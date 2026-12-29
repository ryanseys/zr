# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "an empty container as an element makes the outer literal a" do
  # An empty container literal as an array element is a non-scalar value: the
  # outer literal must become a poly array, not collapse to an int array that
  # stores the nested pointer as an integer.
  x = [[], 1, 2, 3]
  p x
  y = [{}, 5]
  p y.length
  p x[0] == []
end

part "poly array assoc" do
  # Array#assoc / #rassoc on a mixed array. Each element is itself a
  # sub-array; assoc(key) returns the sub-array whose first element
  # matches key, rassoc(val) matches against the second element.

  data = [[1, "one"], [2, "two"], [3, "three"]]
  puts data.assoc(2).inspect
  puts data.rassoc("three").inspect
  # Miss → nil.
  puts data.assoc(99).inspect
end

part "poly array compact" do
  # `Array#compact` on an array with heterogeneous elements and
  # possible nils returns a new array with the nils removed.

  puts [1, nil, 2, nil, 3].compact.inspect

  # Heterogeneous (mix of int + string + nil) still works.
  a = [1, nil, "two", nil, :three, nil]
  puts a.compact.inspect

  # No-nil array passes through unchanged.
  puts [1, 2, 3].compact.inspect
end

part "poly array compact bang" do
  # Array#compact! on a mixed array removes the nils in place, and
  # returns the receiver. (It returns nil when nothing was removed,
  # and this example does not test that case.)
  a = [1, nil, 2, nil, 3]
  a.compact!
  puts a.inspect

  # Mixed types with nils interleaved
  b = ["a", nil, :sym, nil, 42]
  b.compact!
  puts b.inspect

  # Already nil-free
  c = [1, "two", :three]
  c.compact!
  puts c.inspect
end

part "poly array flatten" do
  # Array#flatten on a deep nested mixed array and on a uniform
  # array of Integer arrays (the `[[a,b],[c,d]]` form).

  # Deep recursive nesting: flatten goes into each nested array,
  # whatever its element type.
  puts [[1, [2, [3]]]].flatten.inspect

  # Heterogeneous mix of scalar + array elements.
  puts [1, "two", [3, [:four, 5.0]]].flatten.inspect

  # Uniform [[int...]] flattens to an array of Integers.
  puts [[1, 2], [3, 4], [5]].flatten.inspect

  # Empty array.
  puts [].flatten.inspect
end

part "poly array range aref" do
  # Range indexing on a poly (mixed-element) array: arr[a..b] / arr[a...b]
  # returns a subarray, like the typed-array receivers already did. Doom's WAD
  # reader slices its directory (a poly array of entries) between two markers:
  # `@directory[start_idx + 1...end_idx]`.
  arr = []
  arr << 1
  arr << "two"
  arr << :three
  arr << 4.5
  arr << [5]

  i = arr.index { |e| e == 1 }
  j = arr.index { |e| e == 4.5 }
  raise "missing marker" unless i && j

  p arr[i + 1...j]
  p arr[i..j]
  p arr[1..2]
  p arr[2..]
  p arr[1...1]
  p arr[-3..-2]
end
