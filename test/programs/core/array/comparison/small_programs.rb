# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bsearch find any mode follows the comparator protocol" do
  # A Numeric block result selects find-any mode: 0 is a hit, negative
  # searches the lower half, positive the upper; a non-hit answers nil. The
  # boolean find-minimum mode still works alongside it.

  a = [0, 4, 7, 10, 12]
  p a.bsearch { |x| 7 <=> x }
  p a.bsearch { |x| 10 <=> x }
  p a.bsearch_index { |x| 12 <=> x }
  p(a.bsearch { |x| 3 <=> x })
  p a.bsearch { |x| x >= 10 }
  p [1, 2, 3].bsearch { |x| 1 - x }
  p((1..100).bsearch { |x| x >= 8 })
end

part "bsearch with an integer block follows the comparator" do
  # Array#bsearch / #bsearch_index find-ANY mode: an Integer-valued block follows
  # the comparator protocol (0 found, negative searches left, positive right),
  # distinct from the boolean find-minimum mode. Also: a float-array bsearch miss
  # is nil.
  a = [0, 4, 7, 10, 12]
  p a.bsearch { |x| x <=> 7 }
  p(a.bsearch { |x| x <=> 3 })
  p a.bsearch_index { |x| x <=> 12 }
  p(a.bsearch_index { |x| x <=> 11 })
  p [1, 2, 3].bsearch { |x| 1 - x }
  # find-minimum still works
  p a.bsearch { |x| x >= 10 }
  p a.bsearch_index { |x| x >= 5 }
  b = [1.0, 2.5, 4.0]
  p b.bsearch { |x| x >= 2.0 }
  p(b.bsearch { |x| x >= 9.0 })
end

part "compact s poly result compares equal to a typed literal in" do
  # `[1, nil, 2].compact` starts from an array with mixed element types.
  # It compares equal to a literal like `[1, 2]` element by element, in
  # both operand orders.

  p [1, nil, 2].compact                          #=> [1, 2]
  p([1, nil, 2].compact == [1, 2])               #=> true
  p([1, nil, 2].compact == [1, 3])               #=> false
  p([1, 2] == [1, nil, 2].compact)               #=> true  (reverse order)
  p(["a", nil, "b"].compact == ["a", "b"])       #=> true
  p([1.0, nil, 2.0].compact == [1.0, 2.0])       #=> true
  p([1, nil].compact == [1])                     #=> true
  p([1, nil, 2].compact != [1, 2])               #=> false
  p([1, nil, 2].compact != [9])                  #=> true
  puts "done"
end

part "compares by value whatever storage kind each side holds" do
  # Array == compares by value across storage kinds: a splat-rest rebuilds its
  # arguments as a poly array, while the literal it is compared against may box
  # as an int array. Ruby has one Array; storage kinds must not leak into ==.
  pr = proc do |*a, b|
    [a, b]
  end
  p pr.call(1, 2, 3) == [[1, 2], 3]
  p pr.call("x", "y") == [["x"], "y"]
  p pr.call(1) == [[], 1]
  p pr.call(1, 2) == [[1], 999]
end

part "hash keyed by an array hashes structurally not by" do
  h = {}
  h[[1, 2]] = "pair"
  puts h[[1, 2]]
end

part "nested array eq" do
  # Array#== on an array of arrays/objects compares deeply, element by
  # element, so `[[1]] == [[1]]` is true.

  p([[1]] == [[1]])                         #=> true
  p([[1, 2], [3]] == [[1, 2], [3]])         #=> true
  p([[1]] == [[2]])                         #=> false
  p([[1], [2]] == [[1]])                    #=> false (length)
  p([["a"], ["b"]] == [["a"], ["b"]])       #=> true
  p([["a"]] == [["b"]])                     #=> false
  p([[1.0]] == [[1.0]])                     #=> true
  p([[1]] != [[2]])                         #=> true
  p([[1]] != [[1]])                         #=> false

  x = [[1, 2, 3]]
  y = [[1, 2, 3]]
  p(x == y)                                 #=> true
  x[0] << 4
  p(x == y)                                 #=> false

  puts "done"
end
