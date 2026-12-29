# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a predicate s block may take no parameter at all" do
  # any?/all?/none?/one? with a block that takes NO parameter. The block
  # cannot reference the yielded value, so nothing binds it. Covers empty and
  # non-empty arrays plus the range path.
  p([].any? { true })
  p([1, 2].any? { true })
  p([].all? { false })
  p([1, 2].all? { true })
  p([1, 2].none? { false })
  p([1, 2, 3].one? { true })
  p([1].one? { true })
  p((1..3).any? { true })
  p((1..3).all? { false })
  p((1..3).none? { false })
end

part "array new takes a size a default and a block and a bare" do
  # The block form has to reach the runtime allocator, so `Array.new`
  # joins the block-keeping set in lowering -- routing it through
  # `HirNode::New` (which has no block slot) silently answered nils.

  p Array.new(3) { |i| i * 2 }
  p Array.new(2, "x")
  p Array.new(3)
  p Array.new
end

part "block that changes its array sees crubys walk" do
  # A block that grows, shrinks, replaces or freezes the Array it runs
  # over sees each element where CRuby's walk has it: select!, reject!,
  # delete_if and keep_if keep the Array's length until the walk ends,
  # then cut it to what was kept; uniq! keys with its block; sort! works
  # on a copy.
  a = [3, 1, 2]; a.sort! { |x, y| a << 9 if a.size < 4; x <=> y }; p a
  a = [3, 1, 2]; a.sort! { |x, y| a.pop if a.size > 1; x <=> y }; p a
  a = [3, 1, 2]; a.sort_by! { |x| a << 9 if a.size < 4; x }; p a
  a = [3, 1, 2]; a.sort_by! { |x| a.clear; x }; p a
  a = [1, 2, 3]; a.map! { |x| a << 9 if a.size < 5; x * 2 }; p a
  a = [1, 2, 3, 4]; a.map! { |x| a.pop; x * 2 }; p a
  a = [1, 2, 3, 4]; a.select! { |x| a.pop if x == 1; x.odd? }; p a
  a = [1, 2, 3, 4]; a.reject! { |x| a << 5 if a.size < 6; x.even? }; p a
  a = [1, 2, 3, 4]; a.keep_if { |x| a.shift if x == 2; true }; p a
  a = [1, 1, 2, 3]; a.uniq! { |x| a << 7 if a.size < 6; x }; p a
  a = [0, 0, 0]; a.fill { |i| a << 1 if a.size < 5; i }; p a
  a = [5, 4, 3, 2, 1]; a.sort! { |x, y| a.replace([9, 9]) if a.size == 5; x <=> y }; p a
  a = [3, 1, 2]; b = a.sort { |x, y| a << 9 if a.size < 5; x <=> y }; p a, b
  a = [1, 2, 3, 4, 5]; begin; a.reject! { |x| raise "no" if x == 3; x.even? }; rescue => e; p e.message; end; p a
  a = [1, 2, 3, 4, 5]; a.delete_if { |x| break if x == 4; x.odd? }; p a
  a = [1, -1, 2, -2, 3]; p a.uniq!(&:abs), a, [5].uniq!, [1, 2].uniq!
  a = [1, 2, 3]; p a.select! { true }, a.reject! { false }, a.keep_if { true }, a.filter! { _1 > 1 }, a
end

part "bsearch rejects a non numeric block result" do
  # `Array#bsearch`'s block must answer numeric, true, false or nil; any
  # other type is a TypeError naming the class. zr treats a String result as
  # a truthy find-minimum hit and answers an element. (Found by the
  # 2026-08-24 probe sweep.)
  begin
    p [1, 2].bsearch { |x| "s" }
  rescue TypeError => e
    puts e.message
  end
end

part "bsearch without block" do
  p [1, 2, 3].bsearch.class
  p [1, 2, 3].bsearch_index.class
  p (1..5).bsearch.class
end

part "combination chain in destructured block" do
  # A combination / each_cons chain whose receiver is an Array bound by
  # destructuring a Hash iteration's block parameter compiles and folds like
  # the same chain on a plain local Array.
  h = { "a" => [1, 2, 3] }
  p h.flat_map { |k, rows| rows.combination(2).select { |a, b| a < b }.map { |a, b| a + b } }
  p h.flat_map { |k, rows| rows.combination(2).to_a.size }
  p h.map { |k, rows| rows.each_cons(2).map { |a, b| a + b } }
end

part "combination with a block yields each combination without" do
  # Array#combination(k) with a block iterates each combination
  # without materialising a giant intermediate array.

  count = 0
  [1, 2, 3, 4].combination(2) { |c| count = count + 1 }
  puts count

  # Body actually sees each sub-array.
  out = []
  [1, 2, 3].combination(2) { |c| out.push(c[0] + c[1]) }
  puts out.inspect
end

part "empty array tap block" do
  [].tap do |rings|
    rings = [].take 1000
  end

  [].tap do |rings|
    rings = rings.take 1000
  end

  [].tap { |r| p r }
  [].then { |r| p r }
  p([].tap { |r| r })
  p([].tap { |r| r.push(1) })
  p([1].tap { |r| p r })
  p([].then { |r| r.size })
  p({}.tap { |h| p h })
end

