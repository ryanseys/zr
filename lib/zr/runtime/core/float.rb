# frozen_string_literal: true

# Float: the constants, and the methods written over the kernel's
# arithmetic.
class Float
  # NUM2LONG's refusal of a Float past the machine word.
  def index_range_error
    Primitive.attr! :hidden
    raise RangeError, format("float %-.10g out of range of integer", self)
  end
  private :index_range_error

  INFINITY = 1.0 / 0.0
  NAN = 0.0 / 0.0
  EPSILON = 2.220446049250313e-16
  MAX = 1.7976931348623157e+308
  MIN = 2.2250738585072014e-308
  DIG = 15
  MANT_DIG = 53
  RADIX = 2
  MIN_EXP = -1021
  MAX_EXP = 1024
  MIN_10_EXP = -307
  MAX_10_EXP = 308

  def to_f = self
  def zero? = self == 0.0
  def positive? = self > 0.0
  def negative? = self < 0.0

  def floor(digits = 0)
    digits = Primitive.zr_int_operand_m(digits)
    Primitive.zr_flo_rounded(self, digits, :floor) || exactly(digits, :floor)
  end

  def ceil(digits = 0)
    digits = Primitive.zr_int_operand_m(digits)
    Primitive.zr_flo_rounded(self, digits, :ceil) || exactly(digits, :ceil)
  end

  # flo_truncate calls flo_floor or flo_ceil.
  def truncate(digits = 0)
    digits = Primitive.zr_int_operand_m(digits)
    how = self > 0 ? :floor : :ceil
    Primitive.zr_flo_rounded(self, digits, how) || exactly(digits, how)
  end

  # `half:` decides a tie: :up (the default), :even, or :down. A tie is a
  # scaled value whose fraction is exactly one half in the double.
  def round(digits = 0, half: nil)
    digits = Primitive.zr_int_operand_m(digits)
    how = half.nil? ? :up : Numeric.send(:half_mode, half)
    Primitive.zr_flo_rounded(self, digits, how) || exactly(digits, how)
  end

  def fdiv(other) = self / other

  # flo_quo: `/` under a guard, as num_funcall1 sends it, so a `/` that
  # comes back here (`alias / quo`) raises NameError and no
  # SystemStackError.
  def quo(other)
    raise NameError.new("#{self}/#{other}", :/) if Primitive.zr_recursive_enter_paired(self, other, :quo)

    begin
      # A program's `/` runs, as num_funcall1 sends it; the core's own
      # `__send__` would call the core's `/`.
      public_send(:/, other)
    ensure
      Primitive.zr_recursive_leave(self, :quo)
    end
  end

  # The quotient and the modulo, as CRuby's flodivmod pairs them. An
  # unknown operand coerces, as flo_divmod passes it on.
  def divmod(other)
    other = Primitive.zr_int_float(other) if other.is_a?(Integer)
    return Primitive.zr_num_coerce_m(self, other, :divmod, 0) unless other.is_a?(Float)
    raise ZeroDivisionError, +"divided by 0" if other == 0.0

    [Primitive.zr_float_quotient_value(self, other).to_i, self % other]
  end

  alias to_int to_i

  # `Float(other)` beside self, so a String parses and anything with
  # no to_f is refused as Float() refuses it.
  def coerce(other)
    [Float(other), self]
  end
end

module Kernel
  # `Float(value)`: a Float, an Integer converted, or a String parsed
  # strictly.
  def Float(arg, exception: true)
    Primitive.attr! :ruby
    exception = exception_flag(exception) unless exception.equal?(true)
    Primitive.zr_whole_float(arg) || convert_to_float(arg, exception)
  end

  # What zr_whole_float leaves.
  def convert_to_float(value, exception)
    Primitive.attr! :hidden
    case value
    when Integer then Primitive.zr_int_float(value)
    when Rational then implicit_float(value)
    when String
      # rb_str_to_dbl: ASCII text with no NUL in it.
      encoding = Encoding.at(Primitive.zr_str_encoding_index_m(value))
      raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{encoding}" unless encoding.ascii_compatible?
      if String.instance_method(:include?).bind_call(value, "\0")
        return nil unless exception

        raise ArgumentError, +"string for Float contains null byte"
      end

      result = Primitive.zr_str_to_f_strict(value)
      return result if result || !exception

      raise ArgumentError, "invalid value for Float(): #{value.inspect}"
    when nil, true, false
      return nil unless exception

      raise TypeError, cant_convert(value, "Float")
    else
      # rb_convert_to_float: to_f must give a Float; with exception: false,
      # an error in it gives nil.
      unless exception
        converted = Primitive.zr_protect(nil) { value.to_f if value.respond_to?(:to_f) }
        return converted.is_a?(Float) ? converted : nil
      end
      raise TypeError, cant_convert(value, "Float") unless value.respond_to?(:to_f)

      converted = value.to_f
      return converted if converted.is_a?(Float)

      raise TypeError, cant_convert_gives(value, "Float", :to_f, converted)
    end
  end

  private :Float, :convert_to_float
  module_function :Float
