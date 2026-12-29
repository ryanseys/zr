# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "blockless forms return real enumerators" do
  # A blockless map returns a real Enumerator whose `each` re-invokes the
  # captured method. Oracle-verified.

  e = [1, 2].map
  p e.class
  p e
  p e.each { |x| x * 3 }
  p e.size
end

part "container read blockless enumerator" do
  # A blockless enumerator on a value reached through a container -- a String
  # destructured out of an Array, an Array held as a Hash value -- materializes
  # like the statically typed receiver's does, instead of staying untyped.
  pair = [0, "hello"]
  i, text = pair
  p text.each_byte.reduce(0) { |a, b| a + b }
  p text.each_char.to_a
  p text.each_byte.to_a.size
  p text.each_char.map { |ch| ch.upcase }.join
  p text.each_line.to_a
  p text.each_codepoint.sum
  p text.upcase
  p text.length

  [[1, "ab"]].each do |n, s|
    p s.each_char.to_a
    p s.each_byte.sum
  end

  g = { "k" => [1, 2, 3, 4] }
  p g["k"].each_cons(2).map { |a, b| b - a }
  p g["k"].combination(2).select { |a, b| a < b }.size
  p g["k"].each_slice(2).to_a
  p g["k"].permutation(2).to_a.size
end

part "each cons map types" do
  # each_cons(n).map { |a, b, ...| } destructures the n-window into element-typed
  # params, so arithmetic and comparison behave like the elements rather than the
  # window array. A single param |w| still binds the whole window.
  p [1, 2, 3, 4].each_cons(2).map { |a, b| a + b }               # [3, 5, 7]
  p [1, 2, 3, 4].each_cons(2).map { |a, b| a == 2 ? 99 : a + b }  # [3, 99, 7]
  p [1, 2, 3].each_cons(2).map { |a, b| [a, b] }                 # [[1, 2], [2, 3]]
  p [1, 2, 3, 4, 5].each_cons(3).map { |a, b, c| a + b + c }     # [6, 9, 12]
  p [1, 2, 3, 4].each_cons(2).map { |w| w.sum }                  # [3, 5, 7]
  p [1, 2, 3, 4].each_cons(2).map { |(a, b)| a * b }             # [2, 6, 12]
end

part "each with index filter map" do
  # Enumerator#filter_map over each_with_index: keep truthy block values.
  arr = [10, 20, 30, 40]
  puts arr.each_with_index.filter_map { |s, i| i if s > 15 }.inspect
  puts arr.each_with_index.filter_map { |s, i| s + i if i.even? }.inspect
  puts arr.each_with_index.filter_map { |s, i| "#{i}:#{s}" if s < 35 }.inspect

  # A numeric 0 / 0.0 (and "") block value is truthy in Ruby: filter_map keeps
  # it, dropping only nil/false. A C zero-falsy test would wrongly discard them.
  nums = [3, 0, 5]
  puts nums.each_with_index.filter_map { |v, i| v }.inspect
  puts nums.each_with_index.filter_map { |v, i| v * i * 1.0 }.inspect
  puts nums.each_with_index.filter_map { |v, i| v.to_s }.inspect

  # select/reject/count/any?/all? share the same truthiness path: a block that
  # yields a bare 0 is truthy, so select keeps every pair and reject none.
  puts [7, 0, 9].each_with_index.select { |v, i| v - v }.inspect
  puts [7, 0, 9].each_with_index.reject { |v, i| v - v }.inspect
  puts [7, 0, 9].each_with_index.count { |v, i| v - v }
  puts [7, 0, 9].each_with_index.all? { |v, i| v - v }
  puts [7, 0, 9].each_with_index.any? { |v, i| v - v }
end

part "each with index inject" do
  # inject/reduce over each.with_index / each_with_index
  puts [10, 20, 30].each.with_index.inject(0) { |acc, (val, idx)| acc + idx }       # 3
  chars = [1, 2, 3]
  puts chars.each.with_index.inject(0) { |sum, (c, k)| sum + c * (26 ** k) }         # 2081 (base26)
  puts %w[a b c].each.with_index.inject("") { |str, (ch, n)| str + "#{ch}#{n}" }     # a0b1c2
  puts [10, 20].each.with_index.inject(0) { |t, pr| t + pr[0] + pr[1] }              # 31
  puts [5, 6, 7].each.with_index.reduce(100) { |r, (e, m)| r + e - m }               # 115
  puts [10, 20].each.with_index(10).inject(0) { |o, (x, w)| o + w }                  # 21
  puts [1, 2, 3].each_with_index.inject(0) { |q, (y, z)| q + z }                     # 3
end

part "each with index terminals" do
  p [10, 20, 30].each.with_index.to_a
  p [10, 20, 30].each.with_index.map { |v, i| i }
  p [10, 20, 30].each.with_index.any? { |v, i| i > 1 }
  p [10, 20, 30].each.with_index.select { |v, i| i > 0 }
  puts [10, 20, 30].each.with_index.count { |v, i| i > 0 }
  p [10, 20, 30].each.with_index.reject { |v, i| i > 0 }
  p [10, 20, 30].each.with_index.all? { |v, i| v > 5 }
  p [10, 20, 30].each.with_index.none? { |v, i| i > 5 }
  p %w[a b c].each.with_index.to_a
  p %w[a b c].each.with_index.select { |s, i| i.odd? }
  p [5, 6, 7].each_with_index.map { |v, i| v * i }
  p [10, 20].each.with_index(100).to_a
  p [1, 2, 3, 4].each.with_index.count { |v, i| v.even? }
  p [10, 20, 30].each.with_index.collect { |v, i| v + i }
