# frozen_string_literal: true

# Complex: a real and an imaginary part, each an Integer, Float or
# Rational, kept in hidden ivars as in CRuby's hidden fields.
class Complex < Numeric
  Primitive.zr_class_typed(self, 14) # T_COMPLEX
  # f_add and the others: the parts' operators send by name when a program
  # redefines them.
  Primitive.attr! :sends_ops

  class << self
    Primitive.attr! :sends_ops

    undef_method :new, :allocate

    def build(real, imag)
      Primitive.attr! :hidden
      Primitive.zr_complex_made(self, real, imag)
    end
    private :build

    # safe_mul: a finite Float times an exact or Float zero is that zero
    # with the Float's sign, as is an infinite one.
    def safe_mul(a, b, az, bz)
      Primitive.attr! :hidden
      a = a.negative? || (a.zero? && 1.0 / a < 0) ? -1.0 : 1.0 if !az && bz && a.is_a?(Float) && !a.nan?
      b = b.negative? || (b.zero? && 1.0 / b < 0) ? -1.0 : 1.0 if !bz && az && b.is_a?(Float) && !b.nan?
      a * b
    end
    private :safe_mul

    # nucomp_real_check: a real number, or a Complex whose imaginary part
    # is zero, as its real part. Else "not a real".
    def real_part_of(num)
      Primitive.attr! :hidden
      return num.real if num.is_a?(Complex) && num.imaginary.zero?
      raise TypeError, +"not a real" unless num.is_a?(Numeric) && num.real?

      num
    end
    private :real_part_of

    def rectangular(real, imag = 0)
      build(real_part_of(real), real_part_of(imag))
    end

    alias rect rectangular

    # f_complex_polar_real: a half turn, a quarter and three quarters of one
    # stay exact. A quarter turn back does not.
    def polar(radius, theta = 0)
      radius = real_part_of(radius)
      theta = real_part_of(theta)
      return build(radius, 0.0) if radius == 0 || theta == 0

      if theta.is_a?(Float)
        return build(-radius, 0.0) if theta == Math::PI
        return build(0.0, radius) if theta == Math::PI / 2
        return build(0.0, -radius) if theta == Math::PI / 2 + Math::PI
      end
      build(radius * Math.cos(theta), radius * Math.sin(theta))
    end

    # A value of any numeric kind as a Complex, as Kernel#Complex reads
    # it; nil when `exception` is false and it cannot be.
    # k_numeric_p and f_real_p: a Numeric that says it is real.
    def real_numeric?(value)
      Primitive.attr! :hidden
      value.is_a?(Numeric) && value.real?
    end
    private :real_numeric?

    def convert_one(value, exception)
      Primitive.attr! :hidden
      case value
      when Complex then value
      when Integer, Float, Rational then build(value, 0)
      # string_to_c_strict: a Complex, whatever the receiver.
      when String then Complex.send(:parse, value, exception)
      # nucomp_convert: a Numeric that is not real is already complex.
      when Numeric
        return value unless value.real?

        value.to_c
      when nil
        return nil unless exception

        raise TypeError, cant_convert(nil, "Complex")
      else
        if value.respond_to?(:to_c)
          # nucomp_convert: with exception: false, rb_protect takes any
          # error of to_c, and the answer is nil.
          return value.to_c if exception

          begin
            value.to_c
          rescue Exception
            nil
          end
        else
          return nil unless exception

          raise TypeError, cant_convert(value, "Complex")
        end
      end
    end
    private :convert_one

    # nucomp_s_convert: Kernel#Complex for the receiver's class, which
    # always raises.
    def convert(real, *rest)
      raise ArgumentError, wrong_arity(rest.size + 1, 1..2) if rest.size > 1

      convert_parts(real, rest, true)
    end
    private :convert

    # nucomp_convert: one part, or a real and an imaginary part.
    def convert_parts(real, rest, exception)
      Primitive.attr! :hidden
      return convert_one(real, exception) if rest.empty?

      # nucomp_convert with two parts.
      imag = rest.first
      if real.nil? || imag.nil?
        return nil unless exception

        raise TypeError, cant_convert(nil, "Complex")
      end
      real = convert_one(real, exception) if real.is_a?(String)
      imag = convert_one(imag, exception) if imag.is_a?(String)
      return nil if real.nil? || imag.nil?

      # An exact zero imaginary part unwraps here; a Float zero one counts as
      # real below, and nucomp_real_check unwraps it at the end.
      exact_zero = ->(x) { x == 0 && !x.is_a?(Float) }
      realish = ->(x) { x.is_a?(Complex) ? x.imaginary.zero? : x.real? }
      real = real.real if real.is_a?(Complex) && exact_zero.(real.imaginary)
      imag = imag.real if imag.is_a?(Complex) && exact_zero.(imag.imaginary)
      return real if real.is_a?(Complex) && exact_zero.(imag)
      return real + imag * Complex::I if real.is_a?(Numeric) && imag.is_a?(Numeric) && (!realish.(real) || !realish.(imag))

      # With exception: false, an imaginary part that is not a real number
      # gives nil, whatever the real part is; a real part that is not one
      # raises "not a real" anyway.
      return nil if !exception && !(imag.is_a?(Numeric) && imag.real?)

      rectangular(real, imag)
    end
    private :convert_parts

    # A real number's text, as a pattern piece (a String, so the core
    # loads without the regexp engine). read_num takes ".5" but not "5.";
    # the second part of a pair has no sign of its own.
    UNSIGNED = "(?:(?:\\d+(?:_\\d+)*(?:\\.\\d+(?:_\\d+)*)?|\\.\\d+(?:_\\d+)*)(?:[eE][-+]?\\d+)?(?:\\/\\d+(?:_\\d+)*)?)"
    NUMBER = "[-+]?#{UNSIGNED}"
    private_constant :UNSIGNED, :NUMBER

    # The forms in which a Complex is written (the imaginary unit is any
    # of i, I, j and J, as read_comp takes it), compiled on first use (a
    # constant would call the engine at boot).
    def forms
      Primitive.attr! :hidden
      @forms ||= {
        polar: Regexp.new("\\A(#{NUMBER})@(#{NUMBER})\\z"),
        pair: Regexp.new("\\A(#{NUMBER})?(?:([-+])(#{UNSIGNED})?|(#{NUMBER}))?[iIjJ]\\z"),
        imaginary: Regexp.new("\\A(#{NUMBER})[iIjJ]\\z"),
        real: Regexp.new("\\A(#{NUMBER})\\z"),
        leading: Regexp.new("\\A\\s*(?:#{NUMBER}@#{NUMBER}|#{NUMBER}?[-+]#{UNSIGNED}?[iIjJ]|#{NUMBER}[iIjJ]|[-+]?[iIjJ]|#{NUMBER})")
      }
    end
    private :forms

    # "1+2i", "3i", "-i", "2.5", "1/2+3/4i", "1@2" (polar).
    def parse(text, exception)
      Primitive.attr! :hidden
      Primitive.attr! :own_backref
      # string_to_c_strict: the text is ASCII-compatible, with no NUL.
      raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{text.encoding}" unless text.encoding.ascii_compatible?
      if text.include?("\0")
        return nil unless exception

        raise ArgumentError, +"string contains null byte"
      end
      # read_comp reads bytes, whatever the text's encoding says.
      body = text.b.strip
      if (m = forms[:polar].match(body))
        return polar(real_part(m[1]), real_part(m[2]))
      end
      # A sign and an unsigned part, or (with no real part) a signed one.
      if (m = forms[:pair].match(body)) && (m[2] || (m[1].nil? && (m[4] || %w[i I j J].include?(body))))
        real = m[1] ? real_part(m[1]) : 0
        imag = m[3] || m[4] ? real_part(m[3] || m[4]) : 1
        imag = -imag if m[2] == +"-"
        return build(real, imag)
      end
      if (m = forms[:imaginary].match(body))
        return build(0, real_part(m[1]))
      end
      if (m = forms[:real].match(body))
        return build(real_part(m[1]), 0)
      end
      zero_denominator(body)
      return nil unless exception

      raise ArgumentError, "invalid value for convert(): #{text.inspect}"
    end
    private :parse

    # read_rat reads a denominator as an integer and divides as soon as it
    # has one, so "1/0.0" and "1/0x2" divide by zero before the rest of
    # the text fails to parse.
    def zero_denominator(body)
      Primitive.attr! :hidden
      slash = body.index("/")
      return unless slash && slash > 0 && body.byteslice(0, slash).each_byte.all? { |b| (b >= 48 && b <= 57) || [43, 45, 46, 69, 95, 101].include?(b) }

      j = slash + 1
      j += 1 while body.getbyte(j) == 48 || (body.getbyte(j) == 95 && body.getbyte(j - 1) == 48)
      b = body.getbyte(j)
      raise ZeroDivisionError, +"divided by 0" if j > slash + 1 && !(b && b >= 48 && b <= 57)
    end
    private :zero_denominator

    def leading(text)
      Primitive.attr! :hidden
      Primitive.attr! :own_backref
      m = forms[:leading].match(text.b)
      m && m[0]
    end
    private :leading

    def real_part(digits)
      Primitive.attr! :hidden
      return Rational.send(:parse, digits, true) if digits.include?("/")
      return Primitive.zr_str_to_f(digits.delete("_")) if digits.include?(".") || digits =~ /[eE]/

      digits.delete("_").to_i
    end
    private :real_part
  end

  I = build(0, 1)

  # Complex is not ordered, and has no integer parts.
  %i[< <= > >= between? clamp % div divmod floor ceil modulo remainder round step truncate i positive? negative?].each do |name|
    undef_method(name) if method_defined?(name)
  end

  def real = Primitive.zr_hidden_get(self, :__real__)

  def imaginary = Primitive.zr_hidden_get(self, :__imag__)

  alias imag imaginary

  def real? = false

  def rectangular = [real, imaginary]

  alias rect rectangular

  # Exact along an axis, as CRuby keeps it: a Float on the other axis
  # changes only the type of the result to Float.
  def abs
    if real == 0
      a = imaginary.abs
      return real.is_a?(Float) && !imaginary.is_a?(Float) ? a.to_f : a
    end
    if imaginary == 0
      a = real.abs
      return imaginary.is_a?(Float) && !real.is_a?(Float) ? a.to_f : a
    end
    Math.hypot(real, imaginary)
  end

  alias magnitude abs

  def abs2 = real * real + imaginary * imaginary

  def arg = Math.atan2(imaginary, real)

  alias angle arg
  alias phase arg

  def polar = [abs, arg]

  def conjugate = with_parts(real, -imaginary)

  alias conj conjugate

  def -@ = with_parts(-real, -imaginary)

  def +(other)
    case other
    when Complex then with_parts(add(real, other.real), add(imaginary, other.imaginary))
    when Integer, Float, Rational then with_parts(add(real, other), imaginary)
    # rb_complex_plus: any real Numeric adds to the real part.
    else Complex.send(:real_numeric?, other) ? with_parts(add(real, other), imaginary) : Primitive.zr_num_coerce_m(self, other, :+, 0)
    end
  end

  def -(other)
    case other
    when Complex then with_parts(real - other.real, imaginary - other.imaginary)
    when Integer, Float, Rational then with_parts(real - other, imaginary)
    else Complex.send(:real_numeric?, other) ? with_parts(real - other, imaginary) : Primitive.zr_num_coerce_m(self, other, :-, 0)
    end
  end

  # comp_mul: with a zero part, each product goes through safe_mul, so an
  # infinite part times a zero part is a signed zero, not NaN.
  def *(other)
    case other
    when Complex
      ar, ai, br, bi = real, imaginary, other.real, other.imaginary
      arz, aiz, brz, biz = ar.zero?, ai.zero?, br.zero?, bi.zero?
      return with_parts(ar * br - ai * bi, ar * bi + ai * br) unless arz || aiz || brz || biz

      with_parts(Complex.send(:safe_mul, ar, br, arz, brz) - Complex.send(:safe_mul, ai, bi, aiz, biz),
                 add(Complex.send(:safe_mul, ar, bi, arz, biz), Complex.send(:safe_mul, ai, br, aiz, brz)))
    when Integer, Float, Rational then with_parts(real * other, imaginary * other)
    else Complex.send(:real_numeric?, other) ? with_parts(real * other, imaginary * other) : Primitive.zr_num_coerce_m(self, other, :*, 0)
    end
  end

  def /(other) = divide(other, true)

  alias quo /

  def fdiv(other) = divide(other, false)

  # rb_complex_pow.
  def **(other)
    return with_parts(1, 0) if other.is_a?(Numeric) && exact_zero?(other)

    other = other.numerator if other.is_a?(Rational) && other.denominator == 1
    other = other.real if other.is_a?(Complex) && exact_zero?(other.imaginary)
    return with_parts(real, imaginary) if other.equal?(1)
    if other.is_a?(Integer)
      angle = eighths
      return along(angle, other) if angle
      return power(other) if Primitive.zr_fixnum_p_m(other)

      Primitive.zr_warn_here_m("in a**b, b may be too big")
    elsif other.is_a?(Complex)
      radius, theta = polar
      ore, oim = other.real, other.imaginary
      log = Math.log(radius)
      return Primitive.zr_class_of(self).polar(Math.exp(ore * log - oim * theta), theta * ore + oim * log)
    elsif !Complex.send(:real_numeric?, other)
      return Primitive.zr_num_coerce_m(self, other, :**, 0)
    end
    radius, theta = polar
    Primitive.zr_class_of(self).polar(radius**other, theta * other)
  end

  def ==(other)
    case other
    when Complex then real == other.real && imaginary == other.imaginary
    when Integer, Float, Rational then real == other && imaginary == 0
    else Complex.send(:real_numeric?, other) ? real == other && imaginary == 0 : other == self
    end
  end

  # nucomp_cmp: a value that is not a Numeric, or one that is not real,
  # coerces.
  def <=>(other)
    return Primitive.zr_num_coerce_m(self, other, :<=>, 2) unless other.is_a?(Numeric)
    return nil unless imaginary.zero?
    return other.imaginary.zero? ? real <=> other.real : nil if other.is_a?(Complex)
    return real <=> other if other.real?

    Primitive.zr_num_coerce_m(real, other, :<=>, 2)
  end

  # nucomp_eql_p: the parts' classes and ==, not their eql?.
  def eql?(other) = other.is_a?(Complex) && real.class == other.real.class && imaginary.class == other.imaginary.class && self == other

  def hash = [real, imaginary, :Complex].hash

  def coerce(other)
    case other
    when Complex then [other, self]
    when Integer, Float, Rational then [with_parts(other, 0), self]
    else
      raise TypeError, "#{other.class} can't be coerced into Complex" unless Complex.send(:real_numeric?, other)

      [with_parts(other, 0), self]
    end
  end

  # Over the common denominator of both parts.
  def denominator = real.denominator.lcm(imaginary.denominator)

  def numerator
    d = denominator
    with_parts(real.numerator * (d / real.denominator), imaginary.numerator * (d / imaginary.denominator))
  end

  def finite? = !(real.is_a?(Float) && !real.finite?) && !(imaginary.is_a?(Float) && !imaginary.finite?)

  # A NaN part is not infinite.
  def infinite? = real.infinite? || imaginary.infinite? ? 1 : nil

  def to_c = self

  def to_i
    raise RangeError, "can't convert #{self} into Integer" unless exact_real?

    real.to_i
  end

  def to_f
    raise RangeError, "can't convert #{self} into Float" unless exact_real?

    real.to_f
  end

  # nucomp_to_r: unlike to_f and to_i, a Float zero imaginary part is real.
  # Another imaginary part must be an exact zero, itself or as its to_r.
  def to_r
    unless (imaginary.is_a?(Float) && imaginary.zero?) || exact_zero?(imaginary)
      exact = imaginary.respond_to?(:to_r) ? imaginary.to_r : nil
      raise RangeError, "can't convert #{self} into Rational" unless exact.is_a?(Rational) && exact_zero?(exact)
    end
    real.to_r
  end

  def rationalize(eps = (none = true; nil))
    raise RangeError, "can't convert #{self} into Rational" unless exact_real?

    none ? real.rationalize : real.rationalize(eps)
  end

  def to_s = formatted(:to_s)

  def inspect = String.new(+"(", encoding: Encoding::US_ASCII) << formatted(:inspect) << ")"

  # f_format: `a+bi`, each part as `form` writes it -- rb_String for
  # `to_s`, rb_inspect for `inspect` -- and the text takes the encoding
  # the real part's does.
  def formatted(form)
    Primitive.attr! :hidden
    text = +part_text(real, form)
    text << (sign_bit?(imaginary) ? "-" : "+")
    text << part_text(imaginary.is_a?(Float) && imaginary.nan? ? imaginary : imaginary.abs, form)
    text << "*" unless text[-1].match?(/\d/)
    text << "i"
  end

  # CRuby's f_signbit: a Float shows its own sign bit, so -0.0 takes
  # the minus and a NaN does not. Any other value is checked with `< 0`.
  def sign_bit?(v)
    Primitive.attr! :hidden
    return v < 0 unless v.is_a?(Float)

    !v.nan? && (v.negative? || (v.zero? && 1.0 / v < 0))
  end

  private

  # f_add: an exact 0 gives the other operand itself, so a Float's signed
  # zero stays as it is. A program's own `+` gets the 0 too.
  def add(x, y)
    Primitive.attr! :hidden
    zero = x.equal?(0) || (y.equal?(0) && (x.is_a?(Integer) || x.is_a?(Float) || x.is_a?(Rational)))
    return x + y unless zero && Primitive.zr_basic_method_m(x, :+)

    x.equal?(0) ? y : x
  end

  # f_divide: by a Complex, the parts divide by the larger part of the
  # divisor, so nothing overflows on the way. An `exact` quotient that is
  # whole becomes an Integer.
  def divide(other, exact)
    Primitive.attr! :hidden
    if other.is_a?(Complex)
      ar, ai, br, bi = real, imaginary, other.real, other.imaginary
      if br.abs > bi.abs
        r = quotient(bi, br, exact)
        n = br * add(1, r * r)
        x = quotient(add(ar, ai * r), n, exact)
        y = quotient(ai - ar * r, n, exact)
      else
        r = quotient(br, bi, exact)
        n = bi * add(1, r * r)
        x = quotient(add(ar * r, ai), n, exact)
        y = quotient(ai * r - ar, n, exact)
      end
    elsif Complex.send(:real_numeric?, other)
      x = quotient(real, other, exact)
      y = quotient(imaginary, other, exact)
    else
      return Primitive.zr_num_coerce_m(self, other, exact ? :quo : :fdiv, 0)
    end
    with_parts(canonical(x), canonical(y))
  end

  # f_quo and f_fdiv. rb_numeric_quo divides a Rational by a Float with
  # fdiv, which takes no notice of the sign of a zero.
  def quotient(x, y, exact)
    Primitive.attr! :hidden
    exact && !(x.is_a?(Rational) && y.is_a?(Float)) ? x.quo(y) : x.fdiv(y)
  end

  # The power `n`, a Fixnum but 0 and 1, by squaring.
  def power(n)
    Primitive.attr! :hidden
    base = n.negative? ? with_parts(1, 0) / self : self
    n = n.abs
    x = base.real
    y = base.imaginary
    return with_parts(x**n, y) if y.zero?
    if x.zero?
      y **= n
      y = -y if n[1] == 1
      return n.odd? ? with_parts(x, y) : with_parts(y, x)
    end
    return base * base if n == 2

    result = base
    n -= 1
    while n > 0
      while n.even?
        x, y = x * x - y * y, 2 * x * y
        n /= 2
      end
      result *= with_parts(x, y)
      n -= 1
    end
    result
  end

  # complex_pow_for_special_angle: the angle in eighths of a turn, for a
  # number on an axis or a diagonal. Its powers are on them too.
  def eighths
    Primitive.attr! :hidden
    if imaginary == 0 then real.negative? ? 4 : 0
    elsif real == 0 then imaginary.negative? ? 6 : 2
    elsif real == imaginary then real.negative? ? 5 : 1
    elsif real == -imaginary then imaginary.negative? ? 7 : 3
    end
  end

  # The power `n` of a number at the angle `angle` (`eighths`), from the
  # power of the size of a part.
  def along(angle, n)
    Primitive.attr! :hidden
    part = angle % 4 < 2 ? real : imaginary
    part = -part if part.negative?
    size = angle.even? ? part**n : (2 * part * part)**(n / 2)
    size *= part if angle.odd? && n.odd?
    zero = case size
           when Float then 0.0
           when Rational then 0r
           else 0
           end
    turn = angle * n % 8
    with_parts(turn % 4 == 2 ? zero : (turn.between?(3, 5) ? -size : size), turn % 4 == 0 ? zero : (turn > 4 ? -size : size))
  end

  def part_text(x, form)
    Primitive.attr! :hidden
    form == :inspect ? Primitive.zr_inspect(x) : Primitive.zr_obj_as_string(x)
  end

  def exact_real?
    Primitive.attr! :hidden
    !imaginary.is_a?(Float) && imaginary == 0
  end

  # f_complex_new2(CLASS_OF(self), ...): a result of the receiver's class,
  # so a subclass keeps its own.
  def with_parts(real, imag)
    Primitive.attr! :hidden
    Primitive.zr_class_of(self).send(:build, real, imag)
  end

  # k_exact_zero_p: not a Float, and == 0.
  def exact_zero?(x)
    Primitive.attr! :hidden
    !x.is_a?(Float) && x == 0
  end

  # A Rational that is whole becomes its Integer.
  def canonical(x)
    Primitive.attr! :hidden
    x.is_a?(Rational) && x.denominator == 1 ? x.numerator : x
  end
