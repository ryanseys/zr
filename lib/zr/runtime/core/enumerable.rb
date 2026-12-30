# frozen_string_literal: true

# Enumerable over `each`, in the shape of CRuby's C implementation: a
# block passed on to `each`, whose yields are the element, packed into
# an Array when there are several values. Each such block returns nil,
# so an `each` that stops on a truthy return value (as `find_index`
# does) sees every element.
module Enumerable
  def map(&blk)
    return to_enum(:map) { enumerable_size } unless blk

    Primitive.zr_enum_collect(self, nil, blk)
  end

  def select(&block)
    return to_enum(__callee__) { enumerable_size } unless block_given?

    out = []
    Primitive.zr_enum_each(self, nil) do |x, many|
      out << x if Primitive.zr_yield_packed(block, x, many)
      nil
    end
    out
  end

  def reject(&block)
    return to_enum(:reject) { enumerable_size } unless block_given?

    out = []
    Primitive.zr_enum_each(self, nil) do |x, many|
      out << x unless Primitive.zr_yield_packed(block, x, many)
      nil
    end
    out
  end

  # filter_map and the other iterators that yield with rb_yield_values2
  # give the block each step's values as `each` gave them.
  def filter_map(&blk)
    return to_enum(:filter_map) { enumerable_size } unless blk

    out = []
    Primitive.zr_enum_each_values(self, nil, blk) do |_, v|
      out << v if v
      nil
    end
    out
  end

  def find(ifnone = (omitted = true; nil), &blk)
    return to_enum(__callee__, *([ifnone] unless omitted)) unless blk

    Primitive.zr_enum_each_asked(self, nil, blk) do |x, hit|
      return x if hit
      nil
    end
    ifnone&.call
  end

  def any?(pattern = (bare = true; nil), &blk)
    # rb_warn: a pattern and a block, and the block is not used.
    Primitive.zr_warn_here_m("given block not used") if blk && !bare
    if !bare
      Primitive.zr_enum_each(self, nil) do |x|
        return true if pattern === x
        nil
      end
    elsif blk
      Primitive.zr_enum_each_values(self, nil, blk) do |_, hit|
        return true if hit
        nil
      end
    else
      Primitive.zr_enum_each(self, nil) do |x|
        return true if x
        nil
      end
    end
    false
  end

  def all?(pattern = (bare = true; nil), &blk)
    # rb_warn: a pattern and a block, and the block is not used.
    Primitive.zr_warn_here_m("given block not used") if blk && !bare
    if !bare
      Primitive.zr_enum_each(self, nil) do |x|
        return false unless pattern === x
        nil
      end
    elsif blk
      Primitive.zr_enum_each_values(self, nil, blk) do |_, hit|
        return false unless hit
        nil
      end
    else
      Primitive.zr_enum_each(self, nil) do |x|
        return false unless x
        nil
      end
    end
    true
  end

  def none?(pattern = (bare = true; nil), &blk)
    # rb_warn: a pattern and a block, and the block is not used.
    Primitive.zr_warn_here_m("given block not used") if blk && !bare
    if !bare
      Primitive.zr_enum_each(self, nil) do |x|
        return false if pattern === x
        nil
      end
    elsif blk
      Primitive.zr_enum_each_values(self, nil, blk) do |_, hit|
        return false if hit
        nil
      end
    else
      Primitive.zr_enum_each(self, nil) do |x|
        return false if x
        nil
      end
    end
    true
  end

  # With an argument, CRuby takes exactly one (rb_scan_args "1"), so a
  # second says "expected 1". A second optional parameter catches it
  # with no rest Array on each call.
  def count(item = (none = true), _extra = (one = true), &blk)
    raise ArgumentError, +"wrong number of arguments (given 2, expected 1)" unless one
    Primitive.zr_warn_here_m("given block not used") if blk && !none
    n = 0
    if !none
      Primitive.zr_enum_each(self, nil) do |x|
        n += 1 if Primitive.zr_rb_equal(x, item)
        nil
      end
    elsif blk
      Primitive.zr_enum_each_values(self, nil, blk) do |_, hit|
        n += 1 if hit
        nil
      end
    else
      Primitive.zr_enum_each(self, nil) do |_x|
        n += 1
        nil
      end
    end
    n
  end

  def sort(&blk)
    out = []
    Primitive.zr_enum_each(self, nil) do |x|
      out << x
      nil
    end
    Primitive.zr_ary_sort_copy(out, blk)
  end

  def sort_by(&block)
    return to_enum(:sort_by) { enumerable_size } unless block_given?

    pairs = []
    # A continuation that brings the block back after the end raises.
    done = [false]
    Primitive.zr_enum_each(self, nil) do |x, many|
      key = Primitive.zr_yield_packed(block, x, many)
      raise RuntimeError, +"sort_by reentered" if done[0]

      pairs << key << x
      nil
    end
    sorted = Primitive.zr_sort_by(pairs)
    done[0] = true
    sorted
  end

  def take_while(&blk)
    return to_enum(:take_while) unless blk

    out = []
    Primitive.zr_enum_each_values(self, nil, blk) do |x, kept|
      return out unless kept

      out << x
      nil
    end
    out
  end

  def drop_while(&block)
    return to_enum(:drop_while) unless block_given?

    out = []
    dropping = true
    Primitive.zr_enum_each(self, nil) do |x, many|
      dropping = false if dropping && !Primitive.zr_yield_packed(block, x, many)
      out << x unless dropping
      nil
    end
    out
  end

  def each_with_object(memo)
    return to_enum(:each_with_object, memo) { enumerable_size } unless block_given?

    Primitive.zr_enum_each(self, nil) { |x| yield(x, memo) }
    memo
  end

  def flat_map(&blk)
    return to_enum(__callee__) { enumerable_size } unless blk

    out = []
    Primitive.zr_enum_each_values(self, nil, blk) do |_, v|
      # flat_map_i: rb_check_array_type, so to_ary counts and nil appends.
      array = v.is_a?(Array) ? v : Array.try_convert(v)
      array ? Primitive.zr_ary_append(out, array) : out << v
      nil
    end
    out
  end

  # Its own body, as CRuby binds both names to one function: a subclass's
  # flat_map is not called, and an Enumerator made from it names
  # `collect_concat`.
  def collect_concat(&blk)
    return to_enum(:collect_concat) { enumerable_size } unless blk

    out = []
    Primitive.zr_enum_each_values(self, nil, blk) do |_, v|
      # flat_map_i: rb_check_array_type, so to_ary counts and nil appends.
      array = v.is_a?(Array) ? v : Array.try_convert(v)
      array ? Primitive.zr_ary_append(out, array) : out << v
      nil
    end
    out
  end

  def group_by(&block)
    return to_enum(:group_by) { enumerable_size } unless block_given?

    out = {}
    Primitive.zr_enum_each(self, nil) do |x, many|
      k = Primitive.zr_yield_packed(block, x, many)
      (out[k] ||= []) << x
      nil
    end
    out
  end

  def partition(&block)
    return to_enum(:partition) { enumerable_size } unless block_given?

    yes = []
    no = []
    Primitive.zr_enum_each(self, nil) do |x, many|
      (Primitive.zr_yield_packed(block, x, many) ? yes : no) << x
      nil
    end
    [yes, no]
  end

  # The count that an enumerator reports: the receiver's own, so an
  # endless source returns it without being walked. A receiver with no
  # size, or one whose size is unknown, leaves the enumerator's unknown
  # too. `enum_size` calls rb_check_funcall, which calls a method that the
  # receiver keeps private, and takes its return value as it is.
  # rb_check_funcall(obj, id_size), whose call TracePoint hears.
  def enumerable_size
    Primitive.attr! :hidden
    respond_to?(:size, true) ? Primitive.zr_funcall0_m(self, :size) : nil
  end

  # What a cycle counts: nothing when the receiver counts nothing or
  # has no count to give; infinity when no round count was given;
  # otherwise the given rounds (a round count of zero or less is none).
  def cycle_size(rounds, endless)
    Primitive.attr! :hidden
    # enum_cycle_size: the count converts before the size is asked for.
    rounds = Primitive.zr_index_operand_m(rounds) unless endless || rounds.nil?
    total = enumerable_size
    return total if total.nil? || total == 0
    return Float::INFINITY if endless || rounds.nil?

    rounds <= 0 ? 0 : total * rounds
  end

  def each_cons(given)
    n = Primitive.zr_index_operand_m(given)
    raise ArgumentError, +"invalid size" if n <= 0
    return to_enum(:each_cons, given) { (total = enumerable_size) && [total + (1 - n), 0].max } unless block_given?
    # enum_size_over_p: a source that says it is shorter than a window
    # is not walked.
    total = enumerable_size
    return self if total.is_a?(Integer) && total < n

    window = []
    Primitive.zr_enum_each(self, nil) do |x|
      window.shift if window.size == n
      window << x
      window.size == n ? yield(Primitive.zr_ary_copy(window)) : nil
    end
    self
  end

  def each_slice(given)
    n = Primitive.zr_index_operand_m(given)
    raise ArgumentError, +"invalid slice size" if n <= 0
    return to_enum(:each_slice, given) { (total = enumerable_size) && (total + n - 1) / n } unless block_given?

    # limit_by_enum_size reads the size to reserve a slice's room.
    enumerable_size

    slice = []
    Primitive.zr_enum_each(self, nil) do |x|
      slice << x
      if slice.size == n
        given = yield(slice)
        slice = []
        given
      end
    end
    yield slice unless slice.empty?
    self
  end

  def each_entry(*args, &block)    return to_enum(:each_entry, *args) { enumerable_size } unless block_given?

    Primitive.zr_enum_each(self, args) do |x, many|
      Primitive.zr_yield_packed(block, x, many)
      nil
    end
    self
  end

  def min_by(n = (no_count = true; nil), &block)
    return to_enum(:min_by, *([n] unless no_count)) { enumerable_size } unless block
    return nmin_run(n, true, false, block, false) unless n.nil?

    best = nil
    key = nil
    first = true
    Primitive.zr_enum_each(self, nil) do |x, many|
      k = Primitive.zr_yield_packed(block, x, many)
      if first || compared(k, key) < 0
        best = x
        key = k
        first = false
      end
      nil
    end
    best
  end

  def max_by(n = (no_count = true; nil), &block)
    return to_enum(:max_by, *([n] unless no_count)) { enumerable_size } unless block
    return nmin_run(n, true, true, block, false) unless n.nil?

    best = nil
    key = nil
    first = true
    Primitive.zr_enum_each(self, nil) do |x, many|
      k = Primitive.zr_yield_packed(block, x, many)
      if first || compared(k, key) > 0
        best = x
        key = k
        first = false
      end
      nil
    end
    best
  end

  # CRuby's rb_nmin_run, behind min(n), max(n), min_by(n) and
  # max_by(n): a buffer of 4n rows that quickselect cuts back to n each
  # time it fills, the last pivot kept as a limit an element must beat
  # to be buffered at all, and the survivors sorted at the end. Among
  # equal keys it is quickselect that picks which rows survive, so this
  # keeps CRuby's choice, not merely its order. A row is the element,
  # or in `by` mode its key and the element.
  def nmin_run(num, by, rev, block, ary)
    Primitive.attr! :hidden
    n = Primitive.zr_index_operand_m(num)
    raise ArgumentError, "negative size (#{n})" if n < 0
    return [] if n == 0
    raise ArgumentError, +"too big size" if (((1 << 63) - 1) / 4 / (by ? 2 : 1)) < n

    # OPTIMIZED_CMP, or the block's return value, read as rb_cmpint reads
    # it. A continuation can bring the block or a program's `<=>` back
    # after the end (cmpint_reenter_check).
    done = [false]
    cmp = lambda do |a, b|
      order = Primitive.zr_cmpint(by || block.nil? ? (a <=> b) : block.call(a, b), a, b)
      raise RuntimeError, "#{rev ? 'max' : 'min'}#{'_by' if by} reentered" if done[0] && !(by && Primitive.zr_fixnum_p_m(a))

      order
    end
    bufmax = n * 4
    buf = []
    curlen = 0
    limit = nil
    limited = false

    filter = lambda do
      next if curlen <= n

      left = 0
      right = curlen - 1
      store_index = 0
      while true
        pivot_index = left + ((right - left) / 2)
        num_pivots = 1
        buf[pivot_index], buf[right] = buf[right], buf[pivot_index]
        pivot_index = right
        store_index = left
        i = left
        while i <= right - num_pivots
          c = cmp.(by ? buf[i][0] : buf[i], by ? buf[pivot_index][0] : buf[pivot_index])
          c = -c if rev
          if c == 0
            buf[i], buf[right - num_pivots] = buf[right - num_pivots], buf[i]
            num_pivots += 1
            next
          end
          if c < 0
            buf[i], buf[store_index] = buf[store_index], buf[i]
            store_index += 1
          end
          i += 1
        end
        j = store_index
        i = right
        while right - num_pivots < i
          break if i <= j

          buf[j], buf[i] = buf[i], buf[j]
          j += 1
          i -= 1
        end
        break if store_index <= n && n <= store_index + num_pivots

        if n < store_index
          right = store_index - 1
        else
          left = store_index + num_pivots
        end
      end
      limit = by ? buf[store_index][0] : buf[store_index]
      limited = true
      curlen = n
      buf.pop(buf.size - n)
    end

    add = lambda do |x|
      cmpv = by ? block.call(x) : x
      if limited
        c = cmp.(cmpv, limit)
        c = -c if rev
        next if c >= 0
      end
      next if done[0]

      buf << (by ? [cmpv, x] : x)
      curlen += 1
      filter.call if curlen == bufmax
    end

    if ary
      i = 0
      while i < size
        add.call(self[i])
        i += 1
      end
    else
      Primitive.zr_enum_each(self, nil) do |x|
        add.call(x)
        nil
      end
    end
    filter.call
    result = if by
               Primitive.zr_ary_sort_copy(buf, ->(a, b) { cmp.(a[0], b[0]) }).map { |row| row[1] }
             else
               Primitive.zr_ary_sort_copy(buf, ->(a, b) { cmp.(a, b) })
             end
    done[0] = true
    rev ? result.reverse : result
  end

  # rb_nmin_run converts and checks a count before `each` runs, and a
  # count of zero runs nothing.
  def min(n = nil, &blk)
    return blk ? elements.min(&blk) : extreme(-1) if n.nil?

    n = nmin_count(n)
    n == 0 ? [] : elements.min(n, &blk)
  end

  def max(n = nil, &blk)
    return blk ? elements.max(&blk) : extreme(1) if n.nil?

    n = nmin_count(n)
    n == 0 ? [] : elements.max(n, &blk)
  end

  # min_i and max_i: each element against the best so far, as
  # OPTIMIZED_CMP(i, best) compares them, so the new element is the
  # receiver of `<=>` (Array#min and #max send it to the best).
  def extreme(sign)
    Primitive.attr! :hidden
    found = false
    best = nil
    Primitive.zr_enum_each(self, []) do |x|
      if found
        best = x if Primitive.zr_cmpint(x <=> best, x, best) * sign > 0
      else
        found = true
        best = x
      end
      nil
    end
    best
  end
  private :extreme

  def nmin_count(n)
    Primitive.attr! :hidden
    n = Primitive.zr_index_operand_m(n)
    raise ArgumentError, "negative size (#{n})" if n < 0

    n
  end
  private :nmin_count

  # What `each` yields, gathered as enum_to_a gathers it: a subclass's
  # own `to_a` is not called.
  def elements(*args, **kwargs)
    Primitive.attr! :hidden
    out = []
    # enum_to_a passes the keywords it was given on to each.
    unless kwargs.empty?
      __send__(:each, *args, **kwargs) { |*x| out << (x.size > 1 ? x : x[0]) }
      return out
    end
    Primitive.zr_enum_each(self, args) do |x|
      out << x
      nil
    end
    out
  end

  # One pass, as CRuby makes it: the elements in pairs, each pair
  # ordered once, then its low against the low so far and its high
  # against the high.
  def minmax(&block)
    low = nil
    high = nil
    held = nil
    pending = false
    seen = false
    Primitive.zr_enum_each(self, nil) do |x|
      unless pending
        held = x
        pending = true
        next
      end
      pending = false
      a = held
      b = x
      a, b = b, a if compared(a, b, block) > 0
      if seen
        low = a if compared(a, low, block) < 0
        high = b if compared(b, high, block) > 0
      else
        low = a
        high = b
        seen = true
      end
      nil
    end
    if pending && seen
      low = held if compared(held, low, block) < 0
      high = held if compared(held, high, block) > 0
    elsif pending
      low = held
      high = held
    end
    [low, high]
  end

  # The sign of `a <=> b`, or of what `block` returns when given; nil
  # fails as ruby's comparison does.
  def compared(a, b, block = nil)
    Primitive.attr! :hidden
    Primitive.zr_cmpint(block ? block.call(a, b) : (a <=> b), a, b)
  end

  def one?(pattern = (bare = true; nil), &blk)
    # rb_warn: a pattern and a block, and the block is not used.
    Primitive.zr_warn_here_m("given block not used") if blk && !bare
    # A second match ends the walk, as one_iter_i breaks.
    seen = 0
    if !bare
      Primitive.zr_enum_each(self, nil) do |x|
        return false if pattern === x && (seen += 1) > 1
        nil
      end
    elsif blk
      Primitive.zr_enum_each_values(self, nil, blk) do |_, hit|
        return false if hit && (seen += 1) > 1
        nil
      end
    else
      Primitive.zr_enum_each(self, nil) do |x|
        return false if x && (seen += 1) > 1
        nil
      end
    end
    seen == 1
  end

  # enum_tally: a given Hash, nil included, must convert.
  def tally(counts = (none = true; nil))
    unless none
      counts = Primitive.zr_convert_type(counts, Hash, :to_hash)
      Primitive.zr_frozen_error(counts) if counts.frozen?

      Primitive.zr_enum_each(self, nil) do |x|
        # The Hash's default value or proc does not count.
        counts[x] = counts.fetch(x, 0) + 1
        nil
      end
      return counts
    end
    out = {}
    Primitive.zr_enum_each(self, nil) do |x|
      out[x] = (out[x] || 0) + 1
      nil
    end
    out
  end

  # enum_zip: arguments that all convert with to_ary zip as Arrays; else
  # each must respond to each, and is read through to_enum(:each) and
  # next, nil once it ends.
  def zip(*others, &block)
    arrays = others.map { |other| Array.try_convert(other) }
    if arrays.all?
      rows = elements.zip(*arrays)
      return rows unless block

      # zip_ary: each row goes to the block as enum_yield_array gives it.
      rows.each { |row| Primitive.zr_yield_packed(block, row, row.size > 1) }
      return nil
    end

    enums = others.map do |other|
      raise TypeError, "wrong argument type #{other.class} (must respond to :each)" unless other.respond_to?(:each)

      # By name, as rb_funcallv sends it: a program may define its own.
      other.__send__(:to_enum, :each)
    end
    ended = Array.new(enums.size, false)
    out = block ? nil : []
    Primitive.zr_enum_each(self, nil) do |x|
      row = [x]
      enums.each_with_index do |e, i|
        value = nil
        unless ended[i]
          begin
            value = e.next
          rescue StopIteration
            ended[i] = true
          end
        end
        row << value
      end
      block ? Primitive.zr_yield_packed(block, row, row.size > 1) : out << row
      nil
    end
    out
  end

  def take(n)
    n = Primitive.zr_index_operand_m(n)
    raise ArgumentError, +"attempt to take negative size" if n < 0
    raise ArgumentError, +"array size too big" if n > Primitive.zr_ary_max_size

    out = Primitive.zr_ary_new_m(n)
    return out if n == 0

    Primitive.zr_enum_each(self, nil) do |x|
      out << x
      break if out.size >= n
      nil
    end
    out
  end

  def drop(n)
    n = Primitive.zr_index_operand_m(n)
    raise ArgumentError, +"attempt to drop negative size" if n < 0

    out = []
    i = 0
    Primitive.zr_enum_each(self, nil) do |x|
      out << x if i >= n
      i += 1
      nil
    end
    out
  end

  # More than one argument goes to more_args.
  def find_index(v = (omitted = true; nil), &blk)
    Primitive.attr! :more_args
    return to_enum(:find_index) if omitted && !blk

    Primitive.zr_warn_here_m("given block not used") if blk && !omitted

    i = 0
    if omitted
      Primitive.zr_enum_each_values(self, nil, blk) do |_, hit|
        return i if hit

        i += 1
        nil
      end
      return nil
    end
    Primitive.zr_enum_each(self, nil) do |x|
      return i if Primitive.zr_rb_equal(x, v)

      i += 1
      nil
    end
    nil
  end

  # With a block, the block's value of each step's values is the key, and
  # the first step with each key stays, as uniq_iter does.
  def uniq(&block)
    return elements.uniq unless block

    seen = {}
    out = []
    Primitive.zr_enum_each_values(self, nil, block) do |x, key|
      unless seen.key?(key)
        seen[key] = true
        out << x
      end
      nil
    end
    out
  end

  # `to_a` again, under its own name: a class's own `to_a` does not
  # change it, as CRuby defines both from one function.
  def entries(...) = elements(...)

  def first(n = (none = true))
    if none
      # The block breaks out, as first_i calls rb_iter_break: a call of the
      # block after `first` ends raises "unexpected break".
      found = nil
      Primitive.zr_enum_each(self, nil) do |x|
        found = x
        break
      end
      return found
    end

    n = Primitive.zr_index_operand_m(n)
    raise ArgumentError, +"attempt to take negative size" if n < 0
    raise ArgumentError, +"array size too big" if n > Primitive.zr_ary_max_size

    out = Primitive.zr_ary_new_m(n)
    return out if n == 0

    Primitive.zr_enum_each(self, nil) do |x|
      out << x
      break if out.size >= n
      nil
    end
    out
  end

  def to_a(*args, **kwargs)
    out = []
    # enum_to_a passes the keywords it was given on to each.
    unless kwargs.empty?
      __send__(:each, *args, **kwargs) { |*x| out << (x.size > 1 ? x : x[0]) }
      return out
    end
    Primitive.zr_enum_each(self, args) do |x|
      out << x
      nil
    end
    out
  end

  def include?(target)
    Primitive.zr_enum_each(self, nil) do |x|
      return true if Primitive.zr_rb_equal(x, target)
      nil
    end
    false
  end

  def each_with_index(*args)
    return to_enum(:each_with_index, *args) { enumerable_size } unless block_given?
    # An Array that walks as Array does is walked by index, through a
    # block of this frame's own that yields on. A named `&block`
    # parameter costs a Proc per call here, even when the method only
    # passes the block on, and the compiler calls this 8.8 million times
    # in one cold runtime build.
    return Primitive.zr_ary_each_with_index_m(self) { |x, i| yield(x, i) } if args.empty? && Primitive.zr_ary_plain_each_p(self)

    i = -1
    Primitive.zr_enum_each(self, args) { |x| yield(x, i += 1) }
    self
  end

  # Two optional parameters and `given`, the count of arguments, not a
  # rest Array; more go to more_args.
  def inject(init = (given = 0; nil), op = (given ||= 1; nil), &block)
    Primitive.attr! :more_args
    injected(given || 2, init, op, block)
  end

  def reduce(init = (given = 0; nil), op = (given ||= 1; nil), &block)
    Primitive.attr! :more_args
    injected(given || 2, init, op, block)
  end

  # inject and reduce, which CRuby defines from one function, with the
  # `given` count of their two arguments. With no block, the one
  # argument is the operator.
  def injected(given, init, op, block)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(0, 1..2) if given == 0 && !block

    if given == 2 || (given == 1 && !block)
      op = init if given == 1
      op = Symbol.named(op)
      # Two arguments leave the block unused. rb_warning: only under a
      # true $VERBOSE.
      Primitive.zr_warn_here_m("given block not used") if block && given == 2 && $VERBOSE

      acc = given == 2 ? init : nil
      first = given != 2
      # ary_inject_op: an Array whose each is the core's is read directly.
      return array_injected(acc, first, op) if is_a?(Array) && Primitive.zr_basic_method_m(self, :each)

      Primitive.zr_enum_each(self, nil) do |x|
        if first
          acc = x
          first = false
        else
          # rb_funcallv_public: the operator by name, public only.
          acc = Primitive.zr_public_funcall1_m(acc, op, x)
        end
        nil
      end
      return acc
    end
    acc = init
    first = given == 0
    Primitive.zr_enum_each(self, nil) do |x|
      if first
        acc = x
        first = false
      else
        acc = block.call(acc, x)
      end
      nil
    end
    acc
  end

  # The operator form of inject over an Array, with no `each`
  # (ary_inject_op): `+` on Integers adds them with no call, until an
  # element that is not one; any other operator is called by name.
  def array_injected(acc, first, op)
    Primitive.attr! :hidden
    adding = op == :+ && Primitive.zr_basic_method_m(0, :+)
    if adding && Primitive.zr_ary_len_m(self) > 0
      sum = first ? Primitive.zr_ary_add_plain(self, Primitive.zr_ary_aref1_m(self, 0), 1) : Primitive.zr_ary_add_plain(self, acc, 0)
      return sum if sum
    end

    i = 0
    while i < Primitive.zr_ary_len_m(self)
      x = Primitive.zr_ary_aref1_m(self, i)
      if first
        acc = x
        first = false
      elsif adding && acc.is_a?(Integer) && x.is_a?(Integer)
        acc += x
      else
        adding = false
        acc = Primitive.zr_public_funcall1_m(acc, op, x)
      end
      i += 1
    end
    acc
  end

  # The calls of inject and reduce with more than two arguments, and of
  # find_index with more than one (`Primitive.attr! :more_args`).
  # enum_find_index scans its arguments as "1" once it has any.
  def more_args(name, *args, &block)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(args.size, 1) if name == :find_index

    inject_arity(args.size, block)
  end
  private :more_args

  # enum_inject's arity: with a block, both arguments are optional.
  # Array and Range, which have more_args of their own, call it too.
  def inject_arity(count, block)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(count, block ? 0..2 : 1..2)
  end
  private :inject_arity

  # Exact while it can be; from the first Float met while the sum is
  # still an Integer or a Rational, Kahan-Babuska compensated, as CRuby's
  # enum_sum adds. A value that is no number ends the compensation: the
  # sum goes on without it, with that value's own `+`.
  def sum(init = 0, &block)
    # A Range of Integers adds in closed form, as enum_sum does.
    if !block && (init.is_a?(Integer) || init.is_a?(Rational)) && is_a?(Range) && self.begin.is_a?(Integer) && self.end.is_a?(Integer)
      last = exclude_end? ? self.end - 1 : self.end
      return init if last < self.begin

      return ((self.begin + last) * (last - self.begin + 1) / 2) + init
    end

    acc = init
    c = 0.0
    mode = acc.is_a?(Float) ? :float : :exact
    Primitive.zr_enum_each(self, nil) do |x|
      v = x
      v = yield(v) if block_given?
      if acc.is_a?(Integer) && v.is_a?(Integer)
        acc += v
        next
      end
      if mode == :exact && v.is_a?(Float) && (acc.is_a?(Integer) || acc.is_a?(Rational))
        acc = implicit_float(acc)
        mode = :float
      end
      if mode != :float
        # sum_iter_some_value: any sum but one of two exact numbers goes by
        # name.
        exact = (acc.is_a?(Integer) || acc.is_a?(Rational)) && (v.is_a?(Integer) || v.is_a?(Rational))
        acc = exact ? acc + v : acc.send(:+, v)
      elsif v.is_a?(Float) || v.is_a?(Integer) || v.is_a?(Rational)
        d = v.is_a?(Float) ? v : implicit_float(v)
        if d.nan? || d.infinite? || acc.nan? || acc.infinite?
          acc += d
        else
          t = acc + d
          c += acc.abs >= d.abs ? (acc - t) + d : (d - t) + acc
          acc = t
        end
      else
        acc = acc.send(:+, v)
        mode = :plain
      end
      nil
    end
    mode == :float ? acc + c : acc
  end
