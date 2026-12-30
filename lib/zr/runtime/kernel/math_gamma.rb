# Derived from CORE-MATH 1.4.0 (MIT); see THIRD_PARTY_NOTICES.md.
#
# The gamma function and its logarithm, rounded right. Ported from
# CORE-MATH's tgamma.c and lgamma.c (Alexei Sibidanov, MIT). See
# math_pairs.rb.

module Zr::Kern
  # `c[0] + c[1]*x + ... + c[n-1]*x**(n-1) + rest*x**(n-1)` for a double `x`
  # and coefficients that are pairs, the high part first.
  #: (f64, word, ptr, f64) -> [f64, f64]
  def zr_pair_polynomial_at(x, n, coefficients, rest)
    i = (n - 1) * 2
    h, l = zr_exact_sum(zr_table_f64(coefficients, i), rest)
    l += zr_table_f64(coefficients, i + 1)
    while i > 0
      i -= 2
      h, l = zr_pair_times(h, l, x)
      h, l = zr_pair_sum_any(zr_table_f64(coefficients, i), zr_table_f64(coefficients, i + 1), h, l)
    end
    [h, l]
  end

  # The same polynomial in doubles, from the high parts alone.
  #: (f64, word, ptr) -> f64
  def zr_polynomial_of_high(x, n, coefficients)
    i = (n - 1) * 2
    y = zr_table_f64(coefficients, i)
    while i > 0
      i -= 2
      y = zr_table_f64(coefficients, i) + (x * y)
    end
    y
  end

  # `c[0] + c[1]*x + ... + c[7]*x**7` in doubles.
  #: (f64, f64, ptr) -> f64
  def zr_polynomial_of_eight(x, x2, c)
    a = (zr_table_f64(c, 0) + (x * zr_table_f64(c, 1))) + (x2 * (zr_table_f64(c, 2) + (x * zr_table_f64(c, 3))))
    b = (zr_table_f64(c, 4) + (x * zr_table_f64(c, 5))) + (x2 * (zr_table_f64(c, 6) + (x * zr_table_f64(c, 7))))
    a + ((x2 * x2) * b)
  end

  # The product of two pairs with all four terms.
  #: (f64, f64, f64, f64) -> [f64, f64]
  def zr_pair_product_full(xh, xl, yh, yl)
    h = xh * yh
    a, b = zr_exact_sum(h, Machine.fma(xh, yh, -h) + (((xl * yl) + (xh * yl)) + (xl * yh)))
    [a, b]
  end

  # The inverse of a pair.
  #: (f64, f64) -> [f64, f64]
  def zr_pair_inverse(h, l)
    r = 1.0 / h
    [r, (Machine.fma(r, -h, 1.0) - (l * r)) * r]
  end

  # log(x) as a pair, to 2**-70 of 1.
  #: (f64) -> [f64, f64]
  def zr_gamma_log(x)
    e, fraction = zr_exponent_and_fraction(x)
    k = Machine.to_f64(e)
    t = Machine.f64((1023 << 52) | fraction)
    j = zr_log_index(fraction)
    r = zr_table_f64(zr_gamma_log_coarse, j >> 5) * zr_table_f64(zr_gamma_log_fine, j & 31)
    o = r * t
    ol = Machine.fma(r, t, -o)
    dh = o - 1.0
    d = Machine.fma(r, t, -1.0)
    d2 = d * d
    f = d2 * ((-0.4999999999999975 + (d * 0.3333333333330846)) + (d2 * ((-0.2500000406974906 + (d * 0.20000154654086305)))))
    coarse = FloatPair[zr_gamma_log_of_coarse + ((j >> 5) << 4)]
    fine = FloatPair[zr_gamma_log_of_fine + ((j & 31) << 4)]
    a = (coarse.high + fine.high) + (k * 0.6931471805437468)
    h = a + dh
    l = (a - h) + dh
    l += ((coarse.low + fine.low) + (1.619851018665656e-11 * k)) + ol
    [h, l + f]
  end

  # The same as three doubles, to about 2**-105 of 1.
  #: (f64) -> [f64, f64, f64]
  def zr_gamma_log_slow(x)
    e, fraction = zr_exponent_and_fraction(x)
    k = Machine.to_f64(e)
    t = Machine.f64((1023 << 52) | fraction)
    j = zr_log_index(fraction)
    r = zr_table_f64(zr_gamma_log_coarse, j >> 5) * zr_table_f64(zr_gamma_log_fine, j & 31)
    o = r * t
    dh, dl = zr_exact_sum(o - 1.0, Machine.fma(r, t, -o))
    c = zr_gamma_log_coefficients
    rest = dh * (zr_table_f64(c, 12) + (dh * (zr_table_f64(c, 14) + (dh * zr_table_f64(c, 16)))))
    fh, fl = zr_pair_polynomial(dh, dl, 6, c, rest)
    fh, fl = zr_pair_product(dh, dl, fh, fl)
    a = zr_gamma_log_of_coarse_slow + ((j >> 5) * 24)
    b = zr_gamma_log_of_fine_slow + ((j & 31) * 24)
    h = (0.6931471805598903 * k) + (zr_table_f64(a, 2) + zr_table_f64(b, 2))
    m, l = zr_pair_sum_any(5.49792301870721e-14 * k, 1.1612227229362532e-26 * k, zr_table_f64(a, 1) + zr_table_f64(b, 1), zr_table_f64(a, 0) + zr_table_f64(b, 0))
    m, l = zr_pair_sum_any(m, l, fh, fl)
    h, m = zr_exact_sum(h, m)
    m, l = zr_exact_sum(m, l)
    [h, m, l]
  end

  # sin(pi * x) for x in (0, 1), from the sine and the cosine of the nearest
  # multiple of pi / 128 in `table`: sin(pi * x) times what that table is.
  #: (f64, ptr) -> [f64, f64]
  def zr_sine_of_half_turn(x, table)
    x = Machine.fabs(x - 0.5) * 128.0
    near = Machine.nearest(x)
    d = near - x
    d2 = d * d
    j = Machine.to_int(near)
    s = FloatPair[table + ((64 - j) << 4)]
    c = FloatPair[table + (j << 4)]
    p = d2 * (1.5119880908790113e-08 + (d2 * (-3.0360360343398624e-13 + (d2 * 3.2658548907715e-18))))
    q = d2 * (-2.4641574764489986e-06 + (d2 * (7.421954185251001e-11 + (d2 * -1.0645026354944996e-15))))
    h, l = zr_exact_sum(0.02454369260617026, q)
    h, l = zr_pair_product(h, l + 9.567540887362087e-19, c.high, c.low)
    th, tl = zr_exact_sum(-0.0003011964233730883, p)
    th, tl = zr_pair_times(th, tl - 1.912015617779642e-20, d)
    th, tl = zr_pair_product(th, tl, s.high, s.low)
    h, l = zr_pair_sum(h, l, th, tl)
    h, l = zr_pair_times(h, l, d)
    h, l = zr_pair_sum(s.high, s.low, h, l)
    [h, l]
  end

  # The gamma function. It is NaN at the negative integers.
  #: (f64) -> f64
  def zr_gamma(x)
    size = Machine.fabs(x)
    unless size <= zr_largest
      return x < 0.0 ? zr_not_a_number : x
    end
    return zr_tgamma_near_zero(x) if size < 0.25
    return zr_infinity if x >= 171.62437695630274

    floor = Machine.floor(x)
    if floor == x
      return zr_not_a_number if x < 0.0

      # The product of the integers below.
      h = 1.0
      l = 0.0
      i = 1.0
      while i < x
        h, l = zr_pair_times(h, l, i)
        i += 1.0
      end
      return h + l
    end
    if x <= -184.0
      # Below the least double; the sign is that of the result.
      return 0.0 if size > 9.007199254740992e+15

      return (Machine.to_int(floor) & 1) == 1 ? -0.0 : 0.0
    end
    return zr_tgamma_negative(x, floor) if x < -3.0
    return zr_tgamma_near(x) if x <= 4.0

    # e**log(gamma(x))
    h, l = zr_stirling(x, 0.0)
    h, l, e = zr_gamma_exp(h, l)
    bound = h * (2.0e-21 + (x * 1.84e-22))
    y = h + (l + bound)
    y == h + (l - bound) ? zr_scale(y, e) : zr_tgamma_slow(x)
  end

  #: (f64) -> f64
  def zr_tgamma_near_zero(x)
    return x == 0.0 && Machine.bits(x) != 0 ? -zr_infinity : 1.0 / x if Machine.fabs(x) < 1.925929944387236e-34

    x2 = x * x
    x4 = x2 * x2
    c = zr_tgamma_zero_coefficients
    rest = x * (zr_polynomial_of_eight(x, x2, c + 80) + ((x4 * x4) * zr_polynomial_of_eight(x, x2, c + 144)))
    h, l = zr_pair_polynomial_at(x, 5, c, rest)
    fh = 1.0 / x
    h, l = zr_pair_sum(fh, Machine.fma(fh, -x, 1.0) * fh, h, l)
    bound = h * (3.5e-19 + ((x2 * x4) * 4.0e-15))
    y = h + (l + bound)
    y == h + (l - bound) ? y : zr_tgamma_near_zero_slow(x)
  end

  # gamma(x) from gamma(1 - x), for x in (-184, -3) and `floor` below it.
  #: (f64, f64) -> f64
  def zr_tgamma_negative(x, floor)
    h, l = zr_exact_sum(-x, 1.0)
    h, l = zr_stirling(h, l)
    h, l, e = zr_gamma_exp(h, l)
    sh, sl = zr_sine_of_half_turn(x - floor, zr_gamma_sines)
    h, l = zr_pair_product(sh, sl, h, l)
    inverse = 1.0 / h
    rh = inverse * 3.141592653589793
    rl = inverse * ((1.2246467991473532e-16 - (l * rh)) - Machine.fma(rh, h, -3.141592653589793))
    if (Machine.to_int(floor) & 1) == 1
      rh = -rh
      rl = -rl
    end
    bound = rh * (8.7e-21 - (x * 1.46e-22))
    exponent = ((Machine.bits(rh) >> 52) & 0x7FF) - e
    if exponent <= 0
      # Below the normal numbers a sum with the power of two whose last bit
      # is the least double rounds at the right place.
      rh, lost = zr_exact_sum(zr_with_sign(Machine.f64((e + 1) << 52), rh), rh)
      rl += lost
    end
    y = rh + (rl + bound)
    return zr_tgamma_slow(x) if y != rh + (rl - bound)

    exponent <= 0 ? zr_with_sign(Machine.f64(Machine.bits(y) & FRACTION_BITS), y) : zr_scale(y, -e)
  end

  # gamma(x) for x in (-3, 4], from the nearest of 0.5, 1.5, ...: a
  # polynomial around 3.5, over the factors between.
  #: (f64) -> f64
  def zr_tgamma_near(x)
    near = Machine.nearest(x - 3.5)
    d = x - (near + 3.5)
    d2 = d * d
    c = zr_tgamma_coefficients
    rest = d * (zr_polynomial_of_eight(d, d2, c + 160))
    h, l = zr_pair_polynomial_at(d, 10, c, rest)
    wh = 1.0
    wl = 0.0
    steps = Machine.to_int(Machine.fabs(near))
    if steps != 0
      wh = x
      xh = x
      xl = 0.0
      while steps > 1
        xh, lost = zr_exact_sum_any(xh, 1.0)
        xl += lost
        wh, wl = zr_pair_product(xh, xl, wh, wl)
        steps -= 1
      end
    end
    rh, rl = zr_pair_inverse(wh, wl)
    h, l = zr_pair_product(rh, rl, h, l)
    bound = h * 1.0e-21
    y = h + (l + bound)
    y == h + (l - bound) ? y : zr_tgamma_slow(x)
  end

  # log(gamma(xh + xl)) by Stirling's series, for xh > 4.
  #: (f64, f64) -> [f64, f64]
  def zr_stirling(xh, xl)
    zh = 1.0 / xh
    dz = xl * zh
    zl = (Machine.fma(zh, -xh, 1.0) - dz) * zh
    h, l = zr_gamma_log(xh)
    h, l = zr_pair_product(xh - 0.5, xl, h - 1.0, l + dz)
    z2, z2l = zr_pair_product(zh, zl, zh, zl)
    z4 = z2 * z2
    if xh > 11.5
      c = zr_stirling_far_coefficients
      h, l = zr_pair_sum(h, l, zr_table_f64(c, 0), zr_table_f64(c, 1))
      q0 = zr_table_f64(c, 4) + (z2 * zr_table_f64(c, 6))
      q2 = zr_table_f64(c, 8) + (z2 * zr_table_f64(c, 10))
      q4 = zr_table_f64(c, 12) + (z2 * zr_table_f64(c, 14))
      fh, fl = zr_exact_sum(zr_table_f64(c, 2), z2 * (q0 + (z4 * (q2 + (z4 * q4)))))
      fl += zr_table_f64(c, 3)
    else
      c = zr_stirling_near_coefficients
      h, l = zr_pair_sum(h, l, zr_table_f64(c, 0), zr_table_f64(c, 1))
      q0 = zr_table_f64(c, 6) + (z2 * zr_table_f64(c, 8))
      q2 = zr_table_f64(c, 10) + (z2 * zr_table_f64(c, 12))
      q4 = zr_table_f64(c, 14) + (z2 * zr_table_f64(c, 16))
      q6 = zr_table_f64(c, 18) + (z2 * zr_table_f64(c, 20))
      q8 = zr_table_f64(c, 22) + (z2 * zr_table_f64(c, 24))
      q4 += z4 * (q6 + (z4 * q8))
      fh, fl = zr_pair_polynomial(z2, z2l, 2, c + 16, z2 * ((q0 + (z4 * q2)) + ((z4 * z4) * q4)))
    end
    fh, fl = zr_pair_product(zh, zl, fh, fl)
    h, l = zr_pair_sum(h, l, fh, fl)
    [h, l]
  end

  # e**(xh + xl) = (h + l) * 2**e
  #: (f64, f64) -> [f64, f64, word]
  def zr_gamma_exp(xh, xl)
    xh, xl = zr_pair_product(xh, xl, 1477.3197218702985, 2.0843800310713378e-14)
    near = Machine.nearest(xh)
    xh, xl = zr_exact_sum(xh - near, xl)
    k = Machine.to_int(near)
    c = zr_gamma_exp_coefficients
    h, l = zr_exact_sum(zr_table_f64(c, 0), xh * zr_polynomial_of_high(xh, 4, c + 16))
    h, l = zr_pair_product(xh, xl, h, l + zr_table_f64(c, 1))
    h, lost = zr_exact_sum(1.0, h)
    rh, rl = zr_exp_step(k << 2)
    h, l = zr_pair_product(rh, rl, h, l + lost)
    [h, l, k >> 10]
  end

  #: (f64) -> f64
  def zr_tgamma_near_zero_slow(x)
    x2 = x * x
    rest = x * zr_polynomial_of_eight(x, x2, zr_tgamma_zero_slow_rest)
    h, l = zr_pair_polynomial_at(x, 28, zr_tgamma_zero_slow_coefficients, rest)
    fh = 1.0 / x
    d = Machine.fma(fh, -x, 1.0)
    fl = d * fh
    m, l = zr_pair_sum_any(fl, Machine.fma(fl, -x, d) * fh, h, l)
    m, l = zr_exact_sum_any(m, l)
    zr_hard_case(x, zr_round_nudged(fh, m, l), zr_tgamma_hard_cases)
  end

  # The nearest double to a sum of three doubles. When the first two are a
  # tie, the middle one moves to the side of the last.
  #: (f64, f64, f64) -> f64
  def zr_round_nudged(h, m, l)
    h, m = zr_exact_sum(h, m)
    m, l = zr_exact_sum(m, l)
    twice = 2.0 * m
    m *= zr_same_sign_p(m, l) ? 1.0 + 8.881784197001252e-16 : 1.0 - 8.881784197001252e-16 if (h + twice) - h == twice
    h + m
  end

  #: (f64, f64) -> bool
  def zr_same_sign_p(x, y) = (Machine.bits(x) ^ Machine.bits(y)) >= 0

  # gamma(x) from a polynomial in one of nine parts, times or over the
  # factors between that part and `x`.
  #: (f64) -> f64
  def zr_tgamma_slow(x)
    return zr_tgamma_near_zero_slow(x) if Machine.fabs(x) < 0.25

    floor = Machine.floor(x)
    d = 2.0 * (x - (floor + 0.5))
    i = Machine.to_int(floor)
    row = zr_tgamma_parts
    row += 48 while i <= Machine.load64(row, 0)
    steps = Machine.load64(row, 8) - i
    e = Machine.load64(row, 16)
    h, l = zr_tgamma_part(d, zr_tgamma_part_coefficients + (Machine.load64(row, 40) << 3), Machine.load64(row, 24), Machine.load64(row, 32))
    down = steps < 0
    if steps != 0
      xh = down ? x - 1.0 : x
      xl = 0.0
      wh = xh
      wl = 0.0
      steps = -steps if down
      while steps > 1
        xh, lost = zr_exact_sum_any(xh, down ? -1.0 : 1.0)
        xh, xl = zr_exact_sum(xh, xl + lost)
        wh, wl = zr_pair_product_full(xh, xl, wh, wl)
        if Machine.fabs(wh) > 8.580997075163262e+155
          wh *= 3.054936363499605e-151
          wl *= 3.054936363499605e-151
          e -= 500
        end
        steps -= 1
      end
      wh, wl = zr_pair_inverse(wh, wl) unless down
      h, l = zr_pair_product_full(h, l, wh, wl)
    end
    y = h + l
    exponent = ((Machine.bits(y) >> 52) & 0x7FF) + e
    if exponent <= 0
      h, lost = zr_exact_sum(zr_with_sign(Machine.f64((1 - e) << 52), y), h)
      y = h + (l + lost)
      y = zr_with_sign(Machine.f64(Machine.bits(y) & FRACTION_BITS), y)
    else
      y = zr_scale(y, e)
    end
    zr_hard_case(x, y, zr_tgamma_hard_cases)
  end

  # A polynomial whose first `n` coefficients have few bits, plus one whose
  # `n2` coefficients are pairs: the powers are kept as three doubles.
  #: (f64, ptr, word, word) -> [f64, f64]
  def zr_tgamma_part(d, c, n, n2)
    t0 = 1.0
    t1 = 0.0
    t2 = 0.0
    h = zr_table_f64(c, 0)
    m = 0.0
    l = 0.0
    i = 1
    while i < n
      # t *= d, with the first double cut to a multiple of 2**-25.
      z0, z0l = zr_exact_product(d, t0)
      z1, z1l = zr_exact_product(d, t1)
      z2 = (d * t2) + z1l
      t0 = (z0 + 201326592.0) - 201326592.0
      a, z0l = zr_exact_sum(z0 - t0, z0l)
      t1, a = zr_exact_sum_any(a, z1)
      t2 = (a + z0l) + z2
      ci = zr_table_f64(c, i)
      h += t0 * ci
      fh, fl = zr_pair_times(t1, t2, ci)
      m, l = zr_pair_sum_any(m, l, fh, fl)
      i += 1
    end
    fh, fl = zr_pair_polynomial_at(d, n2, c + (n << 3), 0.0)
    m, l = zr_pair_sum_any(m, l, fh, fl)
    h, m = zr_exact_sum(h, m)
    [h, m + l]
  end

  # The sign of gamma(x), 1 or -1: it changes at each pole, 0 and the
  # integers below it.
  #: (f64) -> word
  def zr_gamma_sign(x)
    return Machine.bits(x) < 0 ? -1 : 1 if x == 0.0

    whole = Machine.floor(x)
    x < 0.0 && x != whole && x > -9.007199254740992e+15 && (Machine.to_int(whole) & 1) == 1 ? -1 : 1
  end

  # log(|gamma(x)|)
  #: (f64) -> f64
  def zr_lgamma(x)
    size = Machine.fabs(x)
    unless size < 2.559983327851638e+305
      return x if x != x
      return 1.7976931348623155e+308 if x == 2.559983327851638e+305
      return zr_largest if x == 2.5599833278516383e+305

      return zr_infinity
    end
    if Machine.floor(x) == x
      return zr_infinity if x <= 0.0
      return 0.0 if x == 1.0 || x == 2.0
    end
    if size < 0.5
      h, l, bound = zr_lgamma_near_zero(x, size)
    else
      if size >= 8.29541015625
        h, l, bound = zr_lgamma_far(size)
      else
        h, l, bound = zr_lgamma_middle(size, 0.0)
      end
      if x < 0.0
        # gamma(x) * gamma(1 - x) = pi / sin(pi * x)
        sh, sl = zr_sine_over_pi(x - Machine.floor(x))
        sh, sl = zr_pair_times(sh, sl, size)
        lh, ll = zr_gamma_log(sh)
        h, l = zr_pair_sum_any(h, l, lh, ll + (sl / sh))
        h = -h
        l = -l
        bound += Machine.fabs(lh) * 8.0e-22
      end
    end
    y = h + (l + bound)
    y == h + (l - bound) ? y : zr_lgamma_slow(x)
  end

  # For |x| < 0.5: log(gamma(1 + x)) - log(|x|).
  #: (f64, f64) -> [f64, f64, f64]
  def zr_lgamma_near_zero(x, size)
    lh, ll = zr_gamma_log(size)
    bound = 1.5e-22
    h = -lh
    l = -ll
    if size >= 2.6469779601696886e-23
      if size < 0.03125
        fh, fl = zr_pair_polynomial_at(x, 4, zr_lgamma_zero_coefficients, x * zr_polynomial_of_eight(x, x * x, zr_lgamma_zero_rest))
        fh, fl = zr_pair_times(fh, fl, x)
      else
        xh, xl = zr_exact_sum(1.0, x)
        fh, fl, _bound = zr_lgamma_middle(xh, xl)
        bound = (Machine.fabs(fh) * 8.3e-20) + (Machine.fabs(lh) * 5.0e-22)
      end
      h, l = zr_pair_sum_any(h, l, fh, fl)
    end
    [h, l, bound]
  end

  # log(gamma(xh + xl)) for xh in [0.5, 8.29], from a polynomial in one of 19
  # parts.
  #: (f64, f64) -> [f64, f64, f64]
  def zr_lgamma_middle(xh, xl)
    bits = Machine.bits(xh) >> 37
    gap = bits - 0x1ff0000
    # A parabola gives the part or the one after it.
    j = (((0x157ced865 - (gap * 0x150d)) * gap) + 0x128000000000) >> 45
    j -= 1 if bits < Machine.load64(zr_lgamma_borders + (j << 3), 0)
    z = (xh - zr_table_f64(zr_lgamma_centers, j)) + xl
    h, l = zr_pair_polynomial_at(z, 5, zr_lgamma_coefficients + (j * 80), z * zr_polynomial_of_eight(z, z * z, zr_lgamma_rests + (j << 6)))
    # The parts with the roots at 1 and 2 have those factors apart.
    h, l = zr_pair_times(h, l, j == 4 ? (1.0 - xh) - xl : j == 10 ? xh - 2.0 : 1.0)
    [h, l, (Machine.fabs(h) * 8.7e-20) + 1.0e-24]
  end

  # log(gamma(x)) for x > 8.29, by Stirling's series.
  #: (f64) -> [f64, f64, f64]
  def zr_lgamma_far(x)
    h, l = zr_gamma_log(x)
    h -= 1.0
    if x >= 4.503599627370496e+15
      h, l = zr_exact_sum(h, l) if x >= 2.5599412134287113e+305
      half = h * 0.5
      h, l = zr_pair_times(h, l, x)
      l -= half
    else
      h, l = zr_pair_times(h, l, x - 0.5)
    end
    h, l = zr_pair_sum(h, l, 0.4189385332046728, -3.870494472086548e-18)
    if x < 1.2676506002282294e+30
      zh = 1.0 / x
      zl = Machine.fma(zh, -x, 1.0) * zh
      z2 = zh * zh
      z4 = z2 * z2
      q = ((-0.002777777776596716 + (z2 * 0.0007936504110986061))) + (z4 * (((-0.0005951722707912049 + (z2 * 0.0008355961988070037))) + (z4 * -0.001617392910785053)))
      fh, fl = zr_exact_sum(0.08333333333333127, z2 * q)
      fh, fl = zr_pair_product(fh, fl - 1.743291330366859e-18, zh, zl)
      h, l = zr_pair_sum(h, l, fh, fl)
    end
    [h, l, Machine.fabs(h) * 4.5e-20]
  end

  # sin(pi * x) / pi, for x in (0, 1).
  #: (f64) -> [f64, f64]
  def zr_sine_over_pi(x)
    z = 0.5 - Machine.fabs(x - 0.5)
    if z * 128.0 < 1.5
      z2, z2l = zr_exact_product(z, z)
      rest = z2 * (0.8117424252833463 + (z2 * (-0.19075182400041193 + (z2 * 0.026146961822224223))))
      h, l = zr_exact_sum(-1.6449340668482264, rest)
      h, l = zr_pair_product(z2, z2l, h, l - 3.02274545379001e-17)
      h, l = zr_pair_times(h, l, z)
      h, lost = zr_exact_sum(z, h)
      l += lost
    else
      h, l = zr_sine_of_half_turn(x, zr_gamma_sines_over_pi)
    end
    [h, l]
  end

  # `(h, m, l) + (ah, am, al)`, each a sum of three doubles.
  #: (f64, f64, f64, f64, f64, f64) -> [f64, f64, f64]
  def zr_three_sum(h, m, l, ah, am, al)
    m, l = zr_pair_sum_any(m, l, am, al)
    h, lost = zr_exact_sum_any(h, ah)
    m, l = zr_pair_sum_any(m, l, lost, 0.0)
    [h, m, l]
  end

  #: (f64) -> f64
  def zr_lgamma_slow(x)
    size = Machine.fabs(x)
    if size < 0.25
      ah, am, al = zr_gamma_log_slow(size)
      m = -am
      l = -al
      if size >= 7.888609052210118e-31
        h, m = zr_pair_polynomial_at(x, 34, zr_lgamma_at_one, 0.0)
        h, m = zr_pair_times(h, m, x)
        h, m = zr_pair_sum_any(h, m, -am, -al)
        h, l = zr_exact_sum_any(-ah, h)
        m, l = zr_exact_sum_any(l, m)
      else
        h = -ah
      end
      return zr_hard_case(x, zr_round_nudged(h, m, l), zr_lgamma_hard_cases)
    end
    if size < 3.75
      h, m, l = zr_lgamma_middle_slow(x, size)
    elsif x < 0.0
      ah, am = zr_exact_sum(size, 1.0)
      h, m, l = zr_stirling_slow(ah, am)
    else
      h, m, l = zr_stirling_slow(size, 0.0)
    end
    if x < 0.0
      sh, sl = zr_sine_over_pi_slow(x < -0.5 ? x - Machine.floor(x) : -x)
      ah, am, al = zr_gamma_log_slow(sh)
      h, m, l = zr_three_sum(h, m, l, ah, am + ((sl / sh) + al), 0.0)
      h = -h
      m = -m
      l = -l
    end
    h, m = zr_exact_sum(h, m)
    m, l = zr_exact_sum(m, l)
    h, m = zr_exact_sum(h, m)
    m, l = zr_exact_sum(m, l)
    twice = 2.0 * m
    m *= zr_same_sign_p(m, l) ? 1.0 + 2.220446049250313e-16 : 1.0 - 2.220446049250313e-16 if (h + twice) - h == twice
    zr_hard_case(x, zr_lgamma_near_root(x, h, m), zr_lgamma_hard_cases)
  end

  # log(gamma(size)), or log(gamma(size + 1)) for a negative `x`, for sizes
  # in [0.25, 3.75): a polynomial around 1 or 1.5, and the logarithms of the
  # factors between.
  #: (f64, f64) -> [f64, f64, f64]
  def zr_lgamma_middle_slow(x, size)
    halves = Machine.nearest(size * 2.0)
    d = size - (halves * 0.5)
    i = Machine.to_int(halves)
    if (i & 1) == 1
      h, m = zr_pair_polynomial_at(d, 30, zr_lgamma_at_three_halves, 0.0)
    else
      h, m = zr_pair_polynomial_at(d, 34, zr_lgamma_at_one, 0.0)
      h, m = zr_pair_times(h, m, d)
    end
    l = 0.0
    if i >= 4
      ah, am, al = zr_gamma_log_slow(size - 1.0)
      if i >= 6
        bh, bm, bl = zr_gamma_log_slow(size - 2.0)
        ah, am, al = zr_three_sum(ah, am, al, bh, bm, bl)
      end
      h, m, l = zr_three_sum(h, m, l, ah, am, al)
    end
    if i == 1
      if x > 0.0
        ah, am, al = zr_gamma_log_slow(size)
        h, m, l = zr_three_sum(h, m, l, -ah, -am, -al)
      end
    elsif x < 0.0
      ah, am, al = zr_gamma_log_slow(size)
      h, m, l = zr_three_sum(h, m, l, ah, am, al)
    end
    [h, m, l]
  end

  # `h + m`, or a better sum when `x` is near one of the 17 negative roots,
  # where much of it cancels: a polynomial around the root.
  #: (f64, f64, f64) -> f64
  def zr_lgamma_near_root(x, h, m)
    if x < -2.0 && x > -10.5
      size = Machine.fabs(h)
      row = zr_lgamma_roots
      row += 80 while x <= zr_table_f64(row, 1)
      if size < zr_table_f64(row, 0)
        zh, zl = zr_exact_sum(zr_table_f64(row, 3) + x, zr_table_f64(row, 4))
        zl += zr_table_f64(row, 5)
        scale = zr_table_f64(row, 6)
        th = zh * scale
        n = Machine.load64(row, 64)
        c = zr_lgamma_root_coefficients + (Machine.load64(row, 72) << 3)
        rest = th * zr_polynomial_of_high(th, Machine.load64(row, 56), c + (n << 4))
        h, m = zr_pair_polynomial(th, zl * scale, n, c, rest)
        h, m = zr_pair_product(zh, zl, h, m)
      end
    end
    h + m
  end

  #: (f64) -> [f64, f64]
  def zr_sine_over_pi_slow(x)
    x = Machine.fabs(x - 0.5) * 128.0
    near = Machine.nearest(x)
    d = near - x
    j = Machine.to_int(near)
    s = FloatPair[zr_gamma_sines_over_pi + ((64 - j) << 4)]
    c = FloatPair[zr_gamma_sines_over_pi + (j << 4)]
    d2, d2l = zr_exact_product(d, d)
    ph, pl = zr_pair_polynomial(d2, d2l, 5, zr_gamma_cosine_coefficients, 0.0)
    ph, pl = zr_pair_times(ph, pl, d)
    ph, pl = zr_pair_product(s.high, s.low, ph, pl)
    qh, ql = zr_pair_polynomial(d2, d2l, 6, zr_gamma_sine_coefficients, 0.0)
    qh, ql = zr_pair_product(c.high, c.low, qh, ql)
    h, l = zr_pair_sum(qh, ql, ph, pl)
    h, l = zr_pair_times(h, l, d)
    h, l = zr_pair_sum(s.high, s.low, h, l)
    [h, l]
  end

  # log(gamma(xh + xl)) = (x - 0.5) * (log(x) - 1) + (log(2 * pi) - 1) / 2
  # and a series in 1 / x.
  #: (f64, f64) -> [f64, f64, f64]
  def zr_stirling_slow(xh, xl)
    lh, lm, ll = zr_gamma_log_slow(xh)
    zh = 1.0 / xh
    near = xh < 1.329227995784916e+36
    rest = Machine.fma(zh, -xh, 1.0)
    zl = (rest - (xl * zh)) * zh
    if near && xl != 0.0
      ah, al = zr_pair_times(zh, rest * zh, xl)
      lm, ll = zr_pair_sum_any(lm, ll, ah, al - ((ah * ah) * 0.5))
    end
    if near && xh < 4.503599627370496e+15
      wh = xh - 0.5
      wl = xl
    else
      wh = xh
      wl = xl - 0.5
    end
    lh -= 1.0
    h, m = zr_exact_product(lh, wh)
    am, al = zr_exact_product(lm, wh)
    m, l = zr_pair_sum_any(am, ll * wh, m, al)
    m, l = zr_pair_sum_any(m, l, lh * wl, lm * wl)
    if near
      z2, z2l = zr_pair_product(zh, zl, zh, zl)
      if xh >= 48.0
        c = zr_stirling_slow_far
        n = 7
      elsif xh >= 14.5
        c = zr_stirling_slow_middle
        n = 11
      else
        c = zr_stirling_slow_near
        n = 27
      end
      m, l = zr_pair_sum_any(m, l, zr_table_f64(c, 0), zr_table_f64(c, 1))
      fh, fl = zr_pair_polynomial(z2, z2l, n, c + 16, 0.0)
      fh, fl = zr_pair_product(zh, zl, fh, fl)
      m, l = zr_pair_sum_any(m, l, fh, fl)
      h, m = zr_exact_sum(h, m)
      m, l = zr_exact_sum(m, l)
    end
    [h, m, l]
  end

  # Numbers of few bits near 2**(-i / 32) and 2**(-i / 1024).
  #: () -> ptr
  def zr_gamma_log_coarse
    Machine.table(
      1.0, 0.97857666015625, 0.9575958251953125, 0.9370880126953125, 0.9170074462890625, 0.8973541259765625,
      0.8781280517578125, 0.85931396484375, 0.8408966064453125, 0.8228759765625, 0.8052520751953125, 0.787994384765625,
      0.7711029052734375, 0.75457763671875, 0.7384185791015625, 0.72259521484375, 0.7071075439453125, 0.69195556640625,
      0.6771240234375, 0.6626129150390625, 0.6484222412109375, 0.634521484375, 0.6209259033203125, 0.6076202392578125,
      0.5946044921875, 0.5818634033203125, 0.56939697265625, 0.55718994140625, 0.545257568359375, 0.5335693359375,
      0.5221405029296875, 0.510955810546875, 0.5
    )
  end

  #: () -> ptr
  def zr_gamma_log_fine
    Machine.table(
      1.0, 0.9993209838867188, 0.9986495971679688, 0.9979705810546875, 0.9972991943359375, 0.9966201782226562,
      0.9959487915039062, 0.995269775390625, 0.994598388671875, 0.993927001953125, 0.993255615234375, 0.992584228515625,
      0.991912841796875, 0.991241455078125, 0.990570068359375, 0.989898681640625, 0.989227294921875, 0.988555908203125,
      0.9878921508789062, 0.9872207641601562, 0.9865570068359375, 0.9858856201171875, 0.9852218627929688,
      0.9845504760742188, 0.98388671875, 0.9832229614257812, 0.9825515747070312, 0.9818878173828125, 0.9812240600585938,
      0.980560302734375, 0.9798965454101562, 0.9792327880859375, 0.9785690307617188
    )
  end

  # -log of each of those.
  #: () -> ptr
  def zr_gamma_log_of_coarse
    Machine.table(
      0.0, 0.0, 1.1805475025881996e-11, 0.021656150638591498, -9.620459248759583e-12, 0.043329484411515296,
      2.2381913049988747e-12, 0.06497807084815577, -5.79458410707672e-13, 0.08663968648761511, -2.6624789748145337e-11,
      0.10830470558721572, -2.2292260740422744e-11, 0.1299628511769697, 9.843703839717895e-12, 0.15162092336686328,
      -1.7761531107138346e-11, 0.1732865677913651, 1.4251836448079743e-11, 0.19494978641159832, 2.887893963022136e-11,
      0.21659991366323084, 1.8461633870186113e-11, 0.23826431506313384, 1.1859820251841252e-11, 0.2599334444385022,
      8.834820147665131e-12, 0.28159710782347247, -7.726273340607149e-12, 0.30324443482095376, 1.117916252476488e-11,
      0.32490608241641894, -1.98409739147048e-11, 0.3465725115966052, -2.4593969522959916e-11, 0.36823353584622964,
      2.576514930906998e-11, 0.38990082719828933, -7.87506100249456e-12, 0.41156429785769433, 4.488887551075488e-12,
      0.43321318802190945, -1.4609868709141755e-12, 0.45488413207931444, -5.6702471219541234e-12, 0.4765435224981047,
      -2.580584990045347e-11, 0.4982051986735314, -2.2628853941503407e-11, 0.5198588134953752, 2.8774315834786872e-11,
      0.541519560967572, 4.147037585794395e-12, 0.5631774208741263, 6.48990635341273e-12, 0.5848490892676637,
      1.3701873260374077e-11, 0.6064969934523106, 1.8042386061707884e-11, 0.6281662523979321, 2.619607956389178e-11,
      0.6498185645905323, 7.639207107015401e-12, 0.6714721689349972, 1.619851018665656e-11, 0.6931471805437468
    )
  end

  #: () -> ptr
  def zr_gamma_log_of_fine
    Machine.table(
      0.0, 0.0, 1.709805765329567e-11, 0.0006792467320337892, -2.231943549566878e-11, 0.0013513154699467123,
      -3.638348190962335e-12, 0.0020314810099080205, 2.740056000223127e-12, 0.0027044594171456993, 9.168597520525822e-12,
      0.003385546267963946, 2.4540440936088917e-11, 0.0040594368474558, 1.5009171463582344e-11, 0.004741447512060404,
      1.2613662256246141e-11, 0.005416252766735852, -2.792506862060493e-11, 0.006091513729188591,
      -1.4668297352289026e-11, 0.0067672309232875705, -2.905110310849348e-11, 0.00744340504752472, 2.336697837618598e-11,
      0.00812003662576899, 5.45172079262684e-12, 0.008797126414719969, 1.4158898442100886e-11, 0.009474674938246608,
      -2.6915924741535216e-11, 0.010152682894840837, -1.8288002708318293e-11, 0.010831150808371603,
      2.4381726776653702e-11, 0.011510079319123179, -2.7556004673636035e-11, 0.012181746249552816,
      2.7786481367291052e-11, 0.012861592636909336, -1.7960528873510352e-11, 0.013534168247133493,
      -2.580948445313029e-11, 0.014214935072232038, 1.0140750530812659e-11, 0.014888421748764813,
      -1.0241168790061936e-11, 0.01557011145632714, 1.8309433726799584e-11, 0.016244511760305613, -1.42875891813086e-11,
      0.01691936724819243, -1.1656619771583104e-11, 0.017602443287614733, 1.1096525510425294e-12, 0.018278216070029885,
      3.2313014206992063e-12, 0.018954445840790868, -2.711381937257544e-11, 0.019631133240181953, 5.923832621821805e-12,
      0.020308278792072088, 2.4830589227130413e-11, 0.020985883194953203
    )
  end

  # The same as three doubles, the lowest first.
  #: () -> ptr
  def zr_gamma_log_of_coarse_slow
    Machine.table(
      0.0, 0.0, 0.0, 3.631929162536462e-29, 2.0941757827716038e-13, 0.021656150650187556, 2.2598598029406585e-30,
      1.5660879529939535e-13, 0.04332948440173823, 4.1769576015476015e-29, 1.9182822600978607e-13, 0.06497807085020213,
      3.125925969906054e-29, 1.0266261562202417e-13, 0.08663968648693299, 7.31390738409895e-30, 2.0530395415604762e-13,
      0.10830470556038563, 1.994040004111065e-29, 2.177331284572296e-13, 0.1299628511544597, 2.594441775177296e-29,
      6.663579565891687e-14, 0.15162092337664035, 3.479485950410588e-29, 2.009892528769876e-13, 0.17328656777340257,
      2.77942884873107e-29, 1.5466857059935615e-13, 0.1949497864256955, 3.0860856080722057e-29, 2.4828489308877232e-15,
      0.2165999136921073, 2.2113750409948636e-30, 4.436615928431593e-14, 0.2382643150815511, 6.731128983411544e-30,
      3.638912879318423e-14, 0.2599334444503256, 4.446039276577361e-29, 1.9462048082231264e-13, 0.28159710783211267,
      4.7411841807855634e-30, 4.431624462740781e-15, 0.30324443481322305, 2.965320667894069e-29, 3.785242804650824e-14,
      0.32490608242756025, 4.754925796688543e-29, 1.6790952429962386e-13, 0.3465725115765963, 1.5634267231987984e-29,
      1.8976110035237755e-13, 0.3682335358214459, 3.4994051078322086e-29, 7.19239839847586e-14, 0.38990082722398256,
      4.05640541367031e-29, 8.301763801856114e-14, 0.41156429784973625, 1.890356188539675e-30, 1.6878771765407881e-13,
      0.43321318802622955, 3.0267797085988697e-29, 1.3062885718844884e-13, 0.4548841320777228, 1.2992782280660457e-29,
      1.4094764126678257e-14, 0.4765435224924204, 1.3129329630988603e-29, 1.147491000749832e-13, 0.4982051986476108,
      3.936541185274357e-29, 1.0851360281979966e-13, 0.5198588134726378, 2.3866240117401116e-29, 1.2523272893963328e-13,
      0.5415195609962211, 2.1496551095060266e-29, 5.431142781621759e-14, 0.563177420878219, 1.5002017591055101e-29,
      1.2344344100223237e-13, 0.5848490892740301, 3.438517882799412e-29, 5.945273378015337e-14, 0.606496993465953,
      6.436459592372268e-30, 7.986570169255212e-14, 0.6281662524158946, 4.592126310488655e-30, 4.810688792009239e-14,
      0.6498185646166803, 8.407218677377686e-30, 1.3587581738874287e-13, 0.6714721689425005, 1.94704509238075e-31,
      5.497923018708371e-14, 0.6931471805598903
    )
  end

  #: () -> ptr
  def zr_gamma_log_of_fine_slow
    Machine.table(
      0.0, 0.0, 0.0, 3.235803058596668e-29, 4.5031995053266677e-14, 0.0006792467490868148, 4.0670182827322255e-29,
      1.9055837321119352e-13, 0.0013513154474367184, 1.2679584433279982e-29, 2.270042915726098e-13, 0.002031481006042668,
      3.189791038972655e-29, 1.1571894904342463e-14, 0.0027044594198741834, 1.401862743337263e-29, 7.365050279653966e-14,
      0.003385546277058893, 4.3520586956352686e-29, 2.1145766366308582e-13, 0.004059436871784783, 4.076976046100068e-29,
      2.5088843290295976e-15, 0.004741447527067066, 6.091084835257411e-30, 1.0811010686837793e-13, 0.005416252779241404,
      3.492819732455552e-29, 4.189345891261241e-14, 0.006091513701221629, 4.127408454073453e-29, 1.1099155152105853e-13,
      0.006767230908508282, 4.134475766912839e-29, 5.2727348240223586e-14, 0.00744340501842089, 3.7399652272710014e-29,
      1.7486348097631163e-13, 0.008120036648961104, 2.9585027653035443e-29, 2.2212625743250315e-13, 0.008797126419949564,
      3.1285454289688137e-29, 6.173056462049871e-14, 0.009474674952343776, 4.46616902486834e-29, 1.415426362094e-13,
      0.01015268286778337, 3.4358733316370244e-29, 1.2926500258350503e-13, 0.010831150789954336, 2.2428693945691508e-29,
      5.2743504227872215e-14, 0.011510079343452162, 4.5706085709959194e-29, 1.8358373043827692e-13, 0.012181746221813228,
      1.945219607319051e-29, 4.6892963216740145e-14, 0.012861592664648924, 5.760286522039024e-31, 1.9914865049789936e-15,
      0.013534168229170973, 3.5386399061077456e-29, 1.1111454739816318e-13, 0.014214935046311439, 2.64134422197228e-29,
      1.3630881131044852e-13, 0.014888421758769255, 3.1140126750143016e-29, 2.1802028032673822e-13, 0.015570111445867951,
      5.033545809471978e-29, 1.1953969134102053e-13, 0.016244511778495507, 7.86540137262246e-30, 3.6952371615020743e-14,
      0.016919367233867888, 2.380625606809352e-30, 1.66811351464963e-13, 0.017602443275791302, 3.317413768628623e-29,
      2.0015784926960108e-13, 0.01827821607093938, 2.6110825194808474e-30, 4.806996449395728e-14, 0.0189544458439741,
      2.160046182979622e-29, 1.7102168061240755e-13, 0.01963113321289711, 7.308706692955563e-30, 1.2117060297771795e-14,
      0.020308278797983803, 1.228890698366805e-29, 4.685860381811971e-14, 0.020985883219736934, 2.223639156862798e-29,
      1.9494834532892496e-13, 0.021663947100478254
    )
  end

  # The coefficients of log(1 + x) / x.
  #: () -> ptr
  def zr_gamma_log_coefficients
    Machine.table(
      1.0, 4.9086000877204215e-36, -0.5, 2.4435592135551845e-30, 0.3333333333333333, 1.8503717075875656e-17, -0.25,
      -2.0062798904959609e-22, 0.2, -1.105743672876824e-17, -0.16666666666666222, -2.115592810301991e-18,
      0.1428571428566262, -5.34817649119905e-18, -0.12500003652775224, 8.19918290175534e-18, 0.11111294767790256,
      3.9233912358975886e-18
    )
  end

  #: () -> ptr
  def zr_gamma_exp_coefficients
    Machine.table(
      0.0006769015435155716, 2.2646941579398243e-20, 2.290978498068816e-07, 1.2718623028245588e-23,
      5.169222938345892e-11, 2.554202293993947e-27, 8.747637514457746e-15, 6.7359886194940715e-31, 1.184257866809437e-18,
      -3.346940045450285e-35
    )
  end

  # sin(i * pi / 128)
  #: () -> ptr
  def zr_gamma_sines
    Machine.table(
      0.0, 0.0, -9.186849012577878e-20, 0.024541228522912288, -6.79610372051828e-19, 0.049067674327418015,
      -2.7784941506273593e-18, 0.07356456359966743, -1.634582362244256e-18, 0.0980171403295606, 2.8354501489965335e-18,
      0.1224106751992162, 3.726947147046568e-18, 0.14673047445536175, 9.19199801817591e-18, 0.17096188876030122,
      -7.991079068461731e-18, 0.19509032201612828, -3.6513812299150776e-19, 0.2191012401568698, -8.751431529719663e-18,
      0.2429801799032639, 2.0941222578826688e-17, 0.26671275747489837, -1.892797870777425e-17, 0.2902846772544624,
      1.4560447299968912e-17, 0.31368174039889146, -4.200094003347509e-19, 0.33688985339222005, -1.7601687123839282e-17,
      0.35989503653498817, -1.0050772696461588e-17, 0.3826834323650898, 9.911140194289988e-18, 0.40524131400498986,
      9.411189816295473e-18, 0.4275550934302821, 4.883192423203524e-18, 0.4496113296546066, 6.516678136069013e-18,
      0.47139673682599764, -1.0257831676562186e-18, 0.49289819222978404, -4.5712707523615624e-17, 0.5141027441932218,
      -5.3683132708358134e-17, 0.5349976198870973, 4.709410940561677e-17, 0.5555702330196022, -3.7909495458942734e-17,
      0.5758081914178453, -1.3438641936579467e-17, 0.5956993044924334, 2.623141776726695e-17, 0.6152315905806268,
      1.0420901929280035e-17, 0.6343932841636455, 8.569564206002624e-18, 0.6531728429537768, -4.048903774929669e-17,
      0.6715589548470184, -1.588932329480679e-17, 0.6895405447370669, -4.833646656726457e-17, 0.7071067811865476,
      2.9198471334403004e-17, 0.7242470829514669, -1.4708616952297345e-17, 0.7409511253549591, -1.9909098777335502e-17,
      0.7572088465064846, -3.256590703364977e-17, 0.773010453362737, 3.439699315405971e-17, 0.7883464276266062,
      -3.306060980481491e-17, 0.8032075314806449, -1.4883149812426772e-17, 0.8175848131515837, 1.4073856984728024e-18,
      0.8314696123025452, -4.363136029687964e-17, 0.8448535652497071, -4.818344793633662e-17, 0.8577286100002721,
      -4.188851086854997e-17, 0.8700869911087115, -1.9843248405890562e-17, 0.881921264348355, -4.116123915190891e-18,
      0.8932243011955153, -6.609754468748431e-18, 0.9039892931234433, -3.631618252781442e-17, 0.9142097557035307,
      1.7645047084336677e-17, 0.9238795325112867, 4.2041415555384355e-17, 0.9329927988347388, -2.789637954769834e-17,
      0.9415440651830208, -7.55441519280433e-18, 0.9495281805930367, 4.05538698618757e-17, 0.9569403357322088,
      2.646395056122003e-17, 0.9637760657954398, 1.8365300348428844e-17, 0.970031253194544, -2.5572556081259686e-17,
      0.9757021300385286, 1.8546939997825006e-17, 0.9807852804032304, 2.3155637027900207e-17, 0.9852776423889412,
      -4.098730993704711e-17, 0.989176509964781, 3.1093055095428906e-17, 0.99247953459871, -4.248691367830441e-17,
      0.9951847266721969, 9.164769537110173e-18, 0.9972904566786902, -1.2291693337075465e-17, 0.9987954562051724,
      -2.985148640379975e-17, 0.9996988186962042, 0.0, 1.0
    )
  end

  # sin(i * pi / 128) / pi
  #: () -> ptr
  def zr_gamma_sines_over_pi
    Machine.table(
      0.0, 0.0, 9.514479430572977e-20, 0.007811715657938608, -3.356808024190129e-19, 0.015618725830463736,
      -4.488158969254586e-19, 0.023416327866570368, -9.380178760197209e-19, 0.031199824782363075, 1.6001221211963379e-18,
      0.038964528090343474, -1.0966216671001661e-18, 0.046705760623579805, -3.0124784860919436e-18, 0.05441885935305737,
      9.20673598389283e-19, 0.06209917819651286, 5.024142532993566e-18, 0.0697420908170606, -1.9570961965201838e-18,
      0.07734299340992491, -2.1331132190283155e-19, 0.08489730747559987, -1.893795836572451e-18, 0.09240048257776633,
      3.639164294526783e-18, 0.09984799908430451, -1.2191308145302098e-18, 0.10723537088975149, -1.1718515279700323e-19,
      0.11455814811756326, -5.3292037395419325e-18, 0.12181191980055409, -8.219579220473635e-18, 0.1289923165378981,
      7.163316435563438e-18, 0.13609501312709307, -1.0659199035262745e-17, 0.14311573116930063, -1.1006507663357736e-18,
      0.15005024164649364, -4.0827691344789575e-18, 0.15689436746885874, -8.187107512657327e-18, 0.16364398599091887,
      1.3227727342393938e-17, 0.1702950314948608, 1.2097146246389688e-17, 0.17684349763957163, 3.675115397602226e-19,
      0.1832854398739087, -1.1544202501506568e-19, 0.18961697781274972, 2.01325261418969e-18, 0.19583429757439183,
      -1.2112299665944573e-17, 0.20193365407789118, -1.2524282108005139e-17, 0.20791137329895967, 5.631007787257419e-19,
      0.21376385448305985, -1.1341576838504279e-17, 0.2194875723143648, 3.4483068790877357e-18, 0.22507907903927651,
      -4.685035179700337e-18, 0.23053500654322384, 9.742627205103034e-18, 0.23585206837948863, 1.1120845051005661e-17,
      0.2410270617488385, 6.209717333381594e-18, 0.24605686942877322, -1.2333052152714912e-17, 0.250938461651223,
      1.5181570777356637e-17, 0.25566889792756753, -1.7992131172162416e-17, 0.2602453288198764, 5.933965598278383e-18,
      0.2646649976573037, 4.502132403456939e-18, 0.268925242196604, -2.369380497996136e-17, 0.2730234962257676,
      -3.768686171367908e-18, 0.2769572911098108, -1.992186809289239e-18, 0.28072425727778966, 1.6876440435257714e-17,
      0.2843221256501404, -1.590926946626287e-17, 0.28774872900548865, -1.1612288815171047e-17, 0.29100200328610193,
      2.005008239729115e-17, 0.2940799888412014, 6.993213127276386e-18, 0.29698083160738203, -2.2402346364675638e-17,
      0.29970278422543095, 2.717783719541411e-17, 0.3022442070928713, 1.2374826528916317e-17, 0.3046035693515978,
      2.6664262748243845e-17, 0.306779449810008, -2.1419249910767316e-17, 0.30877053779907515, 2.59277790026451e-17,
      0.3105756339618461, -2.1454934564801214e-17, 0.3121936509758895, -2.251345290189167e-17, 0.3136236142082575,
      1.0260028774796226e-18, 0.3148646623025687, -1.1201046639601087e-18, 0.3159160476978569, -1.8866822508848974e-17,
      0.31677713707887384, -1.1710694613383182e-17, 0.3174474117575745, 2.1566713079995478e-17, 0.3179264679855557,
      2.6127708245158928e-17, 0.3182140171972587, -1.9678676675182486e-17, 0.3183098861837907
    )
  end

  # Those of `(cos(x) - 1) / x**2` and `sin(x) / x`, for x in 128ths of pi.
  #: () -> ptr
  def zr_gamma_cosine_coefficients
    Machine.table(
      -0.0003011964233730883, -1.9120164516414152e-20, 1.5119880908790113e-08, -9.910019157311934e-25,
      -3.036036034369748e-13, 3.451108199845882e-30, 3.2658685527788965e-18, -6.447101376310924e-35,
      -2.1859212456183623e-23, 6.338816118440823e-41
    )
  end

  #: () -> ptr
  def zr_gamma_sine_coefficients
    Machine.table(
      0.02454369260617026, 9.567553118338697e-19, -2.4641574764489986e-06, 1.080781117715496e-22, 7.421954185344935e-11,
      -2.30822716328948e-27, -1.064507645268961e-15, 5.77108356981848e-32, 8.906274872405494e-21, -3.228907213626295e-37,
      -4.8773267651091934e-26, 1.9570448456525308e-42
    )
  end

  # gamma(x) - 1 / x near 0: five pairs and 16 doubles.
  #: () -> ptr
  def zr_tgamma_zero_coefficients
    Machine.table(
      -0.5772156649015329, 4.8632458335123484e-18, 0.9890559953279725, 2.5908426514128027e-17, -0.907479076080886,
      -4.80538190312254e-17, 0.9817280868344305, -3.30609266195082e-17, -0.98199506890331, -1.5749803884671756e-17,
      0.9931491146108665, -0.9960017604044615, 0.9981056954241345, -0.9990252721292099, 0.9995155140861461,
      -0.9997562843122461, 0.9998856398021305, -0.9999526584810846, 0.999730687093136, -0.9996058078934444,
      1.0048502708796951, -1.0067596326042874, 0.9401592132921188, -0.9258125124009314, 1.39983441558282,
      -1.4457471223581564
    )
  end

  # gamma(3.5 + x): ten pairs and eight doubles.
  #: () -> ptr
  def zr_tgamma_coefficients
    Machine.table(
      3.3233509704478426, -4.968126801374319e-18, 3.666176692244351, 2.4313147241681362e-17, 2.5711309665794273,
      1.465340284174024e-16, 1.2892366950841938, 9.752957461067205e-17, 0.5280543318465433, 2.5378066037508697e-17,
      0.18057518548926005, 2.136422861533192e-18, 0.05434178915960801, -9.936546115201064e-19, 0.014410904638123372,
      5.096452840818532e-19, 0.003493585806965433, 7.4006116038874e-20, 0.0007643285924391368, -1.9305805405250487e-20,
      0.00015726672146996012, 2.932584201345945e-05, 5.333080833120325e-06, 8.53270213357404e-07, 1.4507392315157033e-07,
      1.881127361607426e-08, 3.6250749749854202e-09, 2.2005917973816288e-10
    )
  end

  # The series in 1 / x: from 11.5 on, and from 4 to 11.5.
  #: () -> ptr
  def zr_stirling_far_coefficients
    Machine.table(
      0.4189385332046727, 1.6733336078613244e-17, 0.08333333333333333, 4.139959553099729e-18, -0.002777777777777064,
      1.2152223389804046e-19, 0.0007936507930540774, -1.7645952488521562e-20, -0.0005952378237049756,
      5.3903724303941534e-20, 0.000841680383221869, -3.1940874230661846e-20, -0.001907063210096994,
      1.0045102763119292e-19, 0.005572892338108995, 2.353792070863956e-19
    )
  end

  #: () -> ptr
  def zr_stirling_near_coefficients
    Machine.table(
      0.4189385332046727, 2.6910678026301212e-17, 0.08333333333333305, 5.602262896316811e-18, -0.0027777777777292733,
      -7.231342074338778e-20, 0.0007936507869424239, -5.052917953693489e-20, -0.0005952374525133226,
      -1.0365562189902231e-20, 0.0008417071206636879, 3.0636323838598815e-20, -0.0019153599357114078,
      5.828674788332941e-20, 0.006330427816015286, 4.013619362048965e-19, -0.027328969465990657, -1.337112095548302e-18,
      0.13208611738652953, 5.300559692258317e-18, -0.5857793783720038, -3.504639412992327e-18, 1.896262230323009,
      1.8858321414635453e-17, -3.130868880784038, -7.57177571071935e-17
    )
  end

  # gamma(x) - 1 / x near 0, for the slow path.
  #: () -> ptr
  def zr_tgamma_zero_slow_coefficients
    Machine.table(
      -0.5772156649015329, 4.9429151524306564e-18, 0.9890559953279725, 5.17785754746697e-17, -0.9074790760808863,
      4.25969068605176e-18, 0.9817280868344002, 2.7470614750487813e-17, -0.9819950689031453, 4.9654966428869486e-17,
      0.9931491146212762, -3.525523382902921e-18, -0.9960017604424315, -3.98788047876235e-17, 0.998105693783129,
      -4.462147536671819e-17, -0.9990252676219549, 3.3427935211526293e-18, 0.9995156560727775, -3.9957084797292324e-17,
      -0.9997565975086014, 5.471417741289497e-17, 0.9998782713151333, 1.8261700075773787e-17, -0.9999390642064427,
      -4.6285676743147796e-17, 0.9999695177634776, 5.056642519027067e-17, -0.9999847526995315, 5.373041234481783e-17,
      0.9999923744794592, 3.088889037581629e-17, -0.9999961865782057, 1.9465263915746318e-17, 0.9999980930562359,
      -1.0304005632905206e-17, -0.9999990470782563, -3.1809086720024143e-17, 0.9999995244166867, 3.4585985543317934e-17,
      -0.9999997368265047, 5.4985033262863293e-17, 0.9999998363840049, 3.8149755055269976e-17, -1.0000007026276052,
      -2.0650073943567832e-17, 1.0000012193443863, 8.847546620290499e-17, -0.9999822364124492, -5.239864130394761e-17,
      0.9999732066951811, -3.183225342398254e-17, -1.000310117377962, -2.324356528315691e-17, 1.0004337046048914,
      6.711829074271565e-17
    )
  end

  #: () -> ptr
  def zr_tgamma_zero_slow_rest
    Machine.table(
      -0.9960103759560818, 0.9948025258715641, -1.0364754254350341, 1.0444550408250146, -0.7781516718013286,
      0.7462331765310207, -1.7796585661912598, 1.8380238743705162
    )
  end

  # The nine parts of the slow path: the last integer below the part, the
  # integer after its middle, the exponent that its numbers lack, how many
  # coefficients of each kind it has, and where they are.
  #: () -> ptr
  def zr_tgamma_parts
    Machine.table(
      159, 160, 942, 14, 34, 0, 127, 128, 713, 14, 33, 82, 95, 96, 495, 13, 32, 162, 63, 64, 293, 13, 32, 239, 31, 32,
      115, 12, 30, 316, 25, 26, 86, 12, 29, 388, 15, 16, 42, 11, 29, 458, 7, 8, 14, 10, 28, 527, -1000, 4, 3, 9, 26, 593
    )
  end

  #: () -> ptr
  def zr_tgamma_part_coefficients
    Machine.table(
      1.0018463134765625, 2.542266845703125, 3.226409912109375, 2.7304229736328125, 1.733428955078125,
      0.8805999755859375, 0.3728790283203125, 0.1353759765625, 0.0430145263671875, 0.01214599609375, 0.0030975341796875,
      0.0007171630859375, 0.000152587890625, 3.0517578125e-05, -1.4432563128354465e-07, -1.0326008085939383e-23,
      5.691879364127897e-06, -2.844367834137722e-22, -7.4344095691372666e-06, 2.892793756833233e-22,
      -6.589043220301581e-06, -1.28875580780098e-22, -2.4231336224542637e-06, -9.490441397375268e-23,
      -3.919349066386054e-06, 3.1445717213718875e-22, 2.8984064548864555e-06, 1.359776640705036e-22,
      -5.646912537876642e-06, -4.5192579862833136e-23, -2.7049434735170867e-06, 1.5946338848511324e-22,
      4.768293238805549e-06, 3.0251839440786164e-22, -7.4834135105157316e-06, 1.0040791602950405e-22,
      -2.6034435610418564e-06, -1.629952848642334e-23, -1.0831809735229757e-06, -1.3099699677624537e-23,
      -8.586931979849728e-07, -2.087172170524705e-23, 5.392644187103305e-06, 1.8862633886254165e-22,
      9.153522165967035e-07, -2.965446101939955e-23, 1.4569630488685792e-07, -1.0498844022604306e-23,
      2.183143359278237e-08, 1.1291080476126148e-24, 3.0902566619569605e-09, -1.5062618092556055e-25,
      4.145030398511851e-10, 1.5153549789632073e-26, 5.283068830679602e-11, 3.768325746747565e-28, 6.414415699160319e-12,
      3.695545222055345e-28, 7.435769864070234e-13, -3.520297651421676e-29, 8.246901805310525e-14, 4.250154074635352e-30,
      8.767450292490765e-15, 1.5182470995826847e-31, 8.950099072944541e-16, -1.933463271272151e-32,
      8.787181612457362e-17, -1.9383428080402213e-33, 8.309642346865684e-18, -6.237926907351128e-34,
      7.579257947752066e-19, 3.22118724797853e-35, 6.675363950806831e-20, 5.638441060373783e-36, 5.679707150791329e-21,
      3.3725903212986792e-37, 4.703420769294606e-22, 3.302140807103125e-38, 3.917487516941849e-23,
      2.3167451566762326e-39, 2.770637325078851e-24, 1.3589315461674507e-40, 0.7902069091796875, 1.9170684814453125,
      2.3261871337890625, 1.8823699951171875, 1.1428070068359375, 0.5552215576171875, 0.2248687744140625,
      0.078094482421875, 0.0237274169921875, 0.00640869140625, 0.001556396484375, 0.0003509521484375, 7.62939453125e-05,
      1.52587890625e-05, 5.937210191454932e-06, 2.3237084595125392e-22, 8.461624282796636e-07, -4.4919193855990365e-23,
      5.372241827149976e-06, -2.990157165304367e-22, 4.144871916772738e-06, -2.0622976624426923e-23,
      -5.367407737879077e-06, -3.159835047203221e-22, 3.0747712238414816e-06, 1.8913519477829122e-22,
      -6.191837234253808e-07, -8.226944760991086e-24, -6.780983773169358e-06, 2.3270439631891047e-22,
      7.474420247042693e-06, -1.4280619538108697e-22, 6.0750226227742215e-06, -1.1301522723955597e-22,
      4.442505274858566e-06, -1.1649933949304703e-22, -5.5830576866414835e-06, -4.0401267747730524e-22,
      -6.219333555751049e-06, 1.2849915427799867e-22, -2.1302650495714308e-06, -1.8523104726421333e-22,
      2.2846840179525307e-06, 2.6074593012011526e-23, 3.7120389993800365e-07, 1.0667435788166787e-23,
      5.6559975418123005e-08, -6.236953062163513e-25, 8.113637955239849e-09, 7.882140599805065e-25, 1.09960517903369e-09,
      6.261066291805689e-26, 1.412260492901692e-10, -2.472599106388911e-27, 1.723669841394525e-11,
      -1.3762350965364013e-27, 2.0042013432525333e-12, -2.1596604523551108e-30, 2.225164798581349e-13,
      5.972206529685882e-30, 2.3638203764508532e-14, 8.327779414207746e-31, 2.407241295004007e-15,
      1.2640728507252045e-31, 2.354137897359635e-16, 1.7300120818274797e-32, 2.214354807266515e-17,
      -1.0599795246537663e-34, 2.00637613283515e-18, -1.6905196068173228e-34, 1.7533557302243996e-19,
      -5.126992338029022e-36, 1.4786945673931082e-20, -6.82830226469602e-37, 1.2118284450285586e-21,
      1.4586062212265755e-38, 9.965600407531864e-23, -2.7592430345006268e-39, 6.999478693877648e-24,
      -6.146833410134889e-40, 0.9881439208984375, 2.255126953125, 2.5745849609375, 1.96051025390625, 1.1202239990234375,
      0.5123291015625, 0.1953582763671875, 0.063873291015625, 0.018280029296875, 0.0046539306640625, 0.001068115234375,
      0.0002288818359375, 4.57763671875e-05, 3.394112978031777e-06, -8.197831791666552e-23, -5.14311716474825e-07,
      -1.9564557994038084e-23, -2.0291190487276243e-07, 6.0066747538159395e-24, -2.7763019029546467e-06,
      -1.8414244004804793e-22, 4.28321560713022e-06, -8.392196141026429e-23, 2.0540807014559877e-07,
      -1.0295879807917248e-23, -3.304535421200169e-06, 1.2908518374005645e-22, 6.869802832864709e-06,
      3.362761872737758e-22, 6.355302617223957e-06, -3.025058967780723e-22, 1.379871158267818e-06, -6.61150807957208e-23,
      -9.72099674743139e-07, 4.964971376266787e-23, -6.390072037715137e-06, -1.2598983917762687e-22,
      -3.2335929149340276e-06, -3.5880213591220574e-24, 7.5124911612720146e-06, -1.6913423447425895e-22,
      1.2324380754117808e-06, 5.331184596360317e-24, 1.8879475180287782e-07, -1.0923333975406719e-23,
      2.712639997404485e-08, -2.017758975481125e-25, 3.6700407345703536e-09, -1.7723324332181992e-25,
      4.691705139680158e-10, 5.1682287465058563e-26, 5.684776539664341e-11, -3.143292080355676e-27,
      6.546707334909532e-12, 1.8023373990066208e-28, 7.183658438790447e-13, -3.9759764269733123e-29,
      7.527778704863426e-14, 8.69979450908441e-31, 7.548904828283778e-15, -4.802707165129697e-31, 7.258017421113265e-16,
      -3.0256090550008335e-32, 6.702295281308556e-17, 1.9337579148977487e-33, 5.953863475543371e-18,
      -2.7791804232595468e-34, 5.09499831681438e-19, -1.5457183597715133e-35, 4.203299010441119e-20,
      -1.9423828158645254e-36, 3.3637554420256063e-21, 1.415148448723382e-37, 2.6931809652336314e-22,
      1.5424769722406252e-39, 1.8576145397565454e-23, 4.290331665349451e-40, 0.99468994140625, 2.06842041015625,
      2.15252685546875, 1.4947052001953125, 0.7791290283203125, 0.3251953125, 0.1132049560546875, 0.0338134765625,
      0.00885009765625, 0.0020599365234375, 0.00042724609375, 7.62939453125e-05, 1.52587890625e-05,
      5.111553051637741e-06, 1.472517260758637e-23, -5.136664716859964e-06, 1.1796050283753077e-22,
      -4.548616670356832e-06, -1.962720043975134e-22, 1.352459731961495e-06, 1.0252094741839213e-22,
      5.756435151050697e-06, -2.7843420884125865e-22, -2.9241668259244163e-07, -8.99821949267688e-24,
      2.791490240836365e-06, 1.0767152865668187e-22, -3.7671453437283253e-06, -2.0116849316014711e-22,
      -7.248350873338591e-06, -3.255880712362473e-22, -2.3145419810373543e-06, -1.6790017509466817e-22,
      4.028881330963655e-06, 3.9383270473328916e-22, 5.953184398662775e-06, 6.532374845914173e-24,
      -8.685855227234692e-07, 2.561716062762724e-23, 2.326039283834889e-06, -1.9436949918443951e-22,
      3.494188254550677e-07, -1.408644136328742e-23, 4.9031365422686075e-08, -2.255295228831419e-24,
      6.455538315039533e-09, 4.0719681234836393e-25, 8.006070139797591e-10, 3.6637548028827705e-26,
      9.385081103650764e-11, -6.39947441010656e-27, 1.0431068546048491e-11, 3.210116607551932e-28,
      1.1022861580331564e-12, -8.922889048727285e-29, 1.1102474067095068e-13, -3.277699400602595e-30,
      1.0682894885541891e-14, -6.065937232068463e-31, 9.840069588385748e-16, -2.975264735929859e-32,
      8.692950104169315e-17, 4.1014198863569505e-33, 7.378176398740195e-18, -3.888977716134512e-34,
      6.026146000864919e-19, 1.584098557309071e-35, 4.743008383457881e-20, 2.7411118919397418e-36,
      3.6006338632151765e-21, -2.734118564825411e-37, 2.6492634195186986e-22, 2.2588334239417133e-41,
      1.943202355308677e-23, 1.1167752396735163e-39, 1.2496164314144082e-24, 7.398579003286562e-41, 1.115447998046875,
      1.932952880859375, 1.6791534423828125, 0.974945068359375, 0.4256134033203125, 0.149017333984375, 0.0435791015625,
      0.010955810546875, 0.002410888671875, 0.0004730224609375, 9.1552734375e-05, 1.52587890625e-05,
      3.94092384236588e-06, 6.594487522695221e-23, 7.255612500238309e-07, 6.951656785636497e-24, -2.2500093431341298e-07,
      -1.1806524028566728e-23, -6.1154009934768216e-06, 2.5675137894781297e-22, 1.6903666646089874e-06,
      -9.972977233670859e-23, -5.68163239021732e-06, 2.993882344385231e-22, 2.057942323043227e-06,
      -7.363930725951085e-23, -4.385402959311976e-06, -3.8408634402114917e-22, 2.76347382861698e-06,
      1.628522978407399e-22, 9.300806598310368e-07, 7.864518096361901e-24, -7.600704473142588e-06,
      2.0081883101092238e-24, -1.7095791212743367e-06, -8.506414222707656e-23, 2.0089687179881305e-06,
      1.977092473179196e-22, 2.755634132523382e-07, 2.323452487085234e-23, 3.517411860836765e-08, 1.172603311519757e-24,
      4.199394738786102e-09, -3.733077614368469e-25, 4.71014095250295e-10, -2.9941116240401186e-26,
      4.982558252879531e-11, 1.3900451573898327e-27, 4.988105068052767e-12, -3.083015712468493e-28,
      4.740393851316534e-13, 2.6830632203179417e-29, 4.28827176799339e-14, -1.9602921815799418e-30,
      3.7018201730224825e-15, 3.7897134716456017e-32, 3.0562485199296837e-16, 1.1252356512120932e-32,
      2.4181891174211718e-17, 1.302525034457637e-33, 1.837101126521869e-18, -1.2313423261470802e-34,
      1.3422964752917858e-19, -5.025131580878989e-36, 9.444455493147769e-21, 2.2555070749386245e-37,
      6.423101345578759e-22, -8.538255931221764e-40, 4.3275433133826985e-23, 1.7610798941710337e-40,
      2.6071036005008746e-24, -1.1027212573479082e-40, 1.017333984375, 1.6573257446289062, 1.3548431396484375,
      0.740997314453125, 0.30500030517578125, 0.10077667236328125, 0.02783966064453125, 0.00661468505859375,
      0.00138092041015625, 0.0002593994140625, 4.57763671875e-05, 7.62939453125e-06, 3.156818621522691e-06,
      2.062779796985577e-22, -3.091031451625393e-06, -3.675740829449804e-23, 2.1332162359645747e-06,
      -9.132096718930552e-23, -6.819202997746556e-07, 3.293089698705918e-23, 3.6693731027290785e-06,
      -2.1043931952359273e-22, -1.3898133493560315e-06, 8.832664946412733e-24, -2.6623596757996644e-07,
      1.383040315599255e-23, -1.240088490495015e-06, 3.454063129459833e-24, -1.856221636855257e-06,
      2.1824322072837557e-23, -2.9850820607510893e-06, -1.2360584070206307e-22, -2.736574259566027e-06,
      -1.201338312904029e-22, -1.0420878995417102e-06, -5.6407411641253605e-25, 9.269054856489474e-07,
      -3.265415222734965e-23, 1.207413851293616e-07, -1.1045745309500312e-23, 1.4646203362450607e-08,
      -2.6798836326915544e-25, 1.662807916217313e-09, 1.9143113249624818e-26, 1.7746835803520411e-10,
      -9.64818142670369e-27, 1.787480493033955e-11, 7.144845481962665e-28, 1.7048617960485983e-12,
      -7.407509905564902e-29, 1.5445012602356958e-13, -1.0058893703808172e-29, 1.3326777023091211e-14,
      1.5051121161716054e-31, 1.097916459109429e-15, -1.8707095555391712e-32, 8.65545227919772e-17,
      3.6245955972067986e-33, 6.5428883081456046e-18, -2.6600533004270922e-34, 4.751196936712467e-19,
      4.0652685280989465e-35, 3.318916229678062e-20, -2.3798119563864176e-36, 2.2382857533473217e-21,
      -1.8236891566543893e-37, 1.4925546555918306e-22, -9.449253473204793e-39, 8.935080079502486e-24,
      -6.87110448959998e-40, 1.1800689697265625, 1.636016845703125, 1.143280029296875, 0.5367584228515625,
      0.190399169921875, 0.054412841796875, 0.0130462646484375, 0.0027008056640625, 0.00048828125, 7.62939453125e-05,
      1.52587890625e-05, 5.4085859365630424e-08, -1.7248498178435316e-24, 2.156489506538583e-06, -6.342736164582948e-23,
      4.746053936339326e-06, 3.6766051208311445e-22, 4.536966991334851e-06, -9.20818511486108e-23, 5.85381791318652e-06,
      -2.3881129144918813e-22, 4.439148823276695e-06, -2.4612907046853323e-22, 2.3355894862403853e-06,
      1.3370864156714456e-22, -1.3186465370327341e-06, 2.4041037538982528e-23, 3.463099208410677e-06,
      5.243550409493921e-23, 3.815023290435917e-06, 1.3796547114107618e-22, -3.4443869928718813e-06,
      1.9029413419417918e-22, 1.5929871422564803e-06, 7.980936145832593e-23, 1.9797418724674746e-07,
      -6.558047793413714e-24, 2.2832515484788436e-08, 1.2255964248570448e-24, 2.4578558057648983e-09,
      -6.56686284685536e-26, 2.481836334615143e-10, -1.826368384121986e-26, 2.3608987678166852e-11,
      1.1583255149584864e-27, 2.123787907284477e-12, 1.63119585892898e-28, 1.8126969726997215e-13,
      -1.1387032727208352e-29, 1.472347379613708e-14, 3.9318350974266077e-31, 1.1410953835367222e-15,
      -1.9778855666225356e-32, 8.458640817971461e-17, 5.3652927191236666e-33, 6.0101831523198275e-18,
      7.747920491516913e-35, 4.1014737267683065e-19, -1.2235362950326926e-36, 2.6929757448848833e-20,
      4.824915659673427e-38, 1.7036646205230895e-21, -2.754609343484924e-39, 1.0414655221907633e-22,
      3.3466139047375944e-39, 6.2824178241674475e-24, -3.4762928914133694e-40, 3.4571280188401026e-25,
      -2.468933379420093e-42, 0.8565902709960938, 0.8908920288085938, 0.476654052734375, 0.1742401123046875,
      0.0488128662109375, 0.0111541748046875, 0.00215911865234375, 0.0003662109375, 5.340576171875e-05,
      7.62939453125e-06, 1.971037805944737e-06, -3.746180239009485e-23, 2.7997236477192965e-06, 1.1434899979742125e-22,
      -1.5941476409564545e-06, 9.316277593093531e-23, -3.0015463082768403e-06, -1.870725494214312e-22,
      1.7702601894215104e-06, 3.748979623919078e-23, 1.4204243501360653e-06, 8.981617127066406e-23,
      3.208158891922963e-06, -1.2586098240946313e-23, -1.0952647464718562e-06, -4.749546746871059e-23,
      1.3509259381716835e-06, -1.2978685909852351e-24, -2.2786384541613178e-07, -1.081815793705223e-23,
      9.121816701959194e-07, 3.813132775899035e-23, 1.0345082982674798e-07, 2.269370746463135e-24,
      1.0878700637303323e-08, -5.125232605847933e-25, 1.0674910882552442e-09, 1.3022454824565588e-26,
      9.827178925656769e-11, -4.241827457512835e-27, 8.526527601777108e-12, -6.781061803029844e-29,
      7.000504563232552e-13, 2.5750075811664925e-29, 5.4578108952346856e-14, 1.0542833404602002e-30,
      4.05302155873882e-15, -3.736643998033055e-31, 2.8747537046756016e-16, 1.4582515931864804e-32,
      1.9523058604432482e-17, -3.3677630560089264e-34, 1.2722655346800116e-18, -8.86094870915073e-35,
      7.971796991729215e-20, -6.8956577696731655e-37, 4.8113436131374874e-21, 1.2059399894864022e-37,
      2.801272447981405e-22, 4.23341407747692e-39, 1.577055651311506e-23, 5.663612080952909e-40, 8.744689987364936e-25,
      3.136484145112974e-41, 4.4943825440959224e-26, -9.37139181689726e-43, 1.4539642333984375, 1.0096893310546875,
      0.395782470703125, 0.11067962646484375, 0.02451324462890625, 0.0045318603515625, 0.00072479248046875,
      9.918212890625e-05, 1.52587890625e-05, 1.8161724936161431e-06, -1.0038835665436504e-22, -3.7439732455907016e-06,
      5.982156232954918e-23, 3.000399135841589e-06, -4.8634060848177025e-23, -5.733496233425774e-07,
      3.74788513003839e-23, -2.0973121320721056e-06, -6.929778964229632e-23, -3.467536759548856e-07,
      1.8199109610613416e-23, -6.294969767264654e-07, 7.23580047483766e-24, 3.142046282216134e-06,
      -3.3768864027586576e-24, -2.2517309756288663e-06, 4.102455898623546e-23, 1.5060390334807686e-06,
      -9.545756435528406e-23, 1.6049342340688184e-07, 1.0152291101610076e-23, 1.5863474376654e-08, 7.17391796677353e-25,
      1.4645866956070789e-09, -2.4268873069138105e-26, 1.2694613168525238e-10, 1.0629843468279198e-26,
      1.038529749911826e-11, 7.712466674094374e-28, 8.045024250669599e-13, -4.2176396455367785e-29,
      5.928868645561207e-14, -1.753986816216879e-30, 4.162438511648353e-15, 3.9283599934246153e-31,
      2.7991030955563375e-16, 7.308287766082182e-33, 1.7992721537919643e-17, -1.1821855600990258e-33,
      1.1165517460328672e-18, -5.484382805004676e-35, 6.60994074383464e-20, -3.8464739039253026e-36,
      3.836918953222733e-21, -2.761640662022477e-37, 2.0820583757225848e-22, 1.0831829140215796e-38,
      1.1899143128217192e-23, 5.034581359822796e-40, 5.449495442814926e-25, -1.3507284595910274e-41
    )
  end

  #: () -> ptr
  def zr_tgamma_hard_cases
    Machine.table(
      8, -119.97287233853132, 6.283052177379696e-198, -111.19015000846295, 1.2925504810995213e-180, -62.14400838739558,
      -1.2587486958106846e-85, -10.975247467214203, -1.0762401550495318e-06, -2.357226786145278, -1.223841116230574,
      -0.5208064582611992, -3.549084310546428, -0.2637623116816285, -4.717008821200392, 157.02189298330072,
      8.345023064893461e+275
    )
  end

  # log(gamma(1 + x)) / x near 0: four pairs and eight doubles.
  #: () -> ptr
  def zr_lgamma_zero_coefficients
    Machine.table(
      -0.5772156649015329, 4.942947824046454e-18, 0.8224670334241132, 1.5202997596725895e-17, -0.40068563438653143,
      -1.5791674234993952e-19, 0.27058080842778454, 2.09444231679447e-17
    )
  end

  #: () -> ptr
  def zr_lgamma_zero_rest
    Machine.table(
      -0.20738555102864523, 0.16955717699734227, -0.1440498968945344, 0.12550966973320324, -0.11133401771978549,
      0.1000991331423616, -0.09117976762950081, 0.08359844158349017
    )
  end

  # The 27 high bits of the doubles where the 19 parts begin.
  #: () -> ptr
  def zr_lgamma_borders
    Machine.table(
      0x1FF0000, 0x1FF146C, 0x1FF2B7B, 0x1FF4532, 0x1FF614C, 0x1FF8310, 0x1FF93F7, 0x1FFA880, 0x1FFC05E, 0x1FFDB73,
      0x1FFF8A5, 0x2001147, 0x2002703, 0x20041AC, 0x200622A, 0x20084D9, 0x2009CE7, 0x200BA2C, 0x200DDD7, 0x20104BA
    )
  end

  #: () -> ptr
  def zr_lgamma_centers
    Machine.table(
      0.5398929119110107, 0.6248214244842529, 0.7200825214385986, 0.8251934051513672, 0.9520089626312256,
      1.0899691581726074, 1.2362160682678223, 1.4096546173095703, 1.6086616516113281, 1.8284974098205566,
      2.106274127960205, 2.4398040771484375, 2.817882537841797, 3.2799930572509766, 3.8426990509033203, 4.52740478515625,
      5.360559463500977, 6.375238418579102, 7.61406135559082
    )
  end

  # For each part five pairs, and eight doubles.
  #: () -> ptr
  def zr_lgamma_coefficients
    Machine.table(
      0.49779314307310624, -2.252692609694315e-17, -1.7790821514808637, 8.620376993969491e-17, 2.166770277547164,
      1.4561170058009991e-16, -2.247351760431607, -2.1623720963978092e-16, 2.995740170809078, -1.897843073498453e-16,
      0.3610889679447541, 1.0124944699666282e-18, -1.453316274060218, -3.919088224744755e-17, 1.7013837642368852,
      -4.636434864117629e-17, -1.4792991143440604, 3.5416541508808e-17, 1.6840116798727778, 3.269920794415352e-17,
      0.2369290791467043, 1.1053267687785714e-17, -1.1643723609264032, -9.6271267204735e-17, 1.3549241399215428,
      1.0150436036276174e-16, -0.9905213760317287, 4.527706801986922e-17, 0.9653560345086539, 4.250601356514479e-17,
      0.12846601879484065, -1.0185795168623203e-17, -0.9084431487553527, 1.109809943286857e-17, 1.0962754190435284,
      -5.614949844121929e-18, -0.6775669624797169, 3.551859882705589e-17, 0.5677816878651447, -1.5727219021656853e-17,
      0.6176405983965069, -1.415457646877005e-17, -0.8628916458042565, -5.0263317635133934e-17, 0.44270740730620456,
      1.3007266889501263e-17, -0.31463997311236475, -1.0806633867136487e-17, 0.25357852234481376, 1.1299557777275394e-17,
      -0.04554939974484693, 2.8436020679551653e-18, -0.43822655111540093, -1.2338707950769611e-17, 0.7261004140306115,
      -1.7388924639678673e-17, -0.3179203884837028, -2.4716693385648898e-17, 0.19470753536204743, 1.0988381144123998e-17,
      -0.09502230435049917, -6.454479609743613e-18, -0.2440847969498882, 9.903157731487784e-18, 0.6079493178142871,
      1.161580760288068e-18, -0.2278164825879971, -5.475022906586699e-18, 0.1208644557961213, -4.973948206207298e-18,
      -0.12015791857767591, -3.6403341005790103e-19, -0.05153094697167279, 1.8279160250494295e-18, 0.5079455233582063,
      9.147536924311291e-18, -0.16196297932017978, 6.234804257517564e-18, 0.07392853379644591, 4.2872455568759714e-18,
      -0.11146786092895751, 2.896436280075421e-19, 0.13345661799181777, 9.746011738519173e-18, 0.426189593528316,
      -2.2323972071299668e-17, -0.11567437662850684, -2.4514408944497055e-18, 0.04537223619525485,
      -2.257993167488531e-18, -0.06266510701757572, -6.233728952468509e-18, 0.30578331819413324, 2.1669071225055578e-17,
      0.3611665800253705, 3.156787845375162e-18, -0.08397577692906834, 5.661629354889024e-19, 0.028435527328492072,
      1.5333882540709716e-18, 0.45631734635435517, 1.861085343570739e-17, 0.3088150424931568, -1.6706505136195306e-17,
      -0.06125861292039729, -8.919825240928365e-19, 0.01774118070851763, 1.2734861960687643e-19, -0.0060321107496966245,
      3.7623393939858647e-19, 0.24325283680969054, 1.0672640110200405e-17, 0.6732028391131202, -1.871899176401435e-17,
      0.2524968377851165, 6.059603664001719e-18, -0.04171208408096856, -2.039585158081472e-18, 0.010162119118338546,
      2.789739470193923e-19, 0.531802220654563, 1.6637269229389967e-17, 0.8481778685827528, 3.971267064866604e-17,
      0.21256031096733002, 1.4388483951935878e-18, -0.029710221425710386, -1.035616020982115e-18, 0.006150311587069513,
      -1.805154674337546e-19, 0.966465858752032, 4.8206888354776253e-17, 1.0277251213468392, 4.13165749702217e-17,
      0.17799736279913492, 1.8626224126705088e-18, -0.020914443778007753, -4.904407988831854e-19, 0.003651918702074802,
      2.0533872012043118e-19, 1.5977354641942279, -2.5120371932778838e-17, 1.2104517176981524, -1.639368407536868e-18,
      0.14849689051084433, -1.1869917884734408e-17, -0.01459825683027192, 5.269832406401742e-19, 0.0021382531661783234,
      -7.950944519643799e-20, 2.4918914687856932, 9.795944975505956e-17, 1.3956641725930665, 6.661232056250518e-17,
      0.12352473101289842, -6.698186765160315e-18, -0.010122356601499205, -6.043762084367614e-19, 0.0012383102631996683,
      -9.839024675780454e-20, 3.7351183972653925, 5.079145988356087e-17, 1.5829044278259021, 8.831148319281709e-17,
      0.10251116984685078, -1.897109201157974e-18, -0.006981772833199092, 1.127894153836708e-19, 0.0007108823069228628,
      5.4108736023862304e-20, 5.440178776437958, 4.4335764348164826e-16, 1.7719476969292474, 3.226809154574123e-17,
      0.08489951377137236, -1.573123630400604e-18, -0.004793942704791622, 3.5998103883206833e-20, 0.0004050986367333946,
      -2.3082264571602177e-20, 7.757336768680731, -3.222605492098108e-16, 1.9628937717025579, 2.389793105350135e-17,
      0.07016840181040954, -5.971810671837805e-19, -0.0032770814785318203, 5.8264872515432e-20, 0.00022920643792615048,
      -1.0839165227301463e-20
    )
  end

  #: () -> ptr
  def zr_lgamma_rests
    Machine.table(
      -4.3855828736322815, 6.74304716948889, -10.691556665244043, 17.320089677641928, -28.509340697135304,
      47.5240184507774, -81.23812807030652, 137.6099593614462, -2.1199006347690337, 2.810667838468926,
      -3.847437839999388, 5.383629925426579, -7.656000217663416, 11.027046791282995, -16.27486752173504,
      23.78986889216702, -1.0481007894635863, 1.2024480209472197, -1.426424285382713, 1.730903147451216,
      -2.1353169257407982, 2.668401762767786, -3.413867997599439, 4.320915797535968, -0.5340646162332441,
      0.532764286301865, -0.5505236082086437, 0.5824341008439105, -0.626731669577075, 0.6833200945227192,
      -0.7617985063131887, 0.8377009489858692, -0.2178685632385823, 0.19443442802239705, -0.1779230820598908,
      0.16574405320835578, -0.1564728156812634, 0.14930490504584312, -0.14600786237654703, 0.1413959411492839,
      -0.1360135469762406, 0.10163721199612019, -0.07904637132182123, 0.06310794225009704, -0.05132054542963853,
      0.042306311179100144, -0.03562330311428445, 0.03066501153077977, -0.07365447713890019, 0.048216284156556335,
      -0.032934436375239684, 0.023128653084148004, -0.016559915855514366, 0.012027686340756912, -0.008938257408848188,
      0.006679662166058867, -0.039029737224777296, 0.022232103327598507, -0.013251052541686521, 0.008134858619030913,
      -0.005097541669379363, 0.003242917839922688, -0.0021125896372274394, 0.0013767276801667997, -0.020715212531142974,
      0.010248334855743911, -0.00532065915625662, 0.002850783271958538, -0.0015611873990541228, 0.0008688124175084181,
      -0.0004952786967792873, 0.0002811304790398691, -0.011269295466587817, 0.004858451343346767, -0.00220425367470534,
      0.0010341351361842748, -0.0004965983648342055, 0.00024260815562429826, -0.00012130715722327826,
      5.961942099582415e-05, 0.0022372975692023828, -0.0008752298527159892, 0.00035468436493193327,
      -0.00014732657824665505, 6.230187507561146e-05, -2.670796942029863e-05, 1.1771195592074288e-05,
      -5.17950586029462e-06, -0.0029258951139308617, 0.0009233264688449566, -0.0003084005815634236,
      0.00010698933858065604, -3.811752344754421e-05, 1.3846209328938744e-05, -5.174442274013638e-06,
      1.965125717390162e-06, -0.001510036376980578, 0.00040755049857286606, -0.00011670592443704754,
      3.478011663441861e-05, -1.0661550991683321e-05, 3.3366905409672356e-06, -1.0771858170969695e-06,
      3.5174206814669984e-07, -0.000758537123687775, 0.00017363630865536238, -4.226349696977956e-05,
      1.0725508492678407e-05, -2.8040815984259495e-06, 7.494545798144687e-07, -2.0712294790577417e-07,
      5.778438765301511e-08, -0.0003734360488634534, 7.202586926952018e-05, -1.4798721187565284e-05,
      3.1753527882438197e-06, -7.028928630435549e-07, 1.5926040416008885e-07, -3.7394634811351606e-08,
      8.854558479800468e-09, -0.00018094955695517755, 2.924939520318509e-05, -5.044192634194948e-06,
      9.096794392027198e-07, -1.6944925297342573e-07, 3.2343831278677675e-08, -6.410233985558833e-09,
      1.2804478534095247e-09, -8.657501874694734e-05, 1.1677913942230905e-05, -1.6825302399449428e-06,
      2.53778545086073e-07, -3.9576080862792745e-08, 6.330163873965299e-09, -1.0530494209410835e-09,
      1.7649624795440941e-10, -4.0984203208360545e-05, 4.59679981694744e-06, -5.511946581857602e-07,
      6.924897565158208e-08, -9.00215880719322e-09, 1.2011830480561952e-09, -1.6693192237121976e-10,
      2.336716222736096e-11, -1.920696421322942e-05, 1.7855363241300229e-06, -1.775714068423284e-07,
      1.8514381377920573e-08, -1.9986064746145554e-09, 2.215777273554748e-10, -2.5617508435779352e-11,
      2.9823830812267396e-12
    )
  end

  # log(gamma(1 + x)) / x and log(gamma(1.5 + x)), for |x| <= 0.25.
  #: () -> ptr
  def zr_lgamma_at_one
    Machine.table(
      -0.5772156649015329, 4.9429151524306256e-18, 0.8224670334241132, 1.520336175199303e-17, -0.40068563438653143,
      2.2507470426642094e-18, 0.27058080842778454, 1.1871280105127508e-17, -0.20738555102867398, -4.099767599495712e-18,
      0.1695571769974082, 2.239386985427282e-18, -0.1440498967688461, -9.622975771423665e-18, 0.12550966952474304,
      -2.5222724219598053e-18, -0.11133426586956469, -4.696432977311065e-18, 0.1000994575127818, 2.8101016776923046e-18,
      -0.09095401714582903, -4.5584601001204176e-18, 0.08335384054610898, -3.645490075700542e-18, -0.07693251641135349,
      -6.947367368298923e-19, 0.07143294629536476, 4.571889960152985e-18, -0.06666870588230576, -3.4366186193619732e-18,
      0.06250095514094958, 1.5268985147216393e-18, -0.058823978665988874, 3.028524825969812e-18, 0.05555576764222826,
      3.230849795023974e-19, -0.05263167903796568, 1.6234984715058276e-18, 0.05000004707683866, -2.925404479670744e-18,
      -0.04761908220859991, -3.0870127688049246e-18, 0.04545457586103725, 8.29051239211358e-19, -0.04347795804714225,
      6.848859612533598e-19, 0.04166620534199169, 1.852558660954507e-19, -0.04000592413210242, 1.0699454040195507e-18,
      0.038469752676883455, -6.572684971201799e-19, -0.03695397262772693, -1.0313900403933702e-18, 0.03560755138359309,
      1.4325996414225666e-18, -0.03530441627917072, -3.05388943812827e-18, 0.03431656175381843, -6.580439925243937e-19,
      -0.02687987963167471, -9.873868071775923e-19, 0.02523361290587071, 1.5388848305953908e-18, -0.05061761990065339,
      -3.0209318725927523e-18, 0.05069261759708643, 1.1871113981682285e-18
    )
  end

  #: () -> ptr
  def zr_lgamma_at_three_halves
    Machine.table(
      -0.12078223763524522, -4.179704749294626e-18, 0.03648997397857652, 1.9534229894801886e-19, 0.46740110027233966,
      -9.901065975283489e-18, -0.13813277403905333, -2.748487779662932e-18, 0.05871212641676822, -2.3420398912200818e-18,
      -0.028952081888893543, -1.1102875358773663e-19, 0.0154354841700493, -9.580861739264141e-21, -0.008622603929171286,
      -6.456433651198196e-19, 0.004965728809475818, -2.590571167697595e-19, -0.002920970458667952,
      -7.438489878919766e-20, 0.00174503557579013, -8.184090787275508e-20, -0.001054915693867632, 8.941706151564487e-20,
      0.0006437029830381538, -6.917738061417578e-21, -0.00039577153964651357, -1.3437282670728619e-20,
      0.0002448711904826001, -1.706015998477272e-22, -0.0001523159381423555, 5.00164600858749e-21, 9.517939664099184e-05,
      -1.369483803287959e-21, -5.9713623377073704e-05, -3.3803460560282446e-21, 3.759490873808808e-05,
      -1.4583136103548058e-21, -2.3743185012554186e-05, -1.138206954765272e-21, 1.503699614442912e-05,
      4.735987397032349e-23, -9.547161475467617e-06, 6.778707283792083e-22, 6.075188910706963e-06,
      2.5960902181646654e-22, -3.8739854785405075e-06, 2.236533064846564e-22, 2.4777247790489757e-06,
      -1.5650279539703272e-22, -1.5859692955569145e-06, 7.10274565435088e-23, 9.953388722273115e-07,
      -4.7886246178634035e-23, -6.378638915030802e-07, 4.6761586189123e-23, 5.105500045608663e-07,
      -4.4779096079291115e-23, -3.310863120221838e-07, 2.285602965163975e-23
    )
  end

  # The roots from -2.46 to -10.0000003. Each has the size of the result
  # below which it is used, the interval around it, the root in three parts
  # and with the other sign, a scale, how many coefficients are doubles and
  # how many are pairs, and where they are.
  #: () -> ptr
  def zr_lgamma_roots
    Machine.table(
      0.0908203125, -2.61, -2.0, 2.4570247382208006, 3.7075610815513266e-17, 1.3622663121726005e-33, 8.0, 6, 20, 0,
      0.0679931640625, -3.0, -2.61, 2.7476826467274127, -9.055340329338315e-17, -3.322761057167369e-33, 16.0, 6, 21, 52,
      0.07354736328125, -3.5, -3.0, 3.14358088834998, 2.1818179852331714e-16, 1.1246581285745781e-32, 64.0, 7, 13, 106,
      0.0604248046875, -4.0, -3.5, 3.955294284858598, 1.999428391746348e-17, -6.2357435447617e-34, 256.0, 7, 13, 146,
      0.125, -4.5, -4.0, 4.039361839740537, -2.1143995503980602e-16, 3.5961421111626576e-33, 128.0, 7, 17, 186,
      0.064453125, -5.0, -4.5, 4.991544640560048, -1.5174411760571722e-16, 9.643515906617392e-34, 1024.0, 7, 12, 234,
      0.06640625, -5.5, -5.0, 5.0082181683225935, 4.3926353491015815e-17, 2.68183947324466e-33, 1024.0, 6, 13, 272,
      0.13427734375, -6.0, -5.5, 5.998607480080875, 3.311862478893795e-16, -3.4720224807210337e-33, 4096.0, 6, 18, 310,
      0.13525390625, -6.5, -6.0, 6.001385294453155, -6.415847287933042e-17, 1.116080967205309e-33, 4096.0, 6, 18, 358,
      0.150390625, -7.0, -6.5, 6.999801507890638, -1.0550130037400023e-17, 4.08696427365735e-34, 16384.0, 6, 19, 406,
      0.134918212890625, -7.5, -7.0, 7.000198333407325, -2.504354173632409e-16, -2.413795840298293e-32, 32768.0, 6, 18,
      456, 0.182952880859375, -8.0, -7.5, 7.999975197095821, 5.261737128572354e-17, 2.0441803623138533e-33, 131072.0, 6,
      21, 504, 0.1829833984375, -8.5, -8.0, 8.000024800270682, 4.354586297860107e-16, -2.3599860861934562e-32, 131072.0,
      6, 21, 558, 0.19970703125, -9.0, -8.5, 8.999997244250977, 2.2185620509727132e-16, -7.336677520259467e-33,
      1048576.0, 6, 22, 612, 0.19970703125, -9.5, -9.0, 9.000002755714823, 9.491348611623208e-17, 5.762352109706189e-33,
      1048576.0, 6, 22, 668, 0.182952880859375, -10.0, -9.5, 9.99999972442663, -4.883037618642443e-16,
      -3.548028340923709e-32, 16777216.0, 6, 21, 724, 0.182952880859375, -10.5, -10.0, 10.000000275573013,
      3.4909708332642057e-16, 1.2687206116063323e-32, 16777216.0, 6, 21, 778
    )
  end

  #: () -> ptr
  def zr_lgamma_root_coefficients
    Machine.table(
      1.5156034480216574, -4.0695290379659215e-17, 0.6072901189542496, -4.3074644813891964e-17, 0.022051424110593437,
      -4.837388309683664e-19, 0.017034731609014347, 1.3115425807977466e-18, 0.001416116837548797, -6.953988273178545e-20,
      0.0007575971106535056, -2.120668598357596e-20, 9.170083260457213e-05, -4.671949182528769e-21,
      3.9209917462846055e-05, 1.0677924033220742e-21, 5.999095651239848e-06, -1.1090897487220745e-22,
      2.208623390701512e-06, -1.2716484589977599e-23, 3.9597958855738814e-07, -1.8640179122176505e-23,
      1.3160261537150775e-07, 3.41708283819243e-24, 2.635650771559206e-08, 6.755545851990776e-25, 8.162202817970769e-09,
      2.876807548318887e-25, 1.7680936484318847e-09, -8.819873899696363e-26, 5.214579523393903e-10,
      -1.168425867115639e-26, 1.1947938390510045e-10, -6.858863996402397e-27, 3.4070997143167075e-11,
      9.51293946805372e-28, 8.128624659713758e-12, 2.228685440173242e-28, 2.265047058981486e-12, -9.695350184634743e-29,
      5.563791399595165e-13, -3.8230580387152876e-29, 1.5269196554599643e-13, 7.116828772804166e-30,
      3.856075733774979e-14, 7.620884555112167e-32, 1.0552565632279717e-14, -1.181886992341033e-31,
      2.4507631609930724e-15, 6.242623321291812e-32, 3.790054564298429e-16, 1.8172654048332515e-32, -1.9143501856115988,
      -6.2884735081868e-17, 0.5984493422318542, -3.083329620630319e-17, -0.07849662076891642, 3.3703745180561112e-18,
      0.015289863943728934, -4.1572115134162517e-19, -0.0029718956802894016, 1.403186188053118e-19,
      0.0006169376370553286, -1.5482522132150064e-20, -0.00013071970799449824, 2.1630621218500294e-21,
      2.8350941787132355e-05, 5.14091971308821e-22, -6.2409272465431385e-06, 4.370763980073041e-23,
      1.3914170506664916e-06, -7.523793619893019e-24, -3.1331873600250533e-07, -7.23313057110596e-24,
      7.114337259537828e-08, -2.8845781152861485e-25, -1.6266869076914258e-08, -2.099459113511008e-25,
      3.7415591226771836e-09, -2.4113998560538234e-25, -8.650120180816276e-10, -5.080918251256956e-26,
      2.0087521914502575e-10, -4.969384035430066e-27, -4.683066253589359e-11, -8.92910664644629e-28,
      1.0955686557097896e-11, -5.892179598605392e-28, -2.570938046278725e-12, 1.609830680180377e-28,
      6.04992707960597e-13, -2.670163596630992e-29, -1.4272077444932835e-13, 3.68905012998895e-30, 3.373718380574273e-14,
      -2.089410423436686e-32, -7.992781435590998e-15, 6.492434148865956e-32, 1.9105713183272993e-15,
      -2.1456230412380553e-32, -4.633091381266672e-16, -4.209783814308295e-32, 1.0323682816979496e-16,
      1.796007014910912e-33, -1.4205446216531042e-17, 1.4007882936844792e-33, 7.781884658131351, -1.2366266971852828e-16,
      0.40361466206856184, 2.256507132146391e-17, 0.027409420482708984, 7.975419769600283e-19, 0.0022464399041671806,
      -1.8057767552738617e-19, 0.00019533597144456754, 4.3633184751417104e-21, 1.7716607064340597e-05,
      2.0445884095176993e-22, 1.6525106073405937e-06, -4.460939574310149e-24, 1.5735386166165303e-07,
      3.2026319941217017e-24, 1.5221166349185356e-08, -1.0042189592870042e-24, 1.4907811127549826e-09,
      7.698936425273238e-26, 1.4748388779528426e-10, 2.5001036292875315e-27, 1.471226056467086e-11,
      -8.498821454768307e-28, 1.4778851683615746e-12, -4.63471378042177e-29, 1.4934112040528184e-13,
      -8.78344592987408e-30, 1.5168402827332705e-14, -1.5521111054456111e-30, 1.5475065091369043e-15,
      1.3074833155625987e-32, 1.5847563188836992e-16, -1.2469189350031983e-33, 1.6298406549181093e-17,
      5.372580253301777e-34, 1.7115133724165105e-18, -6.332784744513021e-37, 1.704172988805029e-19,
      -6.432045606612771e-36, -20.725060845803707, 1.4319348367658337e-15, 0.9832604788550368, -3.7619105715711254e-17,
      -0.05692451043213825, 9.241152045463741e-19, 0.0037305403899411, 3.5072435760016824e-20, -0.0002607683422196475,
      -5.544578466134934e-21, 1.8987625232060352e-05, 1.6002400683983846e-21, -1.4220695667698054e-06,
      -6.152651250528969e-23, 1.0872411559584736e-07, -4.705236462345527e-24, -8.444430182049292e-09,
      3.389020772660754e-25, 6.64063862190515e-10, -2.413953408092126e-26, -5.274899017604428e-11, 5.625076199286637e-28,
      4.224959762532295e-12, 3.7607528038906903e-28, -3.407669431488513e-13, -1.5047590696341238e-30,
      2.7648385202505815e-14, 3.6236228570802106e-31, -2.254778028043172e-15, 1.5392860475884964e-32,
      1.8470126579643076e-16, 7.302836062436853e-33, -1.5187187178381524e-17, -1.4054819581013738e-33,
      1.2541831270537938e-18, -5.095201529103335e-35, -1.0568309504135398e-19, 3.7731467336318074e-36,
      8.410102067924965e-21, 3.630106645159742e-37, 26.790480886140593, 7.293033628616712e-16, 2.533244710451931,
      2.3411175432088175e-17, 0.3335993542954794, 7.58186373585564e-18, 0.04966047058174868, -3.8196836012969176e-19,
      0.00788520804635262, 5.303546406617818e-19, 0.0013042071354038697, -1.0223976934791295e-19, 0.00022187809089205406,
      -1.2361449534246988e-20, 3.8533380860729434e-05, -1.1984268713601213e-21, 6.798282915751465e-06,
      1.5024922339243902e-22, 1.2143849745457686e-06, 4.2463676422797216e-23, 2.1911814442565045e-07,
      -1.1469731733279573e-24, 3.986616153420021e-08, -2.6764404380875493e-24, 7.3039359722554464e-09,
      2.8742658743722904e-25, 1.3461297292405428e-09, -4.889098543390422e-26, 2.4936662923238773e-10,
      1.5438536531798623e-27, 4.6400667942026466e-11, 2.9982364172186463e-27, 8.667818322589215e-12,
      -4.3620814583640737e-29, 1.6248110030957372e-12, 3.714214853035293e-29, 3.0552686429248743e-13,
      -1.7436753511390363e-29, 5.759264468843752e-14, 4.009709929718271e-30, 1.0866895585875598e-14,
      -3.878390753409508e-32, 2.0784013178783434e-15, 8.766189976726427e-32, 4.1897212814403033e-16,
      8.054788977405032e-33, 6.924875797675587e-17, 5.735491054752757e-33, -116.53578161624363, -5.7160465473691095e-15,
      6.831285112201234, -1.3524475919286832e-16, -0.5258750895035633, 5.275150321219115e-17, 0.04555246113711879,
      -2.3627913076894657e-19, -0.004208911533841501, -3.263127119848692e-19, 0.00040509466204792017,
      1.3692533918386723e-20, -4.010307734895336e-05, -3.306868250031476e-22, 4.052786464342459e-06,
      4.419461745795722e-23, -4.1607264964158544e-07, 1.9915579818382903e-23, 4.3249356200841034e-08,
      2.3528581219743454e-24, -4.541035854099499e-09, -2.0023747099086514e-25, 4.80766655338772e-10,
      -2.905937848980549e-26, -5.1255468476023424e-11, 2.787883755079559e-27, 5.496974377736452e-12,
      -1.5995316420200649e-28, -5.925523661828163e-13, -3.1663747398819277e-29, 6.415208096183801e-14,
      -8.75460216824021e-31, -6.977680968187545e-15, 2.4023665115881826e-32, 7.742718367088825e-16,
      5.2637429930545066e-33, -8.160064683422863e-17, -2.1739570900993e-33, 123.3621845633534, -1.7685712092821767e-15,
      7.231213312723322, 1.903533401884996e-16, 0.5727349934127912, -3.781936594104917e-17, 0.051043449301883446,
      -3.4600513285941027e-18, 0.004852382283738175, -4.2087311844161885e-19, 0.0004805059542032575,
      -2.477145760816965e-20, 4.894146837471284e-05, -9.016108198665898e-22, 5.0887376273369695e-06,
      3.912541968422674e-22, 5.375050491519447e-07, -4.229429558870215e-23, 5.748440875909129e-08,
      2.2286681298759423e-24, 6.209868375409607e-09, -3.8322639603106504e-25, 6.764237453376503e-10,
      3.3839859740250855e-26, 7.41962157879379e-11, 3.2239022406771886e-28, 8.186953174470213e-12,
      -1.3650348618254179e-28, 9.079928039262221e-13, 1.1373783503716913e-30, 1.011399835295972e-13,
      2.7740321796840815e-30, 1.1318120763963064e-14, -2.13669057382987e-31, 1.292281577619718e-15,
      -7.712826814421688e-32, 1.4026394309569664e-16, 7.437555072977162e-33, -716.2454304275473, -2.9783242920028194e-14,
      62.95204825184634, -3.7266741215182265e-16, -7.357912192215734, -1.301185578480272e-16, 0.9675078557046558,
      5.309909763481054e-18, -0.13570102335383621, 1.7511206991014248e-20, 0.019826247007162925, 4.216454541733531e-19,
      -0.002979424322311712, -5.96101133349189e-20, 0.000457066138103023, -7.168645134063293e-21, -7.123036356387229e-05,
      -6.7539744212739706e-21, 1.1239482262743442e-05, -3.221812993473791e-23, -1.7913987092539256e-06,
      8.685506856657265e-23, 2.8790044217739527e-07, 3.831654601133958e-24, -4.659280549825673e-08,
      -1.704854011624271e-25, 7.585300919040003e-09, 1.689813661567136e-25, -1.2412184680242752e-09,
      -7.92964926099965e-26, 2.0401310762397542e-10, -2.849048324563446e-27, -3.366413980063065e-11,
      -2.684827812168952e-27, 5.574268997291247e-12, -2.134254406293707e-28, -9.25904841263582e-13,
      -7.036474671307364e-29, 1.541251322092213e-13, 2.8725659432027426e-31, -2.567061136654444e-14,
      8.72687756437199e-31, 4.364365205645974e-15, -3.0249388364386536e-31, -7.842884852020418e-16,
      4.669086863352322e-32, 1.0932623670278008e-16, -3.364496070678645e-35, 723.7366299252801, 1.1249184125179747e-14,
      63.6104517341538, 2.681202256944616e-15, 7.4736466968598165, 1.8026093030895136e-16, 0.9878517730797606,
      4.7546247784509435e-17, 0.1392771038595229, 4.635072743819901e-18, 0.020454856551140543, 1.4030701871665997e-18,
      0.00308992263164616, -1.9570343460122386e-19, 0.0004764898074029671, -1.3471228351626052e-21,
      7.464471245439858e-05, 2.643818290246005e-21, 1.1839667760923355e-05, 5.325049758116113e-22,
      1.8969015316306986e-06, -5.707583767191434e-23, 3.064461595639485e-07, -5.1145273124492525e-25,
      4.985285486161596e-08, -2.6376109172686043e-25, 8.158368307748725e-09, -2.916920307355771e-25,
      1.341955278225707e-09, -8.842804161006764e-26, 2.217211921595561e-10, 1.3694814497269498e-27, 3.67769720406255e-11,
      2.7608262308088154e-27, 6.121470476838045e-12, 2.960537291353879e-28, 1.0221012514613567e-12,
      3.631968267463486e-29, 1.7102446929733749e-13, 2.4399098048730308e-30, 2.863298486498948e-14,
      2.8151415743266856e-30, 4.8936909104695725e-15, 2.374620544305254e-32, 8.843727075487546e-16,
      1.4182421346264728e-32, 1.2395023698286618e-16, 5.365418727542277e-33, -5035.967373768125, -3.431412146497793e-13,
      774.5752664823718, -5.0509481400309394e-14, -158.7848729072441, 4.529383312973554e-15, 36.61906092576687,
      2.3967009284084726e-15, -9.008116695471731, -4.2457391918122756e-16, 2.3082857541656505, 1.7032356423138812e-16,
      -0.608386537571166, -3.1782704103747486e-17, 0.16369087195862023, 1.3648172113319614e-18, -0.04474131593124671,
      1.811722684116638e-18, 0.012381922363164773, -1.4358724420111935e-20, -0.00346124391424406, 1.2070908818892666e-19,
      0.000975619468301449, 7.738408708878204e-21, -0.00027692053720603936, -2.5509749049876857e-20,
      7.906919108830608e-05, 1.391195509938253e-21, -2.2692423968453747e-05, -1.6444453704883557e-21,
      6.541675261743044e-06, 3.90551143062539e-22, -1.8932004697454583e-06, 2.744366396246963e-23, 5.498059553915429e-07,
      2.410128717886692e-23, -1.60169496740767e-07, -1.677561657052989e-24, 4.679214266476125e-08,
      -1.4268235597711503e-24, -1.368627655785664e-08, -2.6475280527490524e-25, 4.003237855030896e-09,
      -5.948068212719232e-26, -1.2078287971765482e-09, -1.7597358933435723e-26, 3.855497962061076e-10,
      -1.5571221835996332e-26, -8.981108063245766e-11, 4.0264874069687736e-27, 5044.029941110829, 2.1055091809068126e-13,
      387.9076792587706, -2.7725482949085593e-14, 39.791586624345925, -1.829735696471361e-15, 4.59205109431431,
      7.668544076099298e-17, 0.5652634315721323, 1.3579873966825307e-17, 0.07248094327162517, 2.0749312105075067e-18,
      0.00955941330755672, -2.760784939427283e-19, 0.0012870442659175482, -4.067247824799071e-20, 0.00017603343095748313,
      -2.8782824025862602e-21, 2.4377650991265167e-05, -1.509744812747179e-21, 3.4099920141579966e-06,
      2.1136869855613545e-22, 4.809711124425511e-07, -4.2388406023222004e-23, 6.831421446039518e-08,
      1.2477867339103794e-24, 9.760691533717503e-09, -3.846302187941853e-25, 1.4017532075440514e-09,
      6.872432900634605e-26, 2.0220735861252508e-10, -8.981842754182204e-27, 2.9283430901229166e-11,
      -1.2978328951892703e-27, 4.2555723342883965e-12, -9.318464281922794e-29, 6.203720843965529e-13,
      -2.584611038221688e-29, 9.063019242359053e-14, 1.2817688662933524e-31, 1.324773459531929e-14,
      1.9799651694594505e-31, 1.9768372863842297e-15, 1.3640478648992974e-31, 3.118666036714592e-16,
      -9.366087282510196e-33, 3.8151449342516026e-17, 2.5561419702150694e-33, -40315.71854218779,
      -1.3528231836250762e-12, 6200.904001888152, 2.639488827845725e-13, -1271.6022458880411, 7.557031635553495e-14,
      293.3594535106741, -4.9821398731548805e-15, -72.19009497023367, 9.90069575057737e-16, 18.50477911088001,
      4.47943629704666e-16, -4.878930750427179, 2.0058239243793182e-16, 1.3131678613904014, 6.780715253006352e-18,
      -0.3590502727822438, -1.9751210850498926e-17, 0.09939975379584011, -4.001703513901494e-18, -0.0277958629556318,
      2.96000361980726e-19, 0.00783752860891683, 7.273900171449109e-19, -0.0022253820008886604, -6.035792908967389e-20,
      0.0006356344484780356, -1.2703595350802793e-20, -0.0001824869195934846, -2.6806489235833666e-21,
      5.26248119996751e-05, 1.764222894456204e-21, -1.52352364251781e-05, -6.147124096660503e-22, 4.426016624911302e-06,
      -3.2617542819357124e-22, -1.289784802510836e-06, -1.6101169173933262e-23, 3.7690428149098626e-07,
      2.3287640302213266e-24, -1.1043582909930042e-07, -5.222344914664483e-24, 3.242602086598796e-08,
      -7.166863435724572e-25, -9.499419205568867e-09, 6.493605261214992e-25, 2.7887915548114006e-09,
      4.175189529146613e-26, -8.718138671255657e-10, -4.3260269885347185e-26, 2.823036452517662e-10,
      -1.5189442604325847e-27, -5.85197626650742e-11, -1.5283633977615298e-27, 40324.281108124356,
      -2.389812710483788e-12, 6202.220998111847, 4.451377843373119e-13, 1272.0073765617353, 7.469498358597566e-14,
      293.48407866902295, 2.749933991570724e-15, 72.22843181095332, -5.655976506333277e-15, 18.516572182016017,
      -3.647029626717219e-17, 4.882558501810415, -2.4904122907471046e-16, 1.3142838200714912, 4.6720437078555646e-17,
      0.3593935608545259, 2.164998564502465e-18, 0.09950535510767972, -3.891477028880026e-18, 0.027828347734373423,
      -2.423337891518839e-19, 0.007847521485259955, -7.156572903409503e-19, 0.00222845598142886, -6.347662026567574e-20,
      0.0006365800577345467, 1.8812700877104714e-20, 0.00018277780525577288, -1.282084620370295e-20,
      5.271429343060698e-05, 2.6947367423299788e-21, 1.5262762455254627e-05, 1.1938057817849946e-21,
      4.43448410240734e-06, -5.60541261753958e-23, 1.2923895270217233e-06, 7.938079214446736e-23, 3.777055445398687e-07,
      2.3293151256063093e-23, 1.1068236611677656e-07, -1.1943764773898881e-24, 3.2501862145323727e-08,
      2.0732400586997957e-24, 9.52263619370976e-09, -1.3706752187473133e-25, 2.7958982163615995e-09,
      -7.165919843989772e-26, 8.741363975793739e-10, -3.698617114457722e-26, 2.83090799305424e-10, 4.194983161617278e-27,
      5.868901840510093e-11, 1.3721499461616776e-27, -362875.4964746711, 1.3486075072381975e-11, 62790.04104997679,
      2.190644882047882e-12, -14486.381980459091, -7.367721847453442e-13, 3759.9461125059765, -1.7072519000098247e-13,
      -1040.955184017187, -4.8056864515883555e-14, 300.2003615623997, 1.8820675266197667e-14, -89.04813866485125,
      -2.4250963514779958e-15, 26.96455911435853, -6.144072976007356e-16, -8.294710365800576, 8.748005141145044e-16,
      2.5834743860537, 1.924111783189809e-16, -0.8127779248294899, -1.5230663055025274e-17, 0.257836123701557,
      3.5682345861612255e-18, -0.0823648822343464, -3.0140144234031493e-18, 0.02646779871017542, -2.1380918520665437e-19,
      -0.008548994235039208, 2.9490941911054227e-19, 0.0027736184870452204, -4.804471903588051e-20,
      -0.0009033961242275431, 3.9109164850883897e-20, 0.0002952671880244623, 3.2047919478538047e-21,
      -9.680414937226026e-05, -4.158881667259764e-21, 3.1825300015837004e-05, -2.099603552892237e-21,
      -1.048954483424287e-05, 1.10947939781969e-22, 3.466395429015234e-06, 1.6804344816357396e-22,
      -1.1470787231792584e-06, 1.0068233506201023e-22, 3.7764748783223966e-07, 6.781285530116278e-24,
      -1.2518610379679312e-07, -9.491454606014991e-24, 4.510238464081823e-08, -2.4337598127819863e-24,
      -1.6396127383601278e-08, -7.308356538005303e-25, 3.573207831532966e-09, 9.885703851678309e-26, 362884.5034850277,
      5.41958198120839e-12, 62791.59957502321, -2.1910005014723966e-12, 14486.921338186938, -3.421064946094347e-13,
      3760.1327676766837, -1.5379136739528892e-13, 1041.0197796481634, 1.046409231042842e-13, 300.2227161295166,
      2.0641941900729105e-14, 89.05587489504883, -4.554288423742391e-15, 26.967236386405784, 9.245298751586883e-16,
      8.295636887560146, 7.724364494307896e-16, 2.5837950268237897, 6.17068774616263e-17, 0.8128888887678786,
      4.360170160899399e-17, 0.2578745249180319, 1.4573159837728156e-17, 0.0823781717178325, -3.6691482778964234e-18,
      0.02647239779290105, 1.3385236264750827e-18, 0.00855058583654439, -8.107546403770367e-19, 0.002774169291520058,
      1.614308849673973e-19, 0.0009035867407663032, 4.572540999663984e-20, 0.00029533315457470975,
      -1.7814252278406094e-20, 9.682697836908494e-05, 6.6104061892001705e-21, 3.183320036357145e-05,
      2.7448733516952533e-21, 1.0492278915845768e-05, 5.028874407601408e-22, 3.467341880843386e-06,
      -3.7948753491829933e-23, 1.1474062724535365e-06, -2.248829794781347e-23, 3.7776016503626326e-07,
      1.4541323562629137e-23, 1.2522489622644034e-07, -1.245287144361461e-23, 4.51167845096728e-08,
      -1.3071469582685434e-24, 1.6401627260518797e-08, 6.022812089107567e-25, 3.574498129774545e-09,
      -1.4470430689764528e-25, -3628795.296492739, -1.267174497055282e-10, 392442.1182847145, -1.699185333380073e-11,
      -56588.37302144316, -3.3079179747484954e-12, 9179.759991390652, 4.898066853028483e-13, -1588.4156927215117,
      -2.222156798788695e-14, 286.30292068845006, -4.376216261552064e-15, -53.07889147896094, -4.75197458501171e-16,
      10.0455276369496, 7.931605069720773e-16, -1.931359347468218, 3.4162936954954964e-17, 0.37596589518844375,
      9.25649979029307e-18, -0.07392624054608163, -4.010325951178242e-19, 0.014657264184018701, -8.416460386218347e-19,
      -0.0029263998435773496, 2.0082254359773013e-19, 0.0005877489162449598, -1.986660178376471e-20,
      -0.00011865101796239036, 8.78326654676142e-23, 2.4059444889599056e-05, -1.6487223020189807e-21,
      -4.897783241577327e-06, 7.802069124498651e-23, 1.000503750570806e-06, 7.394630454589685e-23,
      -2.0501151434512164e-07, 8.401435835103402e-24, 4.21257244519922e-08, -2.8968033965576594e-24,
      -8.679238009890647e-09, -7.3866335644776845e-25, 1.7919283761501609e-09, 2.5790419258993806e-27,
      -3.691304330521188e-10, -1.1316473267408382e-26, 7.619973221424454e-11, -6.059905867173142e-27,
      -1.6749889586610875e-11, 3.8392999040979087e-28, 3.8138516541753926e-12, 1.8541359251837476e-28,
      -5.559377744453847e-13, -2.645108176561418e-29, 3628804.7035030955, -3.276412312089428e-11, 392443.1356215355,
      1.6991853081897848e-11, 56588.59306461696, -2.0847224676270087e-12, 9179.807585262548, -7.50634251228206e-13,
      1588.4259869587875, 9.631744629859817e-15, 286.3051472633613, 2.0835890620795286e-14, 53.07937307227404,
      -2.956221102622246e-15, 10.045631802373386, -4.665519780403634e-16, 1.931381877755116, -8.265809366326719e-17,
      0.3759707683393345, 1.8684364483350374e-17, 0.07392729457613956, 5.220038326295607e-18, 0.01465749216369508,
      3.6845193002859337e-19, 0.002926449154061857, 1.2198179136028977e-19, 0.0005877595817741028, 4.301274774796546e-20,
      0.00011865332484525698, -1.3505198806751253e-21, 2.405994385298689e-05, 9.304869515554322e-22,
      4.89789116403735e-06, -3.0730101114116943e-22, 1.0005270934806325e-06, 4.478268038550523e-23,
      2.0501656324546702e-07, 1.7750849838543734e-25, 4.212681649310639e-08, 9.510425915846602e-25,
      8.679474241777708e-09, -4.130491100587912e-25, 1.7919794787199874e-09, -6.923328170846374e-26,
      3.6914144880020117e-10, 6.4499299207415954e-27, 7.620210182422826e-11, 1.8357557014032626e-27,
      1.6750427855773863e-11, -4.125813626085642e-28, 3.813979986617072e-12, 7.998354359253682e-30,
      5.559578661352867e-13, -3.555566279974889e-29
    )
  end

  # Stirling's series for the slow path: from 48 on, from 14.5 to 48, and
  # below 14.5.
  #: () -> ptr
  def zr_stirling_slow_far
    Machine.table(
      0.4189385332046727, 1.672820965058789e-17, 0.08333333333333333, 4.625929268255126e-18, -0.002777777777777778,
      1.0603809735373365e-19, 0.0007936507936507932, 2.685056578894273e-20, -0.0005952380952348093,
      -4.794183978280348e-20, 0.0008417508267765657, 5.175926481109301e-20, -0.0019174882752632505,
      6.263245105325144e-20, 0.0063575847155219745, -1.2163750844633815e-19
    )
  end

  #: () -> ptr
  def zr_stirling_slow_middle
    Machine.table(
      0.4189385332046727, 1.672820965066974e-17, 0.08333333333333333, 4.625929260796161e-18, -0.002777777777777778,
      1.0603069487776985e-19, 0.0007936507936507937, -3.454893292939205e-20, -0.0005952380952380534,
      1.8814933751331697e-20, 0.0008417508417169863, 4.911653741608501e-20, -0.0019175268984354319,
      7.942088679532008e-20, 0.00641024883889698, -2.0330649361327507e-19, -0.02954854786102894, 8.876886560845567e-19,
      0.17924105501963863, -9.280706593725197e-18, -1.3413511488178156, 9.366147931333444e-17, 9.457154291794765,
      6.116914469775277e-16
    )
  end

  #: () -> ptr
  def zr_stirling_slow_near
    Machine.table(
      0.4189385332046727, 1.6728209940438196e-17, 0.08333333333333333, 4.625917010004774e-18, -0.002777777777777778,
      1.1142307215788527e-19, 0.0007936507936507917, -3.490670047641909e-20, -0.0005952380952375601,
      -2.3344497708203455e-20, 0.000841750841642076, -1.6757499862024916e-20, -0.0019175269003183426,
      -5.375554271274795e-20, 0.0064102542380049055, 5.867092683217645e-20, -0.02955043046010787, 5.214403484068196e-19,
      0.17962541477817254, -1.142848881310379e-17, -1.3910812534622385, 1.603595861173478e-17, 13.321074167875222,
      3.7359778274202465e-16, -152.5883380597707, -4.151860399378012e-15, 1999.6350586983845, -5.4683268712995564e-14,
      -28324.846626880604, 1.5664786357776814e-12, 408403.4843907638, 2.5814195460152123e-11, -5684770.399618489,
      -2.6525822835950687e-10, 73279167.85728674, 3.7143219739261023e-09, -847685565.8820181, -4.152006789152812e-08,
      8585291064.381741, -1.520919199447847e-07, -74520273996.62067, -3.7497699499844037e-06, 542850852317.694,
      3.450914370211638e-06, -3241602145407.3057, -0.00020192392222927104, 15405010471045.64, 0.0006165357865898429,
      -55905227385018.88, 0.0008937551527940107, 145263794834068.84, -0.0042458108787747605, -240351091852282.34,
      0.005571580213149154, 190066983824398.66, 0.008247277998023994
    )
  end

  #: () -> ptr
  def zr_lgamma_hard_cases
    Machine.table(0)
  end
end
