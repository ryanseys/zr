# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "lazy first no stage" do
  # `first` needs no stage between it and the lazy source: `e.lazy.first(2)` is
  # as well defined as `e.lazy.map { }.first(2)`, but only the staged form was
  # recognized and the bare one answered nil.
  p([1, 2, 3].each.lazy.first(2))
  p([1, 2, 3].each.lazy.first)
  p([1, 2, 3].lazy.first(2))
  p([1, 2, 3].each.lazy.to_a)
  p([1, 2, 3].each.to_a)
  p((1..9).each.lazy.first(3))
  p([1, 2, 3].each.lazy.map { |x| x * 2 }.first(2))
  p((1..Float::INFINITY).lazy.first(3))
end

part "min and max with a count answer that many ordered and" do
  p (1..10).min(3)
  p (1..10).max(3)
  p [5, 1, 4, 2].min(2)
  p [5, 1, 4, 2].max(2)
  p [1, 2].min(9)
  p [1, 2].min(0)
end

part "slice when chunk while slice before and slice after cut on" do
  a = [1, 2, 4, 9, 10, 11, 12, 15]
  p a.slice_when { |i, j| i + 1 != j }.to_a
  p a.chunk_while { |i, j| i + 1 == j }.to_a
  p [1, 1, 2, 3, 3].chunk_while { |i, j| i == j }.to_a
  p [1, 2, 3, 4, 5].slice_before { |x| x.even? }.to_a
  p [1, 2, 3, 4, 5].slice_after { |x| x.even? }.to_a
  p [1, 2, 3, 4, 5].slice_before(3).to_a
  p [1, 2, 3, 4, 5].slice_after(3).to_a
  p ["a", "b1", "c"].slice_before(/\d/).to_a
end
