require "set"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a blockless each is an enumerator and the constructor" do
  # A blockless Set#each raised LocalJumpError -- the method is written with
  # yield -- where CRuby answers an Enumerator, and the constructor refused an
  # Enumerator operand because nothing said an Enumerator is enumerable.

  # a blockless Set#each is an Enumerator over the members
  p Set[1, 2].each.to_a

  # the constructor takes any Enumerable, including an Enumerator
  p Set.new([1, 2].each).to_a
  p Set.new([1, 2]).to_a
  p Set.new((1..3)).to_a
  p Set.new({ a: 1 }).to_a
  p Set.new([1, 2]) { |x| x * 2 }.to_a
  p Set.new(Set[5, 6]).to_a

  # the block form and the rest of the surface are unchanged
  r = []
  Set[3, 4].each { |x| r << x }
  p r
  p Set[1, 2].map { |x| x + 1 }
  p Set[1, 2].to_a
  p Set[1, 2].include?(2)
end

part "a range is an operand for every combinator and for merge" do
  p((Set[1, 2] & (2..4)).to_a)
  p((Set[1, 2] | (2..4)).to_a)
  p((Set[1, 2] + (2..4)).to_a)
  p(Set[1,2].union(2..4).to_a)
  p(Set[1,2].intersection(2..4).to_a)
  p((Set["a", "b"] & ("a".."c")).to_a)
  p(Set.new(1..3).to_a)
  s = Set[1]; s.merge(2..3); p s.to_a
  t = Set[1,2,3]; t.subtract(2..3); p t.to_a
  u = Set[9]; u.replace(1..2); p u.to_a
  p((Set[1,2,3] - (2..4)).to_a)
end

part "and build fresh sets and subset and superset compare" do
  # Set operators and queries over the array-backed bundled set: & | - build
  # fresh sets, subset?/superset? compare membership, to_a/map expose the
  # elements (map returns an Array, as in CRuby).
  a = Set[1, 2, 3]
  b = Set[2, 3, 4]
  p (a & b).size
  p (a | b).size
  p (a - b).size
  p a.subset?(b)
  p Set[2, 3].subset?(a)
  p a.superset?(Set[1, 2])
  p Set[1, 2].to_a.sort
  p Set[1, 2, 3].map { |x| x * 2 }.sort
  p (a & b).to_a.sort
  p (a | b).to_a.sort
  p (a - b).to_a.sort
  p a.intersection(b).size
  p a.union(b).size
  p a.difference(b).size
end

part "and enumerate the operand so the result follows the" do
  # The intersection and difference ENUMERATE the operand and consult the
  # receiver, so a Hash operand contributes its [key, value] pairs and the result
  # follows the operand's order. Asking the operand for #include? instead read a
  # Hash by key, and kept the receiver's order.
  p((Set[1, 2] & { 1 => :a }).to_a)
  p((Set[1, 2] - { 1 => :a }).to_a)
  p((Set[[:a, 1]] & { a: 1 }).to_a)
  p((Set[[:a, 1]] - { a: 1 }).to_a)

  p((Set[1, 2] & [2, 1]).to_a)
  p((Set[1, 2, 3] & [3, 1]).to_a)
  p((Set[1, 2] - [2]).to_a)
  p((Set[1, 2] & Set[2, 3]).to_a)
  p((Set[1, 2] - Set[2, 3]).to_a)
  p((Set[1, 2] & []).to_a)
  p((Set[1, 2] - []).to_a)
  p((Set[1, 2] | { 3 => :c }).to_a)
  p((Set[1, 2] ^ Set[2, 3]).to_a)
end

part "container read set enumerable" do
  # A Set read out of a container (poly receiver) iterates through the
  # generated to_a hook: map/select run over its elements, inject(:op)
  # folds through the numeric tower.
  h = { a: Set.new([1, 2, 3]) }
  p h[:a].map { |x| x }
  p h[:a].select { |x| x > 1 }
  p h[:a].inject(:+)
  p h[:a].inject(:*)
  p [[1, 2, 3]][0].inject(:+)
