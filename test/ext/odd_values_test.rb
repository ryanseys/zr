# frozen_string_literal: true
# zr-test: runtime

require "test_helper"
require_relative "../support/c_ext"

# Every check and conversion of the C API with a value of each kind: what
# it gives, or its error with the message and the message's encoding, as
# ruby's.
class CExtOddValuesTest < Minitest::Test
  SOURCE = <<~'C'
    #include <ruby.h>
    #include <ruby/encoding.h>
    #include <ruby/io.h>
    #include <errno.h>

    static VALUE pair(long a, long b) { return rb_assoc_new(LONG2NUM(a), LONG2NUM(b)); }
    static VALUE interval(struct timeval t) { return pair(t.tv_sec, t.tv_usec); }
    static VALUE nanoseconds(struct timespec t) { return pair(t.tv_sec, t.tv_nsec); }
    /* ruby keeps a Float in the Time as it is, and shows it as a fraction. */
    static VALUE time_at(VALUE v) {
      if (!RB_INTEGER_TYPE_P(v) && !RB_TYPE_P(v, T_RATIONAL)) return Qnil;
      return rb_inspect(rb_time_num_new(v, INT2FIX(3600)));
    }
    static VALUE known(VALUE v) {
      ID id = RB_TYPE_P(v, T_STRING) ? rb_check_id_cstr(RSTRING_PTR(v), RSTRING_LEN(v), rb_enc_get(v)) : 0;
      return id ? ID2SYM(id) : Qnil;
    }
    static VALUE range(VALUE v) {
      VALUE first, last;
      int exclusive;
      return rb_range_values(v, &first, &last, &exclusive) ? rb_ary_new_from_args(3, first, last, INT2FIX(exclusive)) : Qnil;
    }
    static VALUE part(VALUE v) {
      long at = 0, len = 0;
      VALUE found = rb_range_beg_len(v, &at, &len, 10, 1);
      return found == Qtrue ? pair(at, len) : found;
    }
    static VALUE check(VALUE v, int type) { Check_Type(v, type); return Qtrue; }

    #define FUNCTIONS(F) \
      F(type, INT2FIX(TYPE(v))) F(classname, rb_str_new_cstr(rb_obj_classname(v))) \
      F(double, DBL2NUM(NUM2DBL(v))) F(long, LONG2NUM(NUM2LONG(v))) F(ulong, ULONG2NUM(NUM2ULONG(v))) \
      F(int, INT2NUM(NUM2INT(v))) F(uint, UINT2NUM(NUM2UINT(v))) F(short, INT2NUM(NUM2SHORT(v))) \
      F(ushort, INT2NUM(NUM2USHORT(v))) F(long_long, LL2NUM(NUM2LL(v))) F(ulong_long, ULL2NUM(NUM2ULL(v))) \
      F(chr, INT2NUM(NUM2CHR(v))) F(size, SIZET2NUM(NUM2SIZET(v))) \
      F(Integer, rb_Integer(v)) F(Float, rb_Float(v)) F(String, rb_String(v)) F(Array, rb_Array(v)) \
      F(to_int, rb_to_int(v)) F(to_float, rb_to_float(v)) F(to_symbol, rb_to_symbol(v)) F(to_id, ID2SYM(rb_to_id(v))) \
      F(check_symbol, rb_check_symbol(&v)) F(check_id, rb_check_id(&v) ? Qtrue : Qfalse) \
      F(check_int, rb_check_to_integer(v, "to_int")) F(check_array, rb_check_array_type(v)) \
      F(check_hash, rb_check_hash_type(v)) F(check_string, rb_check_string_type(v)) \
      F(convert, rb_convert_type(v, T_FLOAT, "Float", "to_f")) \
      F(string, StringValue(v)) F(cstr, rb_str_new_cstr(StringValueCStr(v))) F(path, rb_get_path(v)) \
      F(object, check(v, T_OBJECT)) F(struct, check(v, T_STRUCT)) F(bignum, check(v, T_BIGNUM)) \
      F(range, range(v)) F(part, part(v)) F(struct_size, RB_TYPE_P(v, T_STRUCT) ? rb_struct_size(v) : Qnil) \
      F(interval, interval(rb_time_interval(v))) F(timeval, interval(rb_time_timeval(v))) F(known, known(v)) \
      F(nanoseconds, nanoseconds(rb_time_timespec_interval(v))) F(timespec, nanoseconds(rb_time_timespec(v))) \
      F(time, time_at(v)) \
      F(as_string, rb_obj_as_string(v)) F(inspect, rb_inspect(v)) \
      F(encoding, rb_enc_from_encoding(rb_to_encoding(v))) F(encoding_index, INT2NUM(rb_to_encoding_index(v))) \
      F(append, rb_str_append(rb_utf8_str_new_cstr("\xc3\xa9"), v)) \
      F(path2class, rb_path2class(StringValueCStr(v))) F(const_get, rb_const_get_from(rb_cObject, rb_to_id(v))) \
      F(class_name, RB_TYPE_P(v, T_CLASS) ? rb_assoc_new(rb_class_name(v), rb_class_path(v)) : Qnil) F(open, rb_file_open_str(v, "r")) \
      F(sys_fail, (errno = ENOENT, rb_sys_fail_str(v), Qnil)) F(name_error, (rb_name_error(rb_intern("x"), "%"PRIsVALUE, v), Qnil)) \
      F(key_error, (rb_raise(rb_eKeyError, "%+"PRIsVALUE, v), Qnil)) F(frozen, (rb_error_frozen_object(v), Qnil))

    #define DEFINE(name, given) static VALUE o_##name(VALUE self, VALUE v) { return given; }
    FUNCTIONS(DEFINE)
    #define BIND(name, given) rb_define_module_function(odd, #name, o_##name, 1);
    void Init_odd_values(void) {
      VALUE odd = rb_define_module("Odd");
      FUNCTIONS(BIND)
    }
  C

  PROGRAM = <<~'RUBY'
    require "odd_values"
    $VERBOSE = nil

    # An object whose methods give these values.
    def gives(name, **methods)
      Class.new { methods.each { |m, value| define_method(m) { |*| value } } }.tap { |c| Object.const_set(name, c) }.new
    end

    # A path as ruby reads it has no NUL, and names no file of the system.
    sjis = "\x82\xA0".dup.force_encoding("Windows-31J")
    module Outer
      def self.const_missing(name) = raise("asked for #{name}")
      Inner = Class.new
    end
    Pair = Struct.new(:a, :b)
    VALUES = {
      nil: nil, true: true, false: false, "0": 0, "-1": -1, "2**31": 2**31, "2**32": 2**32, "-2**31-1": -2**31 - 1, "2**63": 2**63, "2**64": 2**64,
      "-2**63": -2**63, "-2**63-1": -2**63 - 1, "1.5": 1.5, "-0.5": -0.5, "1e30": 1e30, nan: Float::NAN, infinity: -Float::INFINITY, "2.0**63": 2.0**63,
      rational: -3/2r, complex: 1i, real: Complex(1, 0), text: "abc", number: "12", "é": "é", nul: "a\0b", binary: "\xFF".b, broken: "\xFF",
      utf16: "é".encode("UTF-16LE"), wide: "ab".encode("UTF-16BE"), sjis: sjis, empty: "", symbol: :sym, constant: :Outer, odd: :"a b", ivar: :@a,
      array: [1, 2], pairs: [[1, 2]], hash: { a: 1 }, range: 1..3, exclusive: 2...20, endless: (4..), floats: 1.5..2.5, far: 20..30, huge: (2**70..),
      sequence: 1.step(9, 2), pair: Pair.new(1, 2), time: Time.at(5, 7, :nsec), before: Time.at(-1), regexp: /é/, match: "abc".match(/b/),
      closed: File.open(IO::NULL).tap(&:close), class: Outer::Inner, module: Outer, singleton: Outer.singleton_class, error: ArgumentError.new("é"),
      utf8: Encoding::UTF_8, inner: "Outer::Inner", missing: "Outer::Nope", colon: "Outer:", hidden: "#<Class:0x1>", locale: "locale",
      str: gives(:Str, to_str: "é", inspect: "#<Str>"), str_bad: gives(:StrBad, to_str: 1), str_nil: gives(:StrNil, to_str: nil),
      int: gives(:Int, to_int: 7, to_i: 8), int_bad: gives(:IntBad, to_int: "x", to_i: nil), flo: gives(:Flo, to_f: 1.5), flo_bad: gives(:FloBad, to_f: 1),
      ary: gives(:Ary, to_ary: [1]), ary_bad: gives(:AryBad, to_ary: 1, to_a: 2), hsh: gives(:Hsh, to_hash: { a: 1 }), path: gives(:Path, to_path: "/no/file"),
      shown: gives(:Shown, inspect: "é", to_s: "é"), shown_nil: gives(:ShownNil, inspect: nil, to_s: nil), shown_nul: gives(:ShownNul, inspect: "a\0b", to_s: "a\0b"),
      shown_sjis: gives(:ShownSjis, inspect: sjis, to_s: sjis), basic: BasicObject.new
    }.freeze
    # What stays apart: zr keeps some T_DATA of ruby as plain objects, since
    # C reads a T_DATA's pointer, and ruby cannot write the error for a
    # constant with a name in UTF-16.
    APART = { type: %i[sequence time before utf8], object: %i[sequence time before utf8], const_get: %i[utf16 wide] }.freeze

    def shown(value)
      case value
      when String then "#{value.encoding} #{value.b.gsub(/0x\h{9,}/, "0x").inspect}"
      when Array then "[#{value.map { |v| shown(v) }.join(", ")}]"
      when Numeric, Symbol, Module, Encoding, Hash, true, false, nil then value.inspect
      else Kernel.instance_method(:class).bind_call(value).name
      end
    end

    Odd.singleton_methods(false).sort.each do |function|
      VALUES.each do |name, value|
        next if APART[function]&.include?(name)

        value = value.dup if String === value
        answer = begin
          shown(Odd.send(function, value))
        rescue StandardError, NotImplementedError => e
          "#{e.class}: #{shown((e.message rescue $!.message))}"
        end
        puts "#{function} #{name}: #{answer}".b
      end
    end
  RUBY

  def setup
    skip Zr::Test::CExt::UNSUPPORTED unless Zr::Test::CExt.supported?
    @ext = Zr::Test::CExt.build("odd_values", SOURCE)
  end

  def test_each_check_and_conversion_gives_rubys_answer
    ruby, zr = Zr::Test::CExt.outputs(@ext, PROGRAM)
    assert_equal 0, ruby.status, "ruby failed:\n#{ruby.stderr}"
    assert_equal [ruby.stdout, ruby.status], [zr.stdout, zr.status], "zr stderr:\n#{zr.stderr}"
  end
end
