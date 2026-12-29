# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "combination returns enumerator" do
  p([1, 2, 3].combination(2).class)
  p([1, 2, 3].permutation(2).class)
  p([1, 2, 3].repeated_combination(2).class)
  a001 = [1, 2, 3]
  p a001.combination(2).class
  v001 = a001.permutation(2); p v001.class
  p([1,2,3].combination(2).to_a)
  p([1,2,3].permutation(2).to_a.size)
  r = []; [1,2,3].combination(2) { |x| r << x }; p r
end

part "cycle stops once the block empties the array" do
  a = [1, 2, 3]
  n = 0
  a.cycle { n += 1; a.clear }
  p n
  a = [1, 2, 3]
  r = []
  a.cycle(5) { |x| r << x; a.shift if r.size == 2 }
  p r
  p [1, 2].cycle(-1) { raise "never" }
end

part "enumerator product block" do
  Enumerator.product([1, 2], [3]) { |a, b| p [a, b] }
  r = Enumerator.product([1, 2], [3]) { |a, b| }
  p r
  p Enumerator.product([1, 2], [3]).to_a
end

part "reduce array accumulator" do
  # `acc + elem` on an array accumulator answers a BOXED array -- the concat runs
  # through the poly adder -- which cannot be assigned to the array pointer the
  # accumulator slot holds, so the C would not compile at all.
  g = [[1, 2], [3, 4]]
  p g.reduce([]) { |acc, r| acc + r }
  p g.inject([]) { |acc, r| acc + r }

  p({ a: [1, 2], b: [3] }.reduce([]) { |acc, (_k, v)| acc + v })

  p [[1], [2, 3]].reduce([]) { |acc, r| acc + r }
  p [["a"], ["b"]].reduce([]) { |acc, r| acc + r }
  p [[1, 2]].reduce([9]) { |acc, r| acc + r }

  # the scalar accumulators are unchanged
  p [1, 2, 3].reduce(0) { |a, x| a + x }
  p [1, 2, 3].reduce("") { |a, x| a + x.to_s }
  p [1, 2, 3].reduce(:+)
end

part "reverse each rindex fill and combination while the block" do
  a = [1, 2, 3]
  r = []
  a.reverse_each { |c| r << c; a.clear }
  p r
  a = [1, 2, 3, 4]
  r = []
  p a.rindex { |c| r << c; a.pop; false }, r
  a = [1, 2, 3, 4]
  a.fill { |i| a.pop; i }
  p a
  a = [1, 2, 3]
  r = []
  a.combination(2) { |c| r << c; a.clear }
  p r
  a = [1, 2, 3]
  r = []
  a.permutation(2) { |c| r << c; a.clear }
  p r.size
end

part "sort by array key" do
  # sort_by with an array-returning block (the multi-key sort idiom) orders
  # element-wise, as `<=>` on Arrays does.
  p [[1, 2], [1, 1], [0, 5]].sort_by { |a, b| [a, b] }
  p ["bb", "a", "ccc"].sort_by { |s| [s.length, s] }
  p [["b", 2], ["a", 2], ["a", 1]].sort_by { |x, y| [x, y] }
  p [3, 1, 2].sort_by { |x| -x }
  rows = [{ n: "z", v: 1 }, { n: "a", v: 1 }]
  p rows.sort_by { |r| [r[:v], r[:n]] }.map { |r| r[:n] }
end

part "sort by orders in place and answers the receiver" do
  a = [3, 1, 2]
  r = a.sort_by! { |x| -x }
  p a
  p r
  s = %w[ccc a bb]
  s.sort_by! { |w| w.length }
  p s
  f = [2.5, 0.5, 1.5]
  f.sort_by! { |g| g }
  p f
  mixed = [3, "b", 1, "a"]
  mixed.sort_by! { |m| m.to_s }
  p mixed
  e = []
  p e.sort_by! { |q| q }
  orig = [5, 1, 9]
  ali = orig
  ali.sort_by! { |z| z }
  p orig
end

part "sort keeps equal elements in order and min n takes rubys" do
  # ruby sorts with one stable merge sort on every system since 4.1, so
  # equal elements keep their order. max(n) and min(n) first drop elements in
  # their own partition, so which equal ones stay, and in what order, is ruby's.
  p [24, 14, 34, 29, 4, 9, 39].sort { 0 }
  p (1..40).to_a.max(7) { |x, y| x % 5 <=> y % 5 }
  p (1..40).to_a.min(7) { |x, y| x % 5 <=> y % 5 }
  p (1..12).map { |n| (1..n).to_a.sort { 0 } == (1..n).to_a }
end

part "zip with no argument wraps each element in a one element" do
  # Array#zip with nothing to zip against: each element alone in a one-element
  # array. Every zip arm was written for at least one argument, so this was
  # refused as an unsupported call.
  p([1, 2].zip)
  p([].zip)
  p(["a", "b"].zip)
  p([[1], [2]].zip)
  p([1.5].zip)

  # with arguments, unchanged
  p([1, 2].zip([3, 4]))
  p([1, 2].zip([3, 4], [5, 6]))
end
