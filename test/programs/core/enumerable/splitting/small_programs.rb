# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "chunk answers one pair per run so a repeated key opens a" do
  p [1, 1, 2, 2, 2, 3].chunk { |x| x }.map { |k, v| [k, v.size] }
end

part "chunk first class" do
  # int_array.chunk { |x| key }.to_a returns a first-class array of [key, [members]]
  # pairs (consecutive equal keys grouped), so p/indexing/iteration work.
  p [1, 1, 2, 3, 3].chunk { |x| x }.to_a
  p [1, 2, 3, 4].chunk { |x| x.even? ? 1 : 0 }.to_a
  p [1, 1, 1].chunk { |x| x }.to_a
  p [5].chunk { |x| x }.to_a
  # the result is a real array: destructure pairs and chain
  p [1, 1, 2, 2, 2, 3].chunk { |x| x }.to_a.map { |k, grp| [k, grp.sum] }
  p [1, 1, 2, 3, 3].chunk { |x| x }.to_a.length
  # the existing inspect form still works
  p [1, 1, 2].chunk { |x| x }.to_a.inspect
end

part "chunk while without block" do
  begin
    [1, 2, 3].chunk_while
  rescue ArgumentError => e
    p e.class
  end
  begin
    [1, 2, 3].slice_when
  rescue ArgumentError => e
    p e.class
  end
end

part "partition boxed predicate" do
  # A partition block whose value is boxed: `if (rbval)` is not valid C, and
  # Ruby's truthiness is "not nil and not false" anyway. The C would not compile.
  e = [1, nil, 2]
  p e.partition { |x| x }
  p [1,2,3].partition { |x| x > 1 }
  p [nil, false, 1].partition { |x| x }
  p ["a", nil].partition { |x| x }
end

part "the chunk family groups consecutive elements by a block" do
  # The chunk family groups CONSECUTIVE elements of an enumerable.

  # `chunk` groups runs that share a block-computed key into [key, [run]] pairs.
  runs = [1, 1, 2, 3, 3, 3, 1].chunk { |x| x }.map { |key, group| [key, group.size] }
  p runs                                    # [[1, 2], [2, 1], [3, 3], [1, 1]]

  # Group numbers by even/odd.
  parity = [2, 4, 5, 7, 8].chunk(&:even?).to_a
  p parity                                  # [[true, [2, 4]], [false, [5, 7]], [true, [8]]]

  # `chunk_while` cuts between two adjacent elements when the block is false --
  # here, keeping ascending-by-one runs together.
  ascending = [1, 2, 4, 5, 6, 9].chunk_while { |i, j| i + 1 == j }.to_a
  p ascending                               # [[1, 2], [4, 5, 6], [9]]

  # `slice_when` is its negation: it cuts when the block is TRUE.
  gaps = [1, 2, 4, 9, 10, 11, 12, 0].slice_when { |i, j| i + 1 != j }.to_a
  p gaps                                    # [[1, 2], [4], [9, 10, 11, 12], [0]]
end