end

part "delete is a no op for a missing element and returns the" do
  s = Set.new
  s.add(1)
  s.add(2)
  s << 3
  s.add(2)
  puts s.size
  puts s.include?(2)

  s.delete(2)
  puts s.include?(2)
  puts s.size

  # deleting a missing key is a no-op and still returns the set (chainable)
  s.delete(99).add(4)
  puts s.size
  puts s.include?(4)
  puts s.member?(1)
  puts s.empty?
end

part "divide groups by a one parameter block s value and by a" do
  s = Set[1, 2, 3, 4, 5, 6]
  p s.divide { |x| x % 3 }.map { |sub| sub.to_a.sort }.sort
  p Set[1, 2, 3, 4].divide { |x, y| (x - y).abs == 1 }.map { |sub| sub.to_a.sort }.sort
  p Set[1, 2, 3].divide { |x, y| x - y == 1 }.map { |sub| sub.to_a.sort }.sort
end

part "frozenerror names the receiver and a binary operator on a" do
  # Two Set rows: the FrozenError names the receiver ("can't modify
  # frozen Set: Set[1]"), and a binary op on a Set SUBCLASS answers the
  # subclass. (Found by the 2026-08-24 probe sweep.)
  begin
    Set[1].freeze.add(2)
  rescue FrozenError => e
    puts e.message
  end
  k = Class.new(Set)
  p (k[1] | Set[2]).class == k
end

part "marshal round trip set" do
  p Marshal.load(Marshal.dump(Set[1, 2])).to_a.sort
end

part "max min and sort take a comparator block and max takes a" do
  p(Set[3, 1, 2].max { |x, y| y <=> x })
  p(Set[3, 1, 2].min { |x, y| y <=> x })
  p(Set[3, 1, 2].sort { |x, y| y <=> x })
  p([3,1,2].max { |x, y| y <=> x })
  p(Set[3,1,2].max(2))
  p(Set[3,1,2].sort_by { |x| -x })
end

part "set builds a set from its arguments and drops the" do
  # Set[...] class-method constructor (CRuby's Set.[]).

  s = Set[1, 2, 3, 2, 1]
  puts s.size
  puts s.include?(2)
  puts s.include?(9)

  empty = Set[]
  puts empty.empty?

  t = Set["a", "b", "a"]
  puts t.size
  t << "c"
  puts t.size
end

part "small api matchdata size set join complex i method source" do
  # Small API wins: MatchData#size/#length, Set#join, the Complex::I
  # imaginary-unit constant (and that it multiplies to -1), and Method's
  # source_location/super_method (nil for a builtin, matching CRuby's C-method).

  m = "2026-06".match(/(\d+)-(\d+)/)
  p m.size
  p m.length
  p Set[1, 2, 3].join("-")
  p Complex::I
  p(Complex::I * Complex::I)
  p 5.method(:+).source_location
  p 5.method(:+).super_method
end

part "subtract flatten map select reject classify and divide" do
  s = Set[1, 2, 3, 4]
  p s.subtract([2, 3]).to_a.sort
  p s.replace([9, 8, 8, 7]).to_a.sort
  p Set[Set[1, 2], Set[3, Set[4]]].flatten.to_a.sort
  p Set[Set[1, 2], Set[3]].flatten!.to_a.sort
  p Set[1, 2].flatten!
  m = Set[1, 2, 3]; m.map! { |x| x * 10 }; p m.to_a.sort
  p Set[1, 2, 3, 4].select! { |x| x.even? }.to_a.sort
  p Set[2, 4].select! { |x| x.even? }
  p Set[1, 2, 3, 4].reject! { |x| x.even? }.to_a.sort
  p Set[1, 2, 3, 4, 5].classify { |x| x % 3 }.transform_values { |v| v.to_a.sort }
  p Set[1, 2, 3, 4].divide { |i| i % 3 }.map { |g| g.to_a.sort }.sort
  p Set[1, 2, 3, 4].divide { |x, y| (x - y).abs == 1 }.map { |g| g.to_a.sort }.sort
end
