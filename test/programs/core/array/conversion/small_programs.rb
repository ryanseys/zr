# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "chain with no argument answers the receiver s own" do
  # Array#chain with no argument: the eager .chain.to_a is just the receiver's
  # own elements.
  p([1, 2, 3].chain.to_a)
  p([1, 2].chain([3, 4]).to_a)
  p([1, 2].chain([3], [4, 5]).to_a)
  a = []
  p a.chain.to_a
  p(["x", "y"].chain.to_a)
end

part "hash flatten depth" do
  # Hash#flatten(depth): to_a.flatten(depth) semantics -- depth >= 2 expands
  # array values, 0 keeps the pairs, negative flattens completely (the
  # argless interleave keeps its fast arm).
  h = { a: [1, 2], b: 3 }
  p h.flatten
  p h.flatten(0)
  p h.flatten(1)
  p h.flatten(2)
  p h.flatten(-1)
  g = { x: [1, [2, 3]], y: 4 }
  p g.flatten(2)
  p g.flatten(3)
end

part "permutation answers the k element permutations blockless" do
  # Array#permutation on integer arrays, mirroring combination: blockless returns
  # an array of the k-element permutations; the block form yields each one.
  p [1, 2, 3].permutation(2).to_a
  p [1, 2, 3].permutation.to_a          # argless = full-length permutations
  p [1, 2, 3].permutation(0).to_a       # one empty permutation
  p [1, 2].permutation(5).to_a          # k > length -> none
  p [1, 2, 3].permutation(2).map { |pr| pr.sum }
  acc = []
  [1, 2, 3].permutation(2) { |pr| acc << pr.sum }
  p acc
end

part "sum minmax and the float comparisons answer what cruby" do
  # Array/Float/Integer conformance
  p([1.1, 1.1, 2.2].uniq)          # Float array uniq
  p Array.new                       # bare Array.new as direct p arg
  a = []
  p a.sum(0.0)                      # empty array sum with Float init
  p([1, 2, 3].sum(0.5))             # Integer array sum with Float init
  p([2, 2].all?(2))                 # all? with a value pattern
  p([1, 2, 3].none?(4..9))          # none? with a Range pattern
  p([1, 5, 3].any?(4..9))           # any? Range pattern
  p(["ab", "cd"].none?(/a/))        # none? with a Regexp pattern
  p(["ab", "cd"].any?(/a/))         # any? Regexp pattern
  p((-0.0).abs)                     # Float#abs of negative zero
  p((0.0 * -1.0).magnitude)         # Float#magnitude negative zero
  p(5.downto(1.5).to_a)             # downto with a Float limit
  p(1.upto(3.5).to_a)               # upto with a Float limit
end
