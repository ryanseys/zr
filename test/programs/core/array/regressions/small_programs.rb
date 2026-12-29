# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a splat inside an array literal spreads the whole range or" do
  # `[*0..n]` and `[*arr]` are array literals with a splat element.
  # The splat spreads all the values, not only the first one.
  # optcarrot builds its dummy palette this way.

  a = [*0..5]
  puts a.length
  puts a[0]
  puts a[3]
  puts a[5]

  b = [*0...4]
  puts b.length
  puts b[0]
  puts b[3]

  src = [10, 20, 30]
  c = [*src]
  puts c.length
  puts c[0]
  puts c[2]
end

part "a three argument replaces that many elements with the ones" do
  # `arr[i, n] = src` (Array#[]= with three args) replaces n
  # elements of `arr` starting at index i with the elements of
  # `src`. Here n is always equal to `src.length`.
  #
  # The second argument is a length, not the value to store.

  a = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
  a[2, 8] = [10, 20, 30, 40, 50, 60, 70, 80]
  p a

  # Float array
  f = [0.0, 0.0, 0.0, 0.0]
  f[1, 2] = [3.5, 4.5]
  p f

  # String array
  s = ["", "", "", ""]
  s[0, 3] = ["a", "b", "c"]
  p s
end

part "an array literal built from a widened local holds the" do
  # A local can hold an Integer or a String, because two branches set it.
  # An `[x]` literal of that local holds the value itself.

  addr = 7
  flag = 0
  if flag > 0
    # This path does not run. It only lets `addr` also be a String.
    addr = "x"
  end

  # `addr` can be a String or an Integer, but at run time it is 7.
  # The `[addr]` literal holds that 7.
  arr = [addr]
  puts arr.length          # 1
  puts arr[0]              # 7
end

part "an array of arrays subscripts and iterates two levels" do
  # Array of arrays (2-level nesting)
  a = [[1, 2], [3, 4], [5, 6]]
  puts a.length

  # Iterate nested arrays
  a.each { |sub|
    puts sub[0] + sub[1]
  }

  # String array of arrays
  b = [["hello", "world"], ["foo", "bar"]]
  b.each { |pair|
    puts pair.join(" ")
  }

  # Push to array of arrays
  c = [[10, 20]]
  c.push([30, 40])
  c.push([50, 60])
  puts c.length
  c.each { |row|
    row.each { |v| print v.to_s + " " }
    puts ""
  }
end

part "an array of nils reads nil at every index" do
  # `[nil, nil, ...].first` and `.last` give nil, not 0.
  # So `.nil?` is true.
  p [nil].first.nil?               # true
  p [nil].last.nil?                # true
  p [nil, nil, nil].first.nil?     # true
  p [nil, nil, nil].last.nil?      # true
end

part "an array used as a hash key matches another with the same" do
  # A Hash with Array keys. Each `[a, b]` literal makes a new Array, but
  # two Arrays with the same elements have the same hash and are eql?.
  # So a new `[a, b]` finds the entry, and `||=` does not add a second.

  entries = {}
  entries[[1, 2]] = "a"
  entries[[3, 4]] = "b"
  entries[[1, 2]] ||= "z"   # already set, no overwrite
  puts entries[[1, 2]]      # "a"
  puts entries[[3, 4]]      # "b"
  puts entries.length       # 2

  # Mixed keys also work: an Integer and an Array in one Hash.
  mixed = {}
  mixed[42] = "int-key"
  mixed[[5, 6, 7]] = "arr-key"
  mixed[[5, 6, 7]] ||= "no-overwrite"
  puts mixed[42]            # int-key
  puts mixed[[5, 6, 7]]     # arr-key
  puts mixed.length         # 2
end

part "array concatenates arrays of different element types" do
  # Array#+ on arrays of different element types gives a mixed array.
  # Each element keeps its own type.

  a1 = [1, 2, 3]
  a2 = ["x", "y", "z"]
  a3 = a1 + a2
  puts a3.length
  puts a3[0]
  puts a3[3]
  puts "ok"

  # Float + Int round-trip
  b1 = [1.5, 2.5]
  b2 = [10, 20]
  b3 = b1 + b2
  puts b3.length
  puts b3[0]
  puts b3[2]
  puts "done"
