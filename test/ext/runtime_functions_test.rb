# frozen_string_literal: true
# zr-test: runtime

require "test_helper"
require_relative "../support/c_ext"

# The C functions that reach into ruby's runtime: marks and finalizers,
# the environment, warnings, loading, streams, keywords and fibers, random
# numbers, st tables, and global variables that C defines.
class CExtRuntimeFunctionsTest < Minitest::Test
  SOURCE = <<~'C'
    #include <ruby.h>
    #include <ruby/debug.h>
    #include <ruby/encoding.h>
    #include <ruby/io.h>
    #include <ruby/ractor.h>
    #include <ruby/random.h>
    #include <ruby/st.h>
    #include <ruby/thread.h>
    #include <ruby/util.h>
    #include <errno.h>
    #include <fcntl.h>
    #include <unistd.h>

    #define LEN(x) (int)RARRAY_LEN(x)
    #define PTR(x) RARRAY_CONST_PTR(x)
    #define CSTR(x) StringValueCStr(x)
    #define CSTR_OR_NULL(x) (NIL_P(x) ? NULL : CSTR(x))
    #define BOOL(x) ((x) ? Qtrue : Qfalse)
    #define ONLY(...) ((__VA_ARGS__), Qnil)
    #define LIST(n, ...) rb_ary_new_from_args(n, __VA_ARGS__)

    typedef struct { st_table *hash, *set, *moving, *pinned; } Tables;
    static void tables_mark(void *p) {
      Tables *t = p;
      rb_mark_hash(t->hash); rb_mark_set(t->set); rb_mark_tbl_no_pin(t->moving); rb_mark_tbl(t->pinned);
      rb_mark_hash(0); rb_mark_set(0); rb_mark_tbl_no_pin(0); rb_mark_tbl(0);
    }
    static void tables_compact(void *p) { rb_gc_update_tbl_refs(((Tables *)p)->moving); }
    static void tables_free(void *p) {
      Tables *t = p;
      st_free_table(t->hash); st_free_table(t->set); st_free_table(t->moving); st_free_table(t->pinned); xfree(t);
    }
    static const rb_data_type_t tables_type = {"tables", {tables_mark, tables_free, 0, tables_compact}, 0, 0, RUBY_TYPED_FREE_IMMEDIATELY};
    static VALUE tables_new(int n) {
      Tables *t;
      VALUE v = TypedData_Make_Struct(rb_cObject, Tables, &tables_type, t);
      t->hash = st_init_numtable(); t->set = st_init_numtable(); t->moving = st_init_numtable(); t->pinned = st_init_numtable_with_size(9);
      for (int i = 0; i < n; i++) {
        st_insert(t->hash, rb_sprintf("key %d", i), rb_sprintf("value %d", i)); st_insert(t->set, rb_sprintf("member %d", i), 0);
        st_insert(t->moving, INT2FIX(i), rb_sprintf("moves %d", i)); st_insert(t->pinned, INT2FIX(i), rb_sprintf("stays %d", i));
      }
      return v;
    }
    static int push(st_data_t k, st_data_t v, st_data_t to) { rb_ary_push(to, k); if (v) rb_ary_push(to, v); return ST_CONTINUE; }
    static VALUE tables_read(VALUE v) {
      Tables *t;
      TypedData_Get_Struct(v, Tables, &tables_type, t);
      VALUE to = rb_ary_new();
      st_foreach(t->hash, push, to); st_foreach(t->set, push, to); st_foreach(t->moving, push, to); st_foreach(t->pinned, push, to);
      return to;
    }

    static VALUE errnos(void) {
      rb_errno_set(ENOENT);
      int set = errno, got = rb_errno();
      errno = EPERM;
      return LIST(3, BOOL(set == ENOENT), BOOL(got == ENOENT), BOOL(rb_errno() == EPERM));
    }
    static VALUE cwd(void) { char *p = ruby_getcwd(); VALUE s = rb_str_new_cstr(p); xfree(p); return s; }
    static VALUE warnings(void) {
      rb_compile_warn("dir/file.rb", 12, "%s and %d", "text", 5);
      rb_compile_warning("dir/file.rb", 13, "loud %s", "only");
      rb_category_compile_warn(RB_WARN_CATEGORY_DEPRECATED, "old.rb", 14, "%s is old", "it");
      rb_category_compile_warn(RB_WARN_CATEGORY_EXPERIMENTAL, "new.rb", 15, "%s is new", "it");
      errno = EINVAL;
      rb_sys_warning("%s went wrong", "this");
      return Qnil;
    }

    static rb_io_t *opened(VALUE io) { rb_io_t *f; GetOpenFile(io, f); return f; }
    static VALUE first_line(FILE *f) { char b[20]; VALUE s = fgets(b, 20, f) ? rb_str_new_cstr(b) : Qnil; fclose(f); return s; }
    static VALUE cloexec(int fd) {
      VALUE r = LIST(2, BOOL(fd >= 0), BOOL(fd >= 0 && fcntl(fd, F_GETFD) & FD_CLOEXEC));
      if (fd >= 0) close(fd);
      return r;
    }
    static VALUE piped(int (*make)(int *)) {
      int p[2];
      char c = 0;
      int r = make(p), same = write(p[1], "x", 1) == 1 && read(p[0], &c, 1) == 1 && c == 'x';
      return LIST(4, INT2FIX(r), BOOL(same), cloexec(p[0]), cloexec(p[1]));
    }

    static VALUE sent(RB_BLOCK_CALL_FUNC_ARGLIST(y, data)) {
      return LIST(5, y, data, rb_ary_new_from_values(argc, argv), BOOL(rb_keyword_given_p()), BOOL(!NIL_P(blockarg)));
    }
    static VALUE fiber_body(RB_BLOCK_CALL_FUNC_ARGLIST(y, data)) {
      VALUE h = rb_hash_new();
      rb_hash_aset(h, ID2SYM(rb_intern("k")), sent(y, data, argc, argv, blockarg));
      return rb_fiber_yield_kw(1, &h, RB_PASS_KEYWORDS);
    }

    static int stops_at_7(st_data_t k, st_data_t v, st_data_t to) { rb_ary_push(to, LONG2NUM(k)); return k == 3 ? ST_DELETE : k == 7 ? ST_STOP : ST_CONTINUE; }
    static int drops_odd(st_data_t k, st_data_t v, st_data_t to, int error) { rb_ary_push(to, LONG2NUM(k)); return k % 2 ? ST_DELETE : ST_CHECK; }
    static st_data_t same_key(st_data_t k) { return k; }
    static VALUE longs(const st_data_t *list, st_index_t n) { VALUE to = rb_ary_new(); for (st_index_t i = 0; i < n; i++) rb_ary_push(to, LONG2NUM(list[i])); return to; }
    static VALUE numbers(void) {
      st_table *t = st_init_numtable();
      st_data_t k = 0, v = 0, list[20];
      VALUE to = rb_ary_new();
      for (int i = 0; i < 10; i++) st_add_direct(t, i, i * i);
      rb_ary_push(to, LIST(2, INT2FIX(st_insert2(t, 5, 100, same_key)), INT2FIX(st_insert2(t, 50, 101, same_key))));
      rb_ary_push(to, LIST(3, INT2FIX(st_get_key(t, 5, &k)), LONG2NUM(k), INT2FIX(st_get_key(t, 77, 0))));
      rb_ary_push(to, longs(list, st_keys(t, list, 20))); rb_ary_push(to, longs(list, st_values(t, list, 20)));
      rb_ary_push(to, longs(list, st_keys_check(t, list, 4, Qundef))); rb_ary_push(to, longs(list, st_values_check(t, list, 3, Qundef)));
      rb_ary_push(to, LIST(3, INT2FIX(st_shift(t, &k, &v)), LONG2NUM(k), LONG2NUM(v)));
      st_foreach_safe(t, stops_at_7, to); st_foreach_check(t, drops_odd, to, Qundef);
      k = 4;
      rb_ary_push(to, LIST(2, INT2FIX(st_delete_safe(t, &k, &v, Qundef)), LONG2NUM(v)));
      st_cleanup_safe(t, Qundef);
      rb_ary_push(to, SIZET2NUM(rb_st_table_size(t)));
      while (st_shift(t, &k, 0)) {}
      rb_ary_push(to, LIST(3, SIZET2NUM(t->num_entries), BOOL(rb_st_numcmp(1, 2)), BOOL(rb_st_numhash(5) == rb_st_numhash(5))));
      st_free_table(t);
      return to;
    }

    static VALUE plain, kept, hooked = Qnil, undefined = Qnil, only;
    static int reads, writes;
    static VALUE get_hook(ID id, VALUE *data) {
      reads++;
      if (*data == Qfalse) rb_raise(rb_eIOError, "%s cannot be read", rb_id2name(id));
      return LIST(2, ID2SYM(id), *data);
    }
    static void set_hook(VALUE v, ID id, VALUE *data) {
      writes++;
      if (v == Qfalse) rb_raise(rb_eArgError, "%s cannot be false", rb_id2name(id));
      *data = v;
    }
    static VALUE counts(ID id, VALUE *data) { return LIST(2, INT2FIX(reads), INT2FIX(writes)); }
    static void forget(VALUE v, ID id, VALUE *data) {}
    static VALUE globals(void) {
      plain = rb_str_new_cstr("in C"); rb_define_variable("$rt_plain", &plain); rb_define_readonly_variable("$rt_readonly", &plain);
      kept = LIST(1, INT2FIX(1)); rb_define_variable("rt_kept", &kept);
      hooked = INT2FIX(5);
      rb_define_hooked_variable("$rt_hooked", &hooked, get_hook, set_hook); rb_define_hooked_variable("$rt_default", &hooked, 0, 0);
      rb_define_virtual_variable("$rt_virtual", counts, forget); rb_define_virtual_variable("$rt_none", 0, 0);
      rb_define_hooked_variable("$rt_text", &plain, 0, rb_str_setter);
      rb_define_hooked_variable("$rt_undef", &undefined, rb_gvar_undef_getter, rb_gvar_undef_setter);
      rb_define_virtual_variable("$rt_fixed", counts, rb_gvar_readonly_setter);
      rb_define_hooked_variable("$rt_var", &kept, rb_gvar_var_getter, rb_gvar_var_setter);
      rb_alias_variable(rb_intern("$rt_other"), rb_intern("$rt_plain"));
      return Qnil;
    }
    static VALUE reader(void *k) { rb_attr((VALUE)k, rb_intern("of_a_thread"), 1, 1, 1); rb_define_attr((VALUE)k, "defined", 1, 1); return Qnil; }

    #define FUNCTIONS(F) \
      F(tables, tables_new(FIX2INT(v))) F(tables_read, tables_read(v)) F(finalizer, rb_define_finalizer(v, w)) F(no_finalizer, rb_undefine_finalizer(v)) \
      F(copy_finalizer, ONLY(rb_gc_copy_finalizer(v, w))) F(gc_count, SIZET2NUM(rb_gc_count())) \
      F(setenv, ONLY(ruby_setenv(CSTR(v), CSTR_OR_NULL(w)))) F(unsetenv, ONLY(ruby_unsetenv(CSTR(v)))) F(env_clear, rb_env_clear()) \
      F(cwd, cwd()) F(getwd, rb_dir_getwd()) F(print, ONLY(rb_p(v))) F(write_error, ONLY(rb_write_error2(RSTRING_PTR(v), RSTRING_LEN(v)))) \
      F(errnos, errnos()) F(warnings, warnings()) \
      F(require, rb_f_require(self, v)) F(provide, ONLY(rb_provide(CSTR(v)))) F(provided, BOOL(rb_feature_provided(CSTR(v), 0))) \
      F(initialized, ONLY(rb_io_check_initialized(RFILE(v)->fptr))) F(byte_readable, ONLY(rb_io_check_byte_readable(opened(v)))) \
      F(read_check, ONLY(rb_io_read_check(opened(v)))) F(ungetc, rb_io_ungetc(v, w)) F(ungetbyte, rb_io_ungetbyte(v, w)) \
      F(set_timeout, rb_io_set_timeout(v, w)) F(wait, rb_io_maybe_wait(NUM2INT(v), w, x, y)) \
      F(wait_readable, INT2FIX(rb_io_maybe_wait_readable(NUM2INT(v), w, x))) F(wait_writable, INT2FIX(rb_io_maybe_wait_writable(NUM2INT(v), w, x))) \
      F(io_fdopen, rb_io_fdopen(rb_cloexec_dup(NUM2INT(v)), NUM2INT(w), CSTR_OR_NULL(x))) F(fdopen, first_line(rb_fdopen(rb_cloexec_dup(NUM2INT(v)), "r"))) \
      F(dup, cloexec(rb_cloexec_dup(NUM2INT(v)))) F(dupfd, cloexec(rb_cloexec_fcntl_dupfd(NUM2INT(v), 50))) F(dup2, cloexec(rb_cloexec_dup2(NUM2INT(v), 77))) \
      F(pipe, piped(rb_pipe)) F(cloexec_pipe, piped(rb_cloexec_pipe)) F(gets, rb_gets()) F(reserved, BOOL(rb_reserved_fd_p(NUM2INT(v)))) \
      F(print_line, rb_io_print(0, NULL, v)) F(lastline, rb_lastline_get()) F(set_lastline, ONLY(rb_lastline_set(v))) \
      F(standard, LIST(3, BOOL(rb_ractor_stdin() == rb_stdin), BOOL(rb_ractor_stdout() == rb_stdout), BOOL(rb_ractor_stderr() == rb_stderr))) \
      F(set_standard, ONLY(rb_ractor_stdin_set(v), rb_ractor_stdout_set(w), rb_ractor_stderr_set(x))) \
      F(each, rb_block_call(v, rb_intern("each"), 0, 0, sent, w)) F(proc, rb_proc_new(sent, v)) \
      F(init, ONLY(rb_obj_call_init_kw(v, LEN(w), PTR(w), RB_PASS_KEYWORDS))) F(fiber, rb_fiber_new(fiber_body, v)) \
      F(resume, rb_fiber_resume_kw(v, LEN(w), PTR(w), RB_PASS_KEYWORDS)) F(transfer, rb_fiber_transfer_kw(v, LEN(w), PTR(w), RB_PASS_KEYWORDS)) \
      F(backtrace, rb_make_backtrace()) F(global_const, ONLY(rb_define_global_const("RtGlobal", v))) \
      F(random, LIST(4, UINT2NUM(rb_genrand_int32()), DBL2NUM(rb_genrand_real()), ULONG2NUM(rb_genrand_ulong_limited(1000)), ULONG2NUM(rb_genrand_ulong_limited(0)))) \
      F(reset_seed, ONLY(rb_reset_random_seed())) F(numbers, numbers()) \
      F(data, rb_data_define(NIL_P(v) ? 0 : v, "x", "y", NULL)) F(no_members, rb_data_define(0, NULL)) F(symbols, rb_sym_all_symbols()) \
      F(external, ONLY(rb_enc_set_default_external(v))) F(internal, ONLY(rb_enc_set_default_internal(v))) \
      F(shared, rb_ary_shared_with_p(v, w)) F(clear_cache, ONLY(rb_clear_constant_cache_for_id(SYM2ID(v)))) \
      F(attr_of_a_thread, rb_funcall(rb_thread_create(reader, (void *)v), rb_intern("join"), 0)) \
      F(globals, globals()) F(plain, plain) F(set_plain, ONLY(plain = v)) F(kept, kept) F(gv, rb_gv_get(CSTR(v))) F(set_gv, rb_gv_set(CSTR(v), w)) \
      F(trace, rb_f_trace_var(LEN(v), PTR(v))) F(untrace, rb_f_untrace_var(LEN(v), PTR(v))) F(global_names, rb_f_global_variables())

    #define DEFINE(name, call) static VALUE f_##name(int argc, VALUE *argv, VALUE self) { \
      VALUE v = argc > 0 ? argv[0] : Qnil, w = argc > 1 ? argv[1] : Qnil, x = argc > 2 ? argv[2] : Qnil, y = argc > 3 ? argv[3] : Qnil; \
      (void)v; (void)w; (void)x; (void)y; \
      return call; }
    FUNCTIONS(DEFINE)
    static VALUE super_kw(int argc, VALUE *argv, VALUE self) { return rb_call_super_kw(argc, argv, rb_keyword_given_p()); }
    static VALUE super_called(int argc, VALUE *argv, VALUE self) { return rb_call_super_kw(argc, argv, RB_PASS_CALLED_KEYWORDS); }
    #define BIND(name, call) rb_define_module_function(m, #name, f_##name, -1);
    void Init_runtime_functions(void) {
      VALUE m = rb_define_module("Rt"), k = rb_define_class("Child", rb_const_get(rb_cObject, rb_intern("Parent")));
      FUNCTIONS(BIND)
      rb_define_method(k, "take", super_kw, -1);
      rb_define_method(k, "give", super_called, -1);
      only = rb_str_new_cstr("only C");
      rb_define_variable("$rt_only", &only);
    }
  C

  PROGRAM = <<~'RUBY'
    class Parent
      def initialize(*args, **options) = @got = [args, options]
      def take(*args, **options) = [args, options]
      alias give take
      attr_reader :got
    end
    require "runtime_functions"
    require "stringio"
    require "tempfile"
    $stdout.sync = true
    $stderr = $stdout

    def show(name)
      puts "#{name}: #{yield.inspect}"
    rescue Exception => e
      puts "#{name}: #{e.class}: #{e.message}#{" #{e.name.inspect}" if e.is_a?(NameError)}"
    end

    tables = Rt.tables(50)
    3.times { GC.start; 200.times { "x" * 100 } }
    show(:tables) { read = Rt.tables_read(tables); [read.size, read.first(4), read.last(3), read.grep(String).uniq.size] }
    show(:finalizer) { Rt.finalizer(Object.new, proc {}).map(&:class) }
    show(:finalizer_frozen) { Rt.finalizer("a".freeze, proc {}) }
    show(:finalizer_wrong) { Rt.finalizer(Object.new, 5) }
    show(:finalizer_nil) { Rt.finalizer(nil, proc {}) }
    show(:no_finalizer) { o = Object.new; ObjectSpace.define_finalizer(o, proc { puts "never" }); Rt.no_finalizer(o).equal?(o) }
    show(:copy_finalizer) { a, b = Object.new, Object.new; ObjectSpace.define_finalizer(a, proc { puts "at the end, of the copy" }); Rt.copy_finalizer(b, a); ObjectSpace.undefine_finalizer(a); nil }
    show(:gc_count) { count = Rt.gc_count; GC.start; Rt.gc_count > count }

    show(:setenv) { Rt.setenv("RT_A", "1"); Rt.setenv("RT_É", "ü"); [ENV["RT_A"], ENV["RT_É"], ENV["RT_É"].encoding] }
    show(:unsetenv) { Rt.setenv("RT_A", nil); Rt.unsetenv("RT_É"); [ENV["RT_A"], ENV["RT_É"]] }
    show(:setenv_wrong) { Rt.setenv("a=b", "1") }
    show(:env_clear) { all = ENV.to_h; [Rt.env_clear.equal?(ENV), ENV.size, ENV.replace(all).size == all.size] }
    show(:cwd) { [Rt.cwd == Dir.pwd, Rt.cwd.encoding, Rt.getwd == Dir.pwd, Rt.getwd.encoding] }
    show(:print) { ["é", [1, nil], Class.new { def inspect = raise("no") }.new].each { |v| Rt.print(v) } }
    show(:write_error) { Rt.write_error("to stderr\n"); $stderr = StringIO.new; Rt.write_error("x\0y"); $stderr.string }
    $stderr = $stdout
    show(:errnos) { Rt.errnos }
    [[false, false], [true, true], [nil, true]].each { |verbose, old| show(:warnings) { $VERBOSE = verbose; Warning[:deprecated] = old; Rt.warnings } }
    show(:warnings_seen) do
      $VERBOSE = true
      Warning.extend(Module.new { def warn(text, category: nil) = $stdout.puts("seen #{text.inspect} #{category.inspect}") })
      Rt.warnings
    end
    $VERBOSE = false

    show(:require) { [Rt.require("tempfile"), Rt.require("rt/nope")] }
    show(:require_nil) { Rt.require(nil) }
    show(:provide) { Rt.provide("rt/given"); Rt.provide("rt/two.so"); %w[rt/given rt/given.rb rt/two rt/two.so rt/two.rb rt/none tempfile.rb thread enumerator.so].map { |name| Rt.provided(name) } }

    text = Tempfile.new("rt")
    text << "one\ntwo\nthree\n"
    text.flush
    file = File.open(text.path)
    null = File.open(File::NULL, "w")
    read, write = IO.pipe
    closed = File.open(text.path).tap(&:close)
    show(:checks) { [Rt.initialized(file), Rt.initialized(closed), Rt.byte_readable(file)] }
    show(:byte_readable) { Rt.byte_readable(null) }
    show(:ungetc) { a = file.getc; Rt.ungetc(file, "é"); b = file.getc; Rt.ungetc(file, 0x20ac); [a, b, file.getc] }
    show(:ungetbyte) { Rt.ungetbyte(file, 0x141); Rt.ungetbyte(file, "ab"); Rt.ungetbyte(file, nil); Rt.ungetbyte(file, 2**70 + 66); file.gets }
    [nil, Object.new, 1.5].each { |v| show(:ungetc_wrong) { Rt.ungetc(file, v) } }
    show(:ungetbyte_wrong) { Rt.ungetbyte(file, 1.5) }
    show(:ungetbyte_null) { Rt.ungetbyte(null, 1) }
    show(:set_timeout) { Rt.set_timeout(read, 0.01).equal?(read) && [read.timeout, (read.read(1) rescue $!.class), Rt.set_timeout(read, nil).timeout] }
    ["x", -1].each { |v| show(:set_timeout_wrong) { Rt.set_timeout(read, v) } }
    show(:wait_nothing) { [Rt.wait(Errno::EAGAIN::Errno, read, IO::READABLE, 0), Rt.wait(Errno::EPERM::Errno, read, IO::READABLE, 0)] }
    show(:wait_timeout) { Rt.wait_readable(Errno::EAGAIN::Errno, read, 0.01) }
    show(:wait_closed) { Rt.wait_readable(Errno::EAGAIN::Errno, closed, 0.01) }
    show(:wait_wrong) { Rt.wait(Errno::EAGAIN::Errno, read, "x", 0) }
    write << "more"
    show(:read_check) { Rt.read_check(read) }
    show(:wait) { [Rt.wait(Errno::EAGAIN::Errno, read, IO::READABLE, nil), Rt.wait_readable(Errno::EINTR::Errno, read, 1), Rt.wait_writable(Errno::EAGAIN::Errno, write, nil), Rt.wait_writable(Errno::EBADF::Errno, write, nil)] }
    show(:io_fdopen) { io = Rt.io_fdopen(text.fileno, File::RDONLY, text.path); io.rewind; [io.class, io.path == text.path, io.gets, io.close] }
    show(:io_fdopen_unnamed) { io = Rt.io_fdopen(write.fileno, File::WRONLY, nil); io << "!"; [io.class, io.path, io.close, read.readpartial(9)] }
    show(:fdopen) { text.rewind; Rt.fdopen(text.fileno) }
    show(:duplicates) { %i[dup dupfd dup2].flat_map { |name| [Rt.send(name, text.fileno), Rt.send(name, 987)] } }
    show(:pipes) { [Rt.pipe, Rt.cloexec_pipe, Rt.reserved(text.fileno), Rt.reserved(500)] }
    show(:gets) { ARGV.replace([text.path]); lines = Array.new(4) { Rt.gets }; [lines, $_] }
    show(:lastline) { $_ = "in Ruby"; [Rt.lastline, Rt.set_lastline("from C"), $_] }
    show(:print_line) { $_ = "the line"; out = StringIO.new; Rt.print_line(out); $_ = nil; Rt.print_line(out); out.string }
    show(:standard) do
      before = [$stdin, $stdout, $stderr]
      out = StringIO.new
      Rt.set_standard(file, out, write)
      same = [$stdin.equal?(file), $stdout.equal?(out), $stderr.equal?(write), *Rt.standard]
      puts "into the text"
      Rt.set_standard(*before)
      [same, out.string]
    end

    class Each
      def each
        both = { b: 3 }
        none = {}
        [yield(1, a: 2), yield(a: 1), yield(**both), yield([1, 2], **both), yield(**none), yield(5, **none), yield(both), yield]
      end
      include Enumerable
    end
    show(:each) { Rt.each(Each.new, :data) }
    callee = Rt.proc(:d)
    show(:proc) { [callee.call(1, a: 2), callee.call(a: 1), callee.(1) {}, callee.yield(1, a: 2), callee[1, z: 9], Object.new.instance_exec(1, r: 3, &callee), Each.new.map(&callee)] }
    show(:super) { child = Child.new; %i[take give].map { |name| [child.send(name, 1), child.send(name, 1, a: 2), child.send(name, { a: 1 }), child.send(name, **{})] } }
    show(:init) { [[1, { a: 2 }], [{}], [nil]].map { |args| Parent.allocate.tap { |o| Rt.init(o, args) }.got } }
    show(:init_wrong) { Rt.init(Parent.allocate, [1]) }
    show(:fiber) { f = Rt.fiber(:data); [Rt.resume(f, [2, { a: 1 }]), Rt.resume(f, [{ b: 1 }]), f.alive?] }
    show(:transfer) { [Rt.transfer(Fiber.new { |*args, **options| [args, options] }, [1, { b: 2 }]), Rt.transfer(Fiber.new { 5 }.tap(&:resume), [{}])] }
    def deeper = Rt.backtrace
    show(:backtrace) { deeper.map { |line| line[/[^:]*:.*/] }.map { |line| line.sub(/\A.*\//, "").sub(/\Aprog_\h+/, "") } }

    show(:random) { srand(42); a = Rt.random; srand(42); [a, a == Rt.random, Rt.reset_seed, srand(42) == 42] }
    show(:numbers) { Rt.numbers }
    show(:data) { k = Rt.data(nil); [k.superclass, k.members, k.new(1, 2).to_h, k.new(x: 1, y: 3) == k.new(1, 3), k.frozen?, k.name, Rt.no_members.new] }
    show(:data_of) { parent = Class.new(Data) { def hi = 5 }; k = Rt.data(parent); [k.superclass == parent, k.new(1, 2).hi] }
    show(:data_wrong) { Rt.data(5) }
    show(:symbols) { all = Rt.symbols; [all.include?(:rt_symbol_here), all.all?(Symbol)] }
    show(:external) { was = Encoding.default_external; [Encoding::EUC_JP, "sjis", was].map { |e| Rt.external(e); Encoding.default_external } }
    [nil, "nope"].each { |e| show(:external_wrong) { Rt.external(e) } }
    show(:internal) { [Encoding::EUC_JP, nil].map { |e| Rt.internal(e); Encoding.default_internal } }
    show(:shared) { [Rt.shared([1], [1]), Rt.shared([], []), Rt.clear_cache(:Object), Rt.global_const([1]), RtGlobal] }
    show(:attr_of_a_thread) { k = Class.new; Rt.attr_of_a_thread(k); k.public_instance_methods(false).sort }

    Rt.globals
    show(:plain) { [$rt_plain, $rt_plain = "from Ruby", Rt.plain, Rt.set_plain([1, 2]), $rt_plain, defined?($rt_plain), $rt_other, $rt_other = :x, $rt_plain, $rt_readonly, $rt_only, defined?($rt_nothing)] }
    show(:kept) { Rt.set_gv("rt_kept", ["a" * 50]); GC.start; 200.times { "b" * 50 }; [Rt.kept, Rt.gv("$rt_kept"), $rt_var, $rt_var = 2, Rt.kept] }
    show(:readonly) { $rt_readonly = 1 }
    show(:fixed) { $rt_fixed = 1 }
    show(:hooked) { [$rt_hooked, $rt_hooked = 6, $rt_hooked, $rt_default, defined?($rt_hooked), $rt_virtual = 5, $rt_virtual] }
    show(:hooked_refuses) { $rt_hooked = false }
    show(:hooked_raises) { $rt_default = false; $rt_hooked }
    show(:hooked_again) { $rt_default = 9; [$rt_hooked, $rt_fixed] }
    show(:none) { $rt_none }
    show(:text) { [$rt_text = "a", $rt_plain, $rt_text = nil] }
    show(:text_refuses) { $rt_text = 1 }
    show(:undef) { [$rt_undef, $rt_undef = 5, $rt_undef, $rt_undef = 6, $rt_undef, defined?($rt_undef)] }
    show(:names) { names = Rt.global_names; %i[$rt_plain $rt_kept $rt_readonly $rt_hooked $rt_other $rt_never $stdout].map { |name| names.include?(name) } }
    show(:trace) { seen = []; Rt.trace([:$rt_plain, proc { |v| seen << v }]); $rt_plain = 11; $rt_other = 12; hooks = Rt.untrace([:$rt_plain]); $rt_plain = 13; [seen, hooks.map(&:class)] }
    show(:trace_raises) { Rt.trace([:$rt_hooked, proc { |v| raise "traced #{v}" }]); $rt_hooked = 4 }
    show(:untrace) { [$rt_hooked, Rt.untrace([:$rt_hooked]).size, Rt.untrace([:$rt_hooked])] }
    show(:untrace_unknown) { Rt.untrace([:$rt_unknown_here]) }
    show(:evals) { [eval("$rt_plain = 30"), eval("$rt_plain"), Rt.set_gv("$rt_later", 5), eval("$rt_later")] }
    show(:gv) { "abc" =~ /b/; $_ = "line"; %w[$stdout ~ $& $1 $_ $-w $, a\ b].map { |name| v = Rt.gv(name); v.is_a?(IO) ? v.equal?($stdout) : v } }
    show(:gv_error) { raise "err" rescue [Rt.gv("$!"), Rt.gv("$@").class] }
    { "$!" => 1, "$stdout" => 1, "$1" => 2, "$," => 5 }.each { |name, v| show(name) { Rt.set_gv(name, v) } }
  RUBY

  def setup
    skip Zr::Test::CExt::UNSUPPORTED unless Zr::Test::CExt.supported?
    @ext = Zr::Test::CExt.build("runtime_functions", SOURCE)
  end

  def test_each_function_answers_as_in_ruby
    ruby, runs = Zr::Test::CExt.outputs_under(@ext, PROGRAM, [{}, { "ZR_GC_STRESS" => "1" }])
    assert_equal 0, ruby.status, "ruby failed:\n#{ruby.stderr}"
    expected = ruby.stdout.lines
    runs.each do |zr|
      answers = zr.stdout.lines
      assert_equal [expected - answers, 0], [answers - expected, zr.status], "zr stderr:\n#{zr.stderr}"
    end
  end
end