end

module Enumerable
  # Its own body, so an Enumerator made from it names `collect`, and a
  # subclass's `map` is not called.
  def collect(&blk)
    return to_enum(:collect) { enumerable_size } unless blk

    Primitive.zr_enum_collect(self, nil, blk)
  end
  alias filter select
  alias find_all select
  alias detect find
  alias member? include?

  def to_h(*args, &block)
    out = {}
    add = lambda do |pair|
      pair = Array.try_convert(pair) || pair unless pair.is_a?(Array)
      raise TypeError, "wrong element type #{pair.class} (expected array)" unless pair.is_a?(Array)
      raise ArgumentError, "element has wrong array length (expected 2, was #{pair.size})" unless pair.size == 2

      out[pair[0]] = pair[1]
      out
    end
    if block
      Primitive.zr_enum_each_values(self, args, block) { |_, pair| add.(pair) }
    else
      Primitive.zr_enum_each(self, args) { |pair| add.(pair) }
    end
    out
  end

  def compact
    out = []
    Primitive.zr_enum_each(self, nil) do |x|
      out << x unless x.nil?
      nil
    end
    out
  end

  def reverse_each(*args, **kwargs, &block)
    return to_enum(:reverse_each, *args, **kwargs) { enumerable_size } unless block

    elements(*args, **kwargs).reverse_each(&block)
    self
  end

  def cycle(n = (endless = true; nil), &block)    return to_enum(:cycle, *([n] unless endless)) { cycle_size(n, endless) } unless block_given?

    # enum_cycle: the first round yields each element as it comes and
    # keeps it; the later rounds walk what it kept.
    rounds = n.nil? ? -1 : Primitive.zr_index_operand_m(n)
    return nil if !n.nil? && rounds <= 0

    items = []
    Primitive.zr_enum_each(self, nil) do |x, many|
      items << x << many
      Primitive.zr_yield_packed(block, x, many)
      nil
    end
    return nil if items.empty?

    if rounds < 0
      while true
        items.each_slice(2) { |x, many| Primitive.zr_yield_packed(block, x, many) }
      end
    else
      (rounds - 1).times { items.each_slice(2) { |x, many| Primitive.zr_yield_packed(block, x, many) } }
      nil
    end
  end

  # One pass, as enum_minmax_by makes it: the elements in pairs, the
  # pair's keys compared once, then the low against the low so far and
  # the high against the high.
  def minmax_by(&block)
    return to_enum(:minmax_by) { enumerable_size } unless block_given?

    min = max = min_key = max_key = last = last_key = nil
    seen = held = false
    Primitive.zr_enum_each(self, nil) do |x, many|
      key = Primitive.zr_yield_packed(block, x, many)
      unless held
        last = x
        last_key = key
        held = true
        next nil
      end
      held = false
      low, low_key, high, high_key = x, key, last, last_key
      n = compared(last_key, key)
      if n.zero?
        low = high = last
        low_key = high_key = last_key
      elsif n.negative?
        low, low_key, high, high_key = last, last_key, x, key
      end
      if seen
        (min = low; min_key = low_key) if compared(low_key, min_key).negative?
        (max = high; max_key = high_key) if compared(high_key, max_key).positive?
      else
        min, min_key, max, max_key = low, low_key, high, high_key
        seen = true
      end
      nil
    end
    if held
      if seen
        (min = last; min_key = last_key) if compared(last_key, min_key).negative?
        (max = last; max_key = last_key) if compared(last_key, max_key).positive?
      else
        min = max = last
      end
    end
    [min, max]
  end

  # grep_i: without a block, a Regexp tests a String or a Symbol with
  # rb_reg_match_p, which leaves $~ as it was.
  def grep(pattern, &block)
    out = []
    quiet = !block_given? && Regexp === pattern && pattern.method(:===).owner.equal?(Regexp)
    scope = Primitive.zr_backref_scope_m unless quiet
    Primitive.zr_enum_each(self, nil) do |x, many|
      if quiet ? grep_quiet_match?(pattern, x) : grep_match?(scope, pattern, x)
        out << (block_given? ? Primitive.zr_yield_packed(block, x, many) : x)
      end
      nil
    end
    out
  end

  def grep_v(pattern, &block)
    out = []
    quiet = !block_given? && Regexp === pattern && pattern.method(:===).owner.equal?(Regexp)
    scope = Primitive.zr_backref_scope_m unless quiet
    Primitive.zr_enum_each(self, nil) do |x, many|
      unless quiet ? grep_quiet_match?(pattern, x) : grep_match?(scope, pattern, x)
        out << (block_given? ? Primitive.zr_yield_packed(block, x, many) : x)
      end
      nil
    end
    out
  end

  # grep_regexp_i: a Symbol or what to_str makes of the element, matched
  # without touching `$~`; anything else does not match.
  def grep_quiet_match?(pattern, x)
    Primitive.attr! :hidden
    text = Symbol === x ? x.name : String.try_convert(x)
    !text.nil? && pattern.match?(text)
  end
  private :grep_quiet_match?

  # grep_i: `pattern === x`, whose match sets `$~` of the scope that
  # called grep, even when the block runs after grep returned.
  def grep_match?(scope, pattern, x)
    Primitive.attr! :hidden
    matched = pattern === x
    Primitive.zr_backref_forward_m(scope)
    matched
  end
  private :grep_match?

  # The slicing methods stream: each returns an enumerator that reads
  # its source as it runs, so an endless source still gives its first
  # slices.
  def chunk_while(&block)
    raise ArgumentError, +"tried to create Proc object without a block" unless block

    sliced { |before, x| !block.call(before, x) }
  end

  def slice_when(&block)
    raise ArgumentError, +"tried to create Proc object without a block" unless block

    sliced { |before, x| block.call(before, x) }
  end

  # enum_slice_before: with a block, no argument; with none, exactly one.
  def slice_before(*args, &block)
    raise ArgumentError, "wrong number of arguments (given #{args.size}, expected #{block ? 0 : 1})" unless args.size == (block ? 0 : 1)

    pattern = args[0]
    # enum_slice_before keeps a nil pattern as no pattern, and its walk
    # then calls the block it does not have: nil.call raises.
    test = block || (->(x) { pattern === x } unless pattern.nil?)
    source = self
    Enumerator.new do |y|
      slice = nil
      Primitive.zr_enum_each(source, nil) do |x|
        # slicebefore_ii asks about every element, the first one too.
        if test.call(x) || slice.nil?
          y << slice if slice
          slice = [x]
        else
          slice << x
        end
        nil
      end
      y << slice if slice
    end
  end

  # enum_slice_after: with a block, no argument; with none, exactly one.
  def slice_after(*args, &block)
    raise ArgumentError, +"both pattern and block are given" if block && !args.empty?
    raise ArgumentError, wrong_arity(args.size, 1) unless block || args.size == 1

    pattern = args[0]
    test = block || ->(x) { pattern === x }
    source = self
    Enumerator.new do |y|
      slice = nil
      Primitive.zr_enum_each(source, nil) do |x|
        slice = slice ? slice << x : [x]
        if test.call(x)
          y << slice
          slice = nil
        end
        nil
      end
      y << slice if slice
    end
  end

  def chunk
    return to_enum(:chunk) { enumerable_size } unless block_given?

    source = self
    Enumerator.new do |y|
      key = nil
      slice = nil
      Primitive.zr_enum_each(source, nil) do |x|
        k = yield(x)
        if k.nil? || k == :_separator
          y << [key, slice] if slice
          slice = nil
        elsif k == :_alone
          y << [key, slice] if slice
          y << [:_alone, [x]]
          slice = nil
        elsif k.is_a?(Symbol) && k.start_with?("_")
          raise RuntimeError, +"symbols beginning with an underscore are reserved"
        elsif slice && key == k
          slice << x
        else
          y << [key, slice] if slice
          key = k
          slice = [x]
        end
        nil
      end
      y << [key, slice] if slice
    end
  end

  # An enumerator of runs, a new run starting where the block says
  # the previous element and this one part.
  def sliced(&part)
    Primitive.attr! :hidden
    source = self
    Enumerator.new do |y|
      slice = nil
      before = nil
      Primitive.zr_enum_each(source, nil) do |x|
        if slice.nil?
          slice = [x]
        elsif part.call(before, x)
          y << slice
          slice = [x]
        else
          slice << x
        end
        before = x
        nil
      end
      y << slice if slice
    end
  end

  def chain(*others) = Enumerator::Chain.send(:of, [self, *others])

  def lazy = Enumerator::Lazy.from(self)

  # Ruby 4.1 takes no class argument.
  def to_set(&block)
    Set.send(:new, self, &block)
  end
end