end

class String
  # rb_str_to_dbl: the text must be ASCII-compatible.
  def to_f
    ascii_compatible!
    Primitive.zr_str_to_f(self)
  end
end

# The libm functions, over doubles; an Integer argument converts.
module Math
  PI = 3.141592653589793
  E = 2.718281828459045

  # Each function is a private method too, for `include Math`.
  module_function

  # The kernel returns immediately for a Float or an Integer in the
  # domain (zr_math_sqrt_fast). Any other value goes through the full
  # conversion, which converts or refuses it.
  def sqrt(x)
    r = Primitive.zr_math_sqrt_fast(x)
    return r if r

    return complex_sqrt(x) if x.is_a?(Complex)

    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - sqrt" if x < 0.0
    return 0.0 if x == 0.0

    Primitive.zr_math_sqrt(x)
  end

  def cbrt(x) = Primitive.zr_math_call_fast(1, x) || Primitive.zr_math_call(1, check(x), 0.0)
  def sin(x) = Primitive.zr_math_call_fast(2, x) || Primitive.zr_math_call(2, check(x), 0.0)
  def cos(x) = Primitive.zr_math_call_fast(3, x) || Primitive.zr_math_call(3, check(x), 0.0)
  def tan(x) = Primitive.zr_math_call_fast(4, x) || Primitive.zr_math_call(4, check(x), 0.0)
  def atan(x) = Primitive.zr_math_call_fast(5, x) || Primitive.zr_math_call(5, check(x), 0.0)
  def exp(x) = Primitive.zr_math_call_fast(6, x) || Primitive.zr_math_call(6, check(x), 0.0)

  # The C reads `x` first.
  def atan2(y, x)
    x = check(x)
    Primitive.zr_math_call(7, check(y), x)
  end

  def hypot(x, y) = Primitive.zr_math_call(8, check(x), check(y))
  def sinh(x) = Primitive.zr_math_call(9, check(x), 0.0)
  def cosh(x) = Primitive.zr_math_call(10, check(x), 0.0)
  def tanh(x) = Primitive.zr_math_call(11, check(x), 0.0)
  def expm1(x) = Primitive.zr_math_call(24, check(x), 0.0)

  def log1p(x)
    return log(x + 1) if split(x).last > 0

    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - log1p" if x < -1.0

    Primitive.zr_math_call(25, x, 0.0)
  end

  # rb_math_log: the doublings of a wide Bignum join as the C of this
  # machine adds a product, and a base divides the base-2 logarithms,
  # each with its doublings.
  def log(x, base = (plain = true; nil))
    x, bits = split(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - log" if x < 0.0

    if plain
      return -Float::INFINITY if x == 0.0

      return Primitive.zr_math_muladd(Primitive.zr_int_float(bits), 0.6931471805599453, Primitive.zr_math_call(12, x, 0.0))
    end

    base, base_bits = split(base)
    base = check(base)
    raise DomainError, +"Numerical argument is out of domain - log" if base < 0.0
    return base == 0.0 ? Float::NAN : -Float::INFINITY if x == 0.0
    return -0.0 if base == 0.0

    (Primitive.zr_math_call(13, x, 0.0) + Primitive.zr_int_float(bits)) / (Primitive.zr_math_call(13, base, 0.0) + Primitive.zr_int_float(base_bits))
  end

  def log2(x)
    x, bits = split(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - log2" if x < 0.0

    Primitive.zr_math_call(13, x, 0.0) + bits
  end

  def log10(x)
    x, bits = split(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - log10" if x < 0.0

    Primitive.zr_math_call(14, x, 0.0) + bits * 0.3010299956639812
  end

  def asin(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - asin" if x < -1.0 || x > 1.0

    Primitive.zr_math_call(15, x, 0.0)
  end

  def acos(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - acos" if x < -1.0 || x > 1.0

    Primitive.zr_math_call(16, x, 0.0)
  end

  def asinh(x) = Primitive.zr_math_call(17, check(x), 0.0)

  def acosh(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - acosh" if x < 1.0

    Primitive.zr_math_call(18, x, 0.0)
  end

  def atanh(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - atanh" if x < -1.0 || x > 1.0

    Primitive.zr_math_call(19, x, 0.0)
  end

  # Gamma is exact at the small positive integers, and refused at zero's
  # negative side and the negative integers.
  # math_gamma: an infinity and a zero of either sign are poles, and only
  # the negative whole numbers are out of the domain.
  def gamma(x)
    x = check(x)
    if x.infinite?
      raise DomainError, +"Numerical argument is out of domain - gamma" if x < 0

      return Float::INFINITY
    end
    return 1.0 / x < 0 ? -Float::INFINITY : Float::INFINITY if x == 0.0
    raise DomainError, +"Numerical argument is out of domain - gamma" if x < 0 && x == x.floor
    return FACTORIALS[x.to_i - 1] if x >= 1 && x <= FACTORIALS.size && x == x.floor

    Primitive.zr_math_call(20, x, 0.0)
  end

  # (n - 1)! for n from 1 to 23: gamma's exact results.
  FACTORIALS = (0..22).map { |n| (1..n).reduce(1.0) { |m, i| m * i } }.freeze
  private_constant :FACTORIALS

  def lgamma(x)
    x = check(x)
    raise DomainError, +"Numerical argument is out of domain - lgamma" if x.infinite? && x < 0
    return [Float::INFINITY, 1.0 / x < 0 ? -1 : 1] if x == 0
    return [Float::INFINITY, 1] if x.infinite? || (x < 0 && x == x.floor)

    Primitive.zr_math_lgamma(x)
  end

  def erf(x) = Primitive.zr_math_call(21, check(x), 0.0)

  def erfc(x) = Primitive.zr_math_call(22, check(x), 0.0)

  def frexp(x)
    x = check(x)
    return [x, 0] if x.nan? || x.infinite?

    Primitive.zr_math_frexp(x)
  end

  def ldexp(fraction, exponent)
    fraction = check(fraction)
    exponent = Primitive.zr_int_operand_m(exponent)
    Primitive.zr_math_call(23, fraction, exponent)
  end

  # rb_num_to_dbl: a Float as it is, an Integer with no send unless the
  # program has its own Integer#to_f, any other Numeric through to_f, which
  # must give a Float, and nothing else, even if it responds to to_f.
  def check(x)
    Primitive.attr! :hidden
    return x if Primitive.zr_float_p_m(x)
    return Primitive.zr_int_float(x) if Primitive.zr_integer_p_m(x) && Primitive.zr_basic_method_m(x, :to_f)
    raise TypeError, cant_convert(x, "Float") unless x.is_a?(Numeric)
    return implicit_float(x) if x.is_a?(Rational) && Primitive.zr_basic_method_m(x, :to_f)

    Primitive.zr_convert_type(x, Float, :to_f)
  end

  # rb_math_sqrt: the root on the right of the imaginary axis.
  def complex_sqrt(z)
    Primitive.attr! :hidden
    size = check(z.abs)
    real = check(z.real)
    imaginary = sqrt((size - real) / 2.0)
    Complex(sqrt((size + real) / 2.0), z.sign_bit?(z.imaginary) ? -imaginary : imaginary)
  end

  # A bignum too wide for a double logs through its top bits: the
  # rest is a count of doublings.
  def split(x)
    Primitive.attr! :hidden
    return [x, 0] unless x.is_a?(Integer) && x > 0 && x.bit_length >= 1024

    bits = x.bit_length - 53
    [x >> bits, bits]
  end
end

class Float
  # Past DBL_DIG places the power of ten that the scaling needs is not
  # exact, so ruby works from the exact value of the double. The kernel
  # returns nil to request this.
  def exactly(digits, how)
    Primitive.attr! :hidden
    scale = Rational(10)**digits
    scaled = to_r * scale
    whole = case how
            when :floor then scaled.floor
            when :ceil then scaled.ceil
            else scaled.round(half: how)
            end
    value = whole / scale
    value.numerator.fdiv(value.denominator)
  end
end
