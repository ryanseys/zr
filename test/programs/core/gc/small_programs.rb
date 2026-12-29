# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "array cycle bang forms and values at" do
  p [1, 2, 3].cycle(2).to_a
  c = []
  [1, 2].cycle(2) { |x| c << x }
  p c
  p [1, 2].cycle(0).to_a
  p [[1, [2, 3]], [4]].flatten!
  a = [1, 2]
  p a.flatten!
  b = [3, 1, 2]
  b.sort_by! { |x| -x }
  p b
  p [1, 2, 3].values_at(0, 2, 5)
  p [1, 2, 3].values_at(0..1)
  p [1, 2, 3, 4, 5].values_at(3..9)
end

part "array cycle bounded" do
  # <array>.cycle.first(n) / .take(n) consume the infinite cycle by a bounded count.
  # Unbounded forms (cycle.to_a / .each / bare cycle) remain a compile-time reject so
  # they can never hang -- see the note in the PR; they are intentionally not tested
  # here (they do not compile).
  p [1, 2, 3].cycle.first(7)
  p [1, 2, 3].cycle.take(2)
  p ["a", "b"].cycle.first(5)
  p [10, 20, 30].cycle.first(0)
  p [42].cycle.take(4)
  # a negative count is an ArgumentError, matching Enumerable#first/#take
  begin
    [1, 2, 3].cycle.first(-1)
  rescue ArgumentError => e
    p e.message
  end
  begin
    [1, 2, 3].cycle.take(-2)
  rescue ArgumentError => e
    p e.message
  end
  # the finite block form cycle(n) { } is unchanged
  out = []
  [1, 2].cycle(3) { |x| out << x }
  p out
end

part "array cycle enumerator" do
  # Blockless cycle(n) on an array returns an Enumerator. to_a and first(n)
  # on it give the repeated elements.
  p([].cycle(2).to_a)
  p([1,2].cycle(2).to_a)
  p([].cycle(0).to_a)
  a = [1,:b]
  p a.cycle(2).to_a
  p a.cycle(2).first(3)
  r = []
  a.cycle(2) { |x| r << x }
  p r
end

part "empty array cycle" do
  p([].cycle(2) { |x| p x })
  p([].cycle { |x| p x })
  p([].cycle(0).to_a)
  p([].cycle(2).class)
  v = [].cycle(2).to_a
  p v
  p([1].cycle(2) { |x| p x })
end

part "enumerable zip compact cycle chain over range and hash" do
  p (1..3).zip([4, 5, 6], [7, 8, 9])
  p (1..5).compact
  p (1..3).chain([4, 5]).to_a
  seen = []
  (1..3).cycle(2) { |x| seen << x }
  p seen
  p({ a: 1, b: 2 }.zip([10, 20]))
  p({ a: 1 }.rehash)
  p "hello".tr_s("l", "r")
  p "aabbcc".tr_s("a-c", "x")
  s = "hello"
  p s.tr_s!("l", "r")
  p s
  p "clean".scrub!
end

part "enumerator cycle size" do
  p [1, 2].cycle.size
  p [1, 2].cycle(2).size
  p [1, 2].cycle(0).size
  p [].cycle.size
end

part "range cycle block" do
  # Range#cycle block form: the counted form repeats the materialized int
  # range n times; the argless form cycles forever until a block break.
  a = []
  (1..3).cycle(2) { |x| a << x }
  p a

  b = []
  (0...3).cycle(1) { |x| b << x * 10 }
  p b

  n = 0
  (1..5).cycle { |x| n += x; break if n > 20 }
  p n

  # argless Array#cycle
  m = 0
  [1, 2, 3].cycle { |x| m += x; break if m > 10 }
  p m
end
