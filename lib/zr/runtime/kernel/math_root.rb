# Derived from CORE-MATH 1.4.0 (MIT); see THIRD_PARTY_NOTICES.md.
#
# The cube root and the hypotenuse, rounded right. Ported from CORE-MATH's
# cbrt.c and hypot.c (Alexei Sibidanov and Paul Zimmermann, MIT). See
# math_pairs.rb.

module Zr::Kern
  #: (f64) -> f64
  def zr_cbrt(x)
    return x if x == 0.0 || !(Machine.fabs(x) <= zr_largest)
    # Below the normal numbers.
    return zr_scale(zr_cbrt_normal(x * 1.8014398509481984e+16), -18) if Machine.fabs(x) < 2.2250738585072014e-308

    zr_cbrt_normal(x)
  end

  #: (f64) -> f64
  def zr_cbrt_normal(x)
    # |x| = z * 2**(3 * third + part - 3072) for a z in [1, 2).
    bits = Machine.bits(x)
    e = ((bits >> 52) & 0x7FF) + 3072
    third = e / 3
    part = e % 3
    z = Machine.f64((1023 << 52) | (bits & FRACTION_BITS))
    zz = zr_with_sign(zr_scale(z, part), x)
    z2 = z * z
    inverse = 1.0 / z
    y = (0.5528234184016472 + (z * 0.5871142918266982)) + (z2 * (-0.16296967194987905 + (z * 0.02310496411078147)))
    # A step of Newton's method, but cubic.
    h = ((y * y) * (y * inverse)) - 1.0
    y -= (h * y) * (0.3333333333333333 - (0.2222222222222222 * h))
    # The cube root of 2**part.
    y *= zr_with_sign(part == 0 ? 1.0 : part == 1 ? 1.2599210498948732 : 1.5874010519681996, x)
    inverse *= zr_with_sign(part == 0 ? 1.0 : part == 1 ? 0.5 : 0.25, x)
    y, rest = zr_cbrt_step(y, zz, inverse)
    if zr_cbrt_tie_p(rest, 2.6469779601696886e-23)
      # The result is near the middle of two doubles.
      y, rest = zr_cbrt_step(y, zz, inverse)
      if zr_cbrt_tie_p(rest, 3.1554436208840472e-30)
        y = zr_with_sign(zr_hard_case(Machine.fabs(zz), Machine.fabs(y), zr_cbrt_hard_cases), x)
      end
    end
    zr_scale(y, third - 1365)
  end

  # A step of Newton's method from `y` to the cube root of `zz`: the nearest
  # double, and the rest.
  #: (f64, f64, f64) -> [f64, f64]
  def zr_cbrt_step(y, zz, inverse)
    y2, y2l = zr_exact_product(y, y)
    y3 = y2 * y
    y3l = Machine.fma(y, y2, -y3) + (y * y2l)
    step = (((y3 - zz) + y3l) * inverse) * (y * 0.3333333333333333)
    near = y - step
    [near, (y - near) - step]
  end

  # Whether `rest` is within `gap` of one half or three halves of a unit.
  #: (f64, f64) -> bool
  def zr_cbrt_tie_p(rest, gap)
    size = Machine.fabs(rest)
    Machine.fabs(size - 1.1102230246251565e-16) < gap || Machine.fabs(size - (2.220446049250313e-16 + 1.1102230246251565e-16)) < gap
  end

  #: () -> ptr
  def zr_cbrt_hard_cases
    Machine.table(
      2, 3.2146036897957497, 1.4758508835342132, 6.531417795099968, 1.86925759992312
    )
  end

  # sqrt(x**2 + y**2)
  #: (f64, f64) -> f64
  def zr_hypot(x, y)
    x = Machine.fabs(x)
    y = Machine.fabs(y)
    unless x <= zr_largest && y <= zr_largest
      # An infinity wins over NaN.
      return x == zr_infinity || y == zr_infinity ? zr_infinity : x + y
    end
    large = x < y ? y : x
    small = x < y ? x : y
    return large if small <= large * 8.673617379884035e-19
    return zr_hypot_subnormal(Machine.bits(large), Machine.bits(small)) if large < 2.2250738585072014e-308

    big = Machine.bits(large)
    low = Machine.bits(small)
    if small < 2.2250738585072014e-308
      zeros = Machine.clz(low)
      low = ((low << (zeros - 11)) & FRACTION_BITS) - ((zeros - 12) << 52)
    end
    return Machine.fma(7.450580596923828e-09, small, large) if big - low > (27 << 52)

    # Both by the power of two that brings the larger into [1, 2).
    shift = (1023 << 52) - (big & 0x7FF0000000000000)
    x = Machine.f64(big + shift)
    y = Machine.f64(low + shift)
    x2, x2l = zr_exact_product(x, x)
    y2, y2l = zr_exact_product(y, y)
    sum = x2 + y2
    rest = ((x2 - sum) + y2) + (x2l + y2l)
    root = Machine.sqrt(sum)
    h, l = zr_exact_sum(root, (root * (0.5 / sum)) * (rest - Machine.fma(root, root, -sum)))
    bits = Machine.bits(h)
    # How large the rest is, in units of the last bit of `h`: near nothing
    # or near a half, integers must tell the side.
    unit = Machine.bits(Machine.fabs(l)) + (1022 << 52) - (bits & 0x7FF0000000000000)
    if (unit - 0x3C90000000000000 + 16) >> 5 == 0 || (unit - 0x3C80000000000000 + 16) >> 5 == 0 ||
       unit < 0x39B0000000000000 || unit > 0x3C9FFFFFFFFFFF80
      bits = zr_hypot_exact(x, y)
    end
    bits -= shift
    bits >= 0x7FF0000000000000 ? zr_infinity : Machine.f64(bits)
  end

  # The nearest integer to sqrt(a**2 + b**2) as the bits of a double: both
  # sides are below the normal numbers, where the bits are the number.
  #: (word, word) -> f64
  def zr_hypot_subnormal(a, b)
    x = Machine.to_f64(a)
    y = Machine.to_f64(b)
    root = Machine.to_int(Machine.sqrt((x * x) + (y * y)))
    # The rest is small, so it is right although its terms wrap.
    rest = Machine.sub_wrap(Machine.add_wrap(Machine.mul_wrap(a, a), Machine.mul_wrap(b, b)), Machine.mul_wrap(root, root))
    while rest > root
      rest -= (2 * root) + 1
      root += 1
    end
    while rest <= -root
      rest += (2 * root) - 1
      root -= 1
    end
    Machine.f64(root)
  end

  # The bits of sqrt(x**2 + y**2), for x in [1, 2) and y in (0, x]. It
  # squares integers of 55 bits modulo 2**64, which is enough to compare
  # two squares near each other.
  #: (f64, f64) -> word
  def zr_hypot_exact(x, y)
    one = FRACTION_BITS + 1
    xm = (Machine.bits(x) & FRACTION_BITS) | one
    ym = (Machine.bits(y) & FRACTION_BITS) | one
    root = Machine.bits(Machine.sqrt((x * x) + (y * y)))
    m = (root & FRACTION_BITS) | one
    e = (root >> 52) - 1023
    # Three steps back, to begin below the root.
    i = 0
    while i < 3
      if m == one
        m = (2 * one) - 1
        e -= 1
      else
        m -= 1
      end
      i += 1
    end
    square = Machine.mul_wrap(xm << 2, xm << 2)
    gap = 1023 - (Machine.bits(y) >> 52)
    if gap <= 2
      square = Machine.add_wrap(square, Machine.mul_wrap(ym << (2 - gap), ym << (2 - gap)))
    else
      low, high = Machine.umul_add(Machine.ptr(ym), Machine.ptr(ym), Machine.ptr(0), Machine.ptr(0))
      _high, moved = zr_shift_right(high, low, 2 * (gap - 2))
      square = Machine.add_wrap(square, Machine.word(moved))
      # The last bit tells that the shift lost a bit.
      square |= 1 if Machine.ushl_wrap(low, Machine.ptr(64 - (2 * (gap - 2)))) != 0
    end
    rest = 1
    while rest > 0
      m += m >= 2 * one ? 2 : 1
      rest = Machine.sub_wrap(square, Machine.mul_wrap(m << (2 + e), m << (2 + e)))
    end
    if rest != 0
      # The middle between `m` and the double below.
      middle = (m << (2 + e)) - (1 << (2 + e - (m <= 2 * one ? 1 : 0)))
      rest = Machine.sub_wrap(square, Machine.mul_wrap(middle, middle))
      if rest != 0
        m -= 1 if rest < 0
      else
        m -= m & (m <= 2 * one ? 1 : 2)
      end
    end
    if m >= 2 * one
      m >>= 1
      e += 1
    end
    ((1022 + e) << 52) + m
  end
end
