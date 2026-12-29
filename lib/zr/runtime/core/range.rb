# frozen_string_literal: true

# Range: a plain object holding its bounds, with everything else here.
class Range
  include Enumerable

  # A plain Range is frozen from birth; a subclass's instance is not.
  def initialize(low, high, exclude_end = false)
    modify!
    raise ArgumentError, +"bad value for range" if !low.nil? && !high.nil? && (low <=> high).nil?

    bound(low, high, exclude_end ? true : false)
    freeze if instance_of?(Range)
    nil
  end

  def begin = @begin
  def end = @end

  # range_first: a beginless range raises before the count is read, then
  # CRuby counts the arguments itself, and says it wants one. `first(n)`
  # sends `each` by name, as range_first does, and stops at the element
  # after the nth, as first_i does. Two optional parameters and `given`;
  # more go to more_args.
  def first(n = (given = 0; nil), _extra = (given ||= 1; nil))
    Primitive.attr! :sends_each
    Primitive.attr! :more_args
    given ||= 2
    raise RangeError, +"cannot get the first element of beginless range" if @begin.nil?
    return @begin if given == 0
    raise ArgumentError, wrong_arity(2, 1) if given == 2

    n = Primitive.zr_index_operand_m(n)
    raise ArgumentError, +"negative array size (or size too big)" if n < 0
    raise ArgumentError, +"array size too big" if n > Primitive.zr_ary_max_size

    out = Primitive.zr_ary_new_m(n)
    each do |v|
      break if out.size >= n

      out << v
    end
    out
  end

  # Two optional parameters and `given`, the count of arguments, not a
  # rest Array, so a call allocates nothing; min and max do the same.
  # More go to more_args.
  def last(n = (given = 0; nil), extra = (given ||= 1; nil))
    Primitive.attr! :more_args
    given ||= 2
    raise RangeError, +"cannot get the last element of endless range" if @end.nil?
    return @end if given == 0
    # rb_ary_last over the Array of the range, which is made before the
    # count converts.
    unless @end.is_a?(Integer) && (@begin.nil? || @begin.is_a?(Integer)) && Primitive.zr_basic_method_m(self, :each)
      return given == 1 ? to_a.last(n) : to_a.last(n, extra)
    end

    # rb_int_range_last: an Integer end counts back from it, with no begin
    # or an Integer one, and no Array of the whole range, while Range's
    # each is the core's own. An empty range answers [] before it reads
    # its arguments, then the count must be one argument.
    high = @excl ? @end - 1 : @end
    return [] if !@begin.nil? && high < @begin
    raise ArgumentError, +"wrong number of arguments (given 2, expected 1)" if given == 2

    n = Primitive.zr_index_operand_m(n)
    raise ArgumentError, +"negative array size" if n < 0

    low = high - n + 1
    low = @begin if !@begin.nil? && @begin > low
    low > high ? [] : (low..high).to_a
  end

  # range_min: a block goes to Enumerable#min, and a count, nil too, to
  # first, which checks the arity.
  def min(n = (given = 0; nil), extra = (given ||= 1; nil), &block)
    Primitive.attr! :more_args
    given ||= 2
    raise RangeError, +"cannot get the minimum of beginless range" if @begin.nil?
    if block
      raise RangeError, +"cannot get the minimum of endless range with custom comparison method" if @end.nil?

      return given == 0 ? super() : (given == 1 ? super(n) : super(n, extra))
    end
    return given == 1 ? first(n) : first(n, extra) unless given == 0

    c = @end.nil? ? -1 : Primitive.zr_cmpint(@begin <=> @end, @begin, @end)
    c > 0 || (c == 0 && @excl) ? nil : @begin
  end

  # range_max: a block, or an exclusive end that is not a Number, goes to
  # Enumerable#max. A count, nil too, converts to an Integer first, then
  # takes that many values from the end.
  def max(n = (given = 0; nil), extra = (given ||= 1; nil), &block)
    Primitive.attr! :more_args
    given ||= 2
    raise RangeError, +"cannot get the maximum of endless range" if @end.nil?
    if block || (@excl && !@end.is_a?(Numeric))
      raise RangeError, +"cannot get the maximum of beginless range with custom comparison method" if @begin.nil?

      return given == 0 ? super() : (given == 1 ? super(n) : super(n, extra))
    end
    unless given == 0
      raise ArgumentError, +"wrong number of arguments (given 2, expected 1)" if given == 2

      n = Primitive.zr_index_operand_m(n)
      raise ArgumentError, +"negative array size (or size too big)" if n < 0
      raise ArgumentError, +"array size too big" if n > Primitive.zr_ary_max_size

      # The first n of reverse_each, as range_max takes them: a count of
      # zero still starts the walk.
      top = Primitive.zr_ary_new_m(n)
      send(:reverse_each) do |v|
        break if top.size >= n

        top << v
      end
      return top
    end

    c = @begin.nil? ? -1 : Primitive.zr_cmpint(@begin <=> @end, @begin, @end)
    return nil if c > 0
    if @excl
      raise TypeError, +"cannot exclude non Integer end value" unless @end.is_a?(Integer)
      return nil if c == 0
      raise TypeError, +"cannot exclude end value with non Integer begin value" unless @begin.nil? || @begin.is_a?(Integer)

      return @end - 1
    end
    @end
  end

  # The calls of first, last, min, max and clamp with more than two
  # arguments (`Primitive.attr! :more_args`), checked in their order: the
  # bounds first, then the count that the method they go to takes.
  # inject and reduce have Enumerable's count, and Enumerable#find_index
  # takes the one argument of the default.
  def more_args(name, *args, &block)
    Primitive.attr! :hidden
    expected = "1"
    case name
    when :first
      raise RangeError, +"cannot get the first element of beginless range" if @begin.nil?
    when :last
      raise RangeError, +"cannot get the last element of endless range" if @end.nil?

      if @end.is_a?(Integer) && (@begin.nil? || @begin.is_a?(Integer)) && Primitive.zr_basic_method_m(self, :each)
        return [] if !@begin.nil? && (@excl ? @end - 1 : @end) < @begin
      else
        # rb_ary_last over the Array of the range.
        to_a
        expected = "0..1"
      end
    when :min
      raise RangeError, +"cannot get the minimum of beginless range" if @begin.nil?
      if block
        raise RangeError, +"cannot get the minimum of endless range with custom comparison method" if @end.nil?

        expected = "0..1"
      end
    when :max
      raise RangeError, +"cannot get the maximum of endless range" if @end.nil?
      if block || (@excl && !@end.is_a?(Numeric))
        raise RangeError, +"cannot get the maximum of beginless range with custom comparison method" if @begin.nil?

        expected = "0..1"
      end
    when :clamp
      expected = "1..2"
    when :inject, :reduce
      inject_arity(args.size, block)
    end
    raise ArgumentError, "wrong number of arguments (given #{args.size}, expected #{expected})"
  end
  private :more_args

  # range_clamp (ruby 4.1): a new Range of this one's bounds clamped to
  # `min` and `max`, or to the begin and end of a range (rb_range_values,
  # never an ArithmeticSequence). The end stays excluded where the end it
  # took was, and a range wholly past one side is empty. Two optional
  # parameters and `given`; more go to more_args.
  def clamp(min = (given = 0; nil), max = (given ||= 1; nil))
    Primitive.attr! :more_args
    raise ArgumentError, +"wrong number of arguments (given 0, expected 1..2)" if (given ||= 2) == 0

    excl = false
    if given == 1
      range = min.is_a?(Range) ? min : (Primitive.zr_range_duck_m(min) unless Enumerator::ArithmeticSequence === min)
      raise TypeError, "wrong argument type #{conversion_name(min)} (expected Range)" unless range

      min, max, excl = range.send(:bounds)
    end
    raise ArgumentError, +"min argument must be less than or equal to max argument" if !min.nil? && !max.nil? && clamp_cmp(min, max) > 0

    low = @begin
    high = @end
    high_excl = @excl
    low_side = high_side = 0
    unless min.nil?
      if low.nil? || clamp_cmp(low, min) < 0
        low_side = -1
        low = min
      end
      if !high.nil? && clamp_cmp(high, min) < 0
        high_side = -1
        high = min
      end
    end
    unless max.nil?
      if low_side == 0 && !low.nil? && clamp_cmp(low, max) > 0
        low_side = 1
        low = max
      end
      if high_side == 0
        c = high.nil? ? 1 : clamp_cmp(high, max)
        if c > 0
          high_side = 1
          high = max
          high_excl = excl
        elsif c == 0
          high_excl ||= excl
        end
      end
    end
    # The range is wholly outside the bounds.
    high_excl = true if low_side != 0 && low_side == high_side
    high_excl ? (low...high) : (low..high)
  end

  # r_cmp: `a <=> b` as rb_cmpint reads it, which fails for nil.
  def clamp_cmp(a, b)
    Primitive.attr! :hidden
    Primitive.zr_cmpint(a <=> b, a, b)
  end

  def minmax(&block)
    return super if block

    # range_minmax sends both names, which a subclass may define.
    [send(:min), send(:max)]
  end

  def exclude_end? = @excl ? true : false

  def each
    return to_enum(:each) { size } unless block_given?

    v = @begin
    if v.is_a?(Integer) && (@end.nil? || @end.is_a?(Integer))
      if @end.nil?
        while true
          yield v
          v += 1
        end
      end
      last = @excl ? @end - 1 : @end
      while v <= last
        yield v
        v += 1
      end
    elsif v.is_a?(Symbol) && (@end.nil? || @end.is_a?(Symbol))
      Range.new(v.to_s, @end&.to_s, @excl).each { |s| yield s.to_sym }
    elsif (text = String.try_convert(v))
      if @end.nil?
        text.send(:endless_upto) { |s| yield s }
      else
        text.upto(@end, @excl) { |s| yield s }
      end
    else
      # range_each_func: any object that responds to succ walks toward the
      # end while <=> says it has not passed it.
      raise TypeError, "can't iterate from #{v.class}" unless v.respond_to?(:succ)

      if @end.nil?
        while true
          yield v
          v = v.send(:succ)
        end
      end
      if @excl
        while r_less(v, @end) < 0
          yield v
          v = v.send(:succ)
        end
      else
        while (c = r_less(v, @end)) <= 0
          yield v
          break if c == 0

          v = v.send(:succ)
        end
      end
    end
    self
  end

  # r_less: the sign of `a <=> b` as rb_cmpint reads it (-1, 0 or 1), or
  # INT_MAX, which no direction equals, when the two do not compare.
  def r_less(a, b)
    Primitive.attr! :hidden
    c = a <=> b
    return Primitive.zr_cmpint(c, a, b) unless c.nil?
    # OPTIMIZED_CMP compares two Floats with rb_float_cmp, which refuses
    # a NaN.
    return Primitive.zr_cmperr(a, b) if a.is_a?(Float) && b.is_a?(Float)

    2_147_483_647
  end

  # Integer ends count down without an Array, which a beginless range
  # needs; anything else walks the Array.
  def reverse_each(&block)
    # An endless range has no end to start from, also for its size.
    # A beginless range down from an Integer has no end to its walk.
    return to_enum(:reverse_each) { reverse_size } unless block
    raise TypeError, "can't iterate from #{@end.class}" if @end.nil?
    # Only an Integer end counts down, so a beginless range with any
    # other end walks from its begin, which is nil.
    raise TypeError, "can't iterate from #{@begin.class}" if @begin.nil? && !@end.is_a?(Integer)

    if @end.is_a?(Integer) && (@begin.nil? || @begin.is_a?(Integer))
      v = @excl ? @end - 1 : @end
      while @begin.nil? || v >= @begin
        yield v
        v -= 1
      end
      return self
    end

    to_a.reverse.each(&block)
    self
  end

  # range_reverse_size: the count down from the end, which must be one
  # that a walk can start from; the TypeError names the end.
  def reverse_size
    Primitive.attr! :hidden
    cant = -> { raise TypeError, "can't iterate from #{@end.class}" }
    cant.call if @end.nil?
    return @end.is_a?(Numeric) ? size : cant.call if @begin.is_a?(Integer)
    return @end.is_a?(Integer) ? Float::INFINITY : cant.call if @begin.nil?

    cant.call unless @begin.respond_to?(:succ) && !@begin.is_a?(Time)
    nil
  end

  def to_a
    raise RangeError, +"cannot convert endless range to an array" if @end.nil?
    if Primitive.zr_fixnum_p_m(@begin) && Primitive.zr_fixnum_p_m(@end) && Primitive.zr_basic_method_m(self, :each)
      return Primitive.zr_fixnum_range_ary(@begin, @end, @excl)
    end

    super
  end
  alias entries to_a

  def to_set
    raise RangeError, +"cannot convert endless range to a set" if @end.nil?

    super
  end

  # Counted only from an Integer: a Float or nil start cannot iterate,
  # any other start has no size.
  # range_size: a count only from an Integer to a number or to no end.
  # Any other range has none, and one whose begin has no `succ` cannot
  # be counted at all.
  def size
    unless @begin.is_a?(Integer) && (@end.nil? || @end.is_a?(Numeric))
      raise TypeError, "can't iterate from #{@begin.class}" unless @begin.respond_to?(:succ)

      return nil
    end
    return Float::INFINITY if @end.nil?

    n = if @end.is_a?(Float)
          return Float::INFINITY if @end.infinite? && @end > 0

          Enumerator::ArithmeticSequence.for(self, :step, [], {}, @begin, @end, 1, @excl).size
        else
          delta = @end - @begin
          whole = delta.floor
          @excl && whole == delta ? whole : whole + 1
        end
    n < 0 ? 0 : n
  end

  # A range with an open side has an infinite count, which CRuby
  # returns without a walk. An argument or a block counts the members
  # that match, so those walk as Enumerable does.
  def count(*args, &block)
    # enum_count takes one argument at most (rb_scan_args "1").
    raise ArgumentError, wrong_arity(args.size, 1) if args.size > 1
    return super unless args.empty? && !block
    return Float::INFINITY if @begin.nil? || @end.nil?
    return size if @begin.is_a?(Integer)

    super
  end

  # A Range argument is covered as a whole; `===`, include? and
  # member? compare a Range like any other value.
  def cover?(v)
    return covers_range?(v) if v.is_a?(Range)

    covers_value?(v)
  end

  # r_cover_p: `begin <=> v`, then `v <=> end`, each sent once.
  def covers_value?(v)
    Primitive.attr! :hidden
    return false unless @begin.nil? || r_less(@begin, v) <= 0

    @end.nil? || r_less(v, @end) <= (@excl ? -1 : 0)
  end

  # A String range covers single characters by order and walks the rest.
  # range_include_internal: a range of numbers (or of values that
  # convert with to_int) covers; a range of Strings compares single
  # ASCII bytes, else walks; any other range walks, as
  # Enumerable#include? does.
  # range_include_internal: a range of numbers or of Times covers, a range
  # of two Strings compares the Strings, and any other range iterates
  # (Enumerable#include?), except that a beginless and endless range takes
  # any number or Time, and refuses anything else, as does a range with
  # one open end.
  def include?(v)
    if linear?(@begin) || linear?(@end) || Integer.try_convert(@begin) || Integer.try_convert(@end)
      return covers_value?(v)
    end
    unless @begin.is_a?(String) && @end.is_a?(String)
      return true if @begin.nil? && @end.nil? && linear?(v)
      raise TypeError, +"cannot determine inclusion in beginless/endless ranges" if @begin.nil? || @end.nil?

      return super
    end

    v = String.try_convert(v)
    return false if v.nil?

    if @begin.bytesize == 1 && @end.bytesize == 1 && @begin.ascii_only? && @end.ascii_only?
      return false unless v.bytesize == 1
      return covers_value?(v) if v.ascii_only?
    end
    each { |x| return true if x == v }
    false
  end

  # linear_object_p: a number, or a Time.
  def linear?(value)
    Primitive.attr! :hidden
    value.is_a?(Numeric) || value.is_a?(Time)
  end
  alias member? include?
  def ===(v) = covers_value?(v)

  def step(*args, &block)
    raise ArgumentError, wrong_arity(args.size, 0..1) if args.size > 1

    stride(args, :step, &block)
  end

  def %(n, &block) = stride([n], :%, &block)

  # range_step, which `%` shares: a numeric range with a numeric step
  # and no block is an ArithmeticSequence, a beginless one among them;
  # every other walk adds the step to each value in turn.
  def stride(args, name, &block)
    Primitive.attr! :hidden
    textual = @begin.is_a?(String) || @begin.is_a?(Symbol)
    if args.empty? && !(@begin.is_a?(Numeric) || textual || (@begin.nil? && @end.is_a?(Numeric)))
      raise ArgumentError, +"step is required for non-numeric ranges"
    end

    n = args.empty? ? 1 : args[0]
    numeric = n.is_a?(Numeric)
    raise ArgumentError, +"step can't be 0" if numeric && @begin.is_a?(Numeric) && Primitive.zr_rb_equal(n, 0)

    sequence = numeric && ((@begin.is_a?(Numeric) && (@end.nil? || @end.is_a?(Numeric))) || (@begin.nil? && @end.is_a?(Numeric)))
    return Enumerator::ArithmeticSequence.for(self, name, args, {}, @begin, @end, n, @excl) if sequence && !block
    return stepped(n, name, &block) if textual
    raise ArgumentError, +"#step for non-numeric beginless ranges is meaningless" if @begin.nil? && !block
    raise ArgumentError, +"#step iteration for beginless ranges is meaningless" if @begin.nil?
    return added(n, name, &block) unless sequence
    return fixnum_step(n, &block) if Primitive.zr_fixnum_p_m(@begin) && Primitive.zr_fixnum_p_m(n) && (@end.nil? || Primitive.zr_fixnum_p_m(@end))

    Enumerator::ArithmeticSequence.for(self, name, args, {}, @begin, @end, n, @excl).each(&block)
    self
  end

  # range_step's fixnum walk, which adds and compares in C.
  def fixnum_step(unit)
    Primitive.attr! :hidden
    i = @begin
    if @end.nil?
      while true
        yield i
        i += unit
      end
    end
    if unit < 0
      last = @excl ? @end : @end - 1
      while i > last
        yield i
        i += unit
      end
    else
      last = @excl ? @end : @end + 1
      while i < last
        yield i
        i += unit
      end
    end
    self
  end

  # A step of any kind: each value is the last plus the step, until
  # the end, as range_step walks with `<=>` and `+` alone. A negative
  # numeric step walks back; otherwise the first step must go the way
  # from begin to end, or nothing is yielded.
  def added(n, name)
    Primitive.attr! :hidden
    return to_enum(name, n) unless block_given?
    raise ArgumentError, +"#step iteration for beginless ranges is meaningless" if @begin.nil?

    v = @begin
    if @end.nil?
      while true
        yield v
        v = v.__send__(:+, n)
      end
    elsif @begin.is_a?(Numeric) && n.is_a?(Numeric) && r_less(n, 0) < 0
      while (c = r_less(@end, v)) < 0 || (c.zero? && !@excl)
        yield v
        break if c.zero?

        v = v.__send__(:+, n)
      end
    elsif (dir = r_less(@begin, @end)).zero?
      yield v unless @excl
    elsif dir == r_less(@begin, @begin.__send__(:+, n))
      while (c = r_less(v, @end)) == dir || (c.zero? && !@excl)
        yield v
        break if c.zero?

        v = v.__send__(:+, n)
      end
    end
    self
  end

  # Every `n`th element of a String or Symbol range, by succ, as
  # range_step's step_i counts: down from one, so the begin comes first,
  # then again from `n`. A step of zero or less never counts down to zero
  # again, so the walk yields the begin alone and goes on to the end.
  def stepped(n, name, &block)
    Primitive.attr! :hidden
    return added(n, name, &block) unless Primitive.zr_fixnum_p_m(n)
    return to_enum(name, n) unless block

    # check_step_domain
    raise ArgumentError, "step can't be #{n == 0 ? "0" : "negative"}" if n <= 0

    left = 1
    each do |v|
      left -= 1
      next unless left == 0

      left = n
      yield v
    end
    self
  end

  # range_eq: a pair of ranges met again inside their own comparison is
  # equal (rb_exec_recursive_paired), so a range that holds itself ends.
  def ==(other)
    return true if equal?(other)
    return false unless other.is_a?(Range)
    return true if Primitive.zr_recursive_enter_paired(self, other, :==)

    begin
      @begin == field(other, 0) && @end == field(other, 1) && @excl == field(other, 2)
    ensure
      Primitive.zr_recursive_leave(self, :==)
    end
  end

  # Whether some value lies in both ranges; an empty range overlaps
  # nothing.
  # range_overlap, over both ranges' own bounds: a subclass's begin and
  # end are not called.
  def overlap?(other)
    raise TypeError, "wrong argument type #{Primitive.zr_real_class(other)} (expected Range)" unless other.is_a?(Range)

    other_begin, other_end, other_excl = other.send(:bounds)
    return false if empty_region?(@begin, other_end, other_excl)
    return false if empty_region?(other_begin, @end, @excl)

    if !@begin.nil? && !other_begin.nil?
      c = @begin <=> other_begin
      return false if c.nil?
      return true if Primitive.zr_cmpint(c, @begin, other_begin) == 0
    elsif @begin.nil? && !@end.nil? && other_begin.nil? && !other_end.nil?
      return !(@end <=> other_end).nil?
    end
    return false if empty_region?(@begin, @end, @excl)

    !empty_region?(other_begin, other_end, other_excl)
  end

  def bsearch(&block)
    # range_bsearch refuses ends it cannot search, block or not, and a
    # Range with no end at all.
    if (@begin.nil? && @end.nil?) || ![@begin, @end].all? { |e| e.nil? || e.is_a?(Integer) || e.is_a?(Float) }
      raise TypeError, "can't do binary search for #{@begin.class}"
    end
    return to_enum(:bsearch) unless block
    return float_bsearch(&block) if @begin.is_a?(Float) || @end.is_a?(Float)
    raise TypeError, "can't do binary search for #{@begin.class}" unless (@begin.nil? || @begin.is_a?(Integer)) && (@end.nil? || @end.is_a?(Integer))

    low = @begin
    high = @end.nil? ? nil : (@excl ? @end - 1 : @end)
    if high.nil?
      span = 1
      span *= 2 until bsearch_hit?(yield(low + span))
      high = low + span
    elsif low.nil?
      span = 1
      span *= 2 while bsearch_hit?(yield(high - span))
      low = high - span
    end
    found = nil
    while low <= high
      mid = low + (high - low) / 2
      answer = yield(mid)
      case answer
      when true
        found = mid
        high = mid - 1
      when false, nil
        low = mid + 1
      when Numeric
        return mid if answer == 0

        answer < 0 ? high = mid - 1 : low = mid + 1
      else
        raise TypeError, "wrong argument type #{answer.class} (must be numeric, true, false or nil)"
      end
    end
    found
  end

  def eql?(other)
    return true if equal?(other)
    return false unless other.is_a?(Range)
    return true if Primitive.zr_recursive_enter_paired(self, other, :eql?)

    begin
      @begin.eql?(field(other, 0)) && @end.eql?(field(other, 1)) && @excl == field(other, 2)
    ensure
      Primitive.zr_recursive_leave(self, :eql?)
    end
  end

  def hash = [@begin, @end, @excl].hash

  private

  # CRuby's r_cover_range_p: `v` must start inside and end no later,
  # an exclusive end short of an inclusive one by at least one value.
  def covers_range?(v)
    Primitive.attr! :hidden
    return false if !@end.nil? && v.end.nil?
    return false if !@begin.nil? && v.begin.nil?
    return false if !v.begin.nil? && !v.end.nil? && r_less(v.begin, v.end) > (v.exclude_end? ? -1 : 0)
    return false if !v.begin.nil? && !cover?(v.begin)

    # Two ends that do not compare: no cover.
    if !@end.nil? && !v.end.nil?
      c = @end <=> v.end
      return false if c.nil?

      cmp_end = Primitive.zr_cmpint(c, @end, v.end)
    else
      cmp_end = r_less(@end, v.end)
    end
    return cmp_end >= 0 if @excl == v.exclude_end?
    return cmp_end > 0 if @excl
    return true if cmp_end >= 0

    v_max = begin
      v.send(:max)
    rescue TypeError
      nil
    end
    return false if v_max.nil?

    r_less(@end, v_max) >= 0
  end

  def bounds
    Primitive.attr! :hidden
    [@begin, @end, @excl]
  end

  # empty_region_p: no value lies from `low` to `high`.
  def empty_region?(low, high, excl)
    Primitive.attr! :hidden
    return false if low.nil? || high.nil?

    less = r_less(low, high)
    less > 0 || (excl && less == 0)
  end

  def bsearch_hit?(answer)
    Primitive.attr! :hidden
    answer == true || (answer.is_a?(Numeric) && answer <= 0)
  end

  # Bisection over the order the double bits give, so each step halves
  # the doubles left, not the span. An open end is an infinity.
  def float_bsearch
    Primitive.attr! :hidden
    first = @begin.nil? ? -Float::INFINITY : @begin.to_f
    last = @end.nil? ? Float::INFINITY : @end.to_f
    return nil if first > last || (@excl && first == last)

    low = float_order(first)
    high = float_order(last) - (@excl ? 1 : 0)
    found = nil
    while low <= high
      mid = low + (high - low) / 2
      answer = yield(float_of_order(mid))
      case answer
      when true
        found = mid
        high = mid - 1
      when false, nil
        low = mid + 1
      when Numeric
        return float_of_order(mid) if answer == 0

        answer < 0 ? high = mid - 1 : low = mid + 1
      else
        raise TypeError, "wrong argument type #{answer.class} (must be numeric, true, false or nil)"
      end
    end
    found.nil? ? nil : float_of_order(found)
  end

  # Doubles in ascending order as integers: the bits of a positive one,
  # the bits of a negative one mirrored below zero.
  def float_order(f)
    Primitive.attr! :hidden
    low, high = Primitive.zr_float_halves(f)
    bits = (high << 32) | low
    bits < (1 << 63) ? bits : -(bits - (1 << 63))
  end

  def float_of_order(n)
    Primitive.attr! :hidden
    bits = n >= 0 ? n : (1 << 63) - n
    Primitive.zr_float_of_halves(bits & 0xffff_ffff, bits >> 32)
  end

  public

  # Each end as rb_obj_as_string writes it, joined in the encoding of
  # the beginning's text.
  def to_s = Primitive.zr_obj_as_string(@begin).dup << dots << Primitive.zr_obj_as_string(@end)

  # An endless or beginless range leaves that side blank; only a range
  # with neither end spells its nils. A blank beginning is an empty
  # binary String, as inspect_range starts one.
  # A range inside its own inspect shows as `(... .. ...)`.
  def inspect
    return +"(... #{dots} ...)" if Primitive.zr_recursive_enter(self, :inspect)

    begin
      text = @begin.nil? && !@end.nil? ? String.new : Primitive.zr_inspect(@begin).dup
      text << dots
      text << Primitive.zr_inspect(@end) unless @end.nil? && !@begin.nil?
      text
    ensure
      Primitive.zr_recursive_leave(self, :inspect)
    end
  end

  private

  def dots
    Primitive.attr! :hidden
    @excl ? +"..." : +".."
  end

  # What `dup` and `clone` fill a copy with: the other Range's bounds.
  def initialize_copy(other)
    modify!
    raise TypeError, +"initialize_copy should take same class object" unless Primitive.zr_real_class(other).equal?(Primitive.zr_real_class(self))

    bound(field(other, 0), field(other, 1), field(other, 2))
    self
  end

  # rb_range_modify: a Range is set once, and a frozen one never.
  def modify!
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if frozen?
    raise NameError.new(+"'initialize' called twice", :initialize, receiver: self) if Primitive.zr_hidden_get(self, :__built__)
  end

  # A field of another Range, as range.c reads RANGE_BEG, RANGE_END and
  # RANGE_EXCL: the `begin` that a subclass writes never runs.
  FIELDS = [instance_method(:begin), instance_method(:end), instance_method(:exclude_end?)].freeze
  private_constant :FIELDS

  def field(other, at)
    Primitive.attr! :hidden
    if Primitive.zr_real_class(other).equal?(Range)
      return at == 0 ? other.begin : at == 1 ? other.end : other.exclude_end?
    end

    FIELDS[at].bind_call(other)
  end

  def bound(low, high, exclude_end)
    Primitive.attr! :hidden
    @begin = low
    @end = high
    @excl = exclude_end
    Primitive.zr_hidden_set(self, :__built__, true)
  end

  # The bounds of a Range that Marshal built from a struct record, which
  # holds no excl: the Range is still to be initialized.
  def seat_bounds(low, high)
    Primitive.attr! :hidden
    @begin = low
    @end = high
  end
end
