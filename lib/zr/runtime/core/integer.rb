# frozen_string_literal: true

# Integer over the kernel's arithmetic.
class Integer
  alias inspect to_s
  alias === ==

  # The remainder takes the receiver's sign, as Numeric's rule has it,
  # without a Float or a coercion between two Integers.
  def remainder(other)
    return super unless other.is_a?(Integer)

    r = self % other
    r != 0 && negative? != other.negative? ? r - other : r
  end

  def odd?
    self & 1 == 1
  end

  def even?
    self & 1 == 0
  end

  def zero?
    self == 0
  end

  def -@
    0 - self
  end

  def succ
    self + 1
  end

  def next
    self + 1
  end

  def pred
    self - 1
  end

  def abs
    self < 0 ? -self : self
  end
end

class Integer
  def <=>(other)
    return Primitive.zr_int_float_spaceship(self, other) if other.is_a?(Float)
    return Primitive.zr_num_coerce_m(self, other, :<=>, 2) unless other.is_a?(Integer)

    Primitive.zr_int_cmp_m(self, other)
  end

end


class Integer
  def to_i = self
  alias to_int to_i

  def integer? = true

  def **(other)
    power = Primitive.zr_int_pow(self, other)
    return power unless power.nil?

    if other.is_a?(Float)
      # fix_pow: a zero exponent, and a base of 0 or 1, answer before
      # C's pow, which gives NaN for 0**NaN.
      if Primitive.zr_fixnum_p_m(self)
        return 1.0 if other == 0.0
        return other < 0 ? Float::INFINITY : 0.0 if self == 0
        return 1.0 if self == 1
      end
      return Primitive.zr_int_float(self)**other
    end
    # fix_pow coerces a Rational, so the result stays a Rational.
    return Rational(self, 1)**other if other.is_a?(Rational)
    return Complex(self, 0)**other if other.is_a?(Complex)
    return Primitive.zr_num_coerce_m(self, other, :**, 0) unless other.is_a?(Integer)
    # int_pow: 1 and -1 stay Integers, under a negative exponent too.
    return 1 if self == 1 || other == 0
    return other.odd? ? -1 : 1 if self == -1
    return Rational(1, 1) / (self**-other) if other < 0
    return 0 if self == 0
    raise ArgumentError, +"exponent is too large" if pow_too_large?(other)

    Primitive.zr_int_power(self, other)
  end

  # rb_big_pow refuses a result of more than 2**34 bits: an exponent that
  # is a Bignum, or bits(x) * y past the limit. A Fixnum base first goes
  # through int_pow, which squares it while it fits in a long, so the
  # check reads x and y where int_pow passes them on.
  def pow_too_large?(y)
    Primitive.attr! :hidden
    return true unless Primitive.zr_fixnum_p_m(y)
    return false if y <= 1

    x = abs
    if Primitive.zr_fixnum_p_m(x)
      z = y.odd? ? x : 1
      y &= ~1
      loop do
        while y.even?
          return x.bit_length * y > (1 << 34) unless x < 3_037_000_499

          x *= x
          y >>= 1
        end
        return x.bit_length * y > (1 << 34) unless Primitive.zr_fixnum_p_m(x * z)

        z *= x
        y -= 1
        return false if y == 0
      end
    end
    x.bit_length * y > (1 << 34)
  end

  def pow(exponent, modulus = (omitted = true; nil))
    return self**exponent if omitted
    raise TypeError, +"Integer#pow() 2nd argument not allowed unless a 1st argument is integer" unless exponent.is_a?(Integer)
    raise RangeError, +"Integer#pow() 1st argument cannot be negative when 2nd argument specified" if exponent < 0
    raise TypeError, +"Integer#pow() 2nd argument not allowed unless all arguments are integers" unless modulus.is_a?(Integer)
    raise ZeroDivisionError, +"divided by 0" if modulus.zero?

    Primitive.zr_int_powmod(self, exponent, modulus)
  end

  # `n[i]` is bit i; `n[i, len]` and `n[i..j]` are the bits from i as
  # an Integer, as CRuby's int_aref reads them.
  def [](bit, len = nil)
    unless len.nil?
      bit = to_integer(bit)
      len = to_integer(len)
      return (self >> bit) & ((1 << len) - 1)
    end
    if (range = Primitive.zr_range_operand(bit))
      low = Primitive.zr_range_begin(range)
      high = Primitive.zr_range_end(range)
      excl = Primitive.zr_range_excl(range)
      if low.nil?
        return 0 if high < 0

        high += 1 unless excl
        return 0 if (self & ((1 << high) - 1)) == 0

        raise ArgumentError, +"The beginless range for Integer#[] results in infinity"
      end
      shifted = self >> low
      return shifted if high.nil? || low > high
      if low == high
        return 0 if excl

        return bit_at(low)
      end
      span = high - low
      span += 1 unless excl
      return shifted & ((1 << span) - 1)
    end

    # rb_big_aref reads one bit through NUM2LONG, with its messages for nil
    # and for a Float that is no long.
    unless Primitive.zr_fixnum_p_m(self)
      raise TypeError, no_implicit_conversion(bit, "Integer") if bit.nil?

      bit.send(:index_range_error) if bit.is_a?(Float) && !(bit >= -9.223372036854775808e18 && bit < 9.223372036854775808e18)
    end

    bit_at(to_integer(bit))
  end

  def bit_at(bit)
    Primitive.attr! :hidden
    return 0 if bit < 0
    return Primitive.zr_big_bit(self, bit) unless Primitive.zr_fixnum_p_m(self)
    # Past the last bit every bit reads as the sign.
    return negative? ? 1 : 0 if bit >= 62

    (self >> bit) & 1
  end
  private :bit_at

  # Without an encoding: US-ASCII below 128, else one binary byte.
  # A nil encoding is a name to look up, as any other given value is.
  def chr(encoding = (none = true; nil))
    Primitive.attr! :more_args
    unless none
      char_range!

      encoding = Encoding.find(encoding) unless encoding.is_a?(Encoding)
      index = Encoding.carried(encoding)
      return (+"").force_encoding(encoding).send(:append_unit_point, self) if Encoding.wide?(encoding)
      if encoding.equal?(Encoding::UTF_8) || Encoding.send(:utf8_like?, encoding) || encoding.name == +"CESU-8"
        # Onigmo gives 0xFFFFFFFE and 0xFFFFFFFF one byte each, which is
        # then no character; every other code past U+10FFFF is too big.
        raise RangeError, "invalid codepoint 0x#{format("%X", self)} in #{encoding.name}" if self >= 0xFFFF_FFFE
        raise RangeError, "#{self} out of char range" if self > 0x10FFFF
        raise RangeError, "invalid codepoint 0x#{format("%X", self)} in #{encoding.name}" if self >= 0xD800 && self <= 0xDFFF
        return (+"" << self).force_encoding(encoding) unless encoding.name == +"CESU-8"

        return Encoding.send(:cesu8_bytes, self).pack("C*").force_encoding(encoding)
      end
      # A multibyte encoding's code point is the number its own bytes
      # spell, as rb_enc_codepoint reads one, and the encoding says
      # whether those bytes make a character at all.
      if Encoding.send(:mb?, encoding)
        # A code wider than the encoding's longest character is too big;
        # a narrower one must spell a character.
        raise RangeError, "#{self} out of char range" if self >= 256**Regexp.encoder(encoding).max_len

        bytes = []
        value = self
        while value.positive?
          bytes.unshift(value & 0xFF)
          value >>= 8
        end
        bytes = [0] if bytes.empty?
        text = bytes.pack("C*").force_encoding(encoding)
        unless text.length == 1 && text.valid_encoding?
          raise RangeError, "invalid codepoint 0x#{format('%X', self)} in #{encoding.name}"
        end

        return text
      end
      # A single-byte encoding has no code point past a byte, and US-ASCII
      # none past 127 (onigenc_single_byte_code_to_mbclen).
      if self > 255 || (self > 127 && encoding.equal?(Encoding::US_ASCII))
        raise RangeError, "invalid codepoint 0x#{format('%X', self)} in #{encoding.name}"
      end

      return Primitive.zr_str_set_index_m(Primitive.zr_str_from_byte(self), index)
    end
    # int_chr: a code past 255 is a character of the default internal
    # encoding, when there is one.
    if self > 255 && self <= 0xFFFF_FFFF && (internal = Encoding.default_internal)
      return chr(internal)
    end
    raise RangeError, "#{Primitive.zr_fixnum_p_m(self) ? self : "bignum"} out of char range" if self < 0 || self > 255

    Primitive.zr_str_set_index_m(Primitive.zr_str_from_byte(self), self < 128 ? Encoding::US_ASCII.index : Encoding::BINARY.index)
  end

  def ord = self

  # A zero divisor raises here, as fix_divmod does; a Bignum divides a
  # Float divisor as a Float, so its error comes from Float#divmod.
  def divmod(other)
    raise ZeroDivisionError, +"divided by 0" if zero_divisor?(other)
    return Primitive.zr_int_float(self).divmod(other) if other.is_a?(Float)

    return Primitive.zr_int_divmod(self, other) if other.is_a?(Integer)

    Primitive.zr_num_coerce_m(self, other, :divmod, 0)
  end

  # Whether `other` is a zero that this divides by in its own frame: an
  # Integer zero, or a Float zero when this is a Fixnum.
  def zero_divisor?(other)
    Primitive.attr! :hidden
    return other == 0 if other.is_a?(Integer)

    other.is_a?(Float) && other == 0.0 && Primitive.zr_fixnum_p_m(self)
  end
  private :zero_divisor?

  # A Float divisor of zero divides by zero; a Bignum's Float quotient
  # truncates (rb_big_divide), a Fixnum's floors (fix_divide).
  def div(other)
    if other.is_a?(Float)
      raise ZeroDivisionError, +"divided by 0" if other == 0.0

      q = Primitive.zr_int_float(self) / other
      return between?(-4_611_686_018_427_387_904, 4_611_686_018_427_387_903) ? q.floor : q.truncate
    end
    if other.is_a?(Integer)
      raise ZeroDivisionError, +"divided by 0" if other == 0

      return self / other
    end

    # int_idiv: rb_num_coerce_bin with div itself.
    Primitive.zr_num_coerce_m(self, other, :div, 0)
  end

  def modulo(other)
    raise ZeroDivisionError, +"divided by 0" if zero_divisor?(other)
    # big_modulo: a Bignum takes a Float divisor to Float#%.
    return Primitive.zr_int_float(self).__send__(:%, other) if other.is_a?(Float) && !Primitive.zr_fixnum_p_m(self)

    self % other
  end

  # CRuby's rb_int_fdiv_double: both sides divided by their gcd first;
  # two that fit divide as doubles, and anything wider goes through
  # big_fdiv, so a quotient in range comes out when each side is past a
  # double. A Float divides the double this is, unless that is infinite:
  # then its 53-bit mantissa divides, as big_fdiv_float does.
  def fdiv(other)
    if other.is_a?(Float)
      dx = Primitive.zr_int_float(self)
      return dx / other if dx.finite? || other.nan? || other.zero?
      return (negative? ? -1.0 : 1.0) / other if other.infinite?

      fraction, exp = Primitive.zr_math_frexp(other)
      return Integer.send(:big_fdiv, self, Primitive.zr_math_call(23, fraction, 53).to_i, exp - 53)
    end
    unless other.is_a?(Numeric)
      raise TypeError, "#{other.is_a?(Symbol) ? other.inspect : conversion_name(other)} can't be coerced into Integer" unless other.respond_to?(:coerce)

      first, second = other.coerce(self)
      return first.fdiv(second)
    end
    return Primitive.zr_int_float(self) / other unless other.is_a?(Integer) && !other.zero?

    g = gcd(other)
    x = self / g
    y = other / g
    if Primitive.zr_fixnum_p_m(x)
      return Primitive.zr_int_float(x) / y if Primitive.zr_fixnum_p_m(y) && y.abs < 2**53
    elsif Primitive.zr_fixnum_p_m(y)
      dx = Primitive.zr_int_float(x)
      return dx / y unless dx.infinite?
    end
    Integer.send(:big_fdiv, x, y)
  end

  # CRuby's big_fdiv: `x` shifted to 128 bits, as an arithmetic shift
  # rounds, divided by `y` truncating, and scaled back by both shifts.
  # With no `ey`, `y` is first shifted to 64 bits, as big_fdiv_int does.
  def self.big_fdiv(x, y, ey = nil)
    Primitive.attr! :hidden
    if ey.nil?
      ey = y.abs.bit_length - 64
      y >>= ey
    end
    ex = x.abs.bit_length - 128
    if ex > 64
      ex -= 64
    elsif ex > 0
      ex = 0
    end
    x >>= ex
    q = x.abs / y.abs
    q = -q if x.negative? != y.negative?
    Primitive.zr_math_call(23, Primitive.zr_int_float(q), ex - ey)
  end
  private_class_method :big_fdiv

  # rb_int_parse_cstr (bignum.c) for the C API, over the C string at
  # `address`: `len` bytes, or up to a NUL for a negative `len`; it
  # reads each byte that the C reads. Returns the Integer or
  # nil, the offset of the first byte that it did not take, and what the
  # C stores in `*ndigits`: the bytes before the digits (space, sign,
  # prefix and leading zeros), then the digits. `badcheck` (C's NULL
  # `endp`) refuses anything after the number but space. The steps and
  # their quirks are the C's.
  def self.parse_cstr(address, len, base, flags, badcheck)
    Primitive.attr! :hidden
    byte = ->(at) { Primitive.zr_mem_getbyte(address + at) }
    str = 0
    z = nil
    num_digits = 0
    catch(:bad) do
      advance = lambda do |n|
        throw :bad if len.positive? && len <= n
        str += n
        len -= n
      end
      negative = false
      if len != 0 && flags.anybits?(PARSE_SIGN)
        advance.call(1) while cstr_space?(byte[str])
        if byte[str] == 0x2b
          advance.call(1)
        elsif byte[str] == 0x2d
          advance.call(1)
          negative = true
        end
      end
      if base <= 0
        if byte[str] == 0x30 && len > 1
          prefixed = PREFIX_BASES.find { |_, marks| marks.include?(byte[str + 1]) }
          base = prefixed ? prefixed.first : 8
          advance.call(2) if prefixed
        else
          base = base < -1 ? -base : 10
        end
      elsif !len.between?(0, 1) && flags.anybits?(PARSE_PREFIX) && byte[str] == 0x30 && PREFIX_BASES[base]&.include?(byte[str + 1])
        advance.call(2)
      end
      raise ArgumentError, "invalid radix #{base}" unless base.between?(2, 36)
      throw :bad if len.zero?

      # Leading zeros, with single underscores between them, count. The
      # last byte before the end, a NUL or a space is left to the digits.
      num_digits = str
      if byte[str] == 0x30 && len != 1
        stop = str + len unless len.negative?
        underscores = 0
        loop do
          c = byte[str]
          break unless c == 0x30 || (flags.anybits?(PARSE_UNDERSCORE) && c == 0x5f)

          underscores = c == 0x5f ? underscores + 1 : 0
          following = str + 1
          break if underscores >= 2 || following == stop || byte[following].zero? || cstr_space?(byte[following])

          num_digits += 1 if c == 0x30
          str = following
        end
        len = stop - str if stop
      end
      digit = cstr_digit(byte[str])
      if digit.negative? || digit >= base
        z = 0 if !badcheck && num_digits.positive?
        throw :bad
      end
      ndigits = num_digits

      # ruby_scan_digits: the digits that fit in an unsigned long.
      value = 0
      num_digits = 0
      rest = len
      while rest != 0
        digit = cstr_digit(byte[str + num_digits])
        break if digit.negative? || digit >= base

        value = (value * base) + digit
        num_digits += 1
        break if rest.positive? && (rest -= 1).zero?
      end
      past = str + num_digits
      if value < 2**64 && !(num_digits.positive? && byte[past] == 0x5f && flags.anybits?(PARSE_UNDERSCORE))
        ndigits += num_digits
        if badcheck
          return [nil, past, ndigits] if num_digits.zero?

          at = past
          while len.negative? ? byte[at] != 0 : at < str + len
            return [nil, past, ndigits] unless cstr_space?(byte[at])

            at += 1
          end
        end
        return [negative ? -value : value, past, ndigits]
      end

      # str2big_scan_digits: more digits, or underscores between them.
      count, length = cstr_digits(byte, str, len, base, badcheck)
      throw :bad if count.nil?

      value = Primitive.zr_ffi_read(address + str, length).delete("_").to_i(base)
      return [negative ? -value : value, str + length, ndigits + count]
    end
    [z, str, num_digits]
  end

  # RB_INT_PARSE_SIGN, _UNDERSCORE and _PREFIX.
  PARSE_SIGN = 1
  PARSE_UNDERSCORE = 2
  PARSE_PREFIX = 4
  # The letter after a 0 that names each base: b, o, d and x.
  PREFIX_BASES = { 2 => [0x62, 0x42], 8 => [0x6f, 0x4f], 10 => [0x64, 0x44], 16 => [0x78, 0x58] }.freeze
  private_constant :PARSE_SIGN, :PARSE_UNDERSCORE, :PARSE_PREFIX, :PREFIX_BASES

  # str2big_scan_digits: the count of digits from `str` and the length
  # they take with their underscores, or nil where `badcheck` refuses the
  # text.
  def self.cstr_digits(byte, str, len, base, badcheck)
    Primitive.attr! :hidden
    return [0, 0] if len.zero?
    return if badcheck && byte[str] == 0x5f

    count = 0
    after_underscore = false
    digits_end = at = str
    loop do
      c = byte[at]
      at += 1
      break if c.zero?

      if c == 0x5f
        if after_underscore
          return if badcheck

          break
        end
        after_underscore = true
      else
        digit = cstr_digit(c)
        break if digit.negative? || digit >= base

        after_underscore = false
        count += 1
        digits_end = at
      end
      break if len.positive? && (len -= 1).zero?
    end
    return if badcheck && after_underscore

    if badcheck && len != 0
      at -= 1
      while byte[at] != 0 && cstr_space?(byte[at])
        at += 1
        break if len.positive? && (len -= 1).zero?
      end
      return if len != 0 && byte[at] != 0
    end
    [count, digits_end - str]
  end

  # conv_digit: the value of a digit of base 36, or -1.
  def self.cstr_digit(c)
    Primitive.attr! :hidden
    case c
    when 0x30..0x39 then c - 0x30
    when 0x61..0x7a then c - 0x57
    when 0x41..0x5a then c - 0x37
    else -1
    end
  end

  # ISSPACE: a space, a tab, a newline, a vertical tab, a form feed or a
  # carriage return.
  def self.cstr_space?(c)
    Primitive.attr! :hidden
    c == 0x20 || c.between?(0x09, 0x0d)
  end
  private_class_method :parse_cstr, :cstr_digits, :cstr_digit, :cstr_space?

  def gcdlcm(other) = [gcd(other), lcm(other)]

  def gcd(other)
    raise TypeError, +"not an integer" unless other.is_a?(Integer)

    Primitive.zr_int_gcd(self, other)
  end

  def lcm(other)
    raise TypeError, +"not an integer" unless other.is_a?(Integer)
    return 0 if zero? || other.zero?

    (self * other).abs / gcd(other)
  end

  def bit_length = Primitive.zr_int_bit_length(self)

  # rb_int_bit_count (ruby 4.1): the 1 bits of a number that is not
  # negative.
  def bit_count
    count = Primitive.zr_int_bit_count(self)
    raise ArgumentError, +"bit_count is undefined for negative integers" if count.nil?

    count
  end

  # rb_int_digits: the receiver's sign first, as rb_num_negative_int_p
  # reads it, then the radix.
  def digits(base = 10)
    raise Math::DomainError, +"out of domain" if Integer.send(:negative_int?, self)

    base = to_integer(base)
    raise ArgumentError, +"negative radix" if base < 0
    raise ArgumentError, "invalid radix #{base}" if base < 2

    return [0] if zero?
    return Primitive.zr_int_digits(self, base) if Primitive.zr_fixnum_p_m(base)

    out = []
    n = self
    while n > 0
      out << n % base
      n /= base
    end
    out
  end

  # rb_num_negative_int_p: the sign natively while Integer#< is ruby's
  # own, else `n < 0` sent.
  def self.negative_int?(n)
    Primitive.attr! :hidden
    n.is_a?(Integer) && Primitive.zr_int_lt_basic_p ? n < 0 : n.public_send(:<, 0)
  end
  private_class_method :negative_int?

  def ceil(digits = 0) = Primitive.zr_int_rounded(self, Primitive.zr_int_operand_m(digits), :ceil)

  def truncate(digits = 0) = Primitive.zr_int_rounded(self, Primitive.zr_int_operand_m(digits), :truncate)

  # int_chr: rb_num_to_uint first, as a code point is an unsigned int,
  # before the count of arguments (`more_args`).
  def char_range!
    Primitive.attr! :hidden
    raise RangeError, "#{Primitive.zr_fixnum_p_m(self) ? self : "bignum"} out of char range" if self < 0 || self > 0xFFFF_FFFF
  end
  private :char_range!

  # The calls of chr with more than one argument.
  def more_args(name, *args)
    Primitive.attr! :hidden
    char_range! if name == :chr
    raise ArgumentError, wrong_arity(args.size, 0..1)
  end
  private :more_args

  def allbits?(mask)
    mask = bit_mask(mask)
    self & mask == mask
  end

  def anybits?(mask) = self & bit_mask(mask) != 0

  def nobits?(mask) = self & bit_mask(mask) == 0

  # A mask is any Integer, or what to_int makes of the argument
  # (rb_to_int): a Float's to_int, so NaN is a FloatDomainError and a
  # large Float a Bignum.
  def bit_mask(mask)
    Primitive.attr! :hidden
    mask.is_a?(Integer) ? mask : to_integer(mask)
  end
  private :bit_mask

  alias magnitude abs

  def ceildiv(other)
    Primitive.attr! :ruby
    Primitive.attr! :sends_ops
    -div(0 - other)
  end

  def floor(digits = 0) = Primitive.zr_int_rounded(self, Primitive.zr_int_operand_m(digits), :floor)

  # int_round: with no digits the keywords are not read, so the common
  # call takes no Hash.
  def round(digits = (none = true; nil), **opts)
    return self if none
    return Primitive.zr_int_rounded(self, Primitive.zr_int_operand_m(digits), :up) if Primitive.zr_hash_len_m(opts) == 0

    round_digits(digits, **opts)
  end

  # The digits must fit an int, then the keywords are read, as
  # rb_get_kwargs reads them: an unknown one first, then the mode.
  def round_digits(digits, **opts)
    Primitive.attr! :hidden
    digits = Primitive.zr_int_operand_m(digits)
    unknown = opts.keys - [:half]
    raise ArgumentError, "unknown keyword#{"s" if unknown.size > 1}: #{unknown.map(&:inspect).join(", ")}" unless unknown.empty?

    Primitive.zr_int_rounded(self, digits, Numeric.send(:half_mode, opts.fetch(:half, nil)))
  end

  # An Integer through `to_int` alone, or nil: `String` is not a form
  # this conversion reads.
  def self.try_convert(value)
    return value if Integer === value

    converted = Primitive.zr_check_call(value, :to_int)
    raise TypeError, cant_convert_gives(value, "Integer", :to_int, converted) unless converted.nil? || Integer === converted

    converted
  end

  def self.sqrt(n)
    value = Integer.try_convert(n)
    raise TypeError, no_implicit_conversion(n, "Integer") if value.nil?
    raise Math::DomainError, +'Numerical argument is out of domain - "isqrt"' if value < 0
    return Primitive.zr_fix_isqrt(value) if Primitive.zr_fixnum_p_m(value)

    # The root of the first digits, then Newton's steps, each on twice as
    # many digits as the one before. `root` is the root of the first
    # `known` + 1 pairs of bits, or one more, until the last line. The first
    # 31 pairs fit in a fixnum.
    half = (value.bit_length - 1) / 2
    shift = (half / 31).bit_length
    known = half >> shift
    root = Primitive.zr_fix_isqrt(value >> (2 * (half - known)))
    while shift > 0
      shift -= 1
      wanted = half >> shift
      root = (root << (wanted - known - 1)) + ((value >> ((2 * half) - known - wanted + 1)) / root)
      known = wanted
    end
    root * root > value ? root - 1 : root
  end

  # The bytes a bignum's magnitude takes; a fixnum's word.
  def size = Primitive.zr_fixnum_p_m(self) ? 8 : (abs.bit_length + 7) / 8

  def coerce(other)
    return [other, self] if other.is_a?(Integer)

    [Float(other), Primitive.zr_int_float(self)]
  end

  private

  # int_round_zero_p: whether half of 10**-digits is above any number of as
  # many bytes, so that the rounded number is 0.
  def round_zero?(digits)
    Primitive.attr! :hidden
    -0.415241 * digits - 0.125 > size
  end

  # The Integer nearest to this one that is a multiple of 10**n, in the way
  # that `how` names, where a Bignum takes part (zr_int_places).
  def places(n, how)
    Primitive.attr! :hidden
    return 0 if round_zero?(-n) && !(how == :floor && negative?) && !(how == :ceil && positive?)
    # The least C int has no negative, so ruby raises 10 to a power that no
    # computer reaches.
    raise ArgumentError, +"exponent is too large" if n > 0x7FFF_FFFF

    unit = 10**n
    low = self - self % unit
    case how
    when :floor then low
    when :ceil then low == self ? self : low + unit
    # rb_int_truncate: a multiple of the unit below zero goes up by one unit
    # too.
    when :truncate then negative? ? low + unit : low
    else
      rem = abs % unit
      nearest = abs - rem
      nearest += unit if rem * 2 > unit || (rem * 2 == unit && (how == :up || (how == :even && (nearest / unit).odd?)))
      negative? ? -nearest : nearest
    end
  end
