# frozen_string_literal: true
# zr-test: runtime

require "test_helper"
require_relative "../support/c_ext"

# The C functions of ruby's core that work on values, each with a few
# values of every kind that it takes: what it gives and yields, or its
# error, as ruby's.
class CExtCoreFunctionsTest < Minitest::Test
  SOURCE = <<~'C'
    #include <ruby.h>
    #include <ruby/encoding.h>
    #include <ruby/io.h>
    #include <ruby/random.h>
    #include <ruby/ractor.h>
    #include <ruby/re.h>
    #include <ruby/st.h>
    #include <ruby/util.h>
    #include <errno.h>
    #include <fcntl.h>

    #define LEN(x) (int)RARRAY_LEN(x)
    #define PTR(x) RARRAY_CONST_PTR(x)
    #define CSTR(x) StringValueCStr(x)
    #define NAME(x) SYM2ID(x)
    #define BOOL(x) ((x) ? Qtrue : Qfalse)
    #define ONLY(...) ((__VA_ARGS__), Qnil)
    #define LIST(n, ...) rb_ary_new_from_args(n, __VA_ARGS__)
    #define OWN 1, (VALUE[]){Qfalse}

    static VALUE sent(RB_BLOCK_CALL_FUNC_ARGLIST(y, data)) {
      return LIST(4, y, data, rb_ary_new_from_values(argc, argv), BOOL(rb_keyword_given_p()));
    }
    static VALUE fails(VALUE klass) { rb_raise(klass, "from the body"); return Qnil; }
    static VALUE rescued(VALUE data, VALUE error) { return LIST(2, data, error); }
    static VALUE vrescued(VALUE v, ...) {
      va_list list;
      va_start(list, v);
      VALUE r = rb_vrescue2(fails, v, rescued, Qtrue, list);
      va_end(list);
      return r;
    }
    static VALUE vformat(rb_encoding *enc, const char *fmt, ...) {
      va_list list;
      va_start(list, fmt);
      VALUE r = rb_enc_vsprintf(enc, fmt, list);
      va_end(list);
      return r;
    }
    static VALUE updated(VALUE key, VALUE a, VALUE b) { return LIST(3, key, a, b); }
    static VALUE extracted(VALUE h) {
      VALUE k = rb_extract_keywords(&h);
      return LIST(2, k ? k : ID2SYM(rb_intern("none")), h ? h : ID2SYM(rb_intern("none")));
    }
    static VALUE packed(VALUE v) {
      unsigned long w[3] = {7, 7, 7};
      rb_big_pack(v, w, 2);
      return LIST(3, ULONG2NUM(w[0]), ULONG2NUM(w[1]), ULONG2NUM(w[2]));
    }
    static VALUE unpacked(long a, long b) { return rb_big_unpack((unsigned long[]){a, b}, 2); }
    static VALUE part(VALUE s, long at, long n) {
      char *p = rb_str_subpos(s, at, &n);
      return p ? LIST(2, LONG2NUM(p - RSTRING_PTR(s)), LONG2NUM(n)) : Qnil;
    }
    static VALUE answered(VALUE r) { return RB_UNDEF_P(r) ? ID2SYM(rb_intern("undef")) : r; }
    static VALUE frame(void) {
      ID id;
      VALUE klass;
      int r = rb_frame_method_id_and_class(&id, &klass);
      return LIST(4, INT2FIX(r), ID2SYM(id), klass, ID2SYM(rb_frame_callee()));
    }
    static int some(VALUE v, VALUE to) { rb_ary_push(to, v); return RARRAY_LEN(to) == 2 ? ST_STOP : ST_DELETE; }
    static VALUE members(VALUE set) {
      VALUE to = rb_ary_new();
      rb_set_foreach(set, some, to);
      return LIST(2, to, set);
    }
    static VALUE kinds(ID i) {
      return LIST(7, BOOL(rb_is_const_id(i)), BOOL(rb_is_local_id(i)), BOOL(rb_is_instance_id(i)), BOOL(rb_is_global_id(i)),
                  BOOL(rb_is_class_id(i)), BOOL(rb_is_attrset_id(i)), BOOL(rb_is_junk_id(i)));
    }

    /* The name, the kind of each argument (KINDS in the program), and the call. */
    #define FUNCTIONS(F) \
      F(assoc, "aw", rb_ary_assoc(v, w)) F(rassoc, "aw", rb_ary_rassoc(v, w)) F(ary_cmp, "aw", rb_ary_cmp(v, w)) \
      F(ary_plus, "aw", rb_ary_plus(v, w)) F(ary_each, "a", rb_ary_each(v)) F(resurrect, "a", rb_ary_resurrect(v)) \
      F(ary_modify, "a", ONLY(rb_ary_modify(v))) F(ary_sort, "a", rb_ary_sort(v)) F(ary_rotate, "ai", rb_ary_rotate(v, FIX2LONG(w))) \
      F(call_kw, "PK", rb_proc_call_kw(v, w, 1)) F(call_block, "pa", rb_proc_call_with_block(v, LEN(w), PTR(w), rb_block_proc())) \
      F(call_block_kw, "PK", rb_proc_call_with_block_kw(v, LEN(w), PTR(w), Qnil, 1)) F(method_p, "v", rb_obj_is_method(v)) \
      F(method, "Ma", rb_method_call(LEN(w), PTR(w), v)) F(method_kw, "NK", rb_method_call_kw(LEN(w), PTR(w), v, 1)) \
      F(method_block, "Ma", rb_method_call_with_block(LEN(w), PTR(w), v, Qnil)) F(no_method, "va", rb_method_call(LEN(w), PTR(w), v)) \
      F(method_block_kw, "NK", rb_method_call_with_block_kw(LEN(w), PTR(w), v, Qnil, 1)) \
      F(check_funcall_kw, "OK", answered(rb_check_funcall_kw(v, rb_intern("take"), LEN(w), PTR(w), 1))) \
      F(public_kw, "oK", rb_funcallv_public_kw(v, rb_intern("take"), LEN(w), PTR(w), 1)) \
      F(passing_block, "a", rb_funcall_passing_block(v, rb_intern("map"), 0, 0)) \
      F(passing_block_kw, "oK", rb_funcall_passing_block_kw(v, rb_intern("take"), LEN(w), PTR(w), 1)) \
      F(yield_kw, "K", rb_yield_values_kw(LEN(v), PTR(v), 1)) F(yield_splat, "a", rb_yield_splat(v)) \
      F(yield_splat_kw, "K", rb_yield_splat_kw(v, 1)) F(yield_block, "va", rb_yield_block(v, Qnil, LEN(w), PTR(w), Qnil)) \
      F(eval_cmd, "PK", rb_eval_cmd_kw(v, w, 1)) F(extract, "h", extracted(v)) \
      F(attr, "mz", (rb_attr(v, NAME(w), 1, 1, 1), rb_class_instance_methods(OWN, v))) \
      F(define_attr, "mz", (rb_define_attr(v, rb_id2name(NAME(w)), 1, 1), rb_class_instance_methods(OWN, v))) \
      F(const_defined, "my", BOOL(rb_const_defined_from(v, NAME(w)))) F(const_remove, "my", rb_const_remove(v, NAME(w))) \
      F(remove_method, "my", ONLY(rb_remove_method(v, rb_id2name(NAME(w))))) F(remove_method_id, "my", ONLY(rb_remove_method_id(v, NAME(w)))) \
      F(cv_set, "my", (rb_cv_set(v, rb_id2name(NAME(w)), Qtrue), rb_cv_get(v, rb_id2name(NAME(w))))) F(cv_get, "my", rb_cv_get(v, rb_id2name(NAME(w)))) \
      F(define_cv, "my", (rb_define_class_variable(v, rb_id2name(NAME(w)), Qtrue), rb_mod_class_variables(0, 0, v))) \
      F(remove_cv, "mw", rb_mod_remove_cvar(v, w)) F(remove_cv_name, "my", rb_mod_remove_cvar(v, w)) F(cv_defined, "my", rb_cvar_defined(v, NAME(w))) \
      F(remove_iv, "Oy", rb_obj_remove_instance_variable(v, w)) F(autoload_p, "my", rb_autoload_p(v, NAME(w))) \
      F(autoload_load, "my", rb_autoload_load(v, NAME(w))) F(constants, "m", rb_mod_constants(OWN, v)) \
      F(class_path, "mm", (rb_set_class_path(v, w, "Inner"), rb_mod_name(v))) F(path_cached, "m", rb_class_path_cached(v)) \
      F(included, "m", rb_mod_included_modules(v)) F(public_methods, "m", rb_class_public_instance_methods(OWN, v)) \
      F(protected_methods, "m", rb_class_protected_instance_methods(OWN, v)) F(private_methods, "m", rb_class_private_instance_methods(OWN, v)) \
      F(singleton_methods, "m", rb_obj_singleton_methods(OWN, v)) F(module_exec, "ma", rb_mod_module_exec(LEN(w), PTR(w), v)) \
      F(subclasses, "", rb_class_subclasses(rb_cNumeric)) F(class_real, "c", rb_class_real(v)) \
      F(get_superclass, "c", rb_class_get_superclass(v)) F(inheritable, "v", ONLY(rb_check_inheritable(v))) \
      F(make_exception, "a", rb_make_exception(LEN(v), PTR(v))) F(make_exception_of, "vw", rb_make_exception(2, (VALUE[]){v, w})) \
      F(vrescue2, "E", vrescued(v, rb_eTypeError, rb_eArgError, (VALUE)0)) F(delete_if, "h", rb_hash_delete_if(v)) \
      F(update_by, "hw", rb_hash_update_by(v, w, updated)) F(update, "hw", rb_hash_update_by(v, w, 0)) F(hash, "v", rb_Hash(v)) \
      F(compatible, "vw", rb_enc_from_encoding(rb_enc_compatible(v, w))) F(compatible_texts, "ss", rb_enc_from_encoding(rb_enc_compatible(v, w))) \
      F(enc_capable, "v", BOOL(rb_enc_capable(v))) F(filesystem, "", BOOL(rb_filesystem_encindex() == rb_enc_to_index(rb_filesystem_encoding()))) \
      F(syserr_new, "us", rb_syserr_new(FIX2INT(v) + 1, CSTR(w))) F(mod_sys_fail, "m", ONLY(errno = ENOENT, rb_mod_sys_fail(v, "x"))) \
      F(mod_sys_fail_str, "ms", ONLY(errno = ENOENT, rb_mod_sys_fail_str(v, w))) F(mod_syserr_fail, "ms", ONLY(rb_mod_syserr_fail(v, EPERM, CSTR(w)))) \
      F(mod_syserr_fail_str, "ms", ONLY(rb_mod_syserr_fail_str(v, EACCES, w))) F(readable, "s", ONLY(rb_readwrite_syserr_fail(RB_IO_WAIT_READABLE, EAGAIN, CSTR(v)))) \
      F(writable, "", ONLY(errno = EINPROGRESS, rb_readwrite_sys_fail(RB_IO_WAIT_WRITABLE, "x"))) \
      F(path, "v", rb_get_path_no_checksafe(v)) F(expand_path, "sw", rb_file_expand_path(v, w)) F(absolute_path, "sw", rb_file_absolute_path(v, w)) \
      F(expand_paths, "a", rb_file_s_expand_path(LEN(v), PTR(v))) F(absolute_paths, "a", rb_file_s_absolute_path(LEN(v), PTR(v))) \
      F(dirname, "v", rb_file_dirname(v)) F(directory_p, "v", rb_file_directory_p(Qnil, v)) F(absolute_p, "s", BOOL(rb_is_absolute_path(CSTR(v)))) \
      F(require, "w", rb_require_string(v)) F(provided, "s", BOOL(rb_provided(CSTR(v)))) \
      F(mode_oflags, "s", INT2FIX(rb_io_modestr_oflags(CSTR(v)) & O_ACCMODE)) F(mode_fmode, "s", INT2FIX(rb_io_modestr_fmode(CSTR(v)) & FMODE_READWRITE)) \
      F(coerce_bit, "nn", rb_num_coerce_bit(v, w, '&')) F(coerce_bit_of, "vw", rb_num_coerce_bit(v, w, '|')) F(cmperr, "vw", ONLY(rb_cmperr(v, w))) \
      F(big_and, "Bn", rb_big_and(v, w)) F(big_or, "Bn", rb_big_or(v, w)) F(big_xor, "Bn", rb_big_xor(v, w)) F(big_lshift, "Bi", rb_big_lshift(v, w)) \
      F(big_rshift, "Bi", rb_big_rshift(v, w)) F(big_idiv, "Bn", rb_big_idiv(v, w)) F(big_divmod, "Bw", rb_big_divmod(v, w)) \
      F(big_eql, "Bn", rb_big_eql(v, w)) F(big_clone, "B", rb_big_clone(v)) F(big_zero_p, "B", BOOL(rb_bigzero_p(v))) F(big_pack, "B", packed(v)) \
      F(big_unpack, "uu", unpacked(FIX2LONG(v), FIX2LONG(w))) F(single_bit_p, "B", BOOL(rb_absint_singlebit_p(v))) \
      F(uminus, "C", rb_complex_uminus(v)) F(conjugate, "C", rb_complex_conjugate(v)) F(abs, "C", rb_complex_abs(v)) F(arg, "C", rb_complex_arg(v)) \
      F(plus, "Cn", rb_complex_plus(v, w)) F(minus, "Cn", rb_complex_minus(v, w)) F(mul, "Cn", rb_complex_mul(v, w)) F(div, "Cn", rb_complex_div(v, w)) \
      F(pow, "Cn", rb_complex_pow(v, w)) F(plus_other, "Cw", rb_complex_plus(v, w)) F(complex, "nn", rb_Complex(v, w)) F(complex_raw, "BB", rb_complex_raw(v, w)) \
      F(polar, "ff", rb_complex_new_polar(v, w)) F(complex_double, "ff", rb_dbl_complex_new(NUM2DBL(v), NUM2DBL(w))) F(rational_raw, "BB", rb_rational_raw(v, w)) \
      F(double_cmp, "ff", rb_dbl_cmp(NUM2DBL(v), NUM2DBL(w))) F(num2fix, "v", rb_num2fix(v)) F(zerodiv, "", ONLY(rb_num_zerodiv())) \
      F(rationalize, "f", rb_flt_rationalize(v)) F(rationalize_with, "f", rb_flt_rationalize_with_prec(v, rb_rational_new(INT2FIX(1), INT2FIX(8)))) \
      F(respond_to, "vyu", BOOL(rb_obj_respond_to(v, NAME(w), FIX2INT(x)))) F(instance_exec, "va", rb_obj_instance_exec(LEN(w), PTR(w), v)) \
      F(instance_eval, "v", rb_obj_instance_eval(0, 0, v)) F(receiver, "", rb_current_receiver()) F(frame, "", frame()) \
      F(check_to_int, "v", rb_check_to_int(v)) F(check_to_float, "v", rb_check_to_float(v)) F(copyable, "v", ONLY(rb_check_copyable(v, Qnil))) \
      F(memory_id, "i", rb_memory_id(v)) F(shareable, "v", BOOL(rb_ractor_shareable_p(v))) F(charmap, "", rb_locale_charmap(Qnil)) \
      F(name_error, "ws", ONLY(rb_name_error_str(v, "%s is no name", CSTR(w)))) F(frozen_error, "vw", ONLY(rb_frozen_error_raise(v, "%"PRIsVALUE" stays", w))) \
      F(load_error, "s", ONLY(rb_loaderror("no %s", CSTR(v)))) F(load_error_path, "ws", ONLY(rb_loaderror_with_path(v, "no %s", CSTR(w)))) \
      F(invalid, "s", ONLY(rb_invalid_str(CSTR(v), "Float()"))) F(format, "sew", vformat(rb_to_encoding(w), "%s|%"PRIsVALUE"|%+"PRIsVALUE, CSTR(v), x, x)) \
      F(random_int32, "R", UINT2NUM(rb_random_int32(v))) F(random_real, "R", DBL2NUM(rb_random_real(v))) F(random_bytes, "Ru", rb_random_bytes(v, FIX2LONG(w))) \
      F(random_limited, "Ru", ULONG2NUM(rb_random_ulong_limited(v, FIX2LONG(w)))) \
      F(reg_new, "seu", rb_enc_reg_new(RSTRING_PTR(v), RSTRING_LEN(v), rb_to_encoding(w), FIX2INT(x))) F(regcomp, "q", rb_reg_regcomp(v)) \
      F(quote, "q", rb_reg_quote(v)) F(match2, "r", rb_reg_match2(v)) F(options, "r", INT2FIX(rb_reg_options(v))) F(last_match, "t", rb_reg_last_match(v)) \
      F(match_pre, "t", rb_reg_match_pre(v)) F(match_post, "t", rb_reg_match_post(v)) F(match_last, "t", rb_reg_match_last(v)) \
      F(nth_defined, "ti", rb_reg_nth_defined(FIX2INT(w), v)) F(casecmp, "", INT2FIX(rb_memcicmp("aB1", "Ab2", 3) < 0)) \
      F(set_new, "u", LIST(2, rb_set_new(), rb_set_new_capa(FIX2LONG(v)))) F(set_add, "Sw", LIST(2, BOOL(rb_set_add(v, w)), v)) \
      F(set_delete, "Sw", LIST(2, BOOL(rb_set_delete(v, w)), v)) F(set_clear, "S", rb_set_clear(v)) F(set_lookup, "Sw", BOOL(rb_set_lookup(v, w))) \
      F(set_size, "S", SIZET2NUM(rb_set_size(v))) F(set_foreach, "S", members(v)) \
      F(external, "s", rb_external_str_new_cstr(CSTR(v))) F(external_len, "s", rb_external_str_new(RSTRING_PTR(v), RSTRING_LEN(v))) \
      F(external_enc, "se", rb_external_str_new_with_enc(RSTRING_PTR(v), RSTRING_LEN(v), rb_to_encoding(w))) \
      F(locale, "s", rb_locale_str_new(RSTRING_PTR(v), RSTRING_LEN(v))) F(filesystem_str, "s", rb_filesystem_str_new(RSTRING_PTR(v), RSTRING_LEN(v))) \
      F(interned, "s", rb_interned_str(RSTRING_PTR(v), RSTRING_LEN(v))) F(interned_cstr, "s", rb_interned_str_cstr(CSTR(v))) F(succ, "s", rb_str_succ(v)) \
      F(scrub, "sw", rb_str_scrub(v, w)) F(shared_replace, "ss", (rb_str_shared_replace(v, w), v)) F(export, "s", rb_str_export(v)) \
      F(export_locale, "s", rb_str_export_locale(v)) F(with_class, "ss", rb_str_new_with_class(v, RSTRING_PTR(w), RSTRING_LEN(w))) \
      F(drop_bytes, "su", rb_str_drop_bytes(v, FIX2LONG(w))) F(offset, "su", LONG2NUM(rb_str_offset(v, FIX2LONG(w)))) \
      F(sublen, "s", LONG2NUM(rb_str_sublen(v, RSTRING_LEN(v)))) F(subpos, "si", part(v, FIX2LONG(w), 2)) F(ellipsize, "su", rb_str_ellipsize(v, FIX2LONG(w))) \
      F(comparable, "ss", BOOL(rb_str_comparable(v, w))) F(ascii_only, "s", BOOL(rb_enc_str_asciionly_p(v))) \
      F(struct_alloc, "ka", rb_struct_alloc(v, w)) F(struct_members, "T", rb_ary_dup(rb_struct_members(v))) F(struct_getmember, "Ty", rb_struct_getmember(v, NAME(w))) \
      F(kinds, "y", kinds(NAME(v))) F(attrset, "y", ID2SYM(rb_id_attrset(NAME(v)))) F(symname, "s", BOOL(rb_symname_p(CSTR(v)))) \
      F(enc_symname, "se", BOOL(rb_enc_symname_p(CSTR(v), rb_to_encoding(w)))) F(lambda, "", rb_block_lambda()) \
      F(proc_new, "v", rb_proc_call(rb_proc_new(sent, v), rb_ary_new_from_args(2, v, v)))

    #define DEFINE(name, kinds, call) static VALUE f_##name(int argc, VALUE *argv, VALUE self) { \
      VALUE v = argc > 0 ? argv[0] : Qnil, w = argc > 1 ? argv[1] : Qnil, x = argc > 2 ? argv[2] : Qnil; \
      (void)v; (void)w; (void)x; \
      return call; }
    FUNCTIONS(DEFINE)
    #define BIND(name, kinds, call) rb_define_module_function(m, #name, f_##name, -1); rb_hash_aset(list, ID2SYM(rb_intern(#name)), rb_str_new_cstr(kinds));
    void Init_core_functions(void) {
      VALUE m = rb_define_module("Fn"), list = rb_hash_new();
      rb_define_const(m, "LIST", list);
      FUNCTIONS(BIND)
    }
  C

  PROGRAM = <<~'RUBY'
    require "core_functions"
    $VERBOSE = nil

    class Base
      CONST = 6
      @@a = 5
      def self.b = 1
      def a = 1
      def take(*args, **options) = [args, options]
      protected def shared = 1
      private def own = 2
    end
    module Mixin
      CONST = 1
      @@a = 2
      def a = 1
    end
    class Odd
      def to_str = "é"
      def to_int = 7
      def to_hash = { odd: 1 }
      def coerce(other) = [other, 5]
      def inspect = "#<Odd>"
    end
    class Wrong
      def to_str = 1
      def to_int = "x"
      def to_ary = 1
      def to_hash = 1
      def coerce(other) = 5
      def inspect = "#<Wrong>"
    end
    class Coin
      def bytes(n) = "\x01" * n
      def rand(n = nil) = n ? n / 2 : 0.25
    end
    Pair = Struct.new(:a, :b)
    Texts = Class.new(String)

    # The values of each kind, new ones for each call.
    KINDS = {
      "v" => -> { [nil, true, 0, 2**64, 1.5, 3r, "abc", "é", :a, [1, [2]], [], { a: 1 }, 1..3, Object, Pair.new(1, 2), Odd.new, Wrong.new, ArgumentError.new("é"), Object.new.freeze] },
      "w" => -> { [nil, 1, -2.5, "abc", :@a, [1, 2], { a: 2, "b" => 3 }, Odd.new, Wrong.new] },
      "a" => -> { [[], [2, 1], [[1, 2], ["é", 4]], [1, 2].freeze, [ArgumentError, "x"], ["a/../b", "/x"], [1, { a: 1 }]] },
      "K" => -> { [[1, { a: 1 }], [{}], [{ "s" => 1 }], [1, nil], [Odd.new], [1, 5], [Wrong.new]] },
      "s" => -> { ["abc", "aé", "", "a\xffb", "\xff".b, "Zz9", "r+", Texts.new("é"), "x" * 40, "a[b", "/a/b", "set"].map(&:dup) },
      "q" => -> { KINDS["s"].call.grep_v(Texts) },
      "m" => -> { [Base.clone, Class.new(Base), Mixin.clone, Class.new.freeze] },
      "c" => -> { [Base, Class.new(Base), Object.new.singleton_class] },
      "z" => -> { %i[a CONST @a nope + []=] },
      "y" => -> { KINDS["z"].call.push(:a=, :@@a, :Inner) },
      "i" => -> { [0, 1, -1, 5] },
      "u" => -> { [0, 1, 5] },
      "n" => -> { [0, -1, 5, -2**64, 2**64 + 1, -0.0, 1.5, 1/2r, Complex(1, 2.5), Complex(0, -1)] },
      "B" => -> { [2**64, -2**70, 2**64 + 1] },
      "C" => -> { [Complex(1, 2.5), Complex(-0.0, 1), Complex(0, -3r)] },
      "f" => -> { [0.0, 0.1, 1.5, 3.0] },
      "h" => -> { [{}, { a: 1 }, { a: 1, "s" => 2 }, { "s" => 1 }] },
      "P" => -> { [proc { |*args, **options, &block| [args, options, block&.call] }, ->(a, b = 2) { [a, b] }, ->(k: 1) { k }] },
      "p" => -> { KINDS["P"].call << :then.to_proc },
      "N" => -> { [Base.new.method(:take)] },
      "M" => -> { KINDS["N"].call << method(:Array) },
      "O" => -> { [Base.new, 5] },
      "o" => -> { [Base.new] },
      "E" => -> { [ArgumentError, TypeError] },
      "e" => -> { [Encoding::UTF_8, Encoding::BINARY, Encoding::US_ASCII] },
      "r" => -> { [/é/, /b/n, /a b/ix] },
      "t" => -> { [nil, "abc".match(/b/), "xaéb".match(/(a)(é)?(z)?/)] },
      "R" => -> { [Random.new(42), Coin.new] },
      "S" => -> { [Set[], Set[1, "abc", nil], Set[1].freeze] },
      "k" => -> { [Pair, Class.new(Pair)] },
      "T" => -> { [Pair.new(1, 2)] }
    }.freeze
    ADDRESS = /0x\h{16}/

    def show(value)
      case value
      when String then "#{value.inspect.gsub(ADDRESS, "0x")} #{value.encoding}#{" #{value.class}" unless value.instance_of?(String)}#{" frozen" if value.frozen?}"
      when Array then "[#{value.map { |v| show(v) }.join(", ")}]"
      when Hash then "{#{value.map { |k, v| "#{show(k)} => #{show(v)}" }.join(", ")}}"
      when Exception then "#{value.class}: #{show((value.message rescue $!.class))}#{" #{value.name.inspect}" if value.is_a?(NameError)}"
      else value.inspect.gsub(ADDRESS, "0x")
      end
    end

    Fn::LIST.each do |function, kinds|
      lists = kinds.chars.map { |kind| KINDS.fetch(kind) }
      places = lists.map { |list| (0...list.call.size).to_a }
      (places.empty? ? [[]] : places.first.product(*places.drop(1))).each do |at|
        args = lists.zip(at).map { |list, i| list.call[i] }
        yielded = []
        answer = begin
          Fn.send(function, *args) { |*list, **options| yielded << [list, options]; list[0] }
        rescue Exception => e
          e
        end
        answer = answer.sort if answer.is_a?(Array) && function.end_with?("attr", "methods")
        puts "#{function} #{at.join(" ")}: #{show(answer)} #{show(yielded)} #{show(args[0])}"
      end
    end
  RUBY

  def setup
    skip Zr::Test::CExt::UNSUPPORTED unless Zr::Test::CExt.supported?
    @ext = Zr::Test::CExt.build("core_functions", SOURCE)
  end

  def test_each_function_answers_as_in_ruby
    ruby, zr = Zr::Test::CExt.outputs(@ext, PROGRAM)
    expected = ruby.stdout.lines
    answers = zr.stdout.lines
    assert_equal [expected - answers, ruby.status], [answers - expected, zr.status], "zr stderr:\n#{zr.stderr}"
    assert_operator expected.size, :>, 3000
  end
end
