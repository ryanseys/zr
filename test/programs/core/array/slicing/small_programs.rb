# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a blockless cycle repeated permutation slice before slice" do
  # Blockless enumerator materialization: cycle(n), repeated_permutation,
  # slice_before/slice_after with a pattern value, and each_entry.
  a = [1, 2]
  p a.cycle(2).to_a          # [1, 2, 1, 2]
  p a.cycle(0).to_a          # []
  b = [1, 3, 2, 3, 4]
  p b.slice_before(3).to_a   # [[1], [3, 2], [3, 4]]
  p b.slice_after(3).to_a    # [[1, 3], [2, 3], [4]]
  p ["x", "y", "x"].slice_before("x").to_a  # [["x", "y"], ["x"]]
  c = [1, 2, 3]
  p c.each_entry.to_a        # [1, 2, 3]
  r = []
  a.repeated_permutation(2) { |x| r << x }
  p r                        # [[1, 1], [1, 2], [2, 1], [2, 2]]
  p [5, 6].repeated_permutation(2).to_a  # [[5, 5], [5, 6], [6, 5], [6, 6]]
  p a.repeated_permutation(0).to_a       # [[]]
end

part "fill over a range counts a negative end from the end and" do
  # fill(value, range): a negative end counts from the end and an endless one
  # runs to the last element. Unnormalized, `fill(v, 2..)` grew the array until
  # the process died and `fill(v, 1..-1)` filled nothing.
  a=[1,2,3,4,5]
  p a.fill(9, 1..-1)
  b=[1,2,3,4,5]
  p b.fill(9, 2..)
  c=[1,2,3,4,5]
  p c.fill(9, 1..2)
  d=[1,2,3,4,5]
  p d.fill(9, 2)
  e=[1,2,3,4,5]
  p e.fill(9, 1...3)
  f=[1,2,3,4,5]
  p f.fill(9, -2..)
  g=[1,2,3]
  p g.fill(9, 0..9)
  h=["a","b","c"]
  p h.fill("z", 1..-1)
end

part "fill with a value the element type refuses rebuilds the" do
  # Array#fill with a value incompatible with the element type rebuilds the
  # result as a poly array (CRuby just mixes the element in); positional and
  # range spans, and the compatible typed fills keep their arms.
  p [1, 2, 3, 4, 5].fill("x", 1, 2)
  p [1, 2, 3, 4, 5].fill("x", 1..3)
  p [1, 2, 3].fill(9)
  a = [1, 2, 3, 4, 5]
  a.fill("y", 2, 1)
  p a
  p %w[a b c].fill("z", 1)
end

part "first and last on an empty array answer nil" do
  # Array#first / Array#last on an empty array return nil,
  # not SP_INT_NIL printed as a huge negative number.
  # CRuby returns nil for [].first and [].last.

  puts [].first.inspect
  puts [].last.inspect
  puts [].first.nil?.inspect
  puts [].last.nil?.inspect
  puts [1, 2, 3].first.inspect
  puts [1, 2, 3].last.inspect
  puts [1, 2, 3].first(2).inspect
  puts [1, 2, 3].last(2).inspect
end

part "float array first last nil" do
  # FloatArray#first/#last on an empty array return nil (float? nullable),
  # not 0.0. A non-empty array yields the value as a plain float, and the
  # value flows transparently through arithmetic (the float? rides as a
  # double; base_type strips the `?`).
  a = [1.5, 2.5]
  p a.first
  p a.last
  p a.first.nil?

  b = [3.0, 4.0]
  b.pop
  b.pop
  p b.first
  p b.last
  p b.first.nil?

  c = [10.5, 4.5]
  p c.last - c.first        # float? - float? -> float
  x = c.last
  p x + 1.0                 # float? flowing into bare-float arithmetic
end

part "range bsearch" do
  # Integer Range#bsearch in find-minimum mode: the block returns truthy
  # for the upper half; bsearch returns the smallest member where it does,
  # or nil when no member qualifies.
  p (1..100).bsearch { |x| x >= 42 }
  p (1..100).bsearch { |x| x >= 1 }
  p (1..100).bsearch { |x| x >= 100 }
  p (1..100).bsearch { |x| x >= 200 }
  p (0...10).bsearch { |x| x >= 7 }
  p (0...10).bsearch { |x| x >= 9 }
  p (0...10).bsearch { |x| x >= 10 }
  p (5..5).bsearch { |x| x >= 5 }
end

part "range bsearch float" do
  # Range#bsearch over a float-bounded range bisects the real interval (a
  # float member, or nil), and does not raise "can't iterate from Float".
  # Integer ranges keep their index bisection.
  p((0.1...2.3).bsearch { |x| x > 1.0 })
  p((0.0..10.0).bsearch { |x| x >= 4.0 })
  p((0.1...2.3).bsearch { |x| x > 3 })
  p((-5.0..5.0).bsearch { |x| x >= 0 })
  p((1..10).bsearch { |x| x >= 4 })
  p((1..10).bsearch { |x| x > 100 })
  p((0..8).bsearch { |x| x * x >= 33 })
end

part "range overlap array flatten depth" do
  # Range#overlap? on two numeric ranges, plus Array#flatten(n)
  # with a depth-bounded variant.

  puts (1..5).overlap?(4..10)
  puts (1..3).overlap?(5..10)
  puts (5..10).overlap?(1..3)
  puts (1..10).overlap?(20..30)

  # Depth-bounded flatten.
  puts [[1, [2, [3, [4]]]]].flatten(1).inspect
  puts [[1, [2, [3, [4]]]]].flatten(2).inspect
  puts [[1, [2, [3, [4]]]]].flatten(3).inspect
  # Unbounded still works (no arg).
  puts [[1, [2, [3]]]].flatten.inspect

  # Depth-bounded flatten unboxes float and string sub-arrays one level too
  # (the bounded walker handles IntArray / StrArray / FloatArray / PolyArray).
  puts [[1.5, 2.5], [3.5]].flatten(1).inspect
  puts [["a", "b"], ["c"]].flatten(1).inspect
end

part "safe nav array returning" do
  # `x&.keys` / `&.values` / `&.to_a` on a receiver that is not statically a
  # Hash: the result is nil for a nil receiver, and an Array for a Hash.
  x = nil
  p(x&.keys)
  p(x&.values)
  p(x&.to_a)
  rows = [{ "a" => 1 }]
  p(rows.first&.keys)
  p(rows.first&.values)
  p(rows.first&.to_a)
  h = { "a" => 1 }
  p(h&.keys)
  p(rows.first&.size)
  r2 = [["x", "y"]]
  p(r2.first&.reverse)
  empty = []
  p(empty.first&.keys)
end

part "values at reads a beginless endless or out of range span" do
  a = [1, 2, 3, 4, 5]
  p a.values_at(2..)
  p a.values_at(2...)
  p a.values_at(..2)
  p a.values_at(...2)
  p a.values_at(nil..2)
  p a.values_at(1..3)
  p a.values_at(1..9)
  p a.values_at(-2..)
  p a.values_at(7..9)
  p a.values_at(0, 2..3)
  p([1, 2, 3, 4, 5].fill(9, 2..))
  s = ["a", "b", "c"]
  p s.values_at(1..)
  p s.values_at(..1)
end