end

module Kernel
  def Complex(real = (none = true), *rest, exception: true)
    raise ArgumentError, +"wrong number of arguments (given 0, expected 1..2)" if none
    raise ArgumentError, wrong_arity(rest.size + 1, 1..2) if rest.size > 1

    Complex.send(:convert_parts, real, rest, exception_flag(exception))
  end
  private :Complex
  module_function :Complex
end

class Numeric
  def real? = true

  def real = self

  def imaginary = 0

  alias imag imaginary

  def rectangular = [self, 0]

  alias rect rectangular

  def conjugate = self

  alias conj conjugate

  def abs2 = self * self

  def arg = negative? ? Math::PI : 0

  alias angle arg
  alias phase arg

  def polar = [abs, arg]

  def i = Complex.send(:build, 0, self)

  def to_c = Complex.send(:build, self, 0)

  # A number's singleton is refused, as every Numeric is a value.
  def singleton_method_added(name)
    unless name.is_a?(Symbol) || name.is_a?(String) || String.try_convert(name)
      raise TypeError, "#{name.inspect} is not a symbol nor a string"
    end

    singleton_class.send(:remove_method, name)
    raise TypeError, "can't define singleton method \"#{name}\" for #{self.class}"
  end
end

class Complex
  undef_method :i
end

class Float
  def arg = nan? ? self : (negative? || (zero? && 1.0 / self < 0) ? Math::PI : 0)

  alias angle arg
  alias phase arg
end

class String
  # The longest leading text that reads as a Complex; 0 when none does.
  def to_c
    # rb_must_asciicompat.
    enc = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{enc}" unless enc.ascii_compatible?

    head = Complex.send(:leading, self)
    (head && Complex.send(:parse, head, false)) || Complex.send(:build, 0, 0)
  end
end

class NilClass
  def to_c = Complex.send(:build, 0, 0)
end

class Complex
  def marshal_dump = [real, imaginary]

  def marshal_load(pair)
    Primitive.attr! :hidden
    raise TypeError, "wrong argument type #{Primitive.zr_real_class(pair)} (expected Array)" unless pair.is_a?(Array)
    raise ArgumentError, "marshaled complex must have an array whose length is 2 but #{pair.size}" unless pair.size == 2

    Primitive.zr_hidden_set(self, :__real__, pair[0])
    Primitive.zr_hidden_set(self, :__imag__, pair[1])
    freeze
  end

  private :marshal_dump, :marshal_load
end
