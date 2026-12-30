# Derived from CORE-MATH 1.4.0 (MIT); see THIRD_PARTY_NOTICES.md.
#
# Numbers of 128 bits with an exponent, for the slow paths of math_log.rb,
# math_pow.rb and math_circle.rb. Ported from CORE-MATH's dint.h (Tom Hubrecht
# and Paul Zimmermann, MIT), which has the proofs. See math_pairs.rb.

module Zr::Kern
  # (high + low / 2**64) * 2**(exponent - 63), or its negative. The top bit
  # of `high` is set, except for zero.
  class Wide < Layout
    attr_accessor :high #: ptr
    attr_accessor :low #: ptr
    attr_accessor :exponent #: word
    attr_accessor :negative #: word
  end

  #: (Wide, ptr, ptr, word, word) -> void
  def zr_wide_set(out, high, low, exponent, negative)
    out.high = high
    out.low = low
    out.exponent = exponent
    out.negative = negative
  end

  #: (Wide, Wide) -> void
  def zr_wide_copy(out, a)
    zr_wide_set(out, a.high, a.low, a.exponent, a.negative)
  end

  # `high:low << n`, for `0 <= n < 128`.
  #: (ptr, ptr, word) -> [ptr, ptr]
  def zr_shift_left(high, low, n)
    if n >= 64
      high = low
      low = Machine.ptr(0)
      n -= 64
    end
    if n > 0
      high = Machine.ushl_wrap(high, Machine.ptr(n)) | (low >> Machine.ptr(64 - n))
      low = Machine.ushl_wrap(low, Machine.ptr(n))
    end
    [high, low]
  end

  # `high:low >> n`, for `0 <= n < 128`.
  #: (ptr, ptr, word) -> [ptr, ptr]
  def zr_shift_right(high, low, n)
    if n >= 64
      low = high
      high = Machine.ptr(0)
      n -= 64
    end
    if n > 0
      low = Machine.ushl_wrap(high, Machine.ptr(64 - n)) | (low >> Machine.ptr(n))
      high >>= Machine.ptr(n)
    end
    [high, low]
  end

  # The 128-bit `x - y`.
  #: (ptr, ptr, ptr, ptr) -> [ptr, ptr]
  def zr_double_word_sub(xh, xl, yh, yl)
    high = Machine.ptr(Machine.usub_wrap(xh, yh))
    [Machine.ptr(Machine.usub_wrap(high, xl < yl ? Machine.ptr(1) : Machine.ptr(0))), Machine.ptr(Machine.usub_wrap(xl, yl))]
  end

  # How many zeros the 128 bits begin with, for a number that is not 0.
  #: (ptr, ptr) -> word
  def zr_leading_zeros(high, low)
    high != 0 ? Machine.clz(Machine.word(high)) : 64 + Machine.clz(Machine.word(low))
  end

  # out = a + b, to two units of the last bit.
  #: (Wide, Wide, Wide) -> void
  def zr_wide_add(out, a, b)
    return zr_wide_copy(out, b) if a.high == 0
    return zr_wide_copy(out, a) if b.high == 0

    if a.exponent < b.exponent ||
       (a.exponent == b.exponent && (a.high < b.high || (a.high == b.high && a.low < b.low)))
      return zr_wide_add_smaller(out, b, a)
    end
    zr_wide_add_smaller(out, a, b)
  end

  # out = a + b, for |a| >= |b|.
  #: (Wide, Wide, Wide) -> void
  def zr_wide_add_smaller(out, a, b)
    exponent = a.exponent
    negative = a.negative
    ah = a.high
    al = a.low
    gap = exponent - b.exponent
    bh = Machine.ptr(0)
    bl = Machine.ptr(0)
    if gap < 128
      bh, bl = zr_shift_right(b.high, b.low, gap)
    end
    if negative == b.negative
      low = Machine.uadd_wrap(al, bl)
      high = Machine.uadd_wrap(Machine.uadd_wrap(ah, bh), low < al ? Machine.ptr(1) : Machine.ptr(0))
      if high < ah || (high == ah && low < al)
        low = Machine.ushl_wrap(high, Machine.ptr(63)) | (low >> 1)
        high = (Machine.ptr(1) << 63) | (high >> 1)
        exponent += 1
      end
      return zr_wide_set(out, high, low, exponent, negative)
    end
    high, low = zr_double_word_sub(ah, al, bh, bl)
    return zr_wide_set(out, Machine.ptr(0), Machine.ptr(0), 0, 0) if (high | low) == 0

    zeros = zr_leading_zeros(high, low)
    if zeros > 0
      # The bits that the shift of `b` lost can matter now.
      ah, al = zr_shift_left(ah, al, zeros)
      if gap == 1
        bh, bl = zr_shift_left(b.high, b.low, zeros - 1)
      else
        bh, bl = zr_shift_left(bh, bl, zeros)
      end
      high, low = zr_double_word_sub(ah, al, bh, bl)
      exponent -= zeros
      zeros = zr_leading_zeros(high, low)
      high, low = zr_shift_left(high, low, zeros)
    end
    zr_wide_set(out, high, low, exponent - zeros, negative)
  end

  # out = a * b, to six units of the last bit.
  #: (Wide, Wide, Wide) -> void
  def zr_wide_mul(out, a, b)
    zero = Machine.ptr(0)
    _low, first = Machine.umul_add(a.high, b.low, zero, zero)
    _low, second = Machine.umul_add(a.low, b.high, zero, zero)
    low, high = Machine.umul_add(a.high, b.high, first, second)
    exponent = a.exponent + b.exponent + 1
    if (high >> 63) == 0
      high, low = zr_shift_left(high, low, 1)
      exponent -= 1
    end
    zr_wide_set(out, high, low, exponent, a.negative ^ b.negative)
  end

  # out = b / a for a number `a` that is not 0, to six units of the last bit.
  #: (Wide, Wide, Wide) -> void
  def zr_wide_div(out, b, a)
    one = Wide[Machine.table(0x8000000000000000, 0, 0, 0)]
    inverse = Wide[Machine.slot(Wide.size)]
    rest = Wide[Machine.slot(Wide.size)]
    # A double near the inverse of the number in [1, 2), then two steps of
    # Newton's method, each of which doubles the bits.
    zr_wide_from(inverse, 1.0 / Machine.f64((1023 << 52) | (Machine.word(a.high >> 11) & FRACTION_BITS)))
    inverse.exponent = inverse.exponent - a.exponent
    inverse.negative = a.negative
    step = 0
    while step < 2
      zr_wide_mul(rest, a, inverse)
      rest.negative = 1
      zr_wide_add(rest, one, rest)
      zr_wide_mul(rest, inverse, rest)
      zr_wide_add(inverse, inverse, rest)
      step += 1
    end
    zr_wide_mul(out, b, inverse)
  end

  # out = a * n, to one unit of the last bit.
  #: (Wide, Wide, word) -> void
  def zr_wide_mul_word(out, a, n)
    return zr_wide_set(out, Machine.ptr(0), Machine.ptr(0), 0, 0) if n == 0

    negative = a.negative
    if n < 0
      n = -n
      negative ^= 1
    end
    zero = Machine.ptr(0)
    last, carry = Machine.umul_add(a.low, Machine.ptr(n), zero, zero)
    low, high = Machine.umul_add(a.high, Machine.ptr(n), carry, zero)
    zeros = zr_leading_zeros(high, low)
    # Fewer than 64 bits move up from `last`.
    high, low = zr_shift_left(high, low, zeros)
    if zeros == 64
      low = last
    elsif zeros > 0
      low |= last >> Machine.ptr(64 - zeros)
    end
    zr_wide_set(out, high, low, a.exponent + 64 - zeros, negative)
  end

  # out = the polynomial c[n-1] + c[n-2]*x + ... + c[0]*x**(n-1), whose
  # coefficients are a table of Wide.
  #: (Wide, Wide, ptr, word) -> void
  def zr_wide_polynomial(out, x, coefficients, n)
    zr_wide_copy(out, Wide[coefficients])
    i = 1
    while i < n
      zr_wide_mul(out, x, out)
      zr_wide_add(out, Wide[coefficients + (i * Wide.size)], out)
      i += 1
    end
  end

  # out = x, for a double that is not 0.
  #: (Wide, f64) -> void
  def zr_wide_from(out, x)
    high, exponent = zr_top_bits(x)
    zr_wide_set(out, high, Machine.ptr(0), exponent, x < 0.0 ? 1 : 0)
  end

  # The nearest double to `a`.
  #: (Wide) -> f64
  def zr_wide_round(a) = zr_round_bits(a.high, a.low != 0, a.exponent, a.negative)
end
