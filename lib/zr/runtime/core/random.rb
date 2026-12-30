# frozen_string_literal: true

# Random: seeded and drawn as CRuby does it, so a seeded stream returns the
# same numbers. The kernel has the generator (kernel/random.rb); its state
# is a String in the hidden slot `stream`.
#
# CRuby puts the draws on Random::Base, which leaves Random itself with
# only `==`.
random_base = Class.new

class Random < random_base
  # rand_mt_equal: two generators of one class at the same place in the
  # same stream.
  def ==(other)
    return false unless Primitive.zr_real_class(self).equal?(Primitive.zr_real_class(other))

    Primitive.zr_hidden_get(other, :stream) == @stream && Primitive.zr_rb_equal(@seed, Primitive.zr_hidden_get(other, :seed))
  end

  # random_seed: DEFAULT_SEED_CNT words of 32 bits from the system, 128
  # bits in all.
  def self.new_seed = (Primitive.zr_random_seed << 64) | Primitive.zr_random_seed

  private

  # The whole state of the other generator, so the copy draws what it
  # would have drawn next.
  def initialize_copy(other)
    super
    stream = Primitive.zr_hidden_get(other, :stream)
    @stream = stream && Primitive.zr_mt_copy(stream)
    @seed = Primitive.zr_hidden_get(other, :seed)
    self
  end

  # The generator's 624 words as one Integer, the first word lowest.
  def state = Primitive.zr_mt_state(stream)

  # How many draws are left before the words are made again, counting
  # the one that makes them, as CRuby's MT counts `left`.
  def left = Primitive.zr_mt_left(stream)

  def marshal_dump = [state, left, seed]

  # rand_mt_load: the words, the position in them, and the seed. The
  # last two are optional.
  def marshal_load(dump)
    Primitive.zr_frozen_error(self) if frozen?
    raise TypeError, "wrong argument type #{dump.class} (expected Array)" unless dump.is_a?(Array)
    raise ArgumentError, +"wrong dump data" unless dump.size.between?(1, 3)

    words, rest, seed = dump
    words = to_integer(words)
    rest = 1 if dump.size < 2
    seed = 0 if dump.size < 3
    rest = Primitive.zr_index_operand_m(rest)
    raise ArgumentError, +"wrong value" unless rest.between?(1, 624)

    @stream = Primitive.zr_mt_load(words, rest)
    @seed = to_integer(seed)
    self
  end

  class << self
    private

    def state = default.send(:state)
    def left = default.send(:left)
  end

  public

  def self.default
    Primitive.attr! :hidden
    @default ||= new
  end

  # rb_reset_random_seed: a forked child draws from a seed of its own, not
  # the parent's stream.
  def self.reseed
    Primitive.attr! :hidden
    @default = nil
  end
  private_class_method :reseed

  # random_s_rand
  def self.rand(limit = (none = true; nil)) = Random.default.send(:draw, Random, none, limit)
  def self.bytes(size) = default.bytes(size)

  # random_raw_seed: bytes from the system's own source, not the seeded
  # stream. The size is a C long (NUM2LEN), so a size past it raises
  # RangeError before any byte is drawn.
  def self.urandom(size)
    size = Primitive.zr_index_operand_m(size)
    raise ArgumentError, +"negative string size (or size too big)" if size < 0

    Primitive.zr_no_memory unless Primitive.zr_memory_for_p(size)
    Primitive.zr_random_str(size)
  end

  def self.seed = default.seed

  def self.srand(seed = new_seed)
    was = default.seed
    @default = new(seed)
    was
  end
end

Random::Base = random_base

# Random::Formatter's own draws, which random.c defines for every
# generator and for any object that responds to `bytes`, SecureRandom
# included. A Random draws from its stream, any other object from its bytes.
module Random::Formatter
  def random_number(limit = (none = true; nil))
    rnd = Random.send(:stream_of, self)
    value = none ? nil : Random.send(:rand_random, self, rnd, limit)
    value = Random.send(:random_real, self, rnd, true) if value.nil?
    raise ArgumentError, "invalid argument - #{limit}" if value == false

    value
  end
  alias rand random_number
