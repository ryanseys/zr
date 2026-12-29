# frozen_string_literal: true
# zr-test: runtime

require "test_helper"
require_relative "../support/c_ext"

# The C API that the own C of bigdecimal, nkf and syslog calls:
# rb_Rational, rb_complex_real/imag, rb_opts_exception_p, rb_f_sprintf,
# the errors of rb_num_coerce_*, NUM2LL, NUM2ULL and NUM2DBL, rb_ary_replace,
# rb_respond_to, rb_eql and rb_cmpint, an object's encoding and descriptor,
# ruby_version, rb_define_dummy_encoding and the Ractor-local pointers that
# prism's and ffi's C read, each against ruby's answer.
class CExtBundledGemsCApiTest < Minitest::Test
  SOURCE = <<~'C'
    #include <ruby.h>
    #include <ruby/encoding.h>
    #include <ruby/io.h>
    #include <ruby/ractor.h>

    int rb_opts_exception_p(VALUE opts, int default_value);

    static VALUE b_rational(VALUE self, VALUE n, VALUE d) { return rb_Rational(n, d); }
    static VALUE b_parts(VALUE self, VALUE z) { return rb_assoc_new(rb_complex_real(z), rb_complex_imag(z)); }
    static VALUE b_exception(VALUE self, VALUE opts) { return INT2FIX(rb_opts_exception_p(opts, 7)); }
    static VALUE b_sprintf(VALUE self, VALUE args) { return rb_f_sprintf((int)RARRAY_LEN(args), RARRAY_CONST_PTR(args)); }
    static VALUE b_coerce(VALUE self, VALUE x, VALUE y) { return rb_num_coerce_bin(x, y, '+'); }
    static VALUE b_relop(VALUE self, VALUE x, VALUE y) { return rb_num_coerce_relop(x, y, '<'); }
    static VALUE b_cmp(VALUE self, VALUE x, VALUE y) { return rb_num_coerce_cmp(x, y, rb_intern("<=>")); }
    static VALUE b_same(VALUE self, VALUE a, VALUE b) { return rb_assoc_new(INT2FIX(rb_eql(a, b)), INT2FIX(rb_cmpint(a, a, b))); }
    static VALUE b_encoding(VALUE self, VALUE o) { return rb_enc_get(o) ? rb_enc_from_encoding(rb_enc_get(o)) : Qnil; }
    static VALUE b_associate(VALUE self, VALUE s, VALUE i) { return rb_enc_associate_index(s, NUM2INT(i)); }
    static VALUE b_descriptor(VALUE self, VALUE io) { return INT2FIX(rb_io_descriptor(io)); }
    RUBY_EXTERN const char ruby_version[];
    static rb_ractor_local_key_t ptr_key;
    static VALUE b_ll(VALUE self, VALUE v) { return LL2NUM(NUM2LL(v)); }
    static VALUE b_ull(VALUE self, VALUE v) { return ULL2NUM(NUM2ULL(v)); }
    static VALUE b_dbl(VALUE self, VALUE v) { return DBL2NUM(NUM2DBL(v)); }
    static VALUE b_replace(VALUE self, VALUE a, VALUE b) { return rb_ary_replace(a, b); }
    static VALUE b_bare(VALUE self, VALUE o, VALUE name) { return rb_funcallv(o, rb_sym2id(name), 0, NULL); }
    static VALUE b_respond(VALUE self, VALUE o) { return rb_respond_to(o, rb_intern("go")) ? Qtrue : Qfalse; }
    static VALUE b_version(VALUE self) { return rb_str_new_cstr(ruby_version); }
    static VALUE b_ptr(VALUE self) {
      void *before = rb_ractor_local_storage_ptr(ptr_key);
      rb_ractor_local_storage_ptr_set(ptr_key, (void *)&ptr_key);
      return rb_assoc_new(before ? Qtrue : Qfalse, rb_ractor_local_storage_ptr(ptr_key) == (void *)&ptr_key ? Qtrue : Qfalse);
    }
    static VALUE b_dummy(VALUE self, VALUE name) {
      int index = rb_define_dummy_encoding(StringValueCStr(name));
      return rb_enc_from_encoding(rb_enc_from_index(index));
    }

    void Init_bundledcapi(void) {
      VALUE m = rb_define_module("BundledCApi");
      rb_define_module_function(m, "rational", b_rational, 2);
      rb_define_module_function(m, "parts", b_parts, 1);
      rb_define_module_function(m, "exception", b_exception, 1);
      rb_define_module_function(m, "sprintf", b_sprintf, 1);
      rb_define_module_function(m, "dummy", b_dummy, 1);
      rb_define_module_function(m, "coerce", b_coerce, 2);
      rb_define_module_function(m, "relop", b_relop, 2);
      rb_define_module_function(m, "cmp", b_cmp, 2);
      rb_define_module_function(m, "same", b_same, 2);
      rb_define_module_function(m, "encoding", b_encoding, 1);
      rb_define_module_function(m, "associate", b_associate, 2);
      rb_define_module_function(m, "descriptor", b_descriptor, 1);
      rb_define_module_function(m, "ll", b_ll, 1);
      rb_define_module_function(m, "ull", b_ull, 1);
      rb_define_module_function(m, "dbl", b_dbl, 1);
      rb_define_module_function(m, "replace", b_replace, 2);
      rb_define_module_function(m, "respond", b_respond, 1);
      rb_define_module_function(m, "bare", b_bare, 2);
      rb_define_module_function(m, "version", b_version, 0);
      rb_define_module_function(m, "ptr", b_ptr, 0);
      ptr_key = rb_ractor_local_storage_ptr_newkey(NULL);
    }
  C

  PROGRAM = <<~'RUBY'
    require "bundledcapi"

    p BundledCApi.rational(3, 6), BundledCApi.rational("1/3", 2), BundledCApi.rational(1.5, 1)
    p((BundledCApi.rational(1, 0) rescue $!.class), (BundledCApi.rational(nil, 1) rescue $!.class))
    p BundledCApi.parts(Complex(1, 2)), BundledCApi.parts(Complex(1.5, -0.0))
    p BundledCApi.exception(nil), BundledCApi.exception({}), BundledCApi.exception({ exception: true }), BundledCApi.exception({ exception: false })
    p((BundledCApi.exception({ exception: 1 }) rescue [$!.class, $!.message]), (BundledCApi.exception({ other: 1 }) rescue [$!.class, $!.message]))
    p BundledCApi.sprintf(["%05.1f|%-3s|%x", 3.14159, "a", 255]), BundledCApi.sprintf(["plain"])
    e = BundledCApi.dummy("X-ZR-TEST")
    p e, e.dummy?, e.name, Encoding.find("X-ZR-TEST").equal?(e), Encoding.list.include?(e), "a".force_encoding(e).encoding
