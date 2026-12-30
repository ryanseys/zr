# Derived from Ryu (Apache-2.0 or Boost-1.0); see THIRD_PARTY_NOTICES.md.

module Zr::Kern
  # Float: a double, stored as a flonum (CRuby's rotation, when the
  # exponent fits) or in a heap cell. This file has the shortest
  # round-trip digits (Ryu), CRuby's to_s layout, and the arithmetic and
  # comparisons, also with Integer operands.

  class RFloat < Layout
    attr_reader :basic #: RBasic
    attr_accessor :bits #: word
  end

  T_FLOAT = 4
  G_FLOAT = 40
  # The flonum +0.0, 0x8000000000000002, as a signed Word.
  FLONUM_ZERO = -9223372036854775806
  INF_BITS = 9218868437227405312
  # The bits of C's nan("").
  F64_NAN = 0x7FF8_0000_0000_0000
  # The bits of Float::EPSILON (2.0**-52) and of 0.5.
  F64_EPSILON = 0x3CB0_0000_0000_0000
  F64_HALF = 0x3FE0_0000_0000_0000
  # The gates of the Float operators that compiled code does itself on
  # doubles (`Sends#float_operator` in the lowering). The Integer gates are in
  # lib/zr/runtime/kernel/integer.rb.
  GATE_FLO_PLUS = 4194304
  GATE_FLO_MINUS = 8388608
  GATE_FLO_MUL = 16777216
  GATE_FLO_DIV = 33554432
  GATE_FLO_POW = 1 << 14
  GATE_FLO_LT = 67108864
  GATE_FLO_LE = 134217728
  GATE_FLO_GT = 268435456
  GATE_FLO_GE = 536870912
  GATE_FLO_EQ = 1073741824

  #: (value) -> bool
  def zr_flonum_p(v)
    (Machine.word(v) & 3) == 2
  end

  #: (value) -> bool
  def zr_float_p(v)
    zr_flonum_p(v) || (zr_cell_p(v, T_FLOAT))
  end

  #: (value) -> value
  def zr_float_p_m(v)
    zr_bool(zr_float_p(v))
  end

  # Whether `v` is an Integer: a fixnum or a bignum.
  #: (value) -> value
  def zr_integer_p_m(v)
    zr_bool(zr_integer_p(v))
  end

  # Makes a Float from a double: a flonum when the top bits of the
  # exponent are 011 or 100, the flonum zero for +0.0, else a heap cell.
  #: (f64) -> value
  def zr_float_new(d)
    b = Machine.ptr(Machine.bits(d))
    top = (b >> 60) & 7
    if b != 3458764513820540928 && (top == 3 || top == 4)
      rotated = Machine.ushl_wrap(b, 3) | (b >> 61)
      return Machine.value((rotated & 18446744073709551614) | 2)
    end
    if b == 0
      return Machine.value(FLONUM_ZERO)
    end
    f = zr_alloc(T_FLOAT, zr_global(G_FLOAT), RFloat.size)
    RFloat[f].bits = Machine.word(b)
    RBasic[f].flags = RBasic[f].flags | FL_FREEZE
    f
  end

  #: (value) -> f64
  def zr_float_value(v)
    if zr_flonum_p(v)
      if Machine.word(v) == FLONUM_ZERO
        return Machine.f64(0)
      end
      w = Machine.ptr(v)
      b63 = w >> 63
      x = (2 - b63) | (w & 18446744073709551612)
      return Machine.f64((x >> 3) | Machine.ushl_wrap(x, 61))
    end
    Machine.f64(RFloat[v].bits)
  end

  # Converts a Float or Integer operand to a double. For all other values
  # it raises a TypeError and returns undef (it does not call `coerce`).
  #: (value, value, ptr, word, word) -> value
  def zr_float_operand(recv, v, out, mid, kind)
    if zr_integer_p(v)
      Machine.store64(out, 0, Machine.bits(zr_int_double(v)))
      return Machine.value(QNIL)
    end
    if zr_float_p(v)
      Machine.store64(out, 0, Machine.bits(zr_float_value(v)))
      return Machine.value(QNIL)
    end
    zr_num_coerce(recv, v, mid, kind)
  end

  #: (f64) -> bool
  def zr_nan_p(d)
    d != d
  end

  #: (f64) -> bool
  def zr_inf_p(d)
    Machine.fabs(d) == Machine.f64(INF_BITS)
  end

  # --- arithmetic -------------------------------------------------------

  #: (value, word, ptr, value, value) -> value
  def zr_flo_plus(recv, argc, argv, cref, blk)
    out = Machine.slot(8)
    r = zr_float_operand(recv, Machine.value(Machine.load64(argv, 0)), out, Machine.id(:+), 0)
    return r if r != QNIL
    zr_float_new(zr_float_value(recv) + Machine.f64(Machine.load64(out, 0)))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_minus(recv, argc, argv, cref, blk)
    out = Machine.slot(8)
    r = zr_float_operand(recv, Machine.value(Machine.load64(argv, 0)), out, Machine.id(:-), 0)
    return r if r != QNIL
    zr_float_new(zr_float_value(recv) - Machine.f64(Machine.load64(out, 0)))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_mul(recv, argc, argv, cref, blk)
    out = Machine.slot(8)
    r = zr_float_operand(recv, Machine.value(Machine.load64(argv, 0)), out, Machine.id(:*), 0)
    return r if r != QNIL
    zr_float_new(zr_float_value(recv) * Machine.f64(Machine.load64(out, 0)))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_div(recv, argc, argv, cref, blk)
    out = Machine.slot(8)
    r = zr_float_operand(recv, Machine.value(Machine.load64(argv, 0)), out, Machine.id(:/), 0)
    return r if r != QNIL
    zr_float_new(zr_float_div(zr_float_value(recv), Machine.f64(Machine.load64(out, 0))))
  end

  # x / y as CRuby's double_div_double: 0.0 / 0.0 is the NaN of C's nan(),
  # whose sign is clear. A processor can make the other one.
  #: (f64, f64) -> f64
  def zr_float_div(x, y)
    if x == Machine.f64(0) && y == Machine.f64(0)
      return Machine.f64(F64_NAN)
    end
    x / y
  end

  # CRuby's flodivmod: the modulo takes the divisor's sign.
  #: (f64, f64) -> f64
  def zr_float_mod(x, y)
    if zr_nan_p(y)
      return y
    end
    if x == Machine.f64(0) || (zr_inf_p(y) && !zr_inf_p(x))
      m = x
    else
      m = Libc.fmod(x, y)
    end
    if y * m < Machine.f64(0)
      m = m + y
    end
    m
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_mod(recv, argc, argv, cref, blk)
    out = Machine.slot(8)
    r = zr_float_operand(recv, Machine.value(Machine.load64(argv, 0)), out, Machine.id(:%), 0)
    return r if r != QNIL
    y = Machine.f64(Machine.load64(out, 0))
    if y == Machine.f64(0)
      return zr_raise_msg(zr_global(G_ZERO_DIVISION_ERROR), Machine.bytes("divided by 0"), 12)
    end
    zr_float_new(zr_float_mod(zr_float_value(recv), y))
  end

  # The quotient that CRuby's divmod returns: rounded, and one less when
  # the modulo changed sign.
  #: (f64, f64) -> f64
  def zr_float_quotient(x, y)
    if zr_nan_p(y)
      return y
    end
    if x == Machine.f64(0) || (zr_inf_p(y) && !zr_inf_p(x))
      m = x
    else
      m = Libc.fmod(x, y)
    end
    if zr_inf_p(x) && !zr_inf_p(y)
      d = x
    else
      d = Machine.nearest((x - m) / y)
    end
    if y * m < Machine.f64(0)
      d = d - Machine.f64(4607182418800017408)
    end
    d
  end

  # CRuby's rb_dbl_complex_new_polar_pi: the Complex at the angle `ang`
  # times pi. It is exact on the axes, and else uses cospi and sinpi.
  #: (f64, f64) -> value
  def zr_complex_polar_pi(abs, ang)
    whole = Machine.trunc(ang)
    fr = ang - whole
    pair = Machine.roots(2)
    half_turn = Machine.f64(4602678819172646912)
    if fr == half_turn || fr == Machine.f64(0) - half_turn
      # An odd number of quarter turns is on the imaginary axis.
      half = whole / Machine.f64(4611686018427387904)
      odd = (half - Machine.trunc(half)) != Machine.f64(0)
      if odd == (fr > Machine.f64(0))
        abs = -abs
      end
      Machine.store64(pair, 0, Machine.word(zr_float_new(Machine.f64(0))))
      Machine.store64(pair, 8, Machine.word(zr_float_new(abs)))
    else
      Machine.store64(pair, 0, Machine.word(zr_float_new(abs * zr_os_cospi(ang))))
      Machine.store64(pair, 8, Machine.word(zr_float_new(abs * zr_os_sinpi(ang))))
    end
    zr_core_send(zr_core_class(Machine.id(:Complex)), Machine.id(:rectangular), 2, pair)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_pow(recv, argc, argv, cref, blk)
    out = Machine.slot(8)
    r = zr_float_operand(recv, Machine.value(Machine.load64(argv, 0)), out, Machine.id(:**), 0)
    return r if r != QNIL
    x = zr_float_value(recv)
    y = Machine.f64(Machine.load64(out, 0))
    if x < Machine.f64(0) && y != Machine.nearest(y)
      return zr_complex_polar_pi(Libc.pow(Machine.f64(0) - x, y), y)
    end
    zr_float_new(Libc.pow(x, y))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_uminus(recv, argc, argv, cref, blk)
    zr_float_new(-zr_float_value(recv))
  end

  # --- comparison -------------------------------------------------------

  # Returns -1, 0, 1, or 2 when one side is NaN.
  #: (f64, f64) -> word
  def zr_float_cmp(a, b)
    if a < b
      return 0 - 1
    end
    if a > b
      return 1
    end
    if a == b
      return 0
    end
    2
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_eq(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_float_p(other) || zr_integer_p(other)
      return zr_bool(zr_float_cmp_value(recv, other) == 0)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(recv))
    zr_send(other, Machine.id(:==), 1, slot)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_cmp(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if !zr_float_p(other) && !zr_integer_p(other)
      # flo_cmp: an infinite receiver asks the other value's infinite?.
      a = zr_float_value(recv)
      positive = a > Machine.to_f64(0)
      if zr_inf_p(a) && zr_check_funcall(other, Machine.id(:infinite?)) == QTRUE
        i = zr_send(other, Machine.id(:infinite?), 0, 0)
        return i if i == QUNDEF
        if i == QNIL || i == QFALSE
          return zr_fix(positive ? 1 : 0 - 1)
        end
        j = zr_fixnum_p(i) ? zr_fix2long(i) : 1
        if positive
          return zr_fix(j > 0 ? 0 : 1)
        end
        return zr_fix(j < 0 ? 0 : 0 - 1)
      end
      return zr_num_coerce(recv, other, Machine.id(:<=>), 2)
    end
    c = zr_float_cmp_value(recv, other)
    if c == 2
      return Machine.value(QNIL)
    end
    zr_fix(c)
  end

  # `recv <=> other` for a Float and an Integer or a Float. Returns -1, 0,
  # 1, or 2 when they cannot be compared. An Integer compares exactly,
  # never through a rounded double.
  #: (value, value) -> word
  def zr_float_cmp_value(recv, other)
    if zr_integer_p(other)
      c = zr_int_cmp_double(other, zr_float_value(recv))
      return c == 2 ? 2 : 0 - c
    end
    zr_float_cmp(zr_float_value(recv), zr_float_value(other))
  end

  # `<`, `<=`, `>`, `>=` with a Float or Integer. The comparison fails
  # for all other values.
  #: (value, value, word) -> value
  def zr_flo_relate(recv, other, want)
    if !zr_float_p(other) && !zr_integer_p(other)
      if want == 0
        return zr_num_coerce(recv, other, Machine.id(:<), 1)
      end
      if want == 1
        return zr_num_coerce(recv, other, Machine.id(:<=), 1)
      end
      if want == 2
        return zr_num_coerce(recv, other, Machine.id(:>), 1)
      end
      return zr_num_coerce(recv, other, Machine.id(:>=), 1)
    end
    c = zr_float_cmp_value(recv, other)
    if c == 2
      return Machine.value(QFALSE)
    end
    if want == 0
      return zr_bool(c < 0)
    end
    if want == 1
      return zr_bool(c <= 0)
    end
    if want == 2
      return zr_bool(c > 0)
    end
    zr_bool(c >= 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_lt(recv, argc, argv, cref, blk)
    zr_flo_relate(recv, Machine.value(Machine.load64(argv, 0)), 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_le(recv, argc, argv, cref, blk)
    zr_flo_relate(recv, Machine.value(Machine.load64(argv, 0)), 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_gt(recv, argc, argv, cref, blk)
    zr_flo_relate(recv, Machine.value(Machine.load64(argv, 0)), 2)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_ge(recv, argc, argv, cref, blk)
    zr_flo_relate(recv, Machine.value(Machine.load64(argv, 0)), 3)
  end

  # --- conversions ------------------------------------------------------

  # Converts a double to an Integer, truncated.
  #: (f64) -> value
  def zr_float_to_int(d)
    # No number compares with a NaN.
    if Machine.fabs(d) < Machine.f64(4886405595696988160)
      return zr_fix(Machine.to_int(d))
    end
    zr_float_to_big(d)
  end

  # The same for a value past the fixnum range, which becomes a bignum. NaN
  # and the infinities raise FloatDomainError.
  #: (f64) -> value
  def zr_float_to_big(d)
    if zr_nan_p(d) || zr_inf_p(d)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_float(b, d)
      return zr_raise_buf(zr_core_class(Machine.id(:FloatDomainError)), b)
    end
    zr_big_from_double(Machine.trunc(d))
  end
  slow :zr_float_to_big

  #: (value) -> value
  def zr_flo_to_i(recv)
    zr_float_to_int(zr_float_value(recv))
  end

  #: (value) -> value
  def zr_flo_nan_p(recv)
    zr_bool(zr_nan_p(zr_float_value(recv)))
  end

  #: (value) -> value
  def zr_flo_infinite_p(recv)
    d = zr_float_value(recv)
    if zr_inf_p(d)
      return zr_fix(d < Machine.f64(0) ? 0 - 1 : 1)
    end
    Machine.value(QNIL)
  end

  #: (value) -> value
  def zr_flo_finite_p(recv)
    d = zr_float_value(recv)
    zr_bool(!zr_nan_p(d) && !zr_inf_p(d))
  end

  # `Float#abs`. An immediate Float has its sign in the third bit.
  #: (value) -> value
  def zr_flo_abs(v)
    if zr_flonum_p(v)
      return Machine.value(Machine.word(v) & (0 - 5))
    end
    zr_float_new(Machine.fabs(zr_float_value(v)))
  end

  # `Float#hash`: the bits, with -0.0 as 0.0, so equal Floats have the same
  # hash.
  #: (value) -> value
  def zr_flo_hash(v)
    zr_hash_of_code(zr_value_code(v))
  end

  #: (value, value) -> value
  def zr_flo_eql_p(v, other)
    if !zr_float_p(other)
      return Machine.value(QFALSE)
    end
    zr_bool(zr_float_value(v) == zr_float_value(other))
  end

  # The Float of an Integer as ruby's C makes it, with no send of `to_f`,
  # which a program can define again (fix2dbl_without_to_f).
  #: (value) -> value
  def zr_int_float(v)
    zr_float_new(zr_int_double(v))
  end

  #: (word) -> value
  def zr_float_from_bits(bits)
    zr_float_new(Machine.f64(bits))
  end

  # A Float literal that no immediate can be, from the bits that the compiler
  # read.
  #: (ptr, word) -> value
  def zr_float_literal(cell, bits)
    zr_literal_keep(cell, zr_float_from_bits(bits))
  end

  # --- Ryu: the shortest digits that read back as the same double ----------
  #
  # Derived from Ryu (Copyright 2018 Ulf Adams, Apache License 2.0 or Boost
  # Software License 1.0). See THIRD_PARTY_NOTICES.md.

  # (m * mul) >> j for a 128-bit `mul` at `row`, `j` past 64 and under 128.
  #: (ptr, ptr, word) -> ptr
  def zr_ryu_mul_shift(m, row, j)
    _, carry = Machine.umul_add(m, Machine.ptr(Machine.load64(row, 0)), 0, 0)
    low, high = Machine.umul_add(m, Machine.ptr(Machine.load64(row, 8)), carry, 0)
    (low >> (j - 64)) | Machine.ushl_wrap(high, 128 - j)
  end

  #: (word) -> word
  def zr_pow5_bits(e)
    ((e * 1217359) >> 19) + 1
  end

  # Whether `v` divides by five at least `p` times.
  #: (ptr, word) -> bool
  def zr_multiple_of_pow5(v, p)
    n = 0
    while v > 0 && v % 5 == 0
      v = v / 5
      n += 1
    end
    n >= p
  end

  #: (ptr, word) -> bool
  def zr_multiple_of_pow2(v, p)
    (v & ((Machine.ptr(1) << p) - 1)) == 0
  end

  # The decimal digits of a finite, nonzero, positive double: the
  # significand `out[0]` and the power of ten `out[1]`.
  #: (f64, ptr) -> void
  def zr_ryu(d, out)
    bits = Machine.ptr(Machine.bits(d))
    ieee_mantissa = bits & 4503599627370495
    ieee_exponent = Machine.word((bits >> 52) & 2047)
    if ieee_exponent == 0
      e2 = 0 - 1076
      m2 = ieee_mantissa
    else
      e2 = ieee_exponent - 1077
      m2 = Machine.ptr(4503599627370496) | ieee_mantissa
    end
    even = (m2 & 1) == 0
    accept_bounds = even
    mv = m2 * 4
    mm_shift = ieee_mantissa != 0 || ieee_exponent <= 1 ? 1 : 0
    vm_trailing = false
    vr_trailing = false
    if e2 >= 0
      q = ((e2 * 78913) >> 18) - (e2 > 3 ? 1 : 0)
      e10 = q
      k = 125 + zr_pow5_bits(q) - 1
      i = (0 - e2) + q + k
      row = zr_ryu_pow5_inv() + (q * 16)
      vr = zr_ryu_mul_shift(mv, row, i)
      vp = zr_ryu_mul_shift(mv + 2, row, i)
      vm = zr_ryu_mul_shift(mv - 1 - mm_shift, row, i)
      if q <= 21
        if mv % 5 == 0
          vr_trailing = zr_multiple_of_pow5(mv, q)
        elsif accept_bounds
          vm_trailing = zr_multiple_of_pow5(mv - 1 - mm_shift, q)
        elsif zr_multiple_of_pow5(mv + 2, q)
          vp = vp - 1
        end
      end
    else
      q = (((0 - e2) * 732923) >> 20) - ((0 - e2) > 1 ? 1 : 0)
      e10 = q + e2
      i = (0 - e2) - q
      k = zr_pow5_bits(i) - 125
      j = q - k
      row = zr_ryu_pow5() + (i * 16)
      vr = zr_ryu_mul_shift(mv, row, j)
      vp = zr_ryu_mul_shift(mv + 2, row, j)
      vm = zr_ryu_mul_shift(mv - 1 - mm_shift, row, j)
      if q <= 1
        vr_trailing = true
        if accept_bounds
          vm_trailing = mm_shift == 1
        else
          vp = vp - 1
        end
      elsif q < 63
        vr_trailing = zr_multiple_of_pow2(mv, q)
      end
    end
    removed = 0
    last_removed = 0
    if vm_trailing || vr_trailing
      while vp / 10 > vm / 10
        vm_trailing = vm_trailing && vm % 10 == 0
        vr_trailing = vr_trailing && last_removed == 0
        last_removed = Machine.word(vr % 10)
        vr = vr / 10
        vp = vp / 10
        vm = vm / 10
        removed += 1
      end
      if vm_trailing
        while vm % 10 == 0
          vr_trailing = vr_trailing && last_removed == 0
          last_removed = Machine.word(vr % 10)
          vr = vr / 10
          vp = vp / 10
          vm = vm / 10
          removed += 1
        end
      end
      if vr_trailing && last_removed == 5 && vr % 2 == 0
        last_removed = 4
      end
      output = vr
      if (vr == vm && (!accept_bounds || !vm_trailing)) || last_removed >= 5
        output = output + 1
      end
    else
      round_up = false
      while vp / 100 > vm / 100
        round_up = vr % 100 >= 50
        vr = vr / 100
        vp = vp / 100
        vm = vm / 100
        removed += 2
      end
      while vp / 10 > vm / 10
        round_up = vr % 10 >= 5
        vr = vr / 10
        vp = vp / 10
        vm = vm / 10
        removed += 1
      end
      output = vr
      if vr == vm || round_up
        output = output + 1
      end
    end
    Machine.store64(out, 0, Machine.word(output))
    Machine.store64(out, 8, e10 + removed)
  end

  # --- to_s ----------------------------------------------------------------

  # Room for the longest text of a double, with a sign and an exponent.
  FLOAT_TEXT = 32
  # 10**15: a whole number below it is written with its digits and `.0`.
  FLOAT_WHOLE = 1_000_000_000_000_000

  # Appends a double to `b` as Float#to_s writes it.
  #: (ptr, f64) -> void
  def zr_buf_float(b, d)
    text = Machine.slot(FLOAT_TEXT)
    zr_buf_push(b, text, zr_float_text(d, text))
  end

  # Writes a double at `out` as Float#to_s does and returns the count of
  # bytes. It writes digits with a decimal point when the decimal exponent
  # is between -3 and 15 (or 16 with a fraction), else `d.ddde+XX`. NaN,
  # Infinity and -Infinity are written by name.
  #: (f64, ptr) -> word
  def zr_float_text(d, out)
    if zr_nan_p(d)
      zr_memcpy(out, Machine.bytes("NaN"), 3)
      return 3
    end
    p = out
    if Machine.bits(d) < 0
      Machine.store8(p, 0, Machine.i8(45))
      p += 1
      d = -d
    end
    if zr_inf_p(d)
      zr_memcpy(p, Machine.bytes("Infinity"), 8)
      return p + 8 - out
    end
    if d < Machine.to_f64(FLOAT_WHOLE) && Machine.trunc(d) == d
      p += zr_long_digits(Machine.to_int(d), p)
      Machine.store8(p, 0, Machine.i8(46))
      Machine.store8(p, 1, Machine.i8(48))
      return p + 2 - out
    end
    pair = Machine.slot(16)
    zr_ryu(d, pair)
    digits = Machine.load64(pair, 0)
    n = zr_decimal_count(Machine.ptr(digits))
    zr_decimal_text(p, digits, n, Machine.load64(pair, 8) + n) - out
  end

  # Writes `0.ddd * 10**point`, where `ddd` are the `n` digits of `digits`,
  # at `p` and returns the end of the text.
  #: (ptr, word, word, word) -> ptr
  def zr_decimal_text(p, digits, n, point)
    if point > 0 - 4 && point <= 0
      Machine.store8(p, 0, Machine.i8(48))
      Machine.store8(p, 1, Machine.i8(46))
      p = zr_zeros(p + 2, 0 - point)
      zr_decimal_write(p + n, Machine.ptr(digits), n)
      return p + n
    end
    if point > 0 && (point <= 15 || (point == 16 && n > 16))
      if point >= n
        zr_decimal_write(p + n, Machine.ptr(digits), n)
        p = zr_zeros(p + n, point - n)
        Machine.store8(p, 0, Machine.i8(46))
        Machine.store8(p, 1, Machine.i8(48))
        return p + 2
      end
      return zr_pointed(p, digits, n, point)
    end
    p = n == 1 ? zr_pointed(p, digits * 10, 2, 1) : zr_pointed(p, digits, n, 1)
    e = point - 1
    Machine.store8(p, 0, Machine.i8(101))
    Machine.store8(p, 1, Machine.i8(e < 0 ? 45 : 43))
    e = e < 0 ? 0 - e : e
    if e < 10
      Machine.store8(p, 2, Machine.i8(48))
      return p + 3 + zr_long_digits(e, p + 3)
    end
    p + 2 + zr_long_digits(e, p + 2)
  end

  # Writes the `n` digits of `digits` at `p`, with a point after the first
  # `point`, and returns the end.
  #: (ptr, word, word, word) -> ptr
  def zr_pointed(p, digits, n, point)
    zr_decimal_write(p + 1 + n, Machine.ptr(digits), n)
    i = 0
    while i < point
      Machine.store8(p + i, 0, Machine.load8(p + i, 1))
      i += 1
    end
    Machine.store8(p + point, 0, Machine.i8(46))
    p + 1 + n
  end

  #: (ptr, word) -> ptr
  def zr_zeros(p, n)
    while n > 0
      Machine.store8(p, 0, Machine.i8(48))
      p += 1
      n -= 1
    end
    p
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_to_s(recv, argc, argv, cref, blk)
    text = Machine.slot(FLOAT_TEXT)
    zr_str_set_index(zr_str_new(text, zr_float_text(zr_float_value(recv), text)), ENC_USASCII)
  end

  # --- parsing and libm -----------------------------------------------------

  # cos(pi * x) and sin(pi * x), as complex.c computes them when libm has
  # no __cospi and __sinpi: it multiplies x by pi first.
  PI_BITS = 4614256656552045848

  #: (f64) -> f64
  def zr_cos_of_pi_times(x)
    Libc.cos(x * Machine.f64(PI_BITS))
  end

  #: (f64) -> f64
  def zr_sin_of_pi_times(x)
    Libc.sin(x * Machine.f64(PI_BITS))
  end

  #: (ptr, word) -> bool
  def zr_digit_at(p, i)
    c = Machine.u8(Machine.load8(p + i, 0))
    c >= 48 && c <= 57
  end

  # Reads Ruby's decimal Float syntax from `s`: sign, digits with single
  # underscores between them, a fraction (or a bare point after digits),
  # and an exponent. The digits go to `b` without underscores, for
  # strtod. Returns the number of bytes read, or -1 when the text does
  # not start with a number.
  #: (value, ptr) -> word
  def zr_float_scan(s, b)
    p = RString[s].ptr
    n = RString[s].len
    i = 0
    while i < n && (Machine.u8(Machine.load8(p + i, 0)) == 32 || (Machine.u8(Machine.load8(p + i, 0)) >= 9 && Machine.u8(Machine.load8(p + i, 0)) <= 13))
      i += 1
    end
    if i < n && (Machine.u8(Machine.load8(p + i, 0)) == 45 || Machine.u8(Machine.load8(p + i, 0)) == 43)
      zr_buf_byte(b, Machine.u8(Machine.load8(p + i, 0)))
      i += 1
    end
    digits = 0
    while i < n && zr_digit_at(p, i)
      zr_buf_byte(b, Machine.u8(Machine.load8(p + i, 0)))
      digits += 1
      i += 1
      if i + 1 < n && Machine.u8(Machine.load8(p + i, 0)) == 95 && zr_digit_at(p, i + 1)
        i += 1
      end
    end
    fraction = 0
    if digits > 0 && i < n && Machine.u8(Machine.load8(p + i, 0)) == 46 && !(i + 1 < n && zr_digit_at(p, i + 1))
      i += 1
    elsif i + 1 < n && Machine.u8(Machine.load8(p + i, 0)) == 46 && zr_digit_at(p, i + 1)
      zr_buf_byte(b, 46)
      i += 1
      while i < n && zr_digit_at(p, i)
        zr_buf_byte(b, Machine.u8(Machine.load8(p + i, 0)))
        fraction += 1
        i += 1
        if i + 1 < n && Machine.u8(Machine.load8(p + i, 0)) == 95 && zr_digit_at(p, i + 1)
          i += 1
        end
      end
    end
    if digits == 0 && fraction == 0
      return 0 - 1
    end
    if i < n && (Machine.u8(Machine.load8(p + i, 0)) == 101 || Machine.u8(Machine.load8(p + i, 0)) == 69)
      j = i + 1
      if j < n && (Machine.u8(Machine.load8(p + j, 0)) == 45 || Machine.u8(Machine.load8(p + j, 0)) == 43)
        j += 1
      end
      if j < n && zr_digit_at(p, j)
        zr_buf_byte(b, 101)
        k = i + 1
        while k < j
          zr_buf_byte(b, Machine.u8(Machine.load8(p + k, 0)))
          k += 1
        end
        i = j
        while i < n && zr_digit_at(p, i)
          zr_buf_byte(b, Machine.u8(Machine.load8(p + i, 0)))
          i += 1
          if i + 1 < n && Machine.u8(Machine.load8(p + i, 0)) == 95 && zr_digit_at(p, i + 1)
            i += 1
          end
        end
      end
    end
    i
  end

  # ruby_strtod (missing/dtoa.c) reads at most DBL_DIG * 4 significant
  # digits of a fraction: once it has more than 60 digits, it drops each
  # later digit after the point. Every digit before the point counts, and
  # leading zeros count for nothing. This cuts the number in `b` (the text
  # that zr_float_scan wrote) the same way, so that a long fraction rounds
  # as in ruby and not exactly: the system's strtod reads every digit.
  #: (ptr) -> void
  def zr_float_cut_fraction(b)
    q = Buf[b].ptr
    len = Buf[b].len
    i = 0
    if i < len && (Machine.u8(Machine.load8(q, 0)) == 45 || Machine.u8(Machine.load8(q, 0)) == 43)
      i += 1
    end
    nd = 0
    while i < len && zr_digit_at(q, i)
      if nd > 0 || Machine.u8(Machine.load8(q + i, 0)) != 48
        nd += 1
      end
      i += 1
    end
    if i >= len || Machine.u8(Machine.load8(q + i, 0)) != 46
      return
    end
    i += 1
    zeros = 0
    while i < len && zr_digit_at(q, i)
      if nd > 60
        stop = i
        while stop < len && zr_digit_at(q, stop)
          stop += 1
        end
        zr_memmove(q + i, q + stop, len - stop)
        Buf[b].len = len - (stop - i)
        return
      end
      if Machine.u8(Machine.load8(q + i, 0)) == 48
        zeros += 1
      else
        nd = nd == 0 ? 1 : nd + zeros + 1
        zeros = 0
      end
      i += 1
    end
  end

  #: (ptr) -> f64
  def zr_buf_strtod(b)
    zr_float_cut_fraction(b)
    zr_buf_byte(b, 0)
    d = Libc.strtod(Buf[b].ptr, 0)
    zr_buf_free(b)
    d
  end

  # The number that is all of the `n` bytes at `p`, as Marshal writes a Float.
  #: (ptr, word) -> f64
  def zr_text_double(p, n)
    number = Machine.slot(DecimalText.size)
    if zr_decimal_scan(p, n, number) && DecimalText[number].stop == n
      bits = zr_decimal_bits(number)
      if bits != DECIMAL_UNSURE
        return Machine.f64(bits)
      end
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, p, n)
    zr_buf_strtod(b)
  end

  # `String#to_f` for the text that zr_str_to_f does not read itself.
  #: (value) -> value
  def zr_str_to_f_any(s)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    n = zr_float_scan(s, b)
    if n < 0
      zr_buf_free(b)
      return zr_float_new(Machine.f64(0))
    end
    if n < RString[s].len && zr_signed_zero_p(b) && (Machine.u8(Machine.load8(RString[s].ptr + n, 0)) | 32) == 120
      return zr_signed_hex_to_f(s, n + 1, b)
    end
    zr_float_second_pass(s, n, b)
    zr_float_new(zr_buf_strtod(b))
  end

  # Whether the number in `b` is a sign and one zero.
  #: (ptr) -> bool
  def zr_signed_zero_p(b)
    if Buf[b].len != 2
      return false
    end
    sign = Machine.u8(Machine.load8(Buf[b].ptr, 0))
    (sign == 45 || sign == 43) && Machine.u8(Machine.load8(Buf[b].ptr, 1)) == 48
  end

  # `"-0x1F".to_f` is -31.0: to_f gives 0.0 for a hexadecimal number only
  # when no sign is in front of it. `b` has the sign and the zero, and `i`
  # is the offset of the byte after the `x`. An `x` or a `p` without a digit
  # after it gives 0.0, as ruby_strtod then reads nothing.
  #: (value, word, ptr) -> value
  def zr_signed_hex_to_f(s, i, b)
    p = RString[s].ptr
    n = RString[s].len
    read = zr_hex_digit_at(p, i, n) || (i < n && Machine.u8(Machine.load8(p + i, 0)) == 46)
    if read
      zr_buf_byte(b, 120)
      i = zr_hex_digits(p, i, n, b)
      if i < n && Machine.u8(Machine.load8(p + i, 0)) == 46
        i += 1
        if zr_hex_digit_at(p, i, n)
          zr_buf_byte(b, 46)
          i = zr_hex_digits(p, i, n, b)
        end
      end
      if i < n && (Machine.u8(Machine.load8(p + i, 0)) | 32) == 112
        read = zr_hex_exponent(p, i + 1, n, b)
      end
    end
    zr_buf_byte(b, 0)
    d = read ? Libc.strtod(Buf[b].ptr, 0) : Machine.f64(0)
    zr_buf_free(b)
    zr_float_new(d)
  end

  #: (ptr, word, word) -> bool
  def zr_hex_digit_at(p, i, n)
    i < n && zr_hex_digit_p(Machine.u8(Machine.load8(p + i, 0)))
  end

  # Copies the hexadecimal digits from offset `i`, with single underscores
  # between them, and returns the offset after them.
  #: (ptr, word, word, ptr) -> word
  def zr_hex_digits(p, i, n, b)
    while zr_hex_digit_at(p, i, n)
      zr_buf_byte(b, Machine.u8(Machine.load8(p + i, 0)))
      i += 1
      if i < n && Machine.u8(Machine.load8(p + i, 0)) == 95 && zr_hex_digit_at(p, i + 1, n)
        i += 1
      end
    end
    i
  end

  # Copies the decimal exponent after the `p` of a hexadecimal number.
  # Returns false when it has no digit.
  #: (ptr, word, word, ptr) -> bool
  def zr_hex_exponent(p, i, n, b)
    zr_buf_byte(b, 112)
    if i < n && (Machine.u8(Machine.load8(p + i, 0)) == 45 || Machine.u8(Machine.load8(p + i, 0)) == 43)
      zr_buf_byte(b, Machine.u8(Machine.load8(p + i, 0)))
      i += 1
    end
    if i >= n || !zr_digit_at(p, i)
      return false
    end
    while i < n && zr_digit_at(p, i)
      zr_buf_byte(b, Machine.u8(Machine.load8(p + i, 0)))
      i += 1
      if i + 1 < n && Machine.u8(Machine.load8(p + i, 0)) == 95 && zr_digit_at(p, i + 1)
        i += 1
      end
    end
    true
  end

  # The length of a mantissa that rb_cstr_to_dbl's buffer holds,
  # DBL_DIG * 4.
  FLOAT_MANTISSA_MAX = 60

  # rb_cstr_to_dbl reads the text with strtod, and reads it again when
  # strtod stops before its end (at an underscore or a trailing
  # character, the first `n` bytes being the number). The second pass
  # copies the number into a buffer: leading zeros become one, and the
  # mantissa keeps at most FLOAT_MANTISSA_MAX bytes, so a longer one
  # loses its last digits.
  #: (value, word, ptr) -> void
  def zr_float_second_pass(s, n, b)
    p = RString[s].ptr
    second = n < RString[s].len
    i = 0
    while !second && i < n
      second = Machine.u8(Machine.load8(p + i, 0)) == 95
      i += 1
    end
    unless second
      return
    end
    q = Buf[b].ptr
    len = Buf[b].len
    mantissa = 0
    while mantissa < len && Machine.u8(Machine.load8(q + mantissa, 0)) != 101
      mantissa += 1
    end
    start = mantissa > 0 && (Machine.u8(Machine.load8(q, 0)) == 45 || Machine.u8(Machine.load8(q, 0)) == 43) ? 1 : 0
    zeros = 0
    while start + zeros < mantissa && Machine.u8(Machine.load8(q + start + zeros, 0)) == 48
      zeros += 1
    end
    if zeros > 1
      zr_memmove(q + start + 1, q + start + zeros, len - start - zeros)
      len -= zeros - 1
      mantissa -= zeros - 1
    end
    if mantissa > FLOAT_MANTISSA_MAX
      zr_memmove(q + FLOAT_MANTISSA_MAX, q + mantissa, len - mantissa)
      len -= mantissa - FLOAT_MANTISSA_MAX
    end
    Buf[b].len = len
  end

  # `Float(text)`: all the text, except whitespace, must be a number.
  # Returns nil when it is not. A hex form goes to `zr_hex_to_f`.
  #: (value) -> value
  def zr_str_to_f_strict(s)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    n = zr_float_scan(s, b)
    if n < 0
      zr_buf_free(b)
      return Machine.value(QNIL)
    end
    p = RString[s].ptr
    len = RString[s].len
    if n + 1 < len && (Machine.u8(Machine.load8(p + n, 0)) == 120 || Machine.u8(Machine.load8(p + n, 0)) == 88) && zr_buf_last_is_zero(b)
      zr_buf_free(b)
      return zr_hex_to_f(s)
    end
    while n < len && (Machine.u8(Machine.load8(p + n, 0)) == 32 || (Machine.u8(Machine.load8(p + n, 0)) >= 9 && Machine.u8(Machine.load8(p + n, 0)) <= 13))
      n += 1
    end
    if n != len
      zr_buf_free(b)
      return Machine.value(QNIL)
    end
    zr_float_second_pass(s, zr_float_number_end(s), b)
    zr_float_new(zr_buf_strtod(b))
  end

  # The bytes of `s` that its number spans, before any trailing space.
  #: (value) -> word
  def zr_float_number_end(s)
    p = RString[s].ptr
    n = RString[s].len
    while n > 0 && (Machine.u8(Machine.load8(p + n - 1, 0)) == 32 || (Machine.u8(Machine.load8(p + n - 1, 0)) >= 9 && Machine.u8(Machine.load8(p + n - 1, 0)) <= 13))
      n -= 1
    end
    n
  end

  #: (word) -> bool
  def zr_hex_digit_p(c)
    (c >= 48 && c <= 57) || (c >= 97 && c <= 102) || (c >= 65 && c <= 70)
  end

  # `Float("0x1p+3")`: strtod reads the hex form itself, so all the text
  # goes to it. The end pointer shows whether it read all the text.
  #: (value) -> value
  def zr_hex_to_f(s)
    p = RString[s].ptr
    len = RString[s].len
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    i = 0
    while i < len
      c = Machine.u8(Machine.load8(p + i, 0))
      if c != 95
        zr_buf_byte(b, c)
      elsif i == 0 || i + 1 >= len || !zr_hex_digit_p(Machine.u8(Machine.load8(p + i - 1, 0))) ||
            !zr_hex_digit_p(Machine.u8(Machine.load8(p + i + 1, 0)))
        # An underscore stands only between two digits: not next to the
        # 0x prefix, the p of the exponent, or either end.
        zr_buf_free(b)
        return Machine.value(QNIL)
      end
      i += 1
    end
    zr_buf_byte(b, 0)
    last = Machine.slot(8)
    Machine.store64(last, 0, 0)
    d = Libc.strtod(Buf[b].ptr, last)
    stop = Machine.ptr(Machine.load64(last, 0))
    read = stop == 0 ? 0 : stop - Buf[b].ptr
    while read > 0 && read < Buf[b].len - 1 && (Machine.u8(Machine.load8(Buf[b].ptr + read, 0)) == 32 || (Machine.u8(Machine.load8(Buf[b].ptr + read, 0)) >= 9 && Machine.u8(Machine.load8(Buf[b].ptr + read, 0)) <= 13))
      read += 1
    end
    ok = read > 0 && read == Buf[b].len - 1
    zr_buf_free(b)
    ok ? zr_float_new(d) : Machine.value(QNIL)
  end

  #: (ptr) -> bool
  def zr_buf_last_is_zero(b)
    Buf[b].len > 0 && Machine.u8(Machine.load8(Buf[b].ptr + Buf[b].len - 1, 0)) == 48
  end

  #: (value, value) -> value
  def zr_float_quotient_value(a, b)
    zr_float_new(zr_float_quotient(zr_float_value(a), zr_float_value(b)))
  end

  #: (value) -> value
  def zr_math_sqrt(x)
    zr_float_new(Machine.sqrt(zr_float_value(x)))
  end

  # Math's singleton class, which holds `Math.sqrt` and the others that a
  # site calls directly while GATE_MATH is clear (zr_gates_snapshot).
  G_MATH_META = 63

  # The gate row of each Math function that a site calls directly
  # (Lower::Function::Sends#math).
  #: (word) -> word
  def zr_math_gate_rows(i)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:sqrt), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:cbrt), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:sin), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:cos), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:tan), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:asin), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:acos), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:atan), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:atan2), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:sinh), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:cosh), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:tanh), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:asinh), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:acosh), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:atanh), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:exp), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:expm1), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:log), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:log2), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:log10), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:log1p), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:hypot), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:erf), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:erfc), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:gamma), GATE_MATH)
    i
  end

  # Whether a site calls the Math function `mid` directly: it has a row.
  #: (word) -> bool
  def zr_math_inline_p(mid)
    rows = Machine.static(:gate_rows, GATE_ROWS * GateRow.size)
    i = 0
    while i < GATE_ROWS
      return true if GateRow[rows + (i * GateRow.size)].klass == G_MATH_META && GateRow[rows + (i * GateRow.size)].mid == mid
      i += 1
    end
    false
  end

  # The Math functions that a site calls with doubles in the domain. The
  # square root is an instruction.
  #: (f64) -> f64
  def zr_double_cbrt(x) = zr_os_cbrt(x)
  #: (f64) -> f64
  def zr_double_sin(x) = Libc.sin(x)
  #: (f64) -> f64
  def zr_double_cos(x) = Libc.cos(x)
  #: (f64) -> f64
  def zr_double_tan(x) = Libc.tan(x)
  #: (f64) -> f64
  def zr_double_asin(x) = Libc.asin(x)
  #: (f64) -> f64
  def zr_double_acos(x) = Libc.acos(x)
  #: (f64) -> f64
  def zr_double_atan(x) = Libc.atan(x)
  #: (f64, f64) -> f64
  def zr_double_atan2(y, x) = Libc.atan2(y, x)
  #: (f64) -> f64
  def zr_double_sinh(x) = Libc.sinh(x)
  #: (f64) -> f64
  def zr_double_cosh(x) = Libc.cosh(x)
  #: (f64) -> f64
  def zr_double_tanh(x) = Libc.tanh(x)
  #: (f64) -> f64
  def zr_double_asinh(x) = Libc.asinh(x)
  #: (f64) -> f64
  def zr_double_acosh(x) = Libc.acosh(x)
  #: (f64) -> f64
  def zr_double_atanh(x) = Libc.atanh(x)
  #: (f64) -> f64
  def zr_double_exp(x) = Libc.exp(x)
  #: (f64) -> f64
  def zr_double_expm1(x) = Libc.expm1(x)
  #: (f64) -> f64
  def zr_double_log(x) = Libc.log(x)
  #: (f64) -> f64
  def zr_double_log2(x) = Libc.log2(x)
  #: (f64) -> f64
  def zr_double_log10(x) = Libc.log10(x)
  #: (f64) -> f64
  def zr_double_log1p(x) = Libc.log1p(x)
  #: (f64, f64) -> f64
  def zr_double_hypot(x, y) = Libc.hypot(x, y)
  #: (f64) -> f64
  def zr_double_erf(x) = Libc.erf(x)
  #: (f64) -> f64
  def zr_double_erfc(x) = Libc.erfc(x)
  #: (f64) -> f64
  def zr_double_gamma(x) = Libc.tgamma(x)

  # `x ** y`, where the result is no Complex.
  #: (f64, f64) -> f64
  def zr_double_pow(x, y) = Libc.pow(x, y)

  # `Math.sqrt(x)` for a Float or fixnum `x` in the domain, else nil. It
  # does the send of `check`, the two comparisons and the call of the
  # general path in one function. A zero gives +0.0, as CRuby's math_sqrt
  # does for -0.0.
  #: (value) -> value
  def zr_math_sqrt_fast(x)
    d = Machine.f64(0)
    if zr_fixnum_p(x) && (Machine.gates & GATE_INT_TO_F) == 0
      d = Machine.to_f64(zr_fix2long(x))
    elsif zr_float_p(x)
      d = zr_float_value(x)
    else
      return Machine.value(QNIL)
    end
    if d < Machine.f64(0)
      return Machine.value(QNIL)
    end
    if d == Machine.f64(0)
      return Machine.value(FLONUM_ZERO)
    end
    zr_float_new(Machine.sqrt(d))
  end

  # `zr_math_call(which, x)` for a Float or fixnum `x`, else nil. The
  # functions with no domain check try this first.
  #: (value, value) -> value
  def zr_math_call_fast(which, x)
    if zr_fixnum_p(x) && (Machine.gates & GATE_INT_TO_F) == 0
      return zr_math_call(which, zr_float_new(Machine.to_f64(zr_fix2long(x))), Machine.value(QNIL))
    end
    if zr_fixnum_p(x)
      return Machine.value(QNIL)
    end
    if !zr_float_p(x)
      return Machine.value(QNIL)
    end
    zr_math_call(which, x, Machine.value(QNIL))
  end

  # Calls one libm function, selected by number, on one or two doubles.
  #: (value, value, value) -> value
  def zr_math_call(which, x, y)
    w = zr_fix2long(which)
    a = zr_float_value(x)
    c = Machine.f64(0)
    if zr_float_p(y)
      c = zr_float_value(y)
    end
    if w == 1
      return zr_float_new(zr_os_cbrt(a))
    elsif w == 2
      return zr_float_new(Libc.sin(a))
    elsif w == 3
      return zr_float_new(Libc.cos(a))
    elsif w == 4
      return zr_float_new(Libc.tan(a))
    elsif w == 5
      return zr_float_new(Libc.atan(a))
    elsif w == 6
      return zr_float_new(Libc.exp(a))
    elsif w == 7
      return zr_float_new(Libc.atan2(a, c))
    elsif w == 8
      return zr_float_new(Libc.hypot(a, c))
    elsif w == 9
      return zr_float_new(Libc.sinh(a))
    elsif w == 10
      return zr_float_new(Libc.cosh(a))
    elsif w == 11
      return zr_float_new(Libc.tanh(a))
    elsif w == 12
      return zr_float_new(Libc.log(a))
    elsif w == 13
      return zr_float_new(Libc.log2(a))
    elsif w == 14
      return zr_float_new(Libc.log10(a))
    elsif w == 15
      return zr_float_new(Libc.asin(a))
    elsif w == 16
      return zr_float_new(Libc.acos(a))
    elsif w == 17
      return zr_float_new(Libc.asinh(a))
    elsif w == 18
      return zr_float_new(Libc.acosh(a))
    elsif w == 19
      return zr_float_new(Libc.atanh(a))
    elsif w == 20
      return zr_float_new(Libc.tgamma(a))
    elsif w == 21
      return zr_float_new(Libc.erf(a))
    elsif w == 22
      return zr_float_new(Libc.erfc(a))
    elsif w == 23
      return zr_float_new(Libc.ldexp(a, Machine.i32(zr_fix2long(y))))
    elsif w == 24
      return zr_float_new(Libc.expm1(a))
    elsif w == 25
      return zr_float_new(Libc.log1p(a))
    end
    zr_float_new(Libc.lgamma_r(a, Machine.slot(4)))
  end

  # `[mantissa, exponent]` of frexp: the fraction in [0.5, 1) and the
  # power of two.
  #: (value) -> value
  def zr_math_frexp(x)
    e = Machine.slot(4)
    Machine.store32(e, 0, Machine.i32(0))
    m = Libc.frexp(zr_float_value(x), e)
    out = zr_ary_new(2)
    zr_ary_push(out, zr_float_new(m))
    zr_ary_push(out, zr_fix(Machine.sword(Machine.load32(e, 0))))
    out
  end

  # x * y + z as ruby's C has it on this machine: rounded once on arm64,
  # twice elsewhere (math.c's `d += numbits * M_LN2`, ruby_float_step's
  # `i * unit + beg`).
  #: (value, value, value) -> value
  def zr_math_muladd(x, y, z)
    zr_float_new(zr_arch_muladd(zr_float_value(x), zr_float_value(y), zr_float_value(z)))
  end

  # The value of ruby_float_step after `i` steps of `unit` from `first`,
  # not past `last`.
  #: (value, value, value, value) -> value
  def zr_float_step_at(i, unit, first, last)
    step = zr_float_value(unit)
    limit = zr_float_value(last)
    d = zr_arch_muladd(Machine.to_f64(zr_fix2long(i)), step, zr_float_value(first))
    if step >= Machine.f64(0) ? limit < d : d < limit
      return last
    end
    zr_float_new(d)
  end

  # The whole part of the root of a fixnum that is not below zero.
  #: (value) -> value
  def zr_fix_isqrt(v)
    n = zr_fix2long(v)
    r = Machine.to_int(Machine.sqrt(Machine.to_f64(n)))
    # A double rounds a number over 2**53, and so can its root.
    if r * r > n
      r -= 1
    end
    zr_fix(r)
  end

  # `[log|gamma|, sign]` of lgamma.
  #: (value) -> value
  def zr_math_lgamma(x)
    s = Machine.slot(4)
    Machine.store32(s, 0, Machine.i32(1))
    v = Libc.lgamma_r(zr_float_value(x), s)
    out = zr_ary_new(2)
    zr_ary_push(out, zr_float_new(v))
    zr_ary_push(out, zr_fix(Machine.sword(Machine.load32(s, 0))))
    out
  end

  # The adjacent double. `up` moves toward +Infinity. From a zero, the
  # result is the smallest subnormal. An infinity does not change, and
  # NaN stays NaN.
  #: (value, word) -> value
  def zr_float_adjacent(recv, up)
    d = zr_float_value(recv)
    if zr_nan_p(d)
      return recv
    end
    # nextafter: an infinity moves only toward zero, to the largest double.
    if zr_inf_p(d) && (d > Machine.f64(0)) == (up != 0)
      return recv
    end
    bits = Machine.bits(d)
    if d == Machine.f64(0)
      return zr_float_from_bits(up != 0 ? 1 : 0 - 9223372036854775807)
    end
    if (d > Machine.f64(0)) == (up != 0)
      return zr_float_from_bits(bits + 1)
    end
    zr_float_from_bits(bits - 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_next_float(recv, argc, argv, cref, blk)
    zr_float_adjacent(recv, 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_flo_prev_float(recv, argc, argv, cref, blk)
    zr_float_adjacent(recv, 0)
  end

  # The shortest digits that read back as the same double, and the
  # position of the decimal point: `0.d1d2... * 10^point`.
  #: (value) -> value
  def zr_float_shortest(v)
    d = zr_float_value(v)
    if d < Machine.f64(0)
      d = -d
    end
    out = zr_ary_new(2)
    if d == Machine.f64(0)
      zr_ary_push(out, zr_str_new(Machine.bytes("0"), 1))
      zr_ary_push(out, zr_fix(1))
      return out
    end
    pair = Machine.slot(16)
    zr_ryu(d, pair)
    digits = Machine.slot(24)
    n = zr_long_digits(Machine.load64(pair, 0), digits)
    zr_ary_push(out, zr_str_new(digits, n))
    zr_ary_push(out, zr_fix(Machine.load64(pair, 8) + n))
    out
  end

  # The IEEE 754 bit patterns of a double, as two 32-bit halves (low
  # first), so the core can pack it without a bignum.
  #: (value) -> value
  def zr_float_halves(v)
    bits = Machine.ptr(Machine.bits(zr_float_value(v)))
    out = zr_ary_new(2)
    zr_ary_push(out, zr_fix(Machine.word(bits & 4294967295)))
    zr_ary_push(out, zr_fix(Machine.word(bits >> 32)))
    out
  end

  #: (value, value) -> value
  def zr_float_of_halves(low, high)
    zr_float_from_bits(Machine.shl_wrap(zr_fix2long(high), 32) | zr_fix2long(low))
  end

  # CRuby's float_decode_internal: [mantissa, exponent], where the double
  # is mantissa * 2**exponent. The mantissa is a 53-bit Integer (with the
  # sign), so a Rational can contain the exact value.
  #: (value) -> value
  def zr_float_decode(v)
    bits = Machine.ptr(Machine.bits(zr_float_value(v)))
    negative = (bits >> 63) != 0
    biased = (bits >> 52) & 2047
    fraction = bits & 4503599627370495
    mantissa = 0
    exponent = 0
    if biased == 0
      mantissa = fraction
      exponent = 0 - 1074
    else
      mantissa = fraction | 4503599627370496
      exponent = biased - 1075
    end
    while mantissa != 0 && (mantissa & 1) == 0
      mantissa = mantissa >> 1
      exponent += 1
    end
    out = zr_ary_new(2)
    zr_ary_push(out, zr_fix(negative ? 0 - Machine.word(mantissa) : Machine.word(mantissa)))
    zr_ary_push(out, zr_fix(exponent))
    out
  end
end