end
Random::Base.include(Random::Formatter)
Random::Base.extend(Random::Formatter)

# random.c's draws over a generator or over an object's bytes. `rnd` is
# the state of the generator that a draw reads, as try_get_rnd finds it, or
# nil.
class Random
  class << self
    # The 32-bit words of a non-negative Integer, the lowest first, none
    # for zero. The hexadecimal digits split it in linear time, where a
    # shift copies it once a word.
    def words32(n)
      Primitive.attr! :hidden
      return [] if n.zero?

      hex = n.to_s(16)
      Array.new((hex.bytesize + 7) / 8) do |i|
        stop = hex.bytesize - (8 * i)
        hex.byteslice([stop - 8, 0].max...stop).to_i(16)
      end
    end
    private :words32

    private

    def stream_of(obj)
      Primitive.attr! :hidden
      return default.send(:stream) if obj.equal?(Random)

      obj.is_a?(Random) ? obj.send(:stream) : nil
    end

    # obj_random_bytes: `n` bytes that the object's public `bytes` returns.
    def bytes_of(obj, n)
      Primitive.attr! :hidden
      bytes = Primitive.zr_public_call1_m(obj, :bytes, n)
      raise TypeError, "wrong argument type #{conversion_name(bytes)} (expected String)" unless bytes.is_a?(String)
      raise RangeError, "random data too short #{bytes.bytesize}" if bytes.bytesize < n
      raise RangeError, "random data too long #{bytes.bytesize}" if bytes.bytesize > n

      bytes
    end

    def random_real(obj, rnd, excl)
      Primitive.attr! :hidden
      rnd ? Primitive.zr_mt_real(rnd, excl) : Primitive.zr_bytes_to_real(bytes_of(obj, 8), excl)
    end

    # random_ulong_limited: a draw in 0..limit.
    def ulong_limited(obj, rnd, limit)
      Primitive.attr! :hidden
      return 0 if limit.zero?
      return Primitive.zr_mt_limited(rnd, limit) if rnd

      width = limit.bit_length
      n = width > 32 ? 8 : 4
      mask = (1 << width) - 1
      full = (1 << (n * 8)) - 1
      bits = rest = 0
      loop do
        if (mask & ~rest) != 0
          bits = bytes_of(obj, n).unpack1(n == 4 ? "V" : "Q<")
          rest = full
        end
        value = bits & mask
        bits >>= width
        rest >>= width
        return value unless limit < value
      end
    end

    def ulong_limited_big(obj, rnd, limit)
      Primitive.attr! :hidden
      return big_limited(rnd, limit) if rnd

      words = (limit.bit_length + 31) / 32
      mask = 0xffffffff >> ((words * 32) - limit.bit_length)
      tops = Random.send(:words32, limit).reverse
      loop do
        draws = bytes_of(obj, words * 4).unpack("V*")
        draws[0] &= mask
        again = false
        words.times do |i|
          if tops[i] < draws[i]
            again = true
            break
          end
          break if draws[i] < tops[i]
        end
        next if again

        all = 0
        draws.each { |word| all = (all << 32) | word }
        return all
      end
    end

    # A draw in 0..limit past 64 bits, as CRuby's limited_big_rand makes
    # it: one word at a time from the top, redrawn while the words drawn
    # still sit on the limit's own, taken once one falls below.
    def big_limited(rnd, limit)
      Primitive.attr! :hidden
      words = words32(limit)
      while true
        mask = 0
        boundary = true
        val = 0
        again = false
        i = words.size - 1
        while i >= 0
          top = words[i]
          mask = mask == 0 ? (1 << top.bit_length) - 1 : 0xffffffff
          if mask != 0
            r = Primitive.zr_mt_int32(rnd) & mask
            if boundary
              if top < r
                again = true
                break
              end
              boundary = false if r < top
            end
            val |= r << (32 * i)
          end
          i -= 1
        end
        return val unless again
      end
    end

    # rb_random_ulong_limited: what Array#shuffle and #sample draw, from
    # an object's own `rand` where it has no stream.
    def limited_for(obj, rnd, limit)
      Primitive.attr! :hidden
      return Primitive.zr_mt_limited(rnd, limit) if rnd

      value = Primitive.zr_public_call1_m(obj, :rand, limit + 1)
      value = Integer.try_convert(value) || raise(TypeError, no_implicit_conversion(value, "Integer"))
      raise RangeError, "random number too small #{value}" if value.negative?
      raise RangeError, "random number too big #{value}" if value > limit

      value
    end

    # rand_int: nil where a restrictive draw has no numbers to take.
    def rand_int(obj, rnd, max, restrictive)
      Primitive.attr! :hidden
      if Primitive.zr_fixnum_p_m(max)
        return nil if max.zero?
        if max.negative?
          return nil if restrictive

          max = -max
        end
        return ulong_limited(obj, rnd, max - 1)
      end
      if max.negative?
        return nil if restrictive

        max = -max
      end
      max -= 1
      return ulong_limited(obj, rnd, max) if Primitive.zr_fixnum_p_m(max)

      ulong_limited_big(obj, rnd, max)
    end

    # rand_range: false for what is no range, nil for an empty one.
    def rand_range(obj, rnd, range)
      Primitive.attr! :hidden
      range = Primitive.zr_range_operand(range)
      return false unless range

      low = Primitive.zr_range_begin(range)
      high = Primitive.zr_range_end(range)
      excl = Primitive.zr_range_excl(range)
      domain_error if low.nil? || high.nil?
      return false unless high.respond_to?(:-)

      span = high - low
      domain_error if span.nil?
      value = nil
      if !span.is_a?(Float) && (whole = Integer.try_convert(span))
        max = whole - (excl ? 1 : 0)
        if Primitive.zr_fixnum_p_m(whole)
          value = ulong_limited(obj, rnd, max) if max >= 0
        elsif whole.positive?
          value = Primitive.zr_fixnum_p_m(max) ? ulong_limited(obj, rnd, max) : ulong_limited_big(obj, rnd, max)
        end
      elsif (width = float_of(span))
        mid = 0.5
        scale = 1
        if width.infinite?
          min = finite(Float(low)) / 2.0
          width = finite(Float(high)) / 2.0
          scale = 2
          mid = width + min
          width -= min
        elsif width.nan?
          domain_error
        end
        if width > 0.0
          r = random_real(obj, rnd, excl)
          return ((r - 0.5) * width * scale) + mid if scale > 1

          value = r * width
        elsif width == 0.0 && !excl
          value = 0.0
        end
      end
      return nil if value.nil?
      return low + value if Primitive.zr_fixnum_p_m(low) && Primitive.zr_fixnum_p_m(value)
      return value + low if value.is_a?(Integer) && !Primitive.zr_fixnum_p_m(value)
      if value.is_a?(Float) && (base = float_of(low))
        return value + base
      end

      low + value
    end

    # rand_random: a draw of the kind that the argument selects; nil for
    # a bound with nothing under it, false for a value that selects no draw.
    def rand_random(obj, rnd, max)
      Primitive.attr! :hidden
      return nil if max.nil?
      if !max.is_a?(Float) && (whole = Integer.try_convert(max))
        return rand_int(obj, rnd, whole, true)
      end
      if (bound = float_of(max))
        bound = finite(bound)
        return nil if bound.negative?

        r = random_real(obj, rnd, true)
        return bound > 0.0 ? r * bound : r
      end
      rand_range(obj, rnd, max)
    end

    # check_random_number
    def checked(value, limit)
      Primitive.attr! :hidden
      Primitive.zr_index_operand_m(limit) if value == false
      raise ArgumentError, "invalid argument - #{limit}" if value.nil?

      value
    end

    # rb_check_to_float: a Float, or the value of a Numeric's to_f.
    def float_of(value)
      Primitive.attr! :hidden
      return value if value.is_a?(Float)

      value.is_a?(Numeric) ? Float(value) : nil
    end

    def finite(value)
      Primitive.attr! :hidden
      domain_error unless value.finite?

      value
    end

    def domain_error
      Primitive.attr! :hidden
      raise Errno::EDOM
    end
  end