end

part "array new fills with nil and the slots compare equal" do
  # `Array.new(n, nil)` -- the fill value is the nil singleton, so
  # MRI fills each slot with `nil` and `.inspect` prints
  # "[nil, nil, ...]", not "[0, 0, 0]". `[i].nil?` is true for
  # each slot.

  ary = Array.new(3, nil)
  puts ary.inspect
  puts ary[0].nil?
  puts ary[1].nil?
  puts ary[2].nil?
  puts ary.length
end

part "array new with a block calls it once an index" do
  # Array.new(N) { |i| ... }: block form with index parameter.
  # The block gives each element.

  # Block uses index
  a = Array.new(5) { |i| i * 2 }
  puts a.length      # 5
  puts a[0]          # 0
  puts a[2]          # 4
  puts a[4]          # 8
  puts a.sum         # 20

  # Block returns constant
  b = Array.new(3) { 42 }
  puts b.length      # 3
  puts b[0]          # 42
  puts b[2]          # 42

  # Zero-length
  c = Array.new(0) { 99 }
  puts c.length      # 0
end

part "array new with a count and no block fills with nil" do
  # `Array.new(n)` (single arg, no fill value, no block) is CRuby
  # shorthand for `Array.new(n, nil)`: an array of n nils, NOT an
  # empty array.
  puts Array.new(3).length         # 3
  puts Array.new(3).inspect        # [nil, nil, nil]
  puts Array.new(3)[0].nil?        # true
  puts Array.new(0).length         # 0
  puts Array.new(5).length         # 5
end

part "bsearch finds the first element the block accepts or nil" do
  # Array#bsearch (find-minimum mode) on a sorted typed array: returns the
  # first element for which the block is truthy, or nil when none is.
  p [1, 3, 5, 7, 9].bsearch { |x| x >= 5 }
  p [1, 3, 5, 7, 9].bsearch { |x| x >= 100 }
  p [1, 3, 5, 7, 9].bsearch { |x| x >= 1 }
  p [2, 4, 6, 8].bsearch { |x| x >= 7 }
  p ["a", "b", "c", "d"].bsearch { |s| s >= "c" }
  p ["a", "b", "c", "d"].bsearch { |s| s >= "z" }
end

part "difference removes one occurrence for each occurrence in" do
  # Array#- / Array#difference must preserve LHS duplicates that
  # aren't in the RHS. CRuby semantics:
  #   [1, 1, 2, 3] - [3]  → [1, 1, 2]   (NOT [1, 2])
  #   [1, 1, 2, 3] - [1]  → [2, 3]      (every 1 removed)

  # Integer array
  puts ([1, 1, 2, 3] - [3]).inspect
  puts ([1, 1, 2, 3] - [1]).inspect
  puts ([1, 1, 1, 2, 2] - [1]).inspect
  puts ([1, 2, 1, 3, 1] - [3]).inspect

  # String array
  puts (["a", "a", "b", "c"] - ["c"]).inspect
  puts (["a", "b", "a", "c", "a"] - ["c"]).inspect

  # float_array
  puts ([1.0, 1.0, 2.0, 3.0] - [3.0]).inspect
  puts ([1.5, 1.5, 2.5] - [2.5]).inspect

  # method form
  puts [1, 1, 2, 3].difference([3]).inspect
  puts ["a", "a", "b"].difference(["b"]).inspect
end

part "dig walks a nested array by the indices it is given" do
  a = [10, 20, 30]
  # In-bounds — first / middle / last.
  p a.dig(0)
  p a.dig(1)
  p a.dig(2)
  # Negative indices — counts from the end.
  p a.dig(-1)
  p a.dig(-3)
  # This test does not check an out-of-bounds dig. Ruby gives nil there.
end

