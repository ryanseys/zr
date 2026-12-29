# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a blockless each value or each key is an enumerator that" do
  # Blockless Hash#each_value / #each_key return an Enumerator, so .to_a and
  # .map chains compose (each/each_pair already did).
  h = { a: 1, b: 2 }
  p h.each_value.to_a
  p h.each_key.to_a
  p h.each_value.map { |v| v * 2 }
  p h.each_key.map { |k| k.to_s }
  sh = { "x" => 10 }
  p sh.each_value.to_a
  p sh.each_key.to_a
end

part "an empty literal answers the object queries and a block" do
  # Hash conformance
  p({}.nil?)                          # object query on empty hash literal
  p({}.frozen?)
  p({}.empty?)
  p({}.is_a?(Hash))
  p({}.is_a?(Array))
  p(Hash[])                           # Hash[] with no arguments
  p({ a: 1, b: 2 }.map { |k, v| nil })       # all-nil block map
  p({ a: 1, b: 2 }.collect { |k, v| nil })
  p({ a: 1, b: 2 }.map { |k, v| k })
end

part "each entry yields one pair at a time and returns the" do
  p({}.each_entry { |e| e })

  p({ a: 1, b: 2 }.each_entry { |e| e })    # => {a: 1, b: 2}
  p({ "a" => 1 }.each_entry { |e| e })      # => {"a" => 1}

  h = { a: 1, b: 2 }
  o = []; h.each_entry { |e| o << e }; p o   # => [[:a, 1], [:b, 2]]
  c = (h.each_entry { |e| e }); p c          # => {a: 1, b: 2}
  h2 = {}; o2 = []; h2.each_entry { |e| o2 << e }; p o2   # => []
  p([1, 2].each_entry { |e| e })             # => [1, 2]
end

part "inject folds the boxed elements that values and map" do
  # inject/reduce(:sym) folds a poly (boxed-element) array -- Hash#values,
  # Hash#map results -- via the tag-dispatching operators.
  h = { a: 1, b: 2, c: 3 }
  p h.values.inject(:+)
  p h.values.reduce(:+)
  p h.map { |k, v| v }.inject(:+)
  p h.values.inject { |a, b| a + b }
  p h.keys.length
end

part "map over a symbol keyed hash builds an array from the" do
  # Hash#map with a block on a hash of Symbol keys and Integer values
  # gives an Array of the block's values.
  h = {a: 1, b: 2}
  puts h.map { |k, v| v * 10 }.inspect
  puts h.map { |k, v| "#{k}=#{v}" }.inspect
end

part "merge between two hashes of different key and value kinds" do
  # Hash#merge between hashes of different key and value kinds keeps the
  # pairs of both.
  merged = { 14 => nil }.merge({ 39 => 1 })
  p merged.keys.sort
  p merged[14]
  p merged[39]
  p({ 1 => 2 }.merge({ "a" => "b" }))
  p({ a: 1 }.merge({ "x" => 2 }))
  p({ 1 => 2 }.merge({ 3 => "s" }))
end

part "next skips an entry break answers a value and a delete" do
  { a: 1 }.each do |k, v|
    next
    puts "unreachable"
  end
  puts "ok"

  h = { a: 1, b: 2, c: 3 }
  seen = []
  h.each { |k, v| next if k == :b; seen << k }
  p seen

  h.each_pair { |k, v| next if v == 1; seen << v }
  p seen

  sums = 0
  { "x" => 1, "y" => 2 }.each { |k, v| next if k == "x"; sums += v }
  p sums

  d = { a: 1, b: 2, c: 3 }
  d.each { |k, v| d.delete(k) if k == :a }
  p d

  r = ({ a: 1, b: 2 }.each { |k, v| break k if v == 2 })
  p r
end

part "reduce inject and each with index bind acc k v over the" do
  # Hash#reduce / #inject / #each_with_index materialize the [k, v] pairs once
  # and re-dispatch through the array emitters (the same shape the range
  # redispatch uses). The |acc, (k, v)| destructure binds the pair's leaves.
  h = { a: 1, b: 2, c: 3 }
  p h.reduce(0) { |sum, (k, v)| sum + v }
  p h.inject(0) { |sum, (k, v)| sum + v }
  p h.inject(100) { |sum, (k, v)| sum + v }
  h.each_with_index { |(k, v), i| puts "#{i}:#{k}=#{v}" }
  sh = { "x" => 5, "y" => 7 }
  p sh.reduce(0) { |s, (k, v)| s + v }
  p(({ a: 2 }).reduce(10) { |s, (k, v)| s * v })
  p [[:a, 1], [:b, 2]].reduce(0) { |s, (k, v)| s + v }
end

part "reduce no init hash merge" do
  # reduce / inject with no initial value seeds the accumulator with the first
  # element, so a block whose value has a different shape than that element --
  # a Hash coming back out of #merge over a boxed element -- folds boxed.
  p [{ a: 1 }, { a: 2 }].reduce { |x, y| x.merge(y) }
  p [{ a: 1 }, { b: 2 }].inject { |x, y| x.merge(y) }
  p [{ a: 1 }, { a: 2 }].reduce { |x, y| x.merge(y) { |_k, l, r| l + r } }
  p [{ a: 1 }, { a: 2 }].reduce({}) { |x, y| x.merge(y) }

  rows = [{ "n" => 1 }, { "n" => 2 }, { "m" => 3 }]
  p rows.reduce { |x, y| x.merge(y) }
  p rows.size

  # an each-loop fold and a fold with an explicit seed still agree
  acc = {}
  rows.each { |r| acc = acc.merge(r) }
  p acc

  # arrays fold the same way
  p [[1], [2], [3]].reduce { |x, y| x + y }
  p [1, 2, 3].reduce { |x, y| x + y }
end