end

# The draws themselves, where CRuby keeps them: a generator gets `rand`,
# `bytes` and `seed` from Random::Base, and the words of the state never
# leave this class.
class Random::Base
  def initialize(seed = Random.new_seed)
    # rand_init: a frozen generator takes no seed (rb_check_copyable).
    Primitive.zr_frozen_error(self) if frozen?
    # rb_to_int: a Float truncates; a Rational or a real Complex converts.
    seed = seed.to_i if seed.is_a?(Float)
    seed = seed.to_i if seed.is_a?(Rational) || seed.is_a?(Complex)
    # rb_to_int: nil is named as a value, and to_int converts the rest.
    raise TypeError, +"no implicit conversion of nil into Integer" if seed.nil?

    seed = Primitive.zr_index_operand_m(seed) unless seed.is_a?(Integer)

    @seed = seed
    @stream = Primitive.zr_mt_new(seed)
    nil
  end

  def seed
    stream
    @seed
  end

  # random_rand: rand_random, where a bound with nothing under it is an
  # ArgumentError and a value that selects no draw fails as NUM2LONG does.
  def rand(limit = (none = true; nil)) = draw(self, none, limit)

  # `n` random bytes, four per draw, least significant first. The size is
  # rb_to_int's, so a Float goes through its to_int, and then a long.
  def bytes(size)
    size = Primitive.zr_index_operand_m(implicit_integer(size))
    raise ArgumentError, +"negative string size (or size too big)" if size < 0

    Primitive.zr_no_memory unless Primitive.zr_memory_for_p(size)
    Primitive.zr_mt_bytes(stream, size)
  end

  private

  # get_rnd: the generator's state. One that was only allocated takes a
  # seed when it is used first.
  def stream
    Primitive.attr! :hidden
    @stream || initialize
    @stream
  end

  # The draw of `rand` for the generator, or for Random itself, which has
  # the default one.
  def draw(obj, none, limit)
    Primitive.attr! :hidden
    rnd = @stream || stream
    return Primitive.zr_mt_real(rnd, true) if none

    Primitive.zr_mt_pick(rnd, limit) || Random.send(:checked, Random.send(:rand_random, obj, rnd, limit), limit)
  end
