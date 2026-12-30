# Derived from the C of CRuby and of its gems (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.

module Zr::Kern
  # The C API's numbers. FIX2LONG, INT2FIX and the flonum tests are
  # inline in an extension; these are the calls that NUM2LONG, LONG2NUM
  # and the rest make for the other cases. Each raises as CRuby's
  # numeric.c and bignum.c do, with their messages.

  # 2^63 and 2^64 as doubles: the bounds of a Float that a long and an
  # unsigned long take (LONG_MAX_PLUS_ONE, ULONG_MAX_PLUS_ONE).
  F64_TWO_63 = 4890909195324358656

  # rb_num2long: an Integer, a Float that fits, or what to_int gives, as a
  # long.
  #: (value) -> word
  def rb_num2long(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_long(v)
  end

  # rb_num2ll: the same, for a long long, which is a long here.
  #: (value) -> word
  def rb_num2ll(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_long_of(v, true)
  end

  # rb_big2long and rb_big2ll: a bignum that fits.
  #: (value) -> word
  def rb_big2long(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_long_of(v, false)
  end

  #: (value) -> word
  def rb_big2ll(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_long_of(v, true)
  end

  #: (value) -> word
  def zr_capi_long(v)
    zr_capi_long_of(v, false)
  end

  # A long, or a long long when `ll`, which only the messages tell apart.
  #: (value, bool) -> word
  def zr_capi_long_of(v, ll)
    v = zr_capi_number(v)
    if zr_fixnum_p(v)
      return zr_fix2long(v)
    end
    if zr_float_p(v)
      d = zr_float_value(v)
      if d < Machine.f64(F64_TWO_63) && d >= Machine.f64(0) - Machine.f64(F64_TWO_63)
        return Machine.to_int(Machine.trunc(d))
      end
      zr_capi_float_range(v, ll ? Machine.bytes("long long\0") : Machine.bytes("integer\0"))
    end
    out = Machine.slot(8)
    if !zr_big_to_long(v, out)
      zr_capi_big_range(Machine.bytes("bignum too big to convert into '%s'\0"), ll ? Machine.bytes("long long\0") : Machine.bytes("long\0"))
    end
    Machine.load64(out, 0)
  end

  # What a conversion to a C number reads: an Integer or a Float as it is,
  # else the Integer that `to_int` gives.
  #: (value) -> value
  def zr_capi_number(v)
    if v == QNIL
      zr_c_result(zr_raise_no_conversion(v, Machine.bytes("Integer"), 7))
    end
    zr_fixnum_p(v) || zr_float_p(v) || zr_big_p(v) ? v : zr_c_result(zr_to_int(v))
  end

  # rb_num2ulong: an Integer as an unsigned long. A negative one wraps,
  # as a C cast does.
  #: (value) -> word
  def rb_num2ulong(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_ulong_of(v, false)
  end

  #: (value) -> word
  def rb_num2ull(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_ulong_of(v, true)
  end

  # rb_big2ulong and rb_big2ull: a bignum that fits, a negative one
  # wrapped.
  #: (value) -> word
  def rb_big2ulong(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_big_ulong(v, false)
  end

  #: (value) -> word
  def rb_big2ull(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_big_ulong(v, true)
  end

  # rb_big_sign: 1 for a bignum of 0 or more, else 0.
  #: (value) -> i32
  def rb_big_sign(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_negative_p(v) ? Machine.i32(0) : Machine.i32(1)
  end

  # rb_num2uint and rb_fix2uint: `v` as an unsigned int.
  #: (value) -> word
  def rb_num2uint(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_unsigned_of(v, 4294967295, Machine.bytes("unsigned int\0"))
  end

  #: (value) -> word
  def rb_fix2uint(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_unsigned_of(v, 4294967295, Machine.bytes("unsigned int\0"))
  end

  # rb_absint_size: the bytes of `v`'s magnitude, and in `*nlz` the zero
  # bits at the top of the last byte.
  #: (value, ptr) -> word
  def rb_absint_size(v, nlz)
    Machine.gates_enter
    zr_c_entered()
    magnitude = zr_c_result(zr_core_send(v, Machine.id(:abs), 0, Machine.ptr(0)))
    bits = zr_fix2long(zr_c_result(zr_core_send(magnitude, Machine.id(:bit_length), 0, Machine.ptr(0))))
    bytes = (bits + 7) / 8
    if nlz != 0
      Machine.store32(nlz, 0, Machine.i32((bytes * 8) - bits))
    end
    bytes
  end

  # rb_absint_numwords: the words of `word_numbits` bits that `v`'s
  # magnitude takes, and in `*nlz` the zero bits at the top of the last
  # one; (size_t)-1 for words of no bits.
  #: (value, word, ptr) -> word
  def rb_absint_numwords(v, word_numbits, nlz)
    Machine.gates_enter
    zr_c_entered()
    if word_numbits == 0
      return 0 - 1
    end
    magnitude = zr_c_result(zr_core_send(v, Machine.id(:abs), 0, Machine.ptr(0)))
    bits = zr_fix2long(zr_c_result(zr_core_send(magnitude, Machine.id(:bit_length), 0, Machine.ptr(0))))
    words = bits / word_numbits
    rest = bits % word_numbits
    if rest != 0
      words += 1
    end
    if nlz != 0
      Machine.store64(nlz, 0, rest == 0 ? 0 : word_numbits - rest)
    end
    words
  end

  # Whether the Integer or Float `v` is below 0.
  #: (value) -> bool
  def zr_capi_negative_p(v)
    if zr_fixnum_p(v)
      return zr_fix2long(v) < 0
    end
    if zr_float_p(v)
      return zr_float_value(v) < Machine.f64(0)
    end
    zr_big_p(v) && zr_big_neg_p(v)
  end

  # `v` as the unsigned C type `type`, whose highest number is `max`, or
  # ruby's RangeError. A negative number passes when the signed type of the
  # same size holds it (check_uint, check_ushort).
  #: (value, word, ptr) -> word
  def zr_capi_unsigned_of(v, max, type)
    v = zr_capi_number(v)
    n = zr_capi_ulong_of(v, false)
    negative = zr_capi_negative_p(v)
    if negative ? n < 0 - (max / 2) - 1 : Machine.ptr(n) > Machine.ptr(max)
      zr_capi_out_of(n, negative, type)
    end
    n
  end

  # `v` as the signed C type `type`, whose highest number is `max`.
  #: (value, word, ptr) -> word
  def zr_capi_signed_of(v, max, type)
    n = zr_capi_long(v)
    if n < 0 - max - 1 || n > max
      zr_capi_out_of(n, n < 0, type)
    end
    n
  end

  # The RangeError of the number `n`, which the C type `type` cannot hold
  # (rb_out_of_int and its kind).
  #: (word, bool, ptr) -> void
  def zr_capi_out_of(n, negative, type)
    fmt = negative ? Machine.bytes("integer %ld too small to convert to '%s'\0") : Machine.bytes("integer %lu too big to convert to '%s'\0")
    zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), fmt, n, Machine.word(type))
  end

  # An unsigned long, or an unsigned long long when `ll`.
  #: (value, bool) -> word
  def zr_capi_ulong_of(v, ll)
    v = zr_capi_number(v)
    if zr_fixnum_p(v)
      return zr_fix2long(v)
    end
    if zr_float_p(v)
      d = zr_float_value(v)
      if d < Machine.f64(F64_TWO_63) && d >= Machine.f64(0) - Machine.f64(F64_TWO_63)
        return Machine.to_int(Machine.trunc(d))
      end
      if d < Machine.f64(F64_TWO_64) && d > Machine.f64(0)
        return Machine.to_int(Machine.trunc(d - Machine.f64(F64_TWO_63))) | Machine.word(0x8000000000000000)
      end
      zr_capi_float_range(v, ll ? Machine.bytes("unsigned long long\0") : Machine.bytes("integer\0"))
    end
    zr_capi_big_ulong(v, ll)
  end

  # A bignum as an unsigned long (an unsigned long long when `ll`): its
  # magnitude below 2^64, negated (wrapping) when the bignum is negative
  # and its magnitude is at most 2^63, as rb_big2ulong gives it.
  #: (value, bool) -> word
  def zr_capi_big_ulong(v, ll)
    out = Machine.slot(8)
    if zr_big_to_long(v, out)
      return Machine.load64(out, 0)
    end
    type = ll ? Machine.bytes("unsigned long long\0") : Machine.bytes("unsigned long\0")
    if zr_big_size(v) > 1
      zr_capi_big_range(Machine.bytes("bignum too big to convert into '%s'\0"), type)
    end
    # Past 2^63, a negative magnitude has no unsigned long.
    if zr_big_neg_p(v)
      zr_capi_big_range(Machine.bytes("bignum out of range of %s\0"), type)
    end
    Machine.load64(zr_big_words(v), 0)
  end

  # rb_num2int and rb_fix2int: as rb_num2long, then within an int.
  #: (value) -> word
  def rb_num2int(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_signed_of(v, 2147483647, Machine.bytes("int\0"))
  end

  #: (value) -> word
  def rb_fix2int(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_signed_of(v, 2147483647, Machine.bytes("int\0"))
  end

  # rb_num2dbl: an Integer or a Float as a double. A String, or a special
  # constant that is no number, has no implicit conversion; Float() takes
  # them.
  #: (value) -> f64
  def rb_num2dbl(v)
    Machine.gates_enter
    zr_c_entered()
    if zr_float_p(v)
      return zr_float_value(v)
    end
    if (zr_special_p(v) && !zr_fixnum_p(v)) || (zr_cell_p(v, T_STRING))
      zr_c_result(zr_raise_no_conversion(v, Machine.bytes("Float"), 5))
    end
    # big2dbl_without_to_f and rat2dbl_without_to_f.
    if zr_fixnum_p(v) || zr_type(v) == T_BIGNUM
      return zr_int_double(v)
    end
    if zr_capi_ruby_type(v) == T_RATIONAL
      return zr_int_double(zr_core_send(v, Machine.id(:numerator), 0, Machine.ptr(0))) /
             zr_int_double(zr_core_send(v, Machine.id(:denominator), 0, Machine.ptr(0)))
    end
    f = zr_capi_convert(v, Machine.bytes("Float"), 5, Machine.id(:to_f), true)
    zr_float_value(zr_capi_converted(v, f, T_FLOAT, Machine.bytes("Float"), 5, Machine.id(:to_f)))
  end

  # rb_int2big (and rb_int2inum, LONG2NUM's call): a long as an Integer.
  #: (word) -> value
  def rb_int2big(n)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_int_from_word(n))
  end

  #: (word) -> value
  def rb_int2inum(n)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_int_from_word(n))
  end

  #: (word) -> value
  def rb_ll2inum(n)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_int_from_word(n))
  end

  # rb_uint2big (and rb_uint2inum, rb_ull2inum): an unsigned long as an
  # Integer.
  #: (word) -> value
  def rb_uint2big(n)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_unsigned(n)
  end

  #: (word) -> value
  def rb_uint2inum(n)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_unsigned(n)
  end

  #: (word) -> value
  def rb_ull2inum(n)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_unsigned(n)
  end

  # The Integer of the unsigned 64 bits `n` (zr_int_from_uword).
  #: (word) -> value
  def zr_capi_unsigned(n)
    zr_c_result(zr_int_from_uword(n))
  end

  # rb_float_new (DBL2NUM): a double as a Float.
  #: (f64) -> value
  def rb_float_new(d)
    Machine.gates_enter
    zr_c_entered()
    zr_float_new(d)
  end

  # rb_float_value (RFLOAT_VALUE): a Float's double.
  #: (value) -> f64
  def rb_float_value(v)
    Machine.gates_enter
    zr_c_entered()
    zr_float_value(v)
  end

  # The RangeErrors of a Float and of a bignum that the C type `type`
  # cannot hold: `float 1e+20 out of range of integer`.
  #: (value, ptr) -> void
  def zr_capi_float_range(v, type)
    zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), Machine.bytes("float %-.10g out of range of %s\0"), Machine.bits(zr_float_value(v)), Machine.word(type))
  end

  #: (ptr, ptr) -> void
  def zr_capi_big_range(fmt, type)
    zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), fmt, Machine.word(type), 0)
  end

  # rb_out_of_int: the RangeError of a long that is not an int.
  #: (word) -> void
  def rb_out_of_int(n)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_out_of(n, n < 0, Machine.bytes("int\0"))
  end

  # rb_out_of_long: the RangeError of a number that is not a long, which
  # rb_len2long raises where rb_len_t is wider than long.
  #: (word) -> void
  def rb_out_of_long(n)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_out_of(n, n < 0, Machine.bytes("long\0"))
  end

  # rb_big2str: `x.to_s(base)`.
  #: (value, i32) -> value
  def rb_big2str(x, base)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:to_s), zr_fix(Machine.sword(base)))
  end

  # rb_complex_new: the Complex `real + imag i`, as Complex.rect makes it.
  #: (value, value) -> value
  def rb_complex_new(real, imag)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(real))
    Machine.store64(args, 8, Machine.word(imag))
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:Complex)), Machine.id(:rect), 2, args))
  end

  # rb_rational_new: the Rational `num / den`, reduced.
  #: (value, value) -> value
  def rb_rational_new(num, den)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(num))
    Machine.store64(args, 8, Machine.word(den))
    zr_c_result(zr_core_send(zr_global(G_KERNEL), Machine.id(:Rational), 2, args))
  end

  # rb_to_float: `v` as a Float. A Float is itself, and any other
  # Numeric gives its `to_f`. Any other value cannot convert: CRuby's
  # TypeError names nil, true and false, and the class of the rest.
  #: (value) -> value
  def rb_to_float(v)
    Machine.gates_enter
    zr_c_entered()
    if zr_float_p(v)
      return v
    end
    if !zr_is_a(v, zr_core_class(Machine.id(:Numeric)))
      zr_c_result(zr_raise_cant_convert(v, Machine.bytes("Float"), 5))
    end
    f = zr_c_result(zr_core_send(v, Machine.id(:to_f), 0, Machine.ptr(0)))
    zr_capi_converted(v, f, T_FLOAT, Machine.bytes("Float"), 5, Machine.id(:to_f))
  end

  # rb_big_norm: a bignum in its smallest form; zr's Integers are always
  # in it.
  #: (value) -> value
  def rb_big_norm(x)
    Machine.gates_enter
    zr_c_entered()
    x
  end

  # rb_big2dbl: the Float nearest the Integer `x`, as a double.
  #: (value) -> f64
  def rb_big2dbl(x)
    Machine.gates_enter
    zr_c_entered()
    zr_float_value(zr_c_result(zr_core_send(x, Machine.id(:to_f), 0, Machine.ptr(0))))
  end

  # rb_big_cmp, rb_big_plus, rb_big_minus, rb_big_mul, rb_big_div,
  # rb_big_modulo, rb_big_pow and rb_big_eq: the Integer operators, for an
  # `x` that C knows to be a bignum.
  #: (value, value) -> value
  def rb_big_cmp(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:<=>), y)
  end

  #: (value, value) -> value
  def rb_big_plus(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:+), y)
  end

  #: (value, value) -> value
  def rb_big_minus(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:-), y)
  end

  #: (value, value) -> value
  def rb_big_mul(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:*), y)
  end

  #: (value, value) -> value
  def rb_big_div(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:/), y)
  end

  #: (value, value) -> value
  def rb_big_modulo(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:%), y)
  end

  #: (value, value) -> value
  def rb_big_pow(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:**), y)
  end

  #: (value, value) -> value
  def rb_big_eq(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(x, Machine.id(:==), y)
  end

  # rb_dbl2big: the Integer of the double `d`, truncated.
  #: (f64) -> value
  def rb_dbl2big(d)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_float_new(d), Machine.id(:to_i), 0, Machine.ptr(0)))
  end

  # do_coerce: the pair that `y.coerce(x)` gives. With no coerce, or with
  # a coerce that gives nil, this is a TypeError when `err`, else nil.
  #: (value, value, bool) -> value
  def zr_capi_coerced(x, y, err)
    if zr_c_result(zr_check_funcall(y, Machine.id(:coerce))) != QTRUE
      if !err
        return Machine.value(QNIL)
      end
      zr_capi_coerce_failed(x, y)
    end
    pair = zr_capi_funcall1(y, Machine.id(:coerce), x)
    if pair == QNIL && !err
      return pair
    end
    if !zr_cell_p(pair, T_ARRAY) || RArray[pair].len != 2
      zr_c_result(zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("coerce must return [x, y]"), 25))
    end
    pair
  end

  # The TypeError for a `y` that gives no pair with `x`.
  #: (value, value) -> void
  def zr_capi_coerce_failed(x, y)
    args = Machine.roots(2)
    Machine.store64(args, 0, Machine.word(zr_special_p(y) || zr_float_p(y) ? zr_c_result(zr_inspect(y)) : zr_real_class(y)))
    Machine.store64(args, 8, Machine.word(zr_real_class(x)))
    zr_capi_raise(zr_global(G_TYPE_ERROR), Machine.bytes("%li\v can't be coerced into %li\v\0"), args)
  end

  # rb_num_coerce_bin: `x id y` after `y.coerce(x)`, as a numeric
  # operator does for an operand it does not know.
  #: (value, value, word) -> value
  def rb_num_coerce_bin(x, y, id)
    Machine.gates_enter
    zr_c_entered()
    pair = zr_capi_coerced(x, y, true)
    zr_capi_funcall1(zr_ary_at(pair, 0), zr_capi_mid(id), zr_ary_at(pair, 1))
  end

  # rb_num_coerce_bit: the same for an operator on bits, which the number
  # that coerce gave can lack: a TypeError about `y`.
  #: (value, value, word) -> value
  def rb_num_coerce_bit(x, y, id)
    Machine.gates_enter
    zr_c_entered()
    pair = zr_capi_coerced(x, y, true)
    r = zr_capi_check_send(zr_ary_at(pair, 0), zr_capi_mid(id), Machine.i32(1), zr_capi_one(zr_ary_at(pair, 1)), Machine.i32(0))
    if r == QUNDEF
      zr_capi_coerce_failed(x, y)
    end
    r
  end

  # rb_num_coerce_relop: the same for a comparison. No coerce, or a coerce
  # that gives nil, is CRuby's "coercion was not possible"; an answer of
  # nil is its "comparator returned nil".
  #: (value, value, word) -> value
  def rb_num_coerce_relop(x, y, id)
    Machine.gates_enter
    zr_c_entered()
    pair = zr_capi_coerced(x, y, false)
    if pair == QNIL
      zr_c_result(zr_cmperr_coerce(x, y))
    end
    r = zr_capi_funcall1(zr_ary_at(pair, 0), zr_capi_mid(id), zr_ary_at(pair, 1))
    if r == QNIL
      zr_c_result(zr_cmperr(x, y))
    end
    r
  end

  # rb_cmperr: raises `comparison of X with Y failed`.
  #: (value, value) -> void
  def rb_cmperr(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_cmperr_reason(x, y, Machine.ptr(0), 0))
  end

  # rb_num_coerce_cmp: `x id y` after `y.coerce(x)`, or nil when `y`
  # has no coerce or its coerce gives nil, as a comparison of a number
  # with what it does not know answers.
  #: (value, value, word) -> value
  def rb_num_coerce_cmp(x, y, id)
    Machine.gates_enter
    zr_c_entered()
    pair = zr_capi_coerced(x, y, false)
    if pair == QNIL
      return pair
    end
    zr_capi_funcall1(zr_ary_at(pair, 0), zr_capi_mid(id), zr_ary_at(pair, 1))
  end

  # rb_int_positive_pow: the Integer `x ** y` for a C long and an
  # unsigned long.
  #: (word, word) -> value
  def rb_int_positive_pow(x, y)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_int_from_word(x), Machine.id(:**), zr_capi_unsigned(y))
  end

  # rb_Rational: `Rational(num, den)`, which converts and raises as the
  # Kernel method does.
  #: (value, value) -> value
  def rb_Rational(num, den)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(num))
    Machine.store64(args, 8, Machine.word(den))
    zr_c_result(zr_core_send(zr_global(G_KERNEL), Machine.id(:Rational), 2, args))
  end

  # rb_complex_real and rb_complex_imag: a Complex's parts.
  #: (value) -> value
  def rb_complex_real(z)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(z, Machine.id(:real), 0, Machine.ptr(0)))
  end

  #: (value) -> value
  def rb_complex_imag(z)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(z, Machine.id(:imaginary), 0, Machine.ptr(0)))
  end

  # rb_rational_num and rb_rational_den: a Rational's numerator and
  # denominator.
  #: (value) -> value
  def rb_rational_num(rat)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(rat, Machine.id(:numerator), 0, Machine.ptr(0)))
  end

  #: (value) -> value
  def rb_rational_den(rat)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(rat, Machine.id(:denominator), 0, Machine.ptr(0)))
  end

  # rb_num2short and rb_fix2short: `v` as a short, and rb_num2ushort and
  # rb_fix2ushort as an unsigned short.
  #: (value) -> i32
  def rb_num2short(v)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(zr_capi_signed_of(v, 32767, Machine.bytes("short\0")))
  end

  #: (value) -> i32
  def rb_fix2short(v)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(zr_capi_signed_of(v, 32767, Machine.bytes("short\0")))
  end

  #: (value) -> i32
  def rb_num2ushort(v)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(zr_capi_unsigned_of(v, 65535, Machine.bytes("unsigned short\0")) & 65535)
  end

  #: (value) -> i32
  def rb_fix2ushort(v)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(zr_capi_unsigned_of(v, 65535, Machine.bytes("unsigned short\0")) & 65535)
  end

  # rb_integer_pack's and rb_integer_unpack's flags (INTEGER_PACK_*): the
  # order of the words and of the bytes in a word, two's complement, and
  # a negative magnitude. The last two are the flags that each takes.
  INTEGER_PACK_MSWORD_FIRST = 0x01
  INTEGER_PACK_MSBYTE_FIRST = 0x10
  INTEGER_PACK_2COMP = 0x80
  INTEGER_PACK_NEGATIVE = 0x200
  INTEGER_PACK_FLAGS = 0x4f3
  INTEGER_UNPACK_FLAGS = 0x7f3

  # rb_integer_pack: the Integer `val` into `numwords` words of `wordsize`
  # bytes at `words`, in the order that `flags` gives: its magnitude, or
  # its two's complement under INTEGER_PACK_2COMP. Returns its sign (-1,
  # 0 or 1), or twice it when the words cannot hold it. zr packs whole
  # bytes: `nails` must be 0.
  #: (value, ptr, word, word, word, i32) -> i32
  def rb_integer_pack(val, words, numwords, wordsize, nails, flags)
    Machine.gates_enter
    zr_c_entered()
    f = Machine.sword(flags)
    zr_capi_pack_format(numwords, wordsize, nails, f, INTEGER_PACK_FLAGS)
    n = zr_capi_to_int(val)
    sign = zr_fix2long(zr_capi_call1(n, Machine.id(:<=>), zr_fix(0)))
    total = numwords * wordsize
    room = zr_capi_call1(zr_fix(1), Machine.id(:<<), zr_fix(total * 8))
    magnitude = zr_c_result(zr_core_send(n, Machine.id(:abs), 0, Machine.ptr(0)))
    complement = sign < 0 && (f & INTEGER_PACK_2COMP) != 0
    fits = zr_capi_call1(magnitude, complement ? Machine.id(:<=) : Machine.id(:<), room) == QTRUE
    low = zr_capi_call1(complement ? n : magnitude, Machine.id(:%), room)
    digits = zr_capi_call1(low, Machine.id(:digits), zr_fix(256))
    i = 0
    while i < total
      byte = i < RArray[digits].len ? zr_fix2long(zr_ary_at(digits, i)) : 0
      Machine.store8(zr_capi_packed_at(words, i, numwords, wordsize, f), 0, Machine.i8(byte))
      i += 1
    end
    Machine.i32(fits ? sign : sign * 2)
  end

  # rb_integer_unpack: the Integer in the `numwords` words of `wordsize`
  # bytes at `words`, read in the order that `flags` gives: a magnitude,
  # negative under INTEGER_PACK_NEGATIVE, or a two's complement under
  # INTEGER_PACK_2COMP. With both flags, the bits above the words are ones.
  #: (ptr, word, word, word, i32) -> value
  def rb_integer_unpack(words, numwords, wordsize, nails, flags)
    Machine.gates_enter
    zr_c_entered()
    f = Machine.sword(flags)
    zr_capi_pack_format(numwords, wordsize, nails, f, INTEGER_UNPACK_FLAGS)
    total = numwords * wordsize
    digits = zr_ary_new(total)
    i = 0
    while i < total
      zr_ary_push(digits, zr_fix(Machine.u8(Machine.load8(zr_capi_packed_at(words, i, numwords, wordsize, f), 0))))
      i += 1
    end
    n = zr_capi_from_digits(digits)
    negative = (f & INTEGER_PACK_NEGATIVE) != 0
    if (f & INTEGER_PACK_2COMP) == 0
      return negative ? zr_c_result(zr_core_send(n, Machine.id(:-@), 0, Machine.ptr(0))) : n
    end
    if negative || (total > 0 && (zr_fix2long(zr_ary_at(digits, total - 1)) & 128) != 0)
      return zr_capi_call1(n, Machine.id(:-), zr_capi_call1(zr_fix(1), Machine.id(:<<), zr_fix(total * 8)))
    end
    n
  end

  # The address of the byte of significance `i` (0 the least) of the
  # packed words: the word and the byte within it in the order of `flags`
  # (native byte order is little-endian here).
  #: (ptr, word, word, word, word) -> ptr
  def zr_capi_packed_at(words, i, numwords, wordsize, flags)
    w = i / wordsize
    b = i % wordsize
    if (flags & INTEGER_PACK_MSWORD_FIRST) != 0
      w = numwords - 1 - w
    end
    if (flags & INTEGER_PACK_MSBYTE_FIRST) != 0
      b = wordsize - 1 - b
    end
    words + ((w * wordsize) + b)
  end

  # The Integer of the base-256 `digits`, the least significant first.
  #: (value) -> value
  def zr_capi_from_digits(digits)
    bytes = zr_capi_call1(zr_c_result(zr_core_send(digits, Machine.id(:reverse), 0, Machine.ptr(0))), Machine.id(:pack),
                          zr_str_new(Machine.bytes("C*"), 2))
    hex = zr_capi_call1(bytes, Machine.id(:unpack1), zr_str_new(Machine.bytes("H*"), 2))
    zr_capi_call1(hex, Machine.id(:to_i), zr_fix(16))
  end

  # validate_integer_pack_format: ruby's errors for sizes and `flags` that
  # give no layout, `known` being the flags that the function takes. zr
  # packs whole bytes, so it takes no `nails`.
  #: (word, word, word, word, word) -> void
  def zr_capi_pack_format(numwords, wordsize, nails, flags, known)
    words = flags & 0x03
    bytes = flags & 0x70
    if (flags | known) != known
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("unsupported flags specified"), 27)
    elsif words == 0 && Machine.ptr(numwords) > Machine.ptr(1)
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("word order not specified"), 24)
    elsif words == 0x03
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("unexpected word order"), 21)
    elsif bytes == 0
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("byte order not specified"), 24)
    elsif (bytes & (bytes - 1)) != 0
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("unexpected byte order"), 21)
    elsif wordsize == 0
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("invalid wordsize: 0"), 19)
    elsif wordsize < 0
      zr_capi_raise_of(zr_global(G_ARGUMENT_ERROR), Machine.bytes("too big wordsize: %lu\0"), wordsize, 0)
    elsif Machine.ptr(wordsize) <= Machine.ptr(nails) / Machine.ptr(8)
      zr_capi_raise_of(zr_global(G_ARGUMENT_ERROR), Machine.bytes("too big nails: %lu\0"), nails, 0)
    elsif Machine.ptr(numwords) > Machine.ptr(0 - 1) / Machine.ptr(wordsize)
      zr_capi_raise_of(zr_global(G_ARGUMENT_ERROR), Machine.bytes("too big numwords * wordsize: %lu * %lu\0"), numwords, wordsize)
    elsif nails != 0
      zr_c_raise(zr_core_class(Machine.id(:NotImplementedError)), Machine.bytes("zr packs no nails"), 17)
    end
  end

  # C functions that are a method of Integer, which CRuby has for a big one
  # as the first operand and zr for any.
  #: (value, value) -> value
  def rb_big_and(x, y) = zr_capi_call1(x, Machine.id(:&), y)

  #: (value, value) -> value
  def rb_big_or(x, y) = zr_capi_call1(x, Machine.id(:|), y)

  #: (value, value) -> value
  def rb_big_xor(x, y) = zr_capi_call1(x, Machine.id(:^), y)

  #: (value, value) -> value
  def rb_big_lshift(x, y) = zr_capi_call1(x, Machine.id(:<<), y)

  #: (value, value) -> value
  def rb_big_rshift(x, y) = zr_capi_call1(x, Machine.id(:>>), y)

  #: (value, value) -> value
  def rb_big_idiv(x, y) = zr_capi_call1(x, Machine.id(:div), y)

  #: (value, value) -> value
  def rb_big_divmod(x, y) = zr_capi_call1(x, Machine.id(:divmod), y)

  #: (value, value) -> value
  def rb_big_eql(x, y) = zr_capi_call1(x, Machine.id(:eql?), y)

  # rb_big_clone: `x` itself, as no C writes to an Integer of zr.
  #: (value) -> value
  def rb_big_clone(x) = x

  #: (value) -> i32
  def rb_bigzero_p(x) = x == zr_fix(0) ? Machine.i32(1) : Machine.i32(0)

  # rb_big_pack and rb_big_unpack: an Integer to and from `n` longs in two's
  # complement, the least significant one first.
  BIG_PACK_FLAGS = 0xc2

  #: (value, ptr, word) -> void
  def rb_big_pack(x, longs, n)
    rb_integer_pack(x, longs, n, 8, 0, Machine.i32(BIG_PACK_FLAGS))
  end

  #: (ptr, word) -> value
  def rb_big_unpack(longs, n) = rb_integer_unpack(longs, n, 8, 0, Machine.i32(BIG_PACK_FLAGS))

  # rb_absint_singlebit_p: whether the magnitude of `v` is a power of two.
  #: (value) -> i32
  def rb_absint_singlebit_p(v)
    Machine.gates_enter
    zr_c_entered()
    n = zr_capi_call0(zr_capi_to_int(v), Machine.id(:abs))
    if n == zr_fix(0)
      return Machine.i32(0)
    end
    below = zr_capi_call1(n, Machine.id(:-), zr_fix(1))
    zr_capi_call1(n, Machine.id(:&), below) == zr_fix(0) ? Machine.i32(1) : Machine.i32(0)
  end

  # C functions that are a method of Complex.
  #: (value) -> value
  def rb_complex_uminus(z) = zr_capi_call0(z, Machine.id(:-@))

  #: (value) -> value
  def rb_complex_conjugate(z) = zr_capi_call0(z, Machine.id(:conjugate))

  #: (value) -> value
  def rb_complex_abs(z) = zr_capi_call0(z, Machine.id(:abs))

  #: (value) -> value
  def rb_complex_arg(z) = zr_capi_call0(z, Machine.id(:arg))

  #: (value, value) -> value
  def rb_complex_plus(x, y) = zr_capi_call1(x, Machine.id(:+), y)

  #: (value, value) -> value
  def rb_complex_minus(x, y) = zr_capi_call1(x, Machine.id(:-), y)

  #: (value, value) -> value
  def rb_complex_mul(x, y) = zr_capi_call1(x, Machine.id(:*), y)

  #: (value, value) -> value
  def rb_complex_div(x, y) = zr_capi_call1(x, Machine.id(:/), y)

  #: (value, value) -> value
  def rb_complex_pow(base, exp) = zr_capi_call1(base, Machine.id(:**), exp)

  # rb_complex_raw: a Complex of the two parts as they are, and
  # rb_dbl_complex_new, one of two doubles.
  #: (value, value) -> value
  def rb_complex_raw(real, imag) = zr_complex_made(zr_core_class(Machine.id(:Complex)), real, imag)

  #: (f64, f64) -> value
  def rb_dbl_complex_new(real, imag)
    Machine.gates_enter
    zr_c_entered()
    zr_complex_made(zr_core_class(Machine.id(:Complex)), zr_float_new(real), zr_float_new(imag))
  end

  # rb_complex_new_polar and rb_Complex: `Complex.polar` and `Complex()`.
  #: (value, value) -> value
  def rb_complex_new_polar(abs, arg)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call2(zr_core_class(Machine.id(:Complex)), Machine.id(:polar), abs, arg)
  end

  #: (value, value) -> value
  def rb_Complex(real, imag) = zr_capi_call2(zr_global(G_KERNEL), Machine.id(:Complex), real, imag)

  # rb_rational_raw: the Rational `num / den`, not reduced, with the sign in
  # `num`.
  #: (value, value) -> value
  def rb_rational_raw(num, den)
    Machine.gates_enter
    zr_c_entered()
    num = zr_capi_to_int(num)
    den = zr_capi_to_int(den)
    if zr_capi_negative_p(den)
      num = zr_capi_call0(num, Machine.id(:-@))
      den = zr_capi_call0(den, Machine.id(:-@))
    end
    zr_rational_made(zr_core_class(Machine.id(:Rational)), num, den)
  end

  # rb_dbl_cmp: `a <=> b` for two doubles, nil when one is NaN.
  #: (f64, f64) -> value
  def rb_dbl_cmp(a, b)
    if a == b
      return zr_fix(0)
    elsif a > b
      return zr_fix(1)
    end
    a < b ? zr_fix(0 - 1) : Machine.value(QNIL)
  end

  # rb_num2fix: `v` as an Integer that is a fixnum.
  #: (value) -> value
  def rb_num2fix(v)
    Machine.gates_enter
    zr_c_entered()
    n = zr_capi_long(v)
    r = zr_int_from_word(n)
    if !zr_special_p(r)
      zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), Machine.bytes("integer %ld out of range of fixnum\0"), n, 0)
    end
    r
  end

  # rb_num_zerodiv: raises CRuby's ZeroDivisionError.
  #: () -> void
  def rb_num_zerodiv
    Machine.gates_enter
    zr_c_entered()
    zr_c_raise(zr_core_class(Machine.id(:ZeroDivisionError)), Machine.bytes("divided by 0"), 12)
  end

  # rb_flt_rationalize and rb_flt_rationalize_with_prec: Float#rationalize.
  #: (value) -> value
  def rb_flt_rationalize(flt) = zr_capi_call0(flt, Machine.id(:rationalize))

  #: (value, value) -> value
  def rb_flt_rationalize_with_prec(flt, prec) = zr_capi_call1(flt, Machine.id(:rationalize), prec)
end
