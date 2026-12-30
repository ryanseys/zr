# Decimal text as a number, for `String#to_f`, `Float()`, `Integer()` and
# Marshal.
#
# These functions read the usual text, a number of at most 60 digits, with
# integer arithmetic alone. All other forms (an underscore, a hexadecimal
# number, a point with no digit beside it, more digits), and the rare number
# whose product comes too near to the middle between two doubles, go to C's
# strtod (`zr_str_to_f_any` in lib/zr/runtime/kernel/float.rb).

module Zr::Kern
  # A number that zr_decimal_scan read: digits * 10**exponent.
  class DecimalText < Layout
    attr_accessor :digits #: ptr
    attr_accessor :exponent #: word
    attr_accessor :negative #: word
    # Whether digits that are not zeros follow the ones in `digits`.
    attr_accessor :more #: word
    # The offset of the first byte after the number.
    attr_accessor :stop #: word
  end

  # The most digits that a 64-bit word holds in any case.
  DECIMAL_DIGITS = 19
  # A number below it takes one more digit in a word: 10**18.
  DECIMAL_ROOM = 1_000_000_000_000_000_000
  # The digits that ruby_strtod reads (DBL_DIG * 4). It drops all others.
  DECIMAL_LONGEST = 60
  # The bits of -0.0.
  F64_SIGN = -9223372036854775808
  # 2**53: each whole number up to it is a double.
  DECIMAL_EXACT = 0x20_0000_0000_0000
  # The powers of ten that are doubles, 10**0 to 10**22.
  DECIMAL_POWERS = 22
  # What zr_decimal_bits returns where strtod must decide. These are the bits
  # of a double, too, but of one that only strtod gives.
  DECIMAL_UNSURE = 1

  # `String#to_f`: the number at the start of the text, or 0.0.
  #: (value) -> value
  def zr_str_to_f(s)
    number = Machine.slot(DecimalText.size)
    if zr_decimal_scan(RString[s].ptr, RString[s].len, number)
      bits = zr_decimal_bits(number)
      if bits != DECIMAL_UNSURE
        return zr_float_new(Machine.f64(bits))
      end
    end
    zr_str_to_f_any(s)
  end

  # `Float(v)` of a Float, a Fixnum, or a String that is only a number with
  # white space on its sides. Returns nil for all else, which the core library
  # converts.
  #: (value) -> value
  def zr_whole_float(v)
    if (Machine.word(v) & 1) != 0
      return zr_float_new(Machine.to_f64(zr_fix2long(v)))
    end
    if zr_float_p(v)
      return v
    end
    zr_cell_p(v, T_STRING) ? zr_str_whole_float(v) : Machine.value(QNIL)
  end

  #: (value) -> value
  def zr_str_whole_float(s)
    n = RString[s].len
    p = RString[s].ptr
    number = Machine.slot(DecimalText.size)
    if !zr_enc_ascii_compat_p(zr_str_encoding_index(s)) || !zr_decimal_scan(p, n, number)
      return Machine.value(QNIL)
    end
    if zr_decimal_space(p, DecimalText[number].stop, n) != n
      return Machine.value(QNIL)
    end
    bits = zr_decimal_bits(number)
    bits == DECIMAL_UNSURE ? Machine.value(QNIL) : zr_float_new(Machine.f64(bits))
  end

  # `Integer(text)` for a text of only a sign and decimal digits, at most 18
  # of them and no leading zero. Returns nil for all else, which the core
  # library reads.
  #: (value) -> value
  def zr_str_whole_fixnum(v)
    if !zr_cell_p(v, T_STRING) || !zr_enc_ascii_compat_p(zr_str_encoding_index(v))
      return Machine.value(QNIL)
    end
    p = RString[v].ptr
    n = RString[v].len
    sign = n > 0 ? Machine.u8(Machine.load8(p, 0)) : 0
    i = sign == 45 || sign == 43 ? 1 : 0
    if n - i < 1 || n - i > DECIMAL_DIGITS - 1 || (n - i > 1 && zr_decimal_digit(p + i) == 0)
      return Machine.value(QNIL)
    end
    x = 0
    while i < n
      d = zr_decimal_digit(p + i)
      if d > 9
        return Machine.value(QNIL)
      end
      x = (x * 10) + Machine.word(d)
      i += 1
    end
    zr_fix(sign == 45 ? 0 - x : x)
  end

  # The offset of the first of the `n` bytes at `p`, from `i` on, that is no
  # white space.
  #: (ptr, word, word) -> word
  def zr_decimal_space(p, i, n)
    while i < n
      c = Machine.u8(Machine.load8(p + i, 0))
      break if c != 32 && (c < 9 || c > 13)
      i += 1
    end
    i
  end

  # The digit at `p`, or more than 9 for another byte.
  #: (ptr) -> ptr
  def zr_decimal_digit(p)
    Machine.ptr(Machine.u8(Machine.load8(p, 0)) - 48)
  end

  # Reads the number at the start of the `n` bytes at `p` into `out`, a
  # DecimalText: a sign, digits, a point and more digits, an exponent. Returns
  # false for a form that is not for these functions, and for no number.
  #: (ptr, word, ptr) -> bool
  def zr_decimal_scan(p, n, out)
    i = zr_decimal_space(p, 0, n)
    sign = i < n ? Machine.u8(Machine.load8(p + i, 0)) : 0
    if sign == 45 || sign == 43
      i += 1
    end
    digits = Machine.ptr(0)
    more = Machine.ptr(0)
    exponent = 0
    first = i
    while i < n
      d = zr_decimal_digit(p + i)
      break if d > 9
      if digits < DECIMAL_ROOM
        digits = (digits * 10) + d
      else
        more = more | d
        exponent += 1
      end
      i += 1
    end
    count = i - first
    return false if count == 0
    if i < n && Machine.u8(Machine.load8(p + i, 0)) == 46
      i += 1
      first = i
      while i < n
        d = zr_decimal_digit(p + i)
        break if d > 9
        if digits < DECIMAL_ROOM
          digits = (digits * 10) + d
          exponent -= 1
        else
          more = more | d
        end
        i += 1
      end
      return false if i == first
      count += i - first
    end
    return false if count > DECIMAL_LONGEST
    if i < n
      c = Machine.u8(Machine.load8(p + i, 0))
      return false if c == 95 || c == 120 || c == 88
      if c == 101 || c == 69
        i = zr_decimal_exponent(p, i + 1, n, out)
        return false if i < 0
        exponent += DecimalText[out].exponent
      end
    end
    DecimalText[out].digits = digits
    DecimalText[out].exponent = exponent
    DecimalText[out].negative = sign == 45 ? 1 : 0
    DecimalText[out].more = Machine.word(more)
    DecimalText[out].stop = i
    true
  end

  # Reads the exponent after the `e` into `out` and returns the offset after
  # it, or -1 for a form that is not for these functions.
  #: (ptr, word, word, ptr) -> word
  def zr_decimal_exponent(p, i, n, out)
    sign = i < n ? Machine.u8(Machine.load8(p + i, 0)) : 0
    if sign == 45 || sign == 43
      i += 1
    end
    first = i
    e = 0
    while i < n
      d = zr_decimal_digit(p + i)
      break if d > 9
      e = (e * 10) + Machine.word(d)
      i += 1
      return 0 - 1 if i - first > 6
    end
    if i == first || (i < n && Machine.u8(Machine.load8(p + i, 0)) == 95)
      return 0 - 1
    end
    DecimalText[out].exponent = sign == 45 ? 0 - e : e
    i
  end

  # The bits of the double nearest to the DecimalText at `number`, or
  # DECIMAL_UNSURE.
  #: (ptr) -> word
  def zr_decimal_bits(number)
    digits = DecimalText[number].digits
    e = DecimalText[number].exponent
    if digits == 0
      bits = 0
    elsif DecimalText[number].more != 0
      # The number is between `digits` and the next one.
      bits = zr_decimal_product(digits, e, 1)
      return DECIMAL_UNSURE if bits != zr_decimal_product(digits + 1, e, 1)
      return bits if bits == DECIMAL_UNSURE
    elsif digits <= DECIMAL_EXACT && e >= 0 - DECIMAL_POWERS && e <= DECIMAL_POWERS
      # Both are exact doubles, so the one operation rounds as it must.
      d = Machine.to_f64(Machine.word(digits))
      bits = Machine.bits(e < 0 ? d / zr_ten_double(0 - e) : d * zr_ten_double(e))
    else
      bits = zr_decimal_product(digits, e, 1)
      return bits if bits == DECIMAL_UNSURE
    end
    DecimalText[number].negative == 0 ? bits : bits | F64_SIGN
  end

  # `digits` * 10**`e` from the 125 bits that Ryu's tables have of each power
  # of five. The product is less than one in its second word away from the
  # exact one, so only a product that near to a tie is uncertain. That one and
  # a number that is no normal double give DECIMAL_UNSURE. So does a product
  # less than `margin` above a tie, in units of that second word.
  #: (ptr, word, ptr) -> word
  def zr_decimal_product(digits, e, margin)
    if e < 0 - 326 || e > 308
      return DECIMAL_UNSURE
    end
    shift = Machine.clz(Machine.word(digits))
    m = Machine.ushl_wrap(digits, shift)
    if e < 0
      power = zr_ryu_pow5_inv() + ((0 - e) * 16)
      scale = e - shift - zr_pow5_bits(0 - e) - 124
    else
      power = zr_ryu_pow5() + (e * 16)
      scale = e - shift + zr_pow5_bits(e) - 125
    end
    _low, carry = Machine.umul_add(m, Machine.ptr(Machine.load64(power, 0)), Machine.ptr(0), Machine.ptr(0))
    middle, high = Machine.umul_add(m, Machine.ptr(Machine.load64(power, 8)), carry, Machine.ptr(0))
    # The top word has 60 or 61 bits: the 53 of the double, and `extra`.
    extra = Machine.word(high >> 60) + 7
    half = Machine.ptr(1) << (extra - 1)
    rest = high & ((half << 1) - 1)
    if (rest == half && middle < margin) || (rest == half - 1 && Machine.word(middle) == 0 - 1)
      return DECIMAL_UNSURE
    end
    biased = extra + 128 + scale + 1075
    if biased < 1 || biased > 2045
      return DECIMAL_UNSURE
    end
    (biased << 52) + Machine.word(high >> extra) - 4503599627370496 + (rest >= half ? 1 : 0)
  end
end
