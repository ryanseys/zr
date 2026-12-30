# Derived from CORE-MATH 1.4.0 (MIT); see THIRD_PARTY_NOTICES.md.
#
# Numbers of 256 bits with an exponent, for the last resort of math_arc.rb
# and math_pow.rb: about one call in 2**40 needs them. See math_wide.rb.

module Zr::Kern
  # A number in [1, 2) times 2**exponent, or its negative. The number has
  # four parts of 64 bits, the highest first, and the top bit of the first
  # is set. Zero has no bit set.
  class Huge < Layout
    attr_accessor :first #: ptr
    attr_accessor :second #: ptr
    attr_accessor :third #: ptr
    attr_accessor :fourth #: ptr
    attr_accessor :exponent #: word
    attr_accessor :negative #: word
  end

  # Part `i` of a number of any length.
  #: (ptr, word) -> ptr
  def zr_part(parts, i) = Machine.ptr(Machine.load64(parts + (i << 3), 0))
  #: (ptr, word, ptr) -> void
  def zr_part_set(parts, i, value) = Machine.store64(parts + (i << 3), 0, value)

  #: (Huge, Huge) -> void
  def zr_huge_copy(out, a)
    i = 0
    while i < 6
      zr_part_set(Machine.ptr(out), i, zr_part(Machine.ptr(a), i))
      i += 1
    end
  end

  # out = the first four of `count` parts, from the first bit that is set.
  #: (Huge, ptr, word, word, word) -> void
  def zr_huge_normal(out, parts, count, exponent, negative)
    skip = 0
    skip += 1 while skip < count && zr_part(parts, skip) == 0
    zeros = skip < count ? Machine.clz(Machine.word(zr_part(parts, skip))) : 0
    i = 0
    while i < 4
      at = skip + i
      value = at < count ? zr_part(parts, at) : Machine.ptr(0)
      if zeros > 0
        below = at + 1 < count ? zr_part(parts, at + 1) : Machine.ptr(0)
        value = Machine.ushl_wrap(value, Machine.ptr(zeros)) | (below >> Machine.ptr(64 - zeros))
      end
      zr_part_set(Machine.ptr(out), i, value)
      i += 1
    end
    out.exponent = exponent - (skip * 64) - zeros
    out.negative = negative
  end

  # out = a + b, to one unit of the last bit.
  #: (Huge, Huge, Huge) -> void
  def zr_huge_add(out, a, b)
    return zr_huge_copy(out, b) if a.first == 0
    return zr_huge_copy(out, a) if b.first == 0

    if a.exponent < b.exponent
      large = b
      small = a
    else
      large = a
      small = b
    end
    # A part before the first takes the carry, and one after the last keeps
    # the bits that the shift of the smaller one moves out.
    sum = Machine.slot(48)
    zr_part_set(sum, 0, Machine.ptr(0))
    zr_part_set(sum, 5, Machine.ptr(0))
    i = 0
    while i < 4
      zr_part_set(sum, i + 1, zr_part(Machine.ptr(large), i))
      i += 1
    end
    exponent = large.exponent
    negative = large.negative
    gap = exponent - small.exponent
    skip = gap >> 6
    shift = gap & 63
    subtract = large.negative != small.negative
    carry = Machine.ptr(0)
    i = 5
    while i >= 0
      at = i - 1 - skip
      value = at >= 0 && at < 4 ? zr_part(Machine.ptr(small), at) >> Machine.ptr(shift) : Machine.ptr(0)
      value |= Machine.ushl_wrap(zr_part(Machine.ptr(small), at - 1), Machine.ptr(64 - shift)) if shift > 0 && at > 0 && at <= 4
      had = zr_part(sum, i)
      if subtract
        next_value = Machine.ptr(Machine.usub_wrap(Machine.ptr(Machine.usub_wrap(had, value)), carry))
        carry = had < value || (had == value && carry != 0) ? Machine.ptr(1) : Machine.ptr(0)
      else
        next_value = Machine.uadd_wrap(Machine.uadd_wrap(had, value), carry)
        carry = next_value < had || (next_value == had && carry != 0) ? Machine.ptr(1) : Machine.ptr(0)
      end
      zr_part_set(sum, i, next_value)
      i -= 1
    end
    if carry != 0
      # The exponents were the same, and the second was the larger.
      negative ^= 1
      i = 5
      while i >= 0
        value = zr_part(sum, i) ^ Machine.ptr(Machine.word(0xFFFFFFFFFFFFFFFF))
        value = Machine.uadd_wrap(value, carry)
        carry = carry != 0 && value == 0 ? Machine.ptr(1) : Machine.ptr(0)
        zr_part_set(sum, i, value)
        i -= 1
      end
    end
    zr_huge_normal(out, sum, 6, exponent + 64, negative)
  end

  # out = a * b, to one unit of the last bit.
  #: (Huge, Huge, Huge) -> void
  def zr_huge_mul(out, a, b)
    product = Machine.slot(64)
    i = 0
    while i < 8
      zr_part_set(product, i, Machine.ptr(0))
      i += 1
    end
    i = 3
    while i >= 0
      carry = Machine.ptr(0)
      j = 3
      while j >= 0
        low, carry = Machine.umul_add(zr_part(Machine.ptr(a), i), zr_part(Machine.ptr(b), j), zr_part(product, i + j + 1), carry)
        zr_part_set(product, i + j + 1, low)
        j -= 1
      end
      zr_part_set(product, i, carry)
      i -= 1
    end
    zr_huge_normal(out, product, 8, a.exponent + b.exponent + 1, a.negative ^ b.negative)
  end

  # out = b / a for a number `a` that is not 0, to 2**-250 of the result.
  #: (Huge, Huge, Huge) -> void
  def zr_huge_div(out, b, a)
    one = Huge[Machine.table(0x8000000000000000, 0, 0, 0, 0, 0)]
    inverse = Huge[Machine.slot(Huge.size)]
    rest = Huge[Machine.slot(Huge.size)]
    # A double near the inverse of the number in [1, 2), then three steps
    # of Newton's method, each of which doubles the bits.
    zr_huge_from(inverse, 1.0 / Machine.f64((1023 << 52) | (Machine.word(a.first >> 11) & FRACTION_BITS)))
    inverse.exponent = inverse.exponent - a.exponent
    inverse.negative = a.negative
    step = 0
    while step < 3
      zr_huge_mul(rest, a, inverse)
      rest.negative = 1
      zr_huge_add(rest, one, rest)
      zr_huge_mul(rest, inverse, rest)
      zr_huge_add(inverse, inverse, rest)
      step += 1
    end
    zr_huge_mul(out, b, inverse)
  end

  # out = x, for a double that is not 0.
  #: (Huge, f64) -> void
  def zr_huge_from(out, x)
    high, exponent = zr_top_bits(x)
    out.first = high
    out.second = Machine.ptr(0)
    out.third = Machine.ptr(0)
    out.fourth = Machine.ptr(0)
    out.exponent = exponent
    out.negative = x < 0.0 ? 1 : 0
  end

  # out = c[0] + c[1]*x + ... + c[n-1]*x**(n-1), for a table of Huge.
  #: (Huge, Huge, ptr, word) -> void
  def zr_huge_polynomial(out, x, coefficients, n)
    i = n - 1
    zr_huge_copy(out, Huge[coefficients + (i * Huge.size)])
    while i > 0
      i -= 1
      zr_huge_mul(out, out, x)
      zr_huge_add(out, out, Huge[coefficients + (i * Huge.size)])
    end
  end

  # The nearest double to `a`.
  #: (Huge) -> f64
  def zr_huge_round(a)
    zr_round_bits(a.first, (a.second | a.third | a.fourth) != 0, a.exponent, a.negative)
  end
end