end

module Kernel
  # rb_f_rand: a range as Random draws it, else the bound's Integer, its
  # sign dropped, and a Float where either leaves nothing to draw.
  def rand(max = nil)
    rnd = Random.send(:default).send(:stream)
    unless max.nil?
      value = Primitive.zr_mt_pick(rnd, max)
      return value unless value.nil?

      value = Random.send(:rand_range, Random, rnd, max)
      return value unless value == false

      max = to_integer(max)
      unless max.zero?
        value = Random.send(:rand_int, Random, rnd, max, false)
        return value unless value.nil?
      end
    end
    Primitive.zr_mt_real(rnd, true)
  end
  def srand(seed = Random.new_seed) = Random.srand(seed)
  private :rand, :srand
  module_function :rand, :srand
end

# CRuby writes shuffle and sample in Ruby (its array.rb), so they
# return their own parameters, under CRuby's names.
class Array
  # A plain copy shuffled, as rb_ary_shuffle shuffles rb_ary_dup's.
  def shuffle(random: Random.default)
    Primitive.attr! :ruby
    Array.new(self).send(:shuffled!, random)
  end

  def shuffle!(random: Random.default)
    Primitive.attr! :ruby
    shuffled!(random)
  end

  # CRuby's walk: from the end, each slot but the first swaps with a
  # draw at or before it.
  def shuffled!(random)
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if frozen?
    rnd = Random.send(:stream_of, random)
    return Primitive.zr_ary_shuffle(self, rnd) if rnd

    len = i = Primitive.zr_ary_len_m(self)
    while i > 1
      j = Random.send(:limited_for, random, nil, i - 1)
      i -= 1
      raise RuntimeError, +"modified during shuffle" if Primitive.zr_ary_len_m(self) != len

      Primitive.zr_frozen_error(self) if frozen?
      held = Primitive.zr_ary_aref1_m(self, i)
      Primitive.zr_ary_aset_at(self, i, Primitive.zr_ary_aref1_m(self, j))
      Primitive.zr_ary_aset_at(self, j, held)
    end
    self
  end

  # `sample` and `sample(n)`: CRuby's draws, in CRuby's order, so a
  # seeded generator picks the same elements.
  def sample(n = (none = true), random: Random.default)
    Primitive.attr! :ruby
    len = Primitive.zr_ary_len_m(self)
    rnd = Random.send(:stream_of, random)
    if none
      return nil if len == 0

      # rb_ary_sample draws only for two or more, and reads the element
      # with a bounds check, as the draw may change the Array.
      return Primitive.zr_ary_aref1_m(self, len < 2 ? 0 : Random.send(:limited_for, random, rnd, len - 1))
    end
    n = Primitive.zr_index_operand_m(n)
    raise ArgumentError, +"negative sample number" if n < 0

    # ary_sample: the length after the conversion of n.
    len = Primitive.zr_ary_len_m(self)
    n = len if n > len
    draws = []
    if n <= 10
      i = 0
      while i < n
        draws << Random.send(:limited_for, random, rnd, len - i - 1)
        i += 1
      end
      # A conversion that shrank the Array: the i-th draw past what is left
      # of the new length after i picks samples nothing (ary_sample).
      if Primitive.zr_ary_len_m(self) < len
        len = Primitive.zr_ary_len_m(self)
        return [] if draws.each_with_index.any? { |d, i| d >= len - i }
        n = len if n > len
      end
    end
    case n
    when 0 then return []
    when 1 then return [self[draws[0]]]
    when 2
      i, j = draws
      j += 1 if j >= i
      return [Primitive.zr_ary_aref1_m(self, i), Primitive.zr_ary_aref1_m(self, j)]
    when 3
      i, j, k = draws
      l = j
      g = i
      if j >= i
        l = i
        j += 1
        g = j
      end
      if k >= l
        k += 1
        k += 1 if k >= g
      end
      return [Primitive.zr_ary_aref1_m(self, i), Primitive.zr_ary_aref1_m(self, j), Primitive.zr_ary_aref1_m(self, k)]
    end
    memo_threshold = if len < 2560 then len / 128
                     elsif len < 5120 then len / 64
                     elsif len < 10240 then len / 32
                     else len / 16
                     end
    if n <= 10
      sorted = [draws[0]]
      idx = [draws[0]]
      i = 1
      while i < n
        k = draws[i]
        j = 0
        while j < i
          break if k < sorted[j]

          k += 1
          j += 1
        end
        sorted.insert(j, k)
        idx << k
        i += 1
      end
      return idx.map { |x| Primitive.zr_ary_aref1_m(self, x) }
    end
    if n <= memo_threshold / 2
      picks = Array.new(n) { |i| Random.send(:limited_for, random, rnd, len - i - 1) + i }
      memo = {}
      result = []
      i = 0
      while i < n
        j = picks[i]
        i2 = memo.fetch(i, i)
        j2 = memo.fetch(j, j)
        memo[j] = i2
        result << Primitive.zr_ary_aref1_m(self, j2)
        i += 1
      end
      return result
    end
    return Primitive.zr_ary_sample_many(self, rnd, n) if rnd

    result = Array.new(self)
    i = 0
    while i < n
      j = Random.send(:limited_for, random, nil, len - i - 1) + i
      result[i], result[j] = result[j], result[i]
      i += 1
    end
    result[0, n]
  end
end
