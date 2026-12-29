# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a class a range a regexp and a pair each serve as a" do
  p [1, 2, 3].any?(Integer)
  p [1, "a", 3].all?(Integer)
  p [1, 2, 3].none?(String)
  p [1, 2, 3].one?(2)
  p [1, 2, 3].any?(4..10)
  p %w[foo bar].all?(/o|a/)
  p({ a: 1 }.any?([:a, 1]))
end

part "any all none and one match their pattern argument with" do
  # any?/all?/none?/one? accept a pattern argument, matched with === (case
  # equality) against each element -- a class, range, regexp, or any === value.
  nums = [1, 2, 3, 4]
  p nums.any?(Integer)
  p nums.all?(Integer)
  p nums.none?(String)
  p nums.one?(3)
  p nums.any?(10..20)
  p nums.all?(0..)

  words = %w[apple banana cherry]
  p words.all?(/a/)
  p words.any?(/z/)
  p words.count(/an/)

  # Hash yields [key, value] pairs, matched against an array pattern.
  h = { a: 1, b: 2 }
  p h.any?([:a, 1])
  p h.none?([:c, 3])
end

part "array new fills from a block once per index and from one" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- Array.new -------------------------------------------------------------
  p Array.new
  p Array.new(3)
  p Array.new(3) { |i| i * i }

  # The default-value form SHARES one object across every slot -- which is
  # exactly why the block form exists.
  shared = Array.new(2, "x")
  p shared
  shared[0] << "!"
  p shared

  fresh = Array.new(2) { "x" }
  fresh[0] << "!"
  p fresh
end

part "bsearch answers the leftmost element the block admits or" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- bsearch ---------------------------------------------------------------
  # Find-minimum mode: the array is sorted so every false precedes every true,
  # and the answer is the first true.
  sorted = [1, 2, 3, 4, 5]
  p sorted.bsearch { |x| x >= 3 }
  p sorted.bsearch { |x| x >= 99 }  # nil when nothing matches
  p sorted.bsearch_index { |x| x >= 3 }
end

part "chunk while and slice when walk adjacent pairs and cut on" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- chunk_while / slice_when ----------------------------------------------
  # Exact negations of each other: both walk adjacent pairs and cut between
  # them, `chunk_while` when the block is false, `slice_when` when it's true.
  runs = [1, 2, 4, 9, 10, 11, 12, 15]
  p runs.chunk_while { |i, j| i + 1 == j }.to_a
  p runs.slice_when { |i, j| i + 1 != j }.to_a
  p [1, 1, 2, 3, 3].chunk_while { |i, j| i == j }.to_a

  # No adjacent pair means the block never runs.
  p [].chunk_while { |i, j| true }.to_a
  p [7].chunk_while { |i, j| true }.to_a
end

part "combination and permutation answer their tuples the empty" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- Array combinatorics ---------------------------------------------------
  p [1, 2, 3].combination(2).to_a
  p [1, 2, 3].combination(0).to_a   # one EMPTY tuple...
  p [1, 2, 3].combination(4).to_a   # ...but none at all past the length
  p [1, 2, 3].permutation(2).to_a
  p [1, 2].permutation.to_a         # no argument = full length

  # The block form yields each tuple.
  picked = []
  [1, 2, 3].combination(2) { |c| picked << c.sum }
  p picked
end

part "cycle repeats the source the number of times it is given" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- cycle -----------------------------------------------------------------
  p [1, 2, 3].cycle(2).to_a
  p [1, 2].cycle(0).to_a
  seen = []
  [1, 2].cycle(2) { |x| seen << x }
  p seen

  # With no count `cycle` repeats forever, so it only ends via `break`.
  count = 0
  [1, 2].cycle do |x|
    count += 1
    break if count == 5
  end
  p count
end

part "flatten uniq and reverse answer nil when nothing moved and" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- the destructive forms -------------------------------------------------
  # `flatten!` answers nil when nothing changed; `sort_by!` always answers the
  # receiver.
  p [[1, [2, 3]], [4]].flatten!
  p [1, 2].flatten!
  nested = [1, [2, [3, [4]]]]
  p nested.flatten!(1)
  ordered = [3, 1, 2]
  ordered.sort_by! { |x| -x }
  p ordered
end

part "grep keeps what its pattern matches with and grep v keeps" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- grep / grep_v ---------------------------------------------------------
  # Also `===`, so a Range covers, a Class checks is_a?, a Regexp matches.
  p (1..10).grep(3..5)
  p [1, "a", 2, "b"].grep(Integer)
  p ["apple", "banana", "cherry"].grep(/an/)
  p [1, "a", 2, "b"].grep_v(Integer)

  # A block maps the survivors.
  p [1, "a", 2, "b"].grep(Integer) { |x| x * 10 }
  p [1, "a", 2, "b"].grep_v(Integer) { |x| x.upcase }
