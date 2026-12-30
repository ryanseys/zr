# Derived from the C of CRuby (numeric.c; Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.
module Zr::Kern
  # `round`, `floor`, `ceil` and `truncate` of a Float and of an Integer, as
  # CRuby computes them. `how` is a Symbol: :floor, :ceil or :truncate, or
  # what `round` does with a half: :up, :even or :down. The truncate of a
  # Float is its floor or its ceil, so that one never comes with :truncate.

  # The bits of 1.0.
  F64_ONE = 0x3FF0_0000_0000_0000
  # The bits of 2.0**64.
  F64_TWO_64 = 0x43F0_0000_0000_0000
  # 10**19 is no Fixnum.
  FIX_PLACES = 18
  # CRuby's DBL_DIG. A power of ten with as many zeros counts as inexact in
  # flo_round, which computes with Rationals. zr_flo_exactly gives the same
  # result up to FIX_PLACES, and the core library past them.
  EXACT_PLACES = 15

  # `recv` rounded to `digits` places after the point, or before it when
  # `digits` is negative. A Fixnum from the range of a C int. Returns nil
  # where only an exact calculation gives CRuby's result.
  #: (value, value, value) -> value
  def zr_flo_rounded(recv, digits, how)
    n = zr_fix2long(digits)
    if n > 0
      return zr_flo_places(recv, n, how)
    end
    whole = zr_flo_whole(zr_float_value(recv), n == 0 ? how : zr_flo_before_point(how))
    if n == 0 || whole == QUNDEF
      return whole
    end
    zr_int_places(whole, 0 - n, how)
  end

  # A negative count of digits rounds the Integer that the Float becomes:
  # its floor for :floor, its ceil for :ceil, and to_i for `round`.
  #: (value) -> value
  def zr_flo_before_point(how)
    how == zr_sym(Machine.id(:floor)) || how == zr_sym(Machine.id(:ceil)) ? how : zr_sym(Machine.id(:truncate))
  end

  # The whole number that `d` rounds to, as an Integer. NaN and the
  # infinities raise FloatDomainError.
  #: (f64, value) -> value
  def zr_flo_whole(d, how)
    if how == zr_sym(Machine.id(:up))
      return zr_float_to_int(zr_flo_nearest(d))
    end
    if how == zr_sym(Machine.id(:floor))
      return zr_float_to_int(Machine.floor(d))
    end
    if how == zr_sym(Machine.id(:ceil))
      return zr_float_to_int(Machine.ceil(d))
    end
    if how == zr_sym(Machine.id(:truncate))
      return zr_float_to_int(Machine.trunc(d))
    end
    zr_float_to_int(zr_flo_half(d, Machine.f64(F64_ONE), how))
  end

  # C's round: the nearest whole number, and a half away from zero.
  #: (f64) -> f64
  def zr_flo_nearest(d)
    whole = Machine.trunc(d)
    if Machine.fabs(d - whole) >= Machine.f64(F64_HALF)
      return d > Machine.f64(0) ? whole + Machine.f64(F64_ONE) : whole - Machine.f64(F64_ONE)
    end
    whole
  end

  # numeric.c's round_half_up, round_half_down and round_half_even: `x`
  # scaled by `s` and rounded to a whole number. The scaled number is not
  # exact, so the result is checked against `x` once more.
  #: (f64, f64, value) -> f64
  def zr_flo_half(x, s, how)
    if how == zr_sym(Machine.id(:even))
      return zr_flo_half_even(x, s)
    end
    half = Machine.f64(F64_HALF)
    one = Machine.f64(F64_ONE)
    f = zr_flo_nearest(x * s)
    if how == zr_sym(Machine.id(:down))
      if x > Machine.f64(0)
        return (f - half) / s >= x ? f - one : f
      end
      return (f + half) / s <= x ? f + one : f
    end
    if x > Machine.f64(0)
      return (f + half) / s <= x ? f + one : f
    end
    (f - half) / s >= x ? f - one : f
  end

  #: (f64, f64) -> f64
  def zr_flo_half_even(x, s)
    # modf: an infinity is all whole part.
    u = Machine.trunc(x)
    v = zr_inf_p(x) ? Machine.f64(0) : x - u
    us = u * s
    vs = v * s
    if x > Machine.f64(0)
      f = Machine.floor(vs)
      return us + (f + zr_flo_to_even(vs - f, us + f, (us + f + Machine.f64(F64_HALF)) / s <= x))
    end
    if x < Machine.f64(0)
      f = Machine.ceil(vs)
      return us + (f - zr_flo_to_even(f - vs, -(us + f), (us + f - Machine.f64(F64_HALF)) / s >= x))
    end
    x
  end

  # What round_half_even adds to the magnitude `whole` for its fraction
  # `rest`: 1.0 past a half, and at one (`near`: the scaled number hides it)
  # what makes `whole` even, C's fmod(whole, 2.0).
  #: (f64, f64, bool) -> f64
  def zr_flo_to_even(rest, whole, near)
    if rest > Machine.f64(F64_HALF)
      return Machine.f64(F64_ONE)
    end
    if rest == Machine.f64(F64_HALF) || near
      pairs = Machine.trunc(whole * Machine.f64(F64_HALF))
      return whole - (pairs + pairs)
    end
    Machine.f64(0)
  end

  # `recv` rounded to `n` > 0 places. A number with no more digits than that
  # is its own result, and one with all its digits behind them gives 0.0.
  #: (value, word, value) -> value
  def zr_flo_places(recv, n, how)
    d = zr_float_value(recv)
    up = how == zr_sym(Machine.id(:ceil))
    down = how == zr_sym(Machine.id(:floor))
    if zr_nan_p(d) || zr_inf_p(d)
      # frexp gives them the exponent 0, so flo_floor and flo_ceil leave these
      # counts of digits to exact arithmetic, which raises FloatDomainError.
      return (up || down) && n >= EXACT_PLACES && n < 18 ? Machine.value(QNIL) : recv
    end
    if d == Machine.f64(0) || zr_float_round_overflow(d, n)
      return recv
    end
    if zr_float_round_underflow(d, n) && !(up && d > Machine.f64(0)) && !(down && d < Machine.f64(0))
      return Machine.value(FLONUM_ZERO)
    end
    if n >= EXACT_PLACES
      return n > FIX_PLACES ? Machine.value(QNIL) : zr_flo_exactly(d, n, how)
    end
    s = Machine.to_f64(Machine.word(zr_ten_power(n)))
    if up
      return zr_float_new(Machine.ceil(d * s) / s)
    end
    if down
      scaled = Machine.floor(d * s)
      above = (scaled + Machine.f64(F64_ONE)) / s
      return zr_float_new(above > d ? scaled / s : above)
    end
    zr_float_new(zr_flo_half(d, s, how) / s)
  end

  # `d` rounded to `n` places, from EXACT_PLACES to FIX_PLACES, from its exact
  # value: m * 2**-s, times 10**n, is a number of two words. `d` has a digit
  # after the first `n` places (zr_float_round_overflow), so it is below 2**7
  # and the rounded number below 10**18.
  #: (f64, word, value) -> value
  def zr_flo_exactly(d, n, how)
    bits = Machine.ptr(Machine.bits(d))
    biased = Machine.word((bits >> 52) & 2047)
    m = bits & 4503599627370495
    if biased > 0
      m = m | 4503599627370496
    end
    low, high = Machine.umul_add(m, Machine.ptr(Machine.word(zr_ten_power(n))), 0, 0)
    s = 1075 - biased
    # The whole part, and the first word after the point. A bit past that word
    # sets its last bit: only zero, a half, and what is near them matter.
    if s < 64
      whole = Machine.ushl_wrap(high, 64 - s) | (low >> s)
      rest = Machine.ushl_wrap(low, 64 - s)
    elsif s == 64
      whole = high
      rest = low
    elsif s < 120
      whole = high >> (s - 64)
      rest = Machine.ushl_wrap(high, 128 - s) | (low >> (s - 64)) | (Machine.ushl_wrap(low, 128 - s) == 0 ? 0 : 1)
    else
      # The product has less than 113 bits.
      whole = Machine.ptr(0)
      rest = Machine.ptr(1)
    end
    minus = Machine.word(bits) < 0
    if zr_flo_away_p(whole, rest, how, minus)
      whole += 1
    end
    value = zr_flo_decimal(Machine.word(whole), n)
    value == DECIMAL_UNSURE ? Machine.value(QNIL) : zr_float_new(Machine.f64(minus && whole != 0 ? value | F64_SIGN : value))
  end

  # Whether a magnitude of `whole` and `rest`, a fraction of 2**64, rounds
  # away from zero.
  #: (ptr, ptr, value, bool) -> bool
  def zr_flo_away_p(whole, rest, how, minus)
    if how == zr_sym(Machine.id(:floor))
      return minus && rest != 0
    end
    if how == zr_sym(Machine.id(:ceil))
      return !minus && rest != 0
    end
    half = Machine.ptr(1) << 63
    if rest != half
      return rest > half
    end
    how == zr_sym(Machine.id(:up)) || (how == zr_sym(Machine.id(:even)) && (whole & 1) != 0)
  end

  # The bits of whole / 10**n as Integer#fdiv makes them. It reduces the
  # fraction, and divides two doubles when the divisor is one. A dividend above
  # 2**53 is rounded first then, so its result is not always the nearest double.
  # For a longer divisor, big_fdiv drops the bits of the quotient past the
  # 64th, and what is then a tie goes to the even double. Such a quotient gives
  # DECIMAL_UNSURE.
  #: (word, word) -> word
  def zr_flo_decimal(whole, n)
    if whole == 0
      return 0
    end
    if whole > DECIMAL_EXACT
      x = whole
      y = Machine.word(zr_ten_power(n))
      while ((x | y) & 1) == 0
        x = x >> 1
        y = y >> 1
      end
      while x % 5 == 0 && y % 5 == 0
        x = x / 5
        y = y / 5
      end
      if y < DECIMAL_EXACT
        return Machine.bits(Machine.to_f64(x) / Machine.to_f64(y))
      end
    end
    zr_decimal_product(Machine.ptr(whole), 0 - n, Machine.ptr(1) << 61)
  end

  # The binary exponent that C's frexp gives: the number is f * 2**e with f
  # in [0.5, 1).
  #: (f64) -> word
  def zr_float_binexp(d)
    e = Machine.word((Machine.ptr(Machine.bits(d)) >> 52) & 2047)
    if e == 0
      # A subnormal number, scaled by 2**64.
      return Machine.word((Machine.ptr(Machine.bits(d * Machine.f64(F64_TWO_64))) >> 52) & 2047) - 1022 - 64
    end
    e - 1022
  end

  # CRuby's float_round_overflow: whether a number has no digit after the
  # first `n` places.
  #: (f64, word) -> bool
  def zr_float_round_overflow(d, n)
    e = zr_float_binexp(d)
    n >= 17 - (e > 0 ? e / 4 : Machine.sdiv(e, 3) - 1)
  end

  # CRuby's float_round_underflow: whether all its digits come after them.
  #: (f64, word) -> bool
  def zr_float_round_underflow(d, n)
    e = zr_float_binexp(d)
    n < 0 - (e > 0 ? (e / 3) + 1 : Machine.sdiv(e, 4))
  end

  # The Integer `recv` rounded to a power of ten, for a negative `digits`.
  #: (value, value, value) -> value
  def zr_int_rounded(recv, digits, how)
    n = zr_fix2long(digits)
    n >= 0 ? recv : zr_int_places(recv, 0 - n, how)
  end

  # The Integer `v` rounded to a multiple of 10**n.
  #: (value, word, value) -> value
  def zr_int_places(v, n, how)
    if zr_fixnum_p(v) && n <= FIX_PLACES
      return zr_fix_places(zr_fix2long(v), Machine.word(zr_ten_power(n)), how)
    end
    argv = Machine.slot(16)
    Machine.store64(argv, 0, Machine.word(zr_fix(n)))
    Machine.store64(argv, 8, Machine.word(how))
    zr_core_send(v, Machine.id(:places), 2, argv)
  end

  # `x` rounded to a multiple of `unit`, a power of ten that is a Fixnum.
  # CRuby rounds the magnitude, so the way of :floor and :ceil depends on the
  # sign.
  #: (word, word, value) -> value
  def zr_fix_places(x, unit, how)
    m = x < 0 ? 0 - x : x
    if how == zr_sym(Machine.id(:up))
      m = (m + (unit / 2)) / unit * unit
    elsif how == zr_sym(Machine.id(:even))
      z = (m + (unit / 2)) / unit
      if ((z * unit) - m) * 2 == unit
        z = z & (0 - 2)
      end
      m = z * unit
    elsif how == zr_sym(Machine.id(:down))
      m = (m + (unit / 2) - 1) / unit * unit
    elsif how == zr_sym(x < 0 ? Machine.id(:floor) : Machine.id(:ceil))
      m = (m + unit - 1) / unit * unit
    else
      m = m / unit * unit
    end
    zr_int_from_word(x < 0 ? 0 - m : m)
  end
end
