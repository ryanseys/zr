# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a write past the end fills the gap with nil on a poly" do
  # An index write past the end grows the array, filling the gap with nil, the
  # way every typed array already did. The poly array silently dropped the write.
  a = []
  a[0] = 1
  p a
  b = []
  b[3] = "x"
  p b
  c = [1, 2, 3]
  c[1] = 9
  p c
  c[-1] = 8
  p c
  d = []
  d[0] = 1
  d[2] = 3
  p d
  e = [1]
  e[5] = :z
  p e
  p e.length
end

part "an out of range negative write raises indexerror and a" do
  a = [1, 2, 3]
  begin
    a[-10] = :x
  rescue IndexError => e
    puts "caught out-of-range index assignment"
  end
  a[5] = :y
  puts a.length
  puts a[5]
end

part "compact rotate and a pattern match answer beside the" do
  p [1, nil, 2, nil].compact!
  p [1, 2].compact!
  a = [1, 2, 3, 4]; a.rotate!(2); p a
  case [1, 2]; in [x, y]; p [x, y]; end
  p :hello.start_with?("he")
  p :hello.end_with?("lo")
  p("abc" !~ /z/)
  p "hi".display
end

part "dig multi step typeerror" do
  # A multi-step dig stops at nil and raises TypeError on a step that cannot be
  # dug. It does not answer the scalar that the first step found.
  begin; p [1].dig(0, 0); rescue TypeError => e; p e.class; end
  p [[1, 2], [3]].dig(0, 1)
  p [[1, 2]].dig(5, 0)
  p [[1, 2]].dig(0, 9)
  p({ a: { b: 1 } }.dig(:a, :b))
  p [1].dig(0)
  h = { a: [1, 2] }
  p h.dig(:a, 1)
  begin; p({ a: 1 }.dig(:a, :b)); rescue TypeError => e; p e.class; end
end

part "enumerable grep zip and minmax by" do
  p (1..10).grep(3..5)
  p [1, "a", 2, "b"].grep(Integer)
  p [1, "a", 2, "b"].grep(Integer) { |x| x * 10 }
  p [1, "a", 2, "b"].grep_v(Integer)
  p [1, "a", 2, "b"].grep_v(Integer) { |x| x + "!" }
  p [1, 2, 3].zip([4, 5, 6])
  p [1, 2, 3].zip([4, 5], [6])
  p([1, 2, 3].zip([4, 5, 6]) { |x| })
  p [1, 2, 3, 4].minmax_by { |x| -x }
  p [].minmax_by { |x| x }
end

part "grep and grep v collect by pattern taking a range a class" do
  # Array#grep(pattern) / #grep_v(pattern) without a block: collect the
  # elements matching (or not matching) the pattern via `pattern ===`.
  # Supported: Range over an int array, primitive Class over a poly array,
  # Regexp over a str array. (The block form falls through to unresolved.)
  p [1, 2, 3, 4, 5].grep(1..3)
  p [1, 2, 3, 4, 5].grep_v(1..3)
  p [1, 2, 3, 4, 5].grep(2...4)
  p [1, 2].grep(10..20)
  p [1, "two", 3, "four"].grep(String)
  p [1, "two", 3, "four"].grep(Integer)
  p ["apple", "banana", "avocado"].grep(/^a/)
  p ["apple", "banana", "avocado"].grep_v(/^a/)
end

part "grep and grep v on an empty literal match nothing" do
  # Array#grep / #grep_v on an empty array literal match nothing and return an
  # empty array (the bare literal has no element type to dispatch from).
  p([].grep(Integer))
  p([].grep_v(Integer))
  p([1, "a", 2].grep(Integer))
  p([].grep(Integer) { |x| x * 2 })
end

part "hash dig into array" do
  # Hash#dig must descend into whatever the previous key returned -- an
  # Array element, a nested Hash, etc. -- dispatching each sub-key on the
  # runtime receiver. In a symbol-keyed hash, `dig(:a, 1)` on an Array value
  # reads index 1 of the Array.
  p({ a: [10, 20] }.dig(:a, 1))
  p({ a: { b: 1 } }.dig(:a, :b))
  p({ "a" => { "b" => 1 } }.dig("a", "b"))
  p({ a: { b: [1, 2, 3] } }.dig(:a, :b, 2))
  p({ a: [{ c: 9 }] }.dig(:a, 0, :c))
  p({ a: 1 }.dig(:a))
  p({ a: [1, 2] }.dig(:a, 5))   # out of range -> nil
  p({ a: [10, 20] }.dig(:b, 1)) # missing first key -> nil
  # a sub-key whose static type is poly (a non-constant index into a mixed
  # array) dispatches on both the runtime receiver and key kind.
  keys = [:b, 1, "c"]
  i = keys.length - 2
  p({ a: [10, 20] }.dig(:a, keys[i]))   # keys[1] == 1 -> [10, 20][1] -> 20
end

part "member answers on an empty array held in a variable not" do
  # Array#member? (an alias of include?) works on an empty array held in a
  # variable, not only on the empty literal.
  a = []
  p a.member?(1)
  b = [1, 2, 3]
  p b.member?(2)
  p b.member?(9)
  c = [1, "x"]
  p c.member?("x")
end

part "the indexerror for a too small negative index names the" do
  # An extreme negative index on []= raises IndexError, as in MRI.
  # The index is still negative after `+= len`.
  a = [1, 2, 3]
  begin
    a[-999] = 99
  rescue IndexError => e
    puts "int: " + e.message
  end
  puts a.inspect

  b = ["a", "b", "c"]
  begin
    b[-50] = "x"
  rescue IndexError => e
    puts "str: " + e.message
  end
  puts b.inspect

  # Valid negative index still works.
  a[-1] = 33
  puts a.inspect
end

part "values at truncates a float index toward zero" do
  p([1, 2].values_at(1.5))
  p([1, 2, 3].values_at(0.9))
  p([1, 2, 3].values_at(-1.5))
  p([1, 2, 3].values_at(1.5, 2.5))
  p([1, 2, 3].values_at(0, 1.5))
  b = 1.5
  p([1, 2, 3].values_at(b))
  p([1, 2, 3].values_at(1))
  p(["a", "b", "c"].values_at(2.7))
  p([1.5, 2.5].values_at(1.5))
end
