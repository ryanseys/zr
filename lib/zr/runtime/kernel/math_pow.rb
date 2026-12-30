# Derived from CORE-MATH 1.4.0 (MIT); see THIRD_PARTY_NOTICES.md.
#
# x**y, rounded right. The first step follows CORE-MATH's pow.c (Tom Hubrecht,
# Claude-Pierre Jeannerod and Paul Zimmermann, MIT) with the tables of
# math_log.rb and math_exp.rb. See math_pairs.rb.
#
# x**y is e**(y * log(x)). The product can be 700, so the logarithm must be
# right to 2**-74 of itself for a result that is right to 2**-64.

module Zr::Kern
  # x**y
  #: (f64, f64) -> f64
  def zr_pow(x, y)
    # Both are x**2 rounded right.
    return x * x if y == 2.0

    size = Machine.fabs(y)
    return zr_pow_outside(x, y) unless x > 0.0 && x <= zr_largest && size < 1.8446744073709552e+19 && size > 5.421010862427522e-20

    zr_pow_positive(x, y)
  end

  # x**y for a number `x` that is not above 0, or for an infinity, NaN, or a
  # `y` that is huge or next to 0.
  #: (f64, f64) -> f64
  def zr_pow_outside(x, y)
    return 1.0 if y == 0.0 || x == 1.0
    return x + y if x != x || y != y

    size = Machine.fabs(x)
    power = Machine.fabs(y)
    integer = power >= 9.007199254740992e+15 || Machine.to_f64(Machine.to_int(y)) == y
    odd = power < 9.007199254740992e+15 && integer && (Machine.to_int(y) & 1) == 1
    return zr_not_a_number if x < 0.0 && size <= zr_largest && !integer

    if size == 0.0
      result = y < 0.0 ? zr_infinity : 0.0
    elsif size == 1.0 || power <= 5.421010862427522e-20 && size <= zr_largest
      result = 1.0
    elsif size > zr_largest || power >= 1.8446744073709552e+19
      result = (size > 1.0) == (y > 0.0) ? zr_infinity : 0.0
    else
      result = zr_pow_positive(size, y)
    end
    odd ? zr_with_sign(result, x) : result
  end

  # log(x) as a pair, to 2**-80, and what to add to the error's bound for
  # each unit of `y`: near 1 the logarithm is small and `y` can be large.
  #: (f64) -> [f64, f64, f64]
  def zr_pow_log(x)
    e, fraction = zr_exponent_and_fraction(x)
    # As in zr_log_pair.
    above = fraction >= 0x6A09E667F3BCD ? 1 : 0
    e += above
    y = Machine.f64(((1023 - above) << 52) | fraction)
    i = ((fraction | (FRACTION_BITS + 1)) >> (43 + above)) - 362
    z = Machine.fma(zr_table_f64(zr_log_inverse, i), y, -1.0)
    row = zr_log_of_inverse + (i << 4)
    k = Machine.to_f64(e)
    h, l = zr_exact_sum(Machine.fma(k, 0.6931471805598903, zr_table_f64(row, 0)), z)
    l += Machine.fma(k, 5.497923018708371e-14, zr_table_f64(row, 1))
    # log(1 + z) - z: the square is a pair, and the rest is below 2**-28.
    z2, lost = zr_exact_product(z, z)
    p = Machine.fma(Machine.fma(-0.125, z, 0.14285714285714285), z2, Machine.fma(-0.16666666666666666, z, 0.2))
    p = Machine.fma(p, z2, Machine.fma(-0.25, z, 0.3333333333333333)) * z2
    h, m = zr_exact_sum(h, -0.5 * z2)
    h, l = zr_exact_sum(h, m + (l + Machine.fma(p, z, -0.5 * lost)))
    [h, l, e == 0 ? Machine.fabs(z2 * z) * 2.220446049250313e-16 : 0.0]
  end

  # x**y for x > 0.
  #: (f64, f64) -> f64
  def zr_pow_positive(x, y)
    h, l, bound = zr_pow_log(x)
    h, l = zr_pair_times_fused(h, l, y)
    # Past the largest double, and below half of the least.
    return zr_infinity if h > 709.7827585515907
    return 0.0 if h < -745.1332670341407

    t = Machine.nearest(h * 5909.278887481194)
    k = Machine.to_int(t)
    r = Machine.fma(-0.0001692253858788929, t, h) + Machine.fma(-5.661735385366942e-21, t, l)
    bound = Machine.fma(bound, Machine.fabs(y), 7.453889935837843e-20)
    normal = h > -708.3964185322641
    h, l = zr_exp_step(k)
    k >>= 12
    l = Machine.fma(h, r * zr_exp_polynomial(r), l)
    bound *= h
    least = 0
    unless normal
      # As in zr_exp_subnormal. The result can be the least normal number.
      least = (1 - k) << 52
      h, lost = zr_exact_sum(Machine.f64(least), h)
      l += lost
    end
    z = h + (l - bound)
    return zr_pow_slow(x, y) if z != h + (l + bound)
    return Machine.f64(Machine.bits(z) - least) unless normal
    return zr_infinity if k == 1024 && z >= 1.0

    zr_scale(z, k)
  end

  # x**y when the first step cannot tell how it rounds: it is a number of
  # few bits, or the second step tells, or the last.
  #: (f64, f64) -> f64
  def zr_pow_slow(x, y)
    exact = zr_pow_exact(x, y)
    return exact unless exact < 0.0

    power = Wide[Machine.slot(Wide.size)]
    zr_wide_from(power, y)
    log = Wide[Machine.slot(Wide.size)]
    zr_wide_log(log, x)
    zr_wide_mul(power, log, power)
    # e**z for |z| < 2**-55 rounds to 1.
    return 1.0 if power.exponent < -55

    zr_wide_exp(power, power)
    # The result is right to 2**-103 of itself: do both ends round to one
    # double?
    high = power.high
    low = power.low
    edge = Machine.ptr(1) << 24
    power.low = Machine.ptr(Machine.usub_wrap(low, edge))
    power.high = Machine.ptr(Machine.usub_wrap(high, 1)) if low < edge
    below = zr_wide_round(power)
    power.low = Machine.uadd_wrap(low, edge)
    power.high = power.low < edge ? Machine.uadd_wrap(high, 1) : high
    below == zr_wide_round(power) ? below : zr_pow_last(x, y)
  end

  # x**y when it has 54 bits or fewer, or -1.0. Only such a number can be a
  # double or the middle of two.
  #: (f64, f64) -> f64
  def zr_pow_exact(x, y)
    m, e = zr_odd_part(x)
    n, f = zr_odd_part(y)
    if m == 1
      # A power of two.
      return -1.0 if f < -11 || f > 11 || n > 0x3FFFFF

      e *= y < 0.0 ? -n : n
      return -1.0 if f < 0 && (e & ((1 << -f) - 1)) != 0

      return zr_round_bits(Machine.ptr(1) << 63, false, f < 0 ? e >> -f : e << f, 0)
    end
    return -1.0 if y < 0.0 || y > 34.0 || n > 34 || f < -5

    while f < 0
      root = Machine.to_int(Machine.sqrt(Machine.to_f64(m)))
      return -1.0 if (e & 1) == 1 || root * root != m

      m = root
      e >>= 1
      f += 1
    end
    n <<= f
    power = 1
    i = 0
    while i < n
      return -1.0 if power > (1 << 54) / m

      power *= m
      i += 1
    end
    zeros = Machine.clz(power)
    zr_round_bits(Machine.ptr(power << zeros), false, (e * n) + 63 - zeros, 0)
  end

  # |x| = m * 2**e for an odd `m`.
  #: (f64) -> [word, word]
  def zr_odd_part(x)
    high, e = zr_top_bits(x)
    m = Machine.word(high >> 11)
    zeros = Machine.ctz(m)
    [m >> zeros, e - 52 + zeros]
  end

  # out = e**x for |x| < 746, to 2**-110.
  #: (Wide, Wide) -> void
  def zr_wide_exp(out, x)
    k = Machine.to_int(Machine.nearest(zr_wide_round(x) * 1.4426950408889634))
    r = Wide[Machine.slot(Wide.size)]
    zr_wide_mul_word(r, Wide[Machine.table(
      0xB17217F7D1CF79AB, 0xC9E3B39803F2F6AF, -1, 0
    )], -k)
    zr_wide_add(r, x, r)
    zr_wide_polynomial(out, r, zr_wide_exp_coefficients, 26)
    out.exponent = out.exponent + k
  end

  # The last step: 240 bits, by series that need no table. About one call in
  # 2**50 gets here.
  #: (f64, f64) -> f64
  def zr_pow_last(x, y)
    power = Huge[Machine.slot(Huge.size)]
    log = Huge[Machine.slot(Huge.size)]
    zr_huge_from(power, y)
    zr_huge_log(log, x)
    zr_huge_mul(power, log, power)
    zr_huge_exp(power, power)
    zr_huge_round(power)
  end

  # out = log(x), for x = 2**e * m: log(m) is 2 * (s + s**3/3 + s**5/5 + ...)
  # for s = (m - 1) / (m + 1).
  #: (Huge, f64) -> void
  def zr_huge_log(out, x)
    e, fraction = zr_exponent_and_fraction(x)
    above = fraction >= 0x6A09E667F3BCD ? 1 : 0
    m = Machine.f64(((1023 - above) << 52) | fraction)
    e += above
    s = Huge[Machine.slot(Huge.size)]
    square = Huge[Machine.slot(Huge.size)]
    term = Huge[Machine.slot(Huge.size)]
    if m == 1.0
      s.first = Machine.ptr(0)
      out.first = Machine.ptr(0)
    else
      # Both sums are exact in 256 bits.
      zr_huge_from(term, m)
      zr_huge_from(square, 1.0)
      zr_huge_add(out, term, square)
      square.negative = 1
      zr_huge_add(s, term, square)
      zr_huge_div(s, s, out)
      zr_huge_mul(square, s, s)
      i = 101
      zr_huge_inverse(out, i)
      while i > 1
        i -= 2
        zr_huge_mul(out, out, square)
        zr_huge_inverse(term, i)
        zr_huge_add(out, out, term)
      end
      zr_huge_mul(out, out, s)
      out.exponent = out.exponent + 1
    end
    return if e == 0

    zr_huge_from(term, Machine.to_f64(e))
    zr_huge_mul(term, term, Huge[zr_huge_log_of_two])
    zr_huge_add(out, out, term)
  end

  # out = 1 / n
  #: (Huge, word) -> void
  def zr_huge_inverse(out, n)
    one = Huge[Machine.slot(Huge.size)]
    zr_huge_from(one, 1.0)
    zr_huge_from(out, Machine.to_f64(n))
    zr_huge_div(out, one, out)
  end

  # out = e**x, from the series of e**r for r = x - k * log(2).
  #: (Huge, Huge) -> void
  def zr_huge_exp(out, x)
    k = Machine.nearest(zr_huge_round(x) * 1.4426950408889634)
    r = Huge[Machine.slot(Huge.size)]
    zr_huge_copy(r, x)
    term = Huge[Machine.slot(Huge.size)]
    if k != 0.0
      zr_huge_from(term, -k)
      zr_huge_mul(term, term, Huge[zr_huge_log_of_two])
      zr_huge_add(r, r, term)
    end
    one = Huge[Machine.slot(Huge.size)]
    zr_huge_from(one, 1.0)
    zr_huge_copy(out, one)
    n = 46
    while n > 0
      zr_huge_mul(out, out, r)
      zr_huge_inverse(term, n)
      zr_huge_mul(out, out, term)
      zr_huge_add(out, out, one)
      n -= 1
    end
    out.exponent = out.exponent + Machine.to_int(k)
  end

  # log(2)
  #: () -> ptr
  def zr_huge_log_of_two
    Machine.table(
      0xB17217F7D1CF79AB, 0xC9E3B39803F2F6AF, 0x40F343267298B62D, 0x8A0D175B8BAAFA2B, -1, 0
    )
  end

  # 1 / n!, for n from 25 down to 0.
  #: () -> ptr
  def zr_wide_exp_coefficients
    Machine.table(
      0x9F9E66E8B2FD46A7, 0x22520CBBB7885C4A, -84, 0, 0xF96780CB97ABBE65, 0x25A033E54EC51034, -80, 0, 0xBB0DA098B1C0CECB,
      0xDC3826EBFB13CC27, -75, 0, 0x8671CB6DBFC294A2, 0x86485BF99C763ABC, -70, 0, 0xB8DC77B6E7AB8C5F, 0x78A37E77372290C2,
      -66, 0, 0xF2A15D201011283D, 0x4E5695FC785D5DFF, -62, 0, 0x97A4DA340A0AB926, 0x50F61DBDCB3A5ABF, -57, 0,
      0xB413C31DCBECBBDD, 0x8024435161554BC3, -53, 0, 0xCA963B81856A5359, 0x3028CBBB8D7FF53C, -49, 0, 0xD73F9F399DC0F88E,
      0xC32B58774657F48F, -45, 0, 0xD73F9F399DC0F88E, 0xC32B58774657F48F, -41, 0, 0xC9CBA54603E4E905, 0xD6F8A2EFD1F27546,
      -37, 0, 0xB092309D43684BE5, 0x1C198E91D7B4269E, -33, 0, 0x8F76C77FC6C4BDAA, 0x26D4C3D67F425F60, -29, 0,
      0xD7322B3FAA271C7F, 0x3A3F25C1BEE38F10, -26, 0, 0x93F27DBBC4FAE397, 0x780B69F5333C725B, -22, 0, 0xB8EF1D2AB6399C7D,
      0x560E4472800B8EF2, -19, 0, 0xD00D00D00D00D00D, 0xD00D00D00D00D0, -16, 0, 0xD00D00D00D00D00D, 0xD00D00D00D00D0,
      -13, 0, 0xB60B60B60B60B60B, 0x60B60B60B60B60B6, -10, 0, 0x8888888888888888, 0x8888888888888889, -7, 0,
      0xAAAAAAAAAAAAAAAA, 0xAAAAAAAAAAAAAAAB, -5, 0, 0xAAAAAAAAAAAAAAAA, 0xAAAAAAAAAAAAAAAB, -3, 0, 0x8000000000000000,
      0, -1, 0, 0x8000000000000000, 0, 0, 0, 0x8000000000000000, 0, 0, 0
    )
  end
end