end

part "each with object empty seed" do
  p({ a: 1 }.each_with_object([]) { |x, a| a })

  p({ a: 1 }.each_with_object({}) { |x, a| a })          # Ruby: {}
  p({}.each_with_object([]) { |x, a| a })                # Ruby: []
  v = { a: 1 }.each_with_object([]) { |x, a| a }; p v    # Ruby: []

  p({ a: 1 }.each_with_object([1]) { |x, a| a })         # => [1]
  p({ a: 1 }.each_with_object(0) { |x, a| a })           # => 0
  p({ a: 1 }.each_with_object("s") { |x, a| a })         # => "s"
  p({ a: 1 }.each_with_object([]) { |x, a| a << x })     # => [[:a, 1]]
  p({ a: 1 }.each_with_object([]) { |x, a| a.push(1) })  # => [1]
  p({ a: 1 }.inject([]) { |a, x| a })                    # => []

  p({ a: 1, b: 2 }.each_with_object({}) { |x, a| a[x[0]] = x[1] })
  p({ a: 1 }.each_with_object([]) { |(k, v), a| a << k })
  p([1, 2].each_with_object([]) { |x, a| a })
  p((1..2).each_with_object([]) { |x, a| a })
end

part "enum map chain" do
  a = [1, 2, 3]
  p a.each_index.map { |c| c }
  p a.each_index.collect { |c| c * 10 }
  p a.each_with_index.map { |v, i| v + i }
  p a.each_with_index.flat_map { |v, i| [v, i] }
  p a.each_index.filter_map { |c| c if c > 0 }
end

part "enum with index map" do
  # Enumerator#with_index return value on a stored map/each enumerator
  e = [1, 2, 3].map
  p(e.with_index { |x, i| x * 10 + i })   # map enumerator -> collected array
  g = [1, 2, 3].each
  p(g.with_index { |x, i| p [x, i] })     # each enumerator -> source receiver
  h = %w[a b].collect
  p(h.with_index(1) { |x, i| "#{x}#{i}" })
end

part "enumerator block returns self" do
  p([1, 2, 3].each.each_cons(2) { |a001| a001 })
  p([1, 2, 3].each.each_slice(2) { |a002| a002 })
  p([1, 2, 3].each.each_entry { |a003| a003 })
  p([1, 2, 3].each.each_with_index { |a, i| a })
end

part "enumerator blockless regroup" do
  p([1, 2, 3].each.each_slice(2).to_a)
  p([1, 2, 3].each.each_cons(2).to_a)
  p([1, 2, 3].each.cycle.first(5))
  p([1, 2, 3].each.reverse_each.to_a)
  p((1..3).each.each_slice(2).to_a)
  p([1, 2, 3].each.each_with_index.to_a)
  a = [1, "x"]
  p(a.cycle.first(5))
end

part "enumerator chain new" do
  a = [1, 2].each
  b = [3, 4].each
  p Enumerator::Chain.new(a, b).to_a
  p (a + b).to_a
end

part "enumerator each entry receiver" do
  v = (1..3).each.each_entry { |x| x }
  p v
  v2 = (1..5).each.each_slice(2) { |s| s }
  p v2
  v3 = [1, 2, 3].each.each_entry { |x| x }
  p v3
  v4 = [1, 2, 3].each_entry { |x| x }
  p v4
  v5 = (1..3).each_entry { |x| x }
  p v5
end

part "enumerator lazy" do
  # Enumerator::Lazy over an integer range or array: the whole chain of
  # map/select/reject/filter/take_while fuses into one loop that pulls only as
  # many elements as the terminal (first(n) / take(n) / to_a / force) needs, so an
  # endless range works.

  p (1..Float::INFINITY).lazy.map { |x| x * 2 }.first(5)
  p (1..Float::INFINITY).lazy.select { |x| x.even? }.first(3)
  p (1..).lazy.select { |x| x % 3 == 0 }.first(4)

  # chained transforms
  p (1..10).lazy.map { |x| x * x }.select { |x| x > 10 }.first(2)
  p (1..100).lazy.select { |x| x.even? }.map { |x| x * 10 }.first(3)
  p (1..20).lazy.reject { |x| x.even? }.first(5)

  # array source + to_a / take
  p [1, 2, 3, 4].lazy.map { |x| x + 1 }.to_a
  p [10, 20, 30, 40, 50].lazy.select { |x| x > 25 }.to_a
  p (1..10).lazy.take_while { |x| x < 5 }.to_a

  # first with no count still returns a single element (existing path)
  p (1..Float::INFINITY).lazy.select { |x| x > 100 }.first
end

part "enumerator produce pair" do
  p(Enumerator.produce([0, 1]) { |a, b| [b, a] }.first(2))
  p(Enumerator.produce([0, 1]) { |a, b| [b, a + b] }.take(5))
  p(Enumerator.produce(1) { |n| n + 1 }.first(3))
end

part "enumerator records alias name" do
  p [1, 2].collect.inspect
  p [1, 2].filter.inspect
  p [1, 2].find_all.inspect
  p({ a: 1 }.each_pair.inspect)
  p({ a: 1 }.keep_if.inspect)
end