part "each index yields every index" do
  # Array#each_index { |i| } yields each index (0..length-1). Works on
  # any typed array; only the index is bound, no element.
  [10, 20, 30].each_index { |i| puts i }
  puts "---"
  %w[a b c].each_index { |i| puts "idx #{i}" }
  puts "---"
  [].each_index { |i| puts "never" }
  puts "done"
end

part "empty poly array reassignment" do
  items = [0, ""]
  items = []
  items.push(1)
  items.push("x")

  puts items.length
  puts items[0]
  puts items[1]
end

part "find index answers the first index the block accepts or" do
  # Enumerable#find_index with block returns the index
  # of the first element where the block is truthy, nil otherwise.
  puts [1, 2, 3, 2].find_index { |x| x > 2 }
  puts [1, 2, 3].find_index { |x| x > 10 }.inspect
end

part "group by buckets the elements by the block s value" do
  # Array#group_by — standalone (no fused .each) returns a hash
  # keyed by the block result with arrays of matching elements.
  # The keys keep their insertion order.
  puts [1,2,3,4,5,6].group_by { |x| x % 3 }.inspect
  puts ["apple","ant","bee","cat","cow"].group_by { |s| s[0] }.inspect
end

part "group by then each over an array of hashes reaches the" do
  # Array#group_by, then Hash#each, on an array of Hashes with Symbol
  # keys. group_by gives a Hash from each block result to an array of
  # rows. In the each block, `rows.map`, `rows.sum` and `rows.size`
  # all work on that array.
  #
  # Float interpolation shows 4.0 as "4.0", as Float#to_s does.

  scores = [
    { shop: "ginza", score: 5 },
    { shop: "ginza", score: 4 },
    { shop: "shibuya", score: 3 },
    { shop: "shibuya", score: 5 }
  ]

  scores.group_by { _1[:shop] }.each do |shop, rows|
    avg = rows.map { _1[:score] }.sum.to_f / rows.size
    puts "#{shop}: #{avg}"
  end
end

part "index answers nil when nothing matches" do
  # `Array#index(x)` / `#find_index(x)` / `#rindex(x)` return
  # Integer or nil in CRuby. They give nil when no element matches,
  # not -1. `.nil?` and `== nil` see that nil.

  # Int arrays
  ints = [10, 20, 30, 40]
  puts ints.index(20).inspect       # 1
  puts ints.index(999).inspect      # nil
  puts ints.index(999).nil?         # true
  puts ints.index(20).nil?          # false
  puts ints.find_index(30).inspect  # 2

  # String arrays
  strs = ["alpha", "beta", "gamma"]
  puts strs.index("beta").inspect   # 1
  puts strs.index("zeta").inspect   # nil
  puts strs.rindex("alpha").inspect # 0
  puts strs.rindex("zeta").inspect  # nil
end

part "inspect prints a nested array of every element type" do
  # p and inspect on nested arrays of Integer, String, Float and Symbol.

  p [[1, 2], [3, 4]]
  p [[1, 2, 3], [4, 5, 6]]
  p [[10]]
  p [[1, 2], [3, 4]].transpose

  p [["a", "b"], ["c", "d"]]
  p [["hello", "world"]]

  p [[1.5, 2.5], [3.5, 4.5]]
  p [[0.1]]

  p [[:a, :b], [:c, :d]]
  p [[:foo]]
end

part "int array each with index" do
  # Array#each_with_index on an Integer array. The block params `i` and
  # `j` shadow outer String locals of the same names. The outer locals
  # keep their values. The block does not read the params.

  i = "hi"
  j = "ho"
  puts i
  puts j
  foo = [10, 20, 30]
  n = 0
  foo.each_with_index { |i, j| n = n + 1 }
  puts n   # 3
end

part "int array each with object" do
  # Array#each_with_object on an Integer array. The block params `i` and
  # `acc` shadow outer String locals of the same names. `acc` takes the
  # Integer seed, and the outer `acc` keeps its String. The block does
  # not read the params.

  i = "hi"
  acc = "ho"
  puts i
  puts acc
  foo = [10, 20, 30]
  n = 0
  foo.each_with_object(0) { |i, acc| n = n + 1 }
  puts n   # 3
end
