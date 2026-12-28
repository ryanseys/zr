# frozen_string_literal: true

# Derived from the C half of the ffi gem (BSD-3-Clause); see
# THIRD_PARTY_NOTICES.md.
#
# What every file of the C part shares: ruby's C conversions (NUM2INT and
# the related macros) with the words their errors use, native memory that
# the collector frees with the object that owns it, and libffi's ffi_type.
module FFI
  class << self
    # NUM2INT.
    def int_value(value)
      Primitive.attr! :hidden
      Integer.send(:int_operand, value)
    end

    # NUM2LONG.
    def long_value(value)
      Primitive.attr! :hidden
      Primitive.zr_index_operand_m(value)
    end

    # NUM2ULONG: a value from -2**63 up to 2**64 - 1, which C reads as
    # unsigned.
    def ulong_value(value, type = "unsigned long")
      Primitive.attr! :hidden
      case value
      when Integer
        raise RangeError, "bignum too big to convert into '#{type}'" if value.abs >= 2**64
        raise RangeError, "bignum out of range of #{type}" if value < -2**63

        value
      when Float
        raise RangeError, "float #{format("%-.10g", value)} out of range of integer" unless value >= -2**63 && value < 2**64

        value.truncate
      else
        raise TypeError, "no implicit conversion of nil into Integer" if value.nil?

        Primitive.zr_index_operand_m(value)
      end
    end

    # NUM2UINT: as NUM2ULONG, then within the range of an unsigned int.
    def uint_value(value)
      Primitive.attr! :hidden
      number = ulong_value(value)
      raise RangeError, "integer #{number} too small to convert to 'unsigned int'" if number < -2**31
      raise RangeError, "integer #{number} too big to convert to 'unsigned int'" if number >= 2**32

      number
    end

    # NUM2LL.
    def ll_value(value)
      Primitive.attr! :hidden
      case value
      when Integer
        raise RangeError, "bignum too big to convert into 'long long'" unless value.between?(-2**63, 2**63 - 1)

        value
      when Float
        raise RangeError, "float #{format("%-.10g", value)} out of range of long long" unless value >= -2**63 && value < 2**63

        value.truncate
      when nil, true, false, String then raise TypeError, no_implicit_conversion(value, "Integer")
      else Primitive.zr_index_operand_m(value)
      end
    end

    # NUM2ULL.
    def ull_value(value)
      Primitive.attr! :hidden
      case value
      when Integer
        raise RangeError, "bignum too big to convert into 'unsigned long long'" if value.abs >= 2**64
        raise RangeError, "bignum out of range of unsigned long long" if value < -2**63

        value
      when Float
        raise RangeError, "float #{format("%-.10g", value)} out of range of unsigned long long" unless value >= -2**63 && value < 2**64

        value.truncate
      else ulong_value(value)
      end
    end

    # NUM2DBL.
    def dbl_value(value)
      Primitive.attr! :hidden
      case value
      when Float then value
      when Integer, Rational then value.to_f
      when nil, true, false, Symbol, String then raise TypeError, no_implicit_conversion(value, "Float")
      else
        raise TypeError, cant_convert(value, "Float") unless value.respond_to?(:to_f, true)

        float = value.__send__(:to_f)
        raise TypeError, cant_convert_gives(value, "Float", :to_f, float) unless float.is_a?(Float)

        float
      end
    end

    # rbffi_longdouble_new: a long double, as its bytes, in the 36 digits
    # that C's %.35Le gives a BigDecimal, or as a Float when bigdecimal
    # does not load.
    def longdouble_new(bytes)
      Primitive.attr! :hidden
      @big_decimal = begin
        require "bigdecimal"
        true
      rescue StandardError
        false
      end if @big_decimal.nil?
      @big_decimal ? BigDecimal(LongDouble.digits(bytes)) : LongDouble.to_f(bytes)
    end

    # rbffi_num2longdouble: the bytes of the long double that a value
    # gives. A BigDecimal keeps the digits that a Float would lose.
    def longdouble_bytes(value)
      Primitive.attr! :hidden
      value = dbl_value(value) unless value.is_a?(Float) || (Object.const_defined?(:BigDecimal) && value.is_a?(BigDecimal))
      LongDouble.pack(value)
    end

    # StringValueCStr.
    def cstr_value(value)
      Primitive.attr! :hidden
      text = Primitive.zr_str_operand(value)
      raise ArgumentError, "string contains null byte" if text.include?("\0")

      text
    end

    # TypedData_Get_Struct and Check_Type: `value` itself, when it is
    # the type that the C part expects.
    def typed(value, klass, expected = klass.name)
      Primitive.attr! :hidden
      return value if value.is_a?(klass)

      raise TypeError, "wrong argument type #{__send__(:conversion_name, value)} (expected #{expected})"
    end

    # Bytes that the collector frees when nothing refers to them: the
    # String keeps them, and its bytes never move while no write goes through it.
    def storage(size)
      Primitive.attr! :hidden
      raise NoMemoryError, "failed to allocate memory" if size.negative?

      "\0".b * size
    end

    def address_of(storage)
      Primitive.attr! :hidden
      Primitive.zr_ffi_str_addr(storage)
    end

    # A native address as C's %p writes it inside ruby.
    def hex(address)
      Primitive.attr! :hidden
      format("0x%016x", address & 0xffff_ffff_ffff_ffff)
    end

    # async_cb_dispatcher_ensure_created: the first function over a Proc
    # starts the thread that runs the callbacks from threads that C
    # started. Green threads have one OS thread, which C holds then.
    def dispatch_foreign_calls
      Primitive.attr! :hidden
      return if @dispatcher || !Primitive.zr_threads_native_m

      Primitive.zr_ffi_foreign_init
      @dispatcher = Thread.new do
        loop do
          call = Primitive.zr_ffi_foreign_next
          Thread.new { Primitive.zr_ffi_foreign_run(call) }.name = "FFI Callback Runner" if call
        end
      end
      @dispatcher.name = "FFI Callback Dispatcher"
    end

    # The dispatcher of a forked child, which has only the thread that forked.
    def _async_cb_dispatcher_atfork_child
      return if @dispatcher.nil?

      @dispatcher = nil
      dispatch_foreign_calls
      nil
    end
  end

  # C's long double: x87's 80 bits in 16 bytes on x86_64, IEEE binary128
  # on arm64 Linux, and a double on arm64 darwin. Each is `precision` bits
  # of significand times a power of two, which Integers hold exactly.
  module LongDouble
    SIZE, PRECISION = if RUBY_PLATFORM.start_with?("x86_64") then [16, 64]
                      elsif RUBY_PLATFORM.include?("darwin") then [8, 53]
                      else [16, 113]
                      end
    # SPECIAL is the exponent field of infinity and NaN. LOWEST is the
    # power of two of the last bit of the smallest number.
    EXPONENT_BITS = SIZE == 8 ? 11 : 15
    SPECIAL = (1 << EXPONENT_BITS) - 1
    LOWEST = 2 - (1 << (EXPONENT_BITS - 1)) - (PRECISION - 1)
    # x87 stores the leading one of the significand. The others imply it.
    FRACTION_BITS = PRECISION == 64 ? 64 : PRECISION - 1

    module_function

    # [negative, significand, exponent] of a number, and :inf or :nan for
    # the significand of what is none.
    def split(bytes)
      Primitive.attr! :hidden
      low, high = bytes.unpack("Q2")
      word = low | (high || 0) << 64
      fraction = word & ((1 << FRACTION_BITS) - 1)
      field = (word >> FRACTION_BITS) & SPECIAL
      negative = (word >> (FRACTION_BITS + EXPONENT_BITS)).odd?
      if field == SPECIAL
        [negative, (fraction & ((1 << (PRECISION - 1)) - 1)).zero? ? :inf : :nan, 0]
      else
        fraction |= 1 << FRACTION_BITS if FRACTION_BITS < PRECISION && field.positive?
        [negative, fraction, LOWEST + [field, 1].max - 1]
      end
    end

    def join(negative, field, fraction)
      Primitive.attr! :hidden
      word = (((negative ? 1 : 0) << EXPONENT_BITS) | field) << FRACTION_BITS | fraction
      [word & (2**64 - 1), word >> 64].pack("Q2").byteslice(0, SIZE)
    end

    # sprintf's "%.35Le".
    def digits(bytes)
      Primitive.attr! :hidden
      negative, significand, exponent = split(bytes)
      sign = negative ? "-" : ""
      return "#{sign}#{significand}" if significand.is_a?(Symbol)
      return "#{sign}0.#{"0" * 35}e+00" if significand.zero?

      numerator = significand << [exponent, 0].max
      denominator = 1 << [-exponent, 0].max
      # The decimal exponent, one too low at most.
      power = ((significand.bit_length + exponent - 1) * 30_103).div(100_000) - 1
      power += 1 while numerator * 10**[-power - 1, 0].max >= denominator * 10**[power + 1, 0].max
      digits = nearest(numerator * 10**[35 - power, 0].max, denominator * 10**[power - 35, 0].max)
      if digits == 10**36
        digits = 10**35
        power += 1
      end
      text = digits.to_s
      "#{sign}#{text[0]}.#{text[1..]}e#{format("%+03d", power)}"
    end

    # A C cast to double.
    def to_f(bytes)
      Primitive.attr! :hidden
      negative, significand, exponent = split(bytes)
      value = case significand
              when :inf then Float::INFINITY
              when :nan then Float::NAN
              else Math.ldexp(significand.to_f, exponent)
              end
      negative ? -value : value
    end

    # A Float, or a BigDecimal as strtold reads its digits.
    def pack(value)
      Primitive.attr! :hidden
      return join(false, SPECIAL, (PRECISION == 64 ? 3 : 1) << (PRECISION - 2)) if value.nan?

      negative = value.is_a?(Float) ? 1 / value < 0 || value < 0 : value.sign.negative?
      infinity = PRECISION == 64 ? 1 << 63 : 0
      return join(negative, SPECIAL, infinity) if value.infinite?
      return join(negative, 0, 0) if value.zero?

      exact = value.to_r.abs
      numerator = exact.numerator
      denominator = exact.denominator
      exponent = [numerator.bit_length - denominator.bit_length - PRECISION, LOWEST].max
      significand = scaled(numerator, denominator, exponent)
      if significand.bit_length > PRECISION
        exponent += 1
        significand = scaled(numerator, denominator, exponent)
      end
      if significand.bit_length > PRECISION
        exponent += 1
        significand >>= 1
      end
      field = significand.bit_length < PRECISION ? 0 : exponent - LOWEST + 1
      return join(negative, SPECIAL, infinity) if field >= SPECIAL

      join(negative, field, significand & ((1 << FRACTION_BITS) - 1))
    end

    def scaled(numerator, denominator, exponent)
      Primitive.attr! :hidden
      nearest(numerator << [-exponent, 0].max, denominator << [exponent, 0].max)
    end

    # The quotient, rounded to nearest and a tie to even.
    def nearest(numerator, denominator)
      Primitive.attr! :hidden
      quotient, rest = numerator.divmod(denominator)
      twice = rest * 2
      quotient += 1 if twice > denominator || (twice == denominator && quotient.odd?)
      quotient
    end
  end
  private_constant :LongDouble

  # The typedefs that a program adds, kept separate from TypeDefs.
  module_function def custom_typedefs = @custom_typedefs ||= {}

  # libffi's ffi_type: a size, an alignment, a kind and, for an aggregate,
  # its elements, laid out in native memory for libffi to read. A builtin
  # one is libffi's own; one ffi_c makes lives as long as this does.
  class FFIType
    VOID = 0
    FLOAT = 2
    DOUBLE = 3
    LONG_DOUBLE = 4
    STRUCT = 13

    attr_reader :address, :size, :alignment, :code, :elements

    # One of libffi's scalars, by the name libffi gives it: one object a
    # name, as libffi has one ffi_type.
    def self.builtin(name, code, size)
      (@builtins ||= {})[name] ||= new(Primitive.zr_ffi_type("ffi_type_#{name}"), code, size, size, nil, nil)
    end

    # An aggregate over `elements`, which a nil ends early, as libffi's
    # element list ends at a NULL.
    def self.aggregate(size, alignment, elements)
      header = FFI.storage(24)
      new(FFI.address_of(header), STRUCT, size, alignment, elements, header).update(size, alignment, elements)
    end

    def initialize(address, code, size, alignment, elements, header)
      @address = address
      @code = code
      @size = size
      @alignment = alignment
      @elements = elements
      @header = header
    end

    # The fields libffi reads, written again over a new element list.
    def update(size, alignment, elements)
      @size = size
      @alignment = alignment
      @elements = elements
      addresses = elements.take_while(&:itself).map(&:address)
      @list = FFI.storage(8 * (addresses.size + 1))
      list = [*addresses, 0].pack("Q*")
      Primitive.zr_ffi_write(FFI.address_of(@list), list, 0, list.bytesize)
      fields = [size, alignment, code, FFI.address_of(@list)].pack("QSSx4Q")
      Primitive.zr_ffi_write(@address, fields, 0, fields.bytesize)
      self
    end

    # libffi's long double. On arm64 darwin it is the double.
    def self.long_double
      LongDouble::SIZE == 8 ? builtin("double", DOUBLE, 8) : builtin("longdouble", LONG_DOUBLE, LongDouble::SIZE)
    end

    def float? = code.between?(FLOAT, LONG_DOUBLE)

    # find_homogeneous_leaf_type: the one scalar every leaf is, or nil,
    # and whether each leaf is a float.
    def homogeneous_leaf
      return [self, float?] if code != STRUCT || elements.nil?

      result = nil
      floats = true
      elements.take_while(&:itself).each do |element|
        leaf, float = element.homogeneous_leaf
        floats &&= float
        result = result.nil? || (leaf && leaf.equal?(result)) ? leaf : nil
      end
      [result, floats]
    end
  end
  private_constant :FFIType
end
