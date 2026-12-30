# Arithmetic on a pair of doubles: a number written as a high part and a
# low part, whose sum it is. The functions of math_*.rb compute in pairs,
# so that they know each result to about 100 bits and round it right.
#
# These files are ported from CORE-MATH (Alexei Sibidanov, Paul Zimmermann,
# Tom Hubrecht and others, MIT; see THIRD_PARTY_NOTICES.md), whose comments
# have the proofs. Each function first computes a result with a bound on
# its error. When both ends of the bound round to one double, that is the
# result. Else, about once in a thousand calls, a slower path computes more
# bits. It uses only operations that IEEE 754 defines exactly, so every
# machine gives the same bits.

module Zr::Kern
  # Two doubles of a table.
  class FloatPair < Layout
    attr_accessor :low #: f64
    attr_accessor :high #: f64
  end

  # The bits of a double below its exponent.
  FRACTION_BITS = 0xFFFFFFFFFFFFF

  # The largest double.
  #: () -> f64
  def zr_largest = 1.7976931348623157e+308
  #: () -> f64
  def zr_infinity = Machine.f64(0x7FF0000000000000)
  #: () -> f64
  def zr_not_a_number = Machine.f64(0x7FF8000000000000)

  # Number `i` of a table of doubles.
  #: (ptr, word) -> f64
  def zr_table_f64(table, i) = Machine.f64(Machine.load64(table + (i << 3), 0))

  # `2.0**e`, for a normal result.
  #: (word) -> f64
  def zr_power_of_two(e) = Machine.f64((e + 1023) << 52)

  # `x * 2.0**e`, for a normal `x` and a normal result.
  #: (f64, word) -> f64
  def zr_scale(x, e) = Machine.f64(Machine.bits(x) + (e << 52))

  # The nearest double to high / 2**63 * 2**exponent, or to a number a bit
  # above when `more` holds, or to its negative. The top bit of `high` is
  # set.
  #: (ptr, bool, word, word) -> f64
  def zr_round_bits(high, more, exponent, negative)
    return negative != 0 ? -zr_infinity : zr_infinity if exponent > 1023

    if exponent < -1022
      # Below the normal numbers a double has fewer bits.
      shift = -1022 - exponent
      return negative != 0 ? -0.0 : 0.0 if shift > 63

      more = true if Machine.ushl_wrap(high, Machine.ptr(64 - shift)) != 0
      high >>= Machine.ptr(shift)
      exponent = -1022
    end
    bits = Machine.word(high >> 11)
    rest = Machine.word(high & 0x7FF)
    bits += 1 if rest > 0x400 || (rest == 0x400 && (more || (bits & 1) == 1))
    # The top bit of a normal number adds one to its exponent.
    y = Machine.f64(((exponent + 1022) << 52) + bits)
    negative != 0 ? -y : y
  end

  # The bits of a double that is not 0, from the top bit on, and its
  # exponent.
  #: (f64) -> [ptr, word]
  def zr_top_bits(x)
    bits = Machine.bits(x)
    fraction = bits & FRACTION_BITS
    exponent = (bits >> 52) & 0x7FF
    if exponent == 0
      exponent = 1
    else
      fraction |= FRACTION_BITS + 1
    end
    zeros = Machine.clz(fraction)
    [Machine.ushl_wrap(Machine.ptr(fraction), Machine.ptr(zeros)), exponent - 1012 - zeros]
  end

  # `size` with the sign of `x`.
  #: (f64, f64) -> f64
  def zr_with_sign(size, x) = Machine.f64(Machine.bits(size) | (Machine.bits(x) & Machine.word(0x8000000000000000)))

  # The sum `x + y`, for `|x| >= |y|`, and what its rounding lost.
  #: (f64, f64) -> [f64, f64]
  def zr_exact_sum(x, y)
    s = x + y
    [s, y - (s - x)]
  end

  # The sum `x + y`, in any order, and what its rounding lost.
  #: (f64, f64) -> [f64, f64]
  def zr_exact_sum_any(x, y)
    s = x + y
    d = s - x
    [s, (y - d) + (x + (d - s))]
  end

  # The product `x * y`, and what its rounding lost.
  #: (f64, f64) -> [f64, f64]
  def zr_exact_product(x, y)
    p = x * y
    [p, Machine.fma(x, y, -p)]
  end

  # The sum of two pairs, for `|xh| >= |yh|`.
  #: (f64, f64, f64, f64) -> [f64, f64]
  def zr_pair_sum(xh, xl, yh, yl)
    h, lost = zr_exact_sum(xh, yh)
    [h, (xl + yl) + lost]
  end

  # The sum of two pairs, in any order.
  #: (f64, f64, f64, f64) -> [f64, f64]
  def zr_pair_sum_any(xh, xl, yh, yl)
    h, lost = zr_exact_sum_any(xh, yh)
    [h, (xl + yl) + lost]
  end

  # The product of two pairs.
  #: (f64, f64, f64, f64) -> [f64, f64]
  def zr_pair_product(xh, xl, yh, yl)
    h = xh * yh
    [h, ((yh * xl) + (yl * xh)) + Machine.fma(yh, xh, -h)]
  end

  # The product of a pair and a double.
  #: (f64, f64, f64) -> [f64, f64]
  def zr_pair_times(xh, xl, y)
    h = xh * y
    [h, (y * xl) + Machine.fma(y, xh, -h)]
  end

  # The same, with the low part at most half a unit of the high part.
  #: (f64, f64, f64) -> [f64, f64]
  def zr_pair_times_tight(xh, xl, y)
    h = xh * y
    a, b = zr_exact_sum(h, (y * xl) + Machine.fma(y, xh, -h))
    [a, b]
  end

  # The product of two pairs, whose low part is at most half a unit of the
  # high part.
  #: (f64, f64, f64, f64) -> [f64, f64]
  def zr_pair_product_tight(xh, xl, yh, yl)
    h = xh * yh
    a, b = zr_exact_sum(h, ((yh * xl) + (yl * xh)) + Machine.fma(yh, xh, -h))
    [a, b]
  end

  # The product of a pair and a double, with one rounding less.
  #: (f64, f64, f64) -> [f64, f64]
  def zr_pair_times_fused(xh, xl, y)
    h = xh * y
    [h, Machine.fma(xl, y, Machine.fma(xh, y, -h))]
  end

  # The product of two pairs, with two roundings less.
  #: (f64, f64, f64, f64) -> [f64, f64]
  def zr_pair_product_fused(xh, xl, yh, yl)
    h = xh * yh
    [h, Machine.fma(xl, yh, Machine.fma(xh, yl, Machine.fma(xh, yh, -h)))]
  end

  # The polynomial `c[0] + c[1]*x + ... + c[n-1]*x**(n-1) + rest*x**(n-1)`
  # of a pair, whose coefficients are pairs, the high part first.
  #: (f64, f64, word, ptr, f64) -> [f64, f64]
  def zr_pair_polynomial(xh, xl, n, coefficients, rest)
    i = (n - 1) * 2
    h, l = zr_exact_sum(zr_table_f64(coefficients, i), rest)
    l += zr_table_f64(coefficients, i + 1)
    while i > 0
      i -= 2
      h, l = zr_pair_product(xh, xl, h, l)
      h, l = zr_pair_sum(zr_table_f64(coefficients, i), zr_table_f64(coefficients, i + 1), h, l)
    end
    [h, l]
  end

  # The same with tight products.
  #: (f64, f64, word, ptr, f64) -> [f64, f64]
  def zr_pair_polynomial_tight(xh, xl, n, coefficients, rest)
    i = (n - 1) * 2
    h, l = zr_exact_sum(zr_table_f64(coefficients, i), rest)
    l += zr_table_f64(coefficients, i + 1)
    while i > 0
      i -= 2
      h, l = zr_pair_product_tight(xh, xl, h, l)
      h, lost = zr_exact_sum(zr_table_f64(coefficients, i), h)
      l += lost + zr_table_f64(coefficients, i + 1)
    end
    [h, l]
  end

  # The nearest double to the sum of three, each less than one unit of the
  # last. When `m` is a power of two, `h + m` can be a tie or its rounding
  # can be too coarse, so `m` goes one step to the side of `l`.
  #: (f64, f64, f64) -> f64
  def zr_round_three(h, m, l)
    h, m = zr_exact_sum(h, m)
    m, l = zr_exact_sum(m, l)
    bits = Machine.bits(m)
    return h + m if m == 0.0 || (bits & FRACTION_BITS) != 0

    h + Machine.f64((bits ^ Machine.bits(l)) < 0 ? bits - 1 : bits + 1)
  end

  # The result of a slow path: `y`, or the one in `table` when `x` is one
  # of its inputs. A table has the number of its rows first, and in each row
  # an input whose result is so near the middle of two doubles that the slow
  # path cannot tell the side.
  #: (f64, f64, ptr) -> f64
  def zr_hard_case(x, y, table)
    i = Machine.load64(table, 0)
    while i > 0
      return zr_table_f64(table, i * 2) if zr_table_f64(table, (i * 2) - 1) == x

      i -= 1
    end
    y
  end
end
