# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "min max minmax by flat map and each with object redispatch" do
  # Hash min/max/minmax_by, flat_map splicing, and each_with_object over
  # hashes and ranges (the pair/array redispatch family).
  h = { a: 1, b: 3, c: 2 }
  p h.min
  p h.max
  p h.minmax_by { |k, v| v }
  p h.min_by { |k, v| v }
  data = { a: [1, 2], b: [3, 4] }
  p data.flat_map { |k, v| v }
  p (1..5).each_with_object([]) { |i, acc| acc << i * i }
  r = { a: 1, b: 2 }.each_with_object([]) { |(k, v), arr| arr << "#{k}=#{v}" }
  p r
end

part "the enumerable rows read a hash as a sequence of pairs" do
  # Hash Enumerable conformance
  h = { a: 1, b: 2 }
  p h.first                                  # first pair
  p h.first(1)
  p h.take(1)
  p h.drop(1)
  p({}.first)
  p h.sort { |x, y| y[1] <=> x[1] }          # sort with comparator block
  p h.sort { |x, y| x[1] <=> y[1] }
  p({ "a" => 1, "b" => 2 }.key(2))           # key on a String-keyed hash
  p({ 1 => "x", 2 => "y" }.key("y"))
  p({ "a" => 1 }.key(9))
  p h.any? { |pair| pair[1] > 1 }            # solo param is the pair
  p h.count { |pair| pair[1] > 1 }
  p h.all? { |pair| pair[1] > 0 }
  p h.any? { |k, v| v > 1 }                   # two params still bind k, v
end

part "two ranges with the same bounds are one key so a lookup" do
  # Two Ranges with the same bounds are one Hash key. A fresh box hashed by
  # pointer, so a lookup never found the entry it had just stored.
  h = { (1..3) => :a, (4..6) => :b }
  p h[(1..3)]
  p h[(4..6)]
  p h[(7..9)]
  p h.key?(1..3)
  p h.key?(1...3)
  k = (1..3)
  p h[k]
  p h.size

  g = {}
  g[(1...4)] = :x
  p g[(1...4)]
  p g[(1..4)]
  p g.size

  # the Range value comparisons themselves are unchanged
  p((1..3) == (1..3))
  p((1..3).eql?(1..3))
  p((1..3).hash == (1..3).hash)
end