part "flat map with a scalar block value is exactly map and an" do
  # flat_map whose block value is statically scalar is exactly map (CRuby
  # appends non-array values as-is); array/poly block values keep the
  # splicing emitters.
  p [1, 2, 3].flat_map { |x| x }
  p [1, 2, 3].flat_map { |x| [x, x] }
  p [1, 2, 3].flat_map { |x| x * 10 }
  p %w[ab cd].flat_map { |s| s.upcase }
  p [1, 2, 3].collect_concat { |x| x + 1 }
  p [[1, 2], [3]].flat_map { |a| a }
  h = {a: 1}
  p h.flat_map { |k, v| v }
end

part "minmax honours a two parameter comparator block instead of" do
  # Array#minmax with a 2-param comparator block honours the block's
  # ordering instead of the default < / >.
  p [3, 1, 2].minmax { |a, b| b <=> a }   # reversed: [3, 1]
  p [3, 1, 2].minmax { |a, b| a <=> b }   # normal:   [1, 3]
  p [5, 2, 8, 1, 9].minmax { |a, b| a <=> b }
  p [5, 2, 8, 1, 9].minmax { |a, b| b <=> a }

  # String elements, comparing by length.
  p ["bb", "a", "ccc"].minmax { |a, b| a.length <=> b.length }
  p ["bb", "a", "ccc"].minmax { |a, b| b.length <=> a.length }

  # Single-element and the no-block form still work.
  p [42].minmax { |a, b| a <=> b }
  p [3, 1, 2].minmax
end

part "proc call array autosplat" do
  # Proc#call with a single Array on a multi-parameter non-lambda proc auto-splats
  # the array across the parameters; passing the exact args is unchanged.
  fmt = proc { |a, b, c| "#{a}-#{b}-#{c}" }
  p fmt.call([1, 2, 3])
  p fmt.call(1, 2, 3)
  add = proc { |x, y| x + y }
  p add.call([4, 5])
  p add.call(4, 5)
  cat = proc { |a, b| a + b }
  p cat.call(["x", "y"])
  # A heterogeneous array (element type not a single static kind) auto-splats with
  # each param bound as poly, so a non-integer element is not miscompiled.
  pair = proc { |a, b| [a, b] }
  p pair.call([1, "two"])
end

part "sum over floats compensates so 0 1 0 2 0 3 is 0 6" do
  # Array#sum on floats must use Kahan-Babuska-Neumaier compensated
  # summation, matching CRuby: a naive left-fold of these values drifts
  # (0.1+0.2+0.3 -> 0.6000000000000001), the compensated sum yields 0.6.
  puts [0.1, 0.2, 0.3].sum
  puts [0.1, 0.2, 0.3].sum(1.0)
  puts [1.0, 2.0, 3.0].sum
  puts([0.1] * 10 == [0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1])
  puts [0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1, 0.1].sum
  puts [1, 2, 3].sum            # integer sum stays exact

  # block form promotes to float and compensates too
  arr = [0.1, 0.2, 0.3]
  puts arr.sum { |x| x * 2 }
  puts arr.sum(1.0) { |x| x }
  puts [1, 2, 3].sum { |x| x * 2 }
end

part "the blockless predicates read a value typed array where no" do
  # any?/all?/none?/one? with NO block on value-typed arrays. Elements are never
  # nil/false, so all? is always true, any? is non-empty, none? is empty, one? is
  # a single element. Covers symbol, int, and string arrays.
  p(%i[a b c].all?)
  p(%i[a b c].any?)
  p(%i[a b c].none?)
  p(%i[a b c].one?)
  p(%i[a].one?)
  p([1, 2, 3].all?)
  p([].all?)
  p([].any?)
  p([].none?)
  p(["x", "y"].all?)
  p(["x"].one?)
end

part "to h builds a hash from pairs and sort sorts in place by" do
  # Array#to_h builds a hash from [key, value] pairs. The test checks
  # lookups + length, not the hash #inspect format.
  h1 = [[:a, 1], [:b, 2], [:c, 3]].to_h
  p h1[:a]
  p h1[:c]
  p h1.length
  h2 = [["x", 10], ["y", 20]].to_h
  p h2["x"]
  p h2["y"]
  h3 = [[1, "one"], [2, "two"]].to_h
  p h3[1]
  p h3[2]

  # Array#sort! with a comparator block sorts in place (the block's <=>
  # return drives the order), not in the default ascending order.
  a = [3, 1, 4, 1, 5]
  a.sort! { |x, y| y <=> x }
  p a
  b = [3, 1, 4, 1, 5]
  b.sort! { |x, y| x <=> y }
  p b
  s = ["bb", "a", "ccc"]
  s.sort! { |x, y| x.length <=> y.length }
  p s
end

part "zip block tuples" do
  # Array#zip with a block: a SOLO param receives the boxed [e1, e2] tuple,
  # two params auto-splat it, and the block form returns nil (value position
  # included).
  z = []
  r = [1, 2, 3].zip([4, 5, 6]) { |t| z << t }
  p r
  p z
  w = []
  %w[a b].zip([1, 2]) { |pair| w << pair }
  p w
  q = []
  [1, 2].zip([7, 8]) { |x, y| q << x + y }
  p q
end
