# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "array zero arg set ops" do
  a = [1, 2, 3]
  p a.difference
  p a.intersection
  p a.fetch_values
  p a.union
  b = ["x", "y"]
  p b.difference
  p b.intersection
  p [].difference
end

part "reduce array set ops" do
  # Folding an array of arrays with `&` or `|`: the block parameters are boxed
  # when the receiver is a local. The operator is the Array set operation, not
  # integer bitwise arithmetic.
  l = [[1, 2], [2, 3], [2, 5]]
  p l.reduce { |a, b| a & b }
  p l.reduce { |a, b| a | b }
  p l.inject { |a, b| a & b }
  p l.reduce([1, 2, 9]) { |a, b| a & b }
  p l.reduce([]) { |a, b| a | b }
  s = [%w[a b], %w[b c]]
  p s.reduce { |a, b| a & b }
  p s.reduce { |a, b| a | b }
  m = [[1, 2], ["a", 2]]
  p m.reduce { |a, b| a & b }
  p [1, 3, 7].reduce { |a, b| a & b }
  p [1, 2, 4].reduce { |a, b| a | b }
  p [true, true].reduce { |a, b| a & b }
  p [[1, 2]].reduce { |a, b| a & b }
  p l.reduce(:&)
  p l.reduce(:|)
end

part "size include subset and map answer on a set built from a" do
  s = Set[3, 1, 2, 1]
  p s.size
  p s.include?(2)
  p (Set[1, 2] | Set[2, 3]).to_a.sort
  p Set[1, 2].subset?(Set[1, 2, 3])
  p s.map { |x| x * 2 }.sort
end