end

part "minmax by answers the least and the greatest by the block" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- minmax_by -------------------------------------------------------------
  p [1, 2, 3, 4].minmax_by { |x| -x }
  p ["a", "bbb", "cc"].minmax_by { |s| s.length }
  p [].minmax_by { |x| x }          # a nil PAIR, not []
end

part "non number ends the compensated sum" do
  # A value that is no number ends a compensated Float sum: CRuby goes on
  # from the sum without the compensation it had gathered, for an Array
  # and for any Enumerable.
  p [0.1, 0.2, 0.3, 1i].sum, [0.1, 0.2, 0.3, 1i].each.sum
  p [1e100, 1.0, -1e100, 1i].sum, [1e100, 1.0, -1e100, 1i].each.sum
  p [0.1, 0.2, 0.3, 1r, 1i].sum
end

part "scalar isa dead branch" do
  h = {}
  h[57] = -4

  h.keys.sort.each do |key|
    value = h[key]
    puts(key.to_s + "=" + (value.is_a?(Array) ?
      ("[" + value.map { |item| item.to_s }.join(",") + "]") :
      (value.is_a?(Hash) ?
        ("{" + value.keys.sort_by(&:to_s).map { |nested_key| nested_key.to_s + ":" + value[nested_key].to_s }.join(",") + "}") :
        (value.is_a?(Float) ? format("%.2f", value) : value.to_s))))
  end

  # A bool's class depends on its value, and a module target is an ancestor:
  # neither guard may be folded away.
  flag = true
  puts(flag.is_a?(TrueClass) ? "true-class" : "false-class")
  n = 5
  puts(n.is_a?(Comparable) ? "comparable" : "not")
  puts(n.is_a?(Numeric) ? "numeric" : "not")
  puts(n.is_a?(String) ? "string" : "not-string")
  s = "x"
  puts(s.instance_of?(String) ? "exact" : "inexact")
  puts(s.is_a?(Object) ? "object" : "not")
end

part "slice before cuts ahead of a match and slice after behind" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- slice_before / slice_after --------------------------------------------
  # `before` puts the match at the START of the next slice, `after` at the END
  # of the current one.
  p [1, 2, 3, 4, 5].slice_before { |x| x.even? }.to_a
  p [1, 2, 3, 4, 5].slice_after { |x| x.even? }.to_a

  # A match at the very start opens the first slice -- it does not close an
  # empty one.
  p [1, 2, 3].slice_before { |x| x == 1 }.to_a

  # Both also take a PATTERN instead of a block, matched with `===`.
  p [1, 2, 3, 4, 5].slice_before(3).to_a
  p [1, 2, 3, 4, 5].slice_after(3).to_a
  p ["a", "b1", "c"].slice_before(/\d/).to_a
end

part "take while boxed predicate" do
  # take_while / drop_while whose block answers a boxed value: `!(rbval)` is not
  # valid C -- the value is a struct -- so the loop condition did not compile.
  p([1,nil,2].take_while { |q| q })
  p([1,nil,2].drop_while { |q| q })
  p([nil,1].take_while { |w| w })
  p([1,2,3].take_while { |e| e < 3 })
end

part "tally accumulator" do
  # Enumerable#tally(hash) accumulates into the given hash and returns it
  h = Hash.new(0)
  p([1, 1, 2, 3, 3, 3].tally(h))
  p(h)
  g = { 5 => 10 }
  p([5, 5, 6].tally(g))            # accumulates onto existing counts
  s = Hash.new(0)
  p(%w[a a b].tally(s))
  # plain tally still works (no arg)
  p([1, 1, 2].tally)
end

part "values at reads a list of indices and pads past the end" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- values_at / each_index ------------------------------------------------
  p [1, 2, 3].values_at(0, 2, 5)     # out of bounds is nil, not skipped
  p [1, 2, 3].values_at(-1, -3)
  p [1, 2, 3].values_at(0..1)
  p [1, 2, 3, 4, 5].values_at(3..9)  # one entry PER INDEX the range names
  p [1, 2, 3].each_index.to_a
end

part "zip pads a short source with nil and stops at the receiver" do
  # Enumerable chunking/slicing and Array combinatorics/search.
  #
  # Everything here is driven by the receiver's own `each`, so it works the
  # same on an Array, a Range, or a user class that includes Enumerable --
  # which the last section shows.

  # --- zip -------------------------------------------------------------------
  p [1, 2, 3].zip([4, 5, 6])
  p [1, 2, 3].zip([4, 5], [6])      # short others pad with nil
  p [1, 2].zip([3, 4], [5, 6])
  p([1, 2].zip([3, 4]) { |pair| })  # the block form answers nil
end