p((BundledCApi.dummy("UTF-8") rescue [$!.class, $!.message]))
bad = Object.new
def bad.coerce(_) = 1
good = Object.new
def good.coerce(x) = [x, 2]
none = Object.new
def none.coerce(_) = nil
one = Object.new
def one.coerce(x) = [x]
[["s"], [nil], [bad], [good], [none], [one], [2.5]].each do |(y)|
  p(%i[coerce relop cmp].map { |name| BundledCApi.send(name, 1, y) rescue [$!.class, $!.message.sub(/#<Object:\w+>/, "an Object")] })
end
    [1e30, -1e30, Float::NAN, 2.5, 2**70].each do |v|
      p [(BundledCApi.ll(v) rescue $!.message), (BundledCApi.ull(v) rescue $!.message)]
    end
    p BundledCApi.dbl(3), BundledCApi.dbl(1r / 4), (BundledCApi.dbl(Object.new) rescue [$!.class, $!.message])
    a = [1]
    p BundledCApi.replace(a, [2, 3]).equal?(a), a, BundledCApi.version == RUBY_VERSION
    p BundledCApi.ptr, BundledCApi.ptr
    # Any true answer of eql? and > counts, and C reads the encoding and the
    # descriptor of the objects that have one.
    yes = Struct.new(:encoding, :fileno) do
      def eql?(_) = 1
      def >(_) = "yes"
    end
    p BundledCApi.same(yes.new, 1), BundledCApi.same(1, 1.0), BundledCApi.same(-2, -2)
    odd = yes.new(Struct.new(:index).new(10**10), 7)
    p ["s", :s, "s".b.to_sym, /s/n, Encoding::UTF_16LE, odd, yes.new("UTF-8"), nil, 1].map { |o| BundledCApi.encoding(o) }
    p BundledCApi.associate(+"s", 1).encoding, (BundledCApi.associate(+"s", 9999) rescue [$!.class, $!.message])
    p BundledCApi.descriptor($stdout), BundledCApi.descriptor(odd)
    p([yes.new(1, nil), yes.new(1, 2**40), "s"].map { |o| BundledCApi.descriptor(o) rescue [$!.class, $!.message] })
    # C can call with no arguments and a null pointer.
    p([[[1], :[]], [String, :autoload?], [{}, :fetch], [Array, :new]].map { |o, m| BundledCApi.bare(o, m) rescue [$!.class, $!.message] })
    # C calls the program's to_f and respond_to?, and no method that only
    # has the name of a core one.
    class Real < Numeric
      def initialize(f) = @f = f
      def to_f = @f
    end
    class List < Array
      def replace(*) = raise("called")
      def size = "size"
    end
    class Integer
      def to_f = 7.5
    end
    class Bare < BasicObject
      def go = 1
    end
    class Asked
      def respond_to?(*) = true
    end
    p BundledCApi.dbl(Real.new(1.5)), BundledCApi.dbl(3), BundledCApi.dbl(2**70), (BundledCApi.dbl(Real.new("x")) rescue [$!.class, $!.message])
    p BundledCApi.replace(List.new([1]), List.new([2, 3])), [Bare.new, BasicObject.new, Asked.new, 1].map { |o| BundledCApi.respond(o) }
  RUBY

  def setup

    skip Zr::Test::CExt::UNSUPPORTED unless Zr::Test::CExt.supported?
    @ext = Zr::Test::CExt.build("bundledcapi", SOURCE)
  end

  def test_each_function_gives_rubys_answer
    ruby, (plain,) = Zr::Test::CExt.outputs_under(@ext, PROGRAM, [{}])
    assert_equal 0, ruby.status, "ruby failed:\n#{ruby.stderr}"
    assert_equal [ruby.stdout, ruby.status], [plain.stdout, plain.status], "zr stderr:\n#{plain.stderr}"
  end
end