end

class Numeric
  # A number never copies: `clone` and `dup` return the receiver. The
  # default `<=>` knows only that a number equals itself; a subclass
  # that orders its values writes its own.
  def clone(freeze: true)
    raise ArgumentError, "can't unfreeze #{self.class}" if freeze == false

    self
  end

  def dup = self

  def <=>(other) = equal?(other) ? 0 : nil

  # num_eql: a number of the same builtin type, then rb_equal, which sends
  # a redefined `==`. An instance of a subclass of Rational has the type
  # of a Rational.
  def eql?(other) = Numeric.send(:builtin_type, self).equal?(Numeric.send(:builtin_type, other)) && Primitive.zr_rb_equal(self, other)

  # The core number class whose type `value` has, or nil for any other.
  def self.builtin_type(value)
    Primitive.attr! :hidden
    case value
    when Integer then Integer
    when Float then Float
    when Rational then Rational
    when Complex then Complex
    end
  end
  private_class_method :builtin_type

  # CRuby's rule: the modulo, moved back by the divisor when the signs
  # differ, so the remainder takes the receiver's sign.
  # An operand that is no Numeric coerces first, as num_remainder does.
  # num_remainder: an operand that is no Numeric coerces, and the pair
  # it gives goes on in place of the two.
  def remainder(other)
    x = self
    y = other
    unless other.is_a?(Numeric)
      unless other.respond_to?(:coerce, true)
        # coerce_failed: a special constant or a Symbol shows as inspect.
        shown = other.nil? || other == true || other == false || other.is_a?(Symbol) ? other.inspect : other.class
        raise TypeError, "#{shown} can't be coerced into #{self.class}"
      end

      x, y = coerce_pair(other, self)
    end
    z = x % y
    return z if z == 0

    if (compare_with_zero(x, :<) && compare_with_zero(y, :>)) || (compare_with_zero(x, :>) && compare_with_zero(y, :<))
      return x if y.is_a?(Float) && y.infinite?

      return z - y
    end
    z
  end

  # do_coerce: `target.coerce(value)`, which must give a pair. Its name
  # is not `coerced`, which Rational has for a helper of its own.
  def coerce_pair(target, value)
    Primitive.attr! :hidden
    pair = target.coerce(value)
    raise TypeError, +"coerce must return [x, y]" unless pair.is_a?(Array) && pair.size == 2

    pair
  end

  # rb_num_compare_with_zero: `num < 0` or `num > 0`, and the comparison
  # error when `num` has no such operator.
  def compare_with_zero(num, op)
    Primitive.attr! :hidden
    Primitive.zr_cmperr_zero(num, 0) unless num.respond_to?(op, true)

    num.__send__(op, 0)
  end

  private :coerce_pair, :compare_with_zero

  def nonzero? = zero? ? nil : self

  def magnitude = abs

  # The defaults a Numeric subclass inherits, each through the
  # operators and conversions the subclass defines.
  def abs = below_zero? ? -self : self

  # num_uminus: zero minus the receiver, after the receiver coerces zero.
  def -@
    zero, own = coerce_pair(self, 0)
    zero - own
  end

  def +@ = self

  def zero? = self == 0

  # num_positive_p gives what `>` gives; num_negative_p, a boolean. With
  # no such operator, each fails as rb_num_compare_with_zero does.
  def positive?
    Primitive.zr_cmperr_zero(self, 0) unless respond_to?(:>, true)

    self > 0
  end

  def negative? = below_zero? ? true : false

  # rb_num_negative_int_p: `self < 0`, or the comparison failure when
  # there is no `<`.
  def below_zero?
    Primitive.attr! :hidden
    Primitive.zr_cmperr_zero(self, 0) unless respond_to?(:<, true)

    self < 0
  end
  private :below_zero?

  def integer? = false

  def finite? = true

  def infinite? = nil

  def div(other)
    raise ZeroDivisionError, +"divided by 0" if other == 0

    (self / other).floor
  end

  def modulo(other) = self - other * div(other)

  alias % modulo

  def divmod(other) = [div(other), modulo(other)]

  # rb_numeric_quo: a Float divides by name; otherwise to_r must give a
  # Rational.
  def quo(other)
    return send(:fdiv, other) if other.is_a?(Float)

    Primitive.zr_convert_type(self, Rational, :to_r) / other
  end

  def fdiv(other) = Float(self).send(:/, other)

  def to_int = self.to_i

  def numerator = to_r.numerator

  def denominator = to_r.denominator

  def floor(digits = 0) = Float(self).floor(digits)

  def ceil(digits = 0) = Float(self).ceil(digits)

  def round(digits = 0, half: nil) = Float(self).round(digits, half: half)

  def truncate(digits = 0) = Float(self).truncate(digits)

  def coerce(other)
    return [other, self] if other.instance_of?(self.class)

    [Float(other), Float(self)]
  end

  # int_upto_size and int_downto_size over a stop that is no number:
  # the two ends compare when the size is asked for, which most such
  # stops refuse. The span divides by the step with `div`, as
  # ruby_num_interval_step_size does, so a Rational stop counts whole
  # steps.
  def interval_enum(name, stop)
    Primitive.attr! :hidden
    to_enum(name, stop) do
      up = name == :upto
      (up ? self > stop : self < stop) ? 0 : (stop - self).div(up ? 1 : -1) + 1
    end
  end
  private :interval_enum

  # The `half:` keyword as one of :up, :even, :down.
  def self.half_mode(half)
    Primitive.attr! :hidden
    return :up if half.nil?
    return half if half == :up || half == :even || half == :down

    # rb_num_get_rounding_option: a Symbol's name, a String, or what
    # to_str gives, read without regard to case.
    name = half.is_a?(Symbol) ? half.name : String.try_convert(half)
    raise ArgumentError, "invalid rounding mode: #{half_shown(half)}" if name.nil?
    # rb_must_asciicompat: a String in a wide encoding is no name.
    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{name.encoding}" unless name.encoding.ascii_compatible?

    mode = %i[up even down].find { |m| m.name.casecmp?(name.b) }
    return mode if mode

    raise ArgumentError, "invalid rounding mode: #{half_shown(half)}"
  end

  # A wrong `half:` as rb_raise shows it: a name as it is, and anything else
  # with what is not printable escaped.
  def self.half_shown(half)
    Primitive.attr! :hidden
    return Primitive.zr_obj_as_string(half).send(:quote_unprintable) unless half.is_a?(Symbol)

    half.inspect.start_with?(":\"") ? half.name.send(:escape) : half.name
  end

  # CRuby's NUM2INT: an operand as an Integer that fits in a C int, with
  # a RangeError past that range.
  def self.int_operand(n)
    Primitive.attr! :hidden
    n = Primitive.zr_index_operand_m(n)
    # Written out, because Integer#** reaches Rational, which the core does
    # not have yet when its first split runs.
    return n if n >= -0x8000_0000 && n <= 0x7fff_ffff

    raise RangeError, "integer #{n} too #{n.negative? ? "small" : "big"} to convert to 'int'"
  end

  # CRuby's NUM2UINT: an operand that fits in a C unsigned int. As
  # rb_num2uint does, a negative one down to INT_MIN passes too, so a
  # uid of -2 is 4294967294. rb_num2ulong reads a Bignum first, so one
  # whose magnitude is past 64 bits names unsigned long.
  def self.uint_operand(n)
    Primitive.attr! :hidden
    if n.is_a?(Integer)
      raise RangeError, "bignum too big to convert into 'unsigned long'" unless n.abs < 2**64
    else
      n = Primitive.zr_index_operand_m(n)
    end
    raise RangeError, "integer #{n} too big to convert to 'unsigned int'" if n > 2**32 - 1
    raise RangeError, "integer #{n} too small to convert to 'unsigned int'" if n < -2**31

    n
  end
  private_class_method :half_mode, :half_shown, :int_operand, :uint_operand

  # num_step: `step(limit, step)` or `step(to:, by:)`. Without a block,
  # an ArithmeticSequence over numbers, else an Enumerator; with one,
  # each value up to `limit`. A Float anywhere makes every value a
  # Float, spaced as CRuby's float step is. The common call, a block and
  # no keywords, takes no Array and no Hash.
  def step(limit = (given = 0; nil), step = (given ||= 1; nil), **keywords, &block)
    given ||= 2
    if block && Primitive.zr_hash_len_m(keywords) == 0 && !(given == 2 && step.nil?)
      step = 1 if step.nil?
      raise ArgumentError, +"step can't be 0" if Primitive.zr_rb_equal(step, 0)

      stepping(limit, step, &block)
      return self
    end
    step_as_given(given == 0 ? [] : (given == 1 ? [limit] : [limit, step]), { **keywords }, &block)
  end

  # `step` with its arguments as given: `args` and `kwargs` also go into
  # the ArithmeticSequence, which shows them.
  def step_as_given(args, kwargs, &block)
    Primitive.attr! :hidden
    unknown = kwargs.keys - %i[to by]
    raise ArgumentError, "unknown keyword#{'s' if unknown.size > 1}: #{unknown.map(&:inspect).join(', ')}" unless unknown.empty?

    limit, step = args
    if kwargs.key?(:to)
      raise ArgumentError, +"to is given twice" unless args.empty?

      limit = kwargs[:to]
    end
    if kwargs.key?(:by)
      raise ArgumentError, +"step is given twice" if args.size > 1

      step = kwargs[:by]
    elsif block && args.size > 1 && step.nil?
      raise TypeError, +"step must be numeric"
    end
    raise ArgumentError, +"step can't be 0" if !step.nil? && Primitive.zr_rb_equal(step, 0)

    step = 1 if step.nil?
    unless block
      numeric = (limit.nil? || limit.is_a?(Numeric)) && step.is_a?(Numeric)
      return Enumerator::ArithmeticSequence.for(self, :step, args, kwargs, self, limit, step, false) if numeric

      return to_enum(:step, limit, step) { step_size(limit, step) }
    end

    stepping(limit, step, &block)
    self
  end

  private

  # num_step_negative_p: an Integer's sign while Integer#< is ruby's
  # own, else `step > 0` sent.
  def step_descending?(step)
    Primitive.attr! :hidden
    if step.is_a?(Integer) && Primitive.zr_int_lt_basic_p then step < 0
    elsif step.respond_to?(:>) then !step.public_send(:>, 0)
    else raise TypeError, "#{step.class} can't be coerced into Integer"
    end
  end

  # num_step_size over values that are not all numbers, as
  # ruby_num_interval_step_size counts them.
  def step_size(limit, step)
    Primitive.attr! :hidden
    descending = step_descending?(step)
    return Float::INFINITY if limit.nil? || Primitive.zr_rb_equal(step, 0)
    # A Float anywhere counts as ruby_float_step_size, over each end's
    # NUM2DBL.
    if is_a?(Float) || limit.is_a?(Float) || step.is_a?(Float)
      from = step_float(self)
      to = step_float(limit)
      by = step_float(step)
      return Enumerator::ArithmeticSequence.for(from, :step, [to, by], {}, from, to, by, false).size
    end
    return 0 if descending ? self < limit : self > limit

    (limit - self).div(step) + 1
  end

  # NUM2DBL: a special constant that is no number, or a String, has no
  # implicit conversion.
  def step_float(x)
    Primitive.attr! :hidden
    case x
    when Float then x
    when nil, true, false, Symbol, String then raise TypeError, no_implicit_conversion(x, "Float")
    else Float(x)
    end
  end

  # num_step's walk: a missing limit is an infinite one in the step's
  # direction, a Float anywhere walks as ruby_float_step does, and any
  # other value is compared with the limit before each yield.
  def stepping(limit, step)
    Primitive.attr! :hidden
    descending = step_descending?(step)
    limit = descending ? -Float::INFINITY : Float::INFINITY if limit.nil?
    endless = Primitive.zr_rb_equal(step, 0) || (limit.is_a?(Float) && limit.infinite? && (limit.negative? ? descending : !descending))
    whole = is_a?(Integer) && step.is_a?(Integer) && (endless || limit.is_a?(Integer))
    if !whole && (is_a?(Float) || limit.is_a?(Float) || step.is_a?(Float))
      return Enumerator::ArithmeticSequence.for(self, :step, [], {}, self, limit, step, false).each { |v| yield v }
    end

    i = self
    if endless
      while true
        yield i
        i += step
      end
    end
    until descending ? i < limit : i > limit
      yield i
      i += step
    end
  end
end
