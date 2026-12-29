# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "int array fetch" do
  a = [10, 20, 30]
  p a.fetch(0)
  p a.fetch(2)
  p a.fetch(5, 99)
  p a.fetch(1, 99)
  s = [:x, :y, :z]
  p s.fetch(1)
end

part "int array one arg" do
  # Enumerable#one?(x) — true iff exactly one element equals x.
  # This is the argument form, with no block.
  puts [1,2,3].one?(2)
  puts [1,2,3].one?(99)
  puts [1,2,2].one?(2)
  puts [].one?(1)
  puts [5].one?(5)
end

part "int array reduce" do
  # Array#inject and Array#reduce are aliases. The test calls both, so
  # a difference between them shows. The block param `i` shadows an
  # outer String local of the same name and does not change it.

  i = "hi"
  puts i

  foo = [1, 2, 3, 4, 5]
  sum_inject = foo.inject(0) { |acc, i| acc + i }
  puts sum_inject   # 15

  sum_reduce = foo.reduce(0) { |acc, i| acc + i }
  puts sum_reduce   # 15
end

part "int array reduce init sym" do
  # Enumerable#reduce(init, :op) — explicit init plus a symbol
  # operator. The test also checks the 1-arg Symbol form.
  puts [1,2,3,4].reduce(:+)
  puts [1,2,3,4].reduce(:*)
  puts [1,2,3,4].reduce(10, :+)
  puts [1,2,3,4].reduce(100, :*)
  puts [].reduce(7, :+)
end

part "int array reject" do
  # Array#reject on an Integer array. The block param `i` shadows an outer
  # String local of the same name. The block does not read the param,
  # and gives a constant result.

  i = "hi"
  puts i
  foo = [10, 20, 30]
  none = foo.reject { |i| true }
  puts none.length  # 0
  all = foo.reject { |i| false }
  puts all.length   # 3
  puts all[0]       # 10
  puts all[1]       # 20
  puts all[2]       # 30
end

part "int array select" do
  # Array#select on an Integer array. The block param `i` shadows an outer
  # String local of the same name. The block does not read the param,
  # and gives a constant result.

  i = "hi"
  puts i
  foo = [10, 20, 30]
  all = foo.select { |i| true }
  puts all.length   # 3
  puts all[0]       # 10
  puts all[1]       # 20
  puts all[2]       # 30
  none = foo.select { |i| false }
  puts none.length  # 0
end

part "int array zip" do
  # Array#zip with a block on Integer arrays. The block params `a` and
  # `b` shadow outer String locals of the same names. The block only
  # counts, and does not read the params.

  a = "ha"
  b = "hb"
  puts a
  puts b
  foo = [1, 2, 3]
  bar = [10, 20, 30]
  n = 0
  foo.zip(bar) { |a, b| n = n + 1 }
  puts n   # 3
end

part "join calls to s on each element of a mixed array" do
  # Array#join on a mixed-element (poly) array: each element is to_s'd and
  # joined with the separator. Each literal holds elements of more than
  # one type.
  puts [1, "x", :y].join(",")
  puts [1, "x", :y].join
  puts [10, "y"].join("-")
  puts "done"
end

part "member is include" do
  # Enumerable#member? is the documented alias of #include?. It works
  # on Integer arrays and on String arrays.
  puts [1,2,3].member?(2)
  puts [1,2,3].member?(99)
  puts ["a","b"].member?("a")
  puts ["a","b"].member?("z")
end

part "minmax answers the smallest and the largest at once" do
  p [3,1,4,1,5,9,2,6].minmax
  p [3,1,2].minmax
  # minmax on a Float array gives a pair of Floats, and inspect shows it.
  p [1.5, 0.5, 2.5].minmax
end

part "poly array zip" do
  # Array#zip on mixed arrays gives an array of mixed pairs.
  # inspect shows each element as its own type.
  puts [1, "a"].zip([2, "b"]).inspect

  # Three heterogeneous arrays
  puts [1, "a", :s].zip([2, "b", :t]).inspect
end

part "product pairs every element with every element of the" do
  # Array#product with a single array argument of a different element type
  # gives [recv_elem, arg_elem] pairs of mixed types. Two Integer arrays
  # give pairs of Integers.
  p [1, 2].product(["a", "b"])
  p [1, 2, 3].product(["x"])
  p ["a", "b"].product([1, 2])
  p [1, 2].product([3, 4])
  p [1.5, 2.5].product([1, 2])
end

part "push append concat unshift and prepend with no argument" do
  a001 = [1, 2]
  p a001.push
  p a001
  p a001.append
  p a001.concat
  p a001.unshift
  p a001.prepend
end

part "push takes an element of a type the array did not hold" do
  # Array#<< with elements of different types on an array that starts
  # empty. The array holds all of them: the type of the first push does
  # not decide the type of the array.

  arr = []
  arr << 1
  arr << "string"
  arr << :symbol
  puts arr.length
  puts arr[0]
  puts arr[1]
  puts arr[2]
  puts "ok"
end

part "repeated combination lists the combinations that may reuse" do
  # Array#repeated_combination(k) on an int array: k-element combinations
  # allowing repeats, materialised as an array of arrays via .to_a.
  p [1, 2].repeated_combination(2).to_a
  p [1, 2, 3].repeated_combination(2).to_a
  p [1, 2].repeated_combination(3).to_a
  p [1, 2, 3].repeated_combination(1).to_a
end

part "scan with a block collects the matches and without one the" do
  r = []
  "a(b)c(d)".scan(/[()]/) { |t| r << t }
  p r
  p "a(b)".scan(/[()]/)
  p "x1y2".scan(/(\d)/)
  p "a[b]c".scan(/[\[\]]/)
end

part "shuffle keeps the length of a symbol or mixed array" do
  # Array#shuffle keeps all the elements of a Symbol array and of a
  # mixed array.

  # Symbol array
  sa = [:a, :b, :c, :d].shuffle
  puts sa.length

  # Mixed array
  pa = [1, "a", :s, 2.0].shuffle
  puts pa.length
end

part "start with and end with take several candidates on a" do
  # A multi-argument String#start_with? / #end_with? on a poly string (a String
  # element read out of an each_line -> each_with_object chain) must dispatch on
  # the string tag, ORing the candidates, not raise NoMethodError.
  p "ab\ncd\n".each_line.each_with_object([]) { |raw, acc| acc << raw.start_with?("a", "c") }
  p "ab\ncd\n".each_line.each_with_object([]) { |raw, acc| acc << raw.end_with?("b\n", "z") }
  p "ab\ncd\n".each_line.each_with_object([]) { |raw, acc| acc << raw.start_with?("a") }
end

part "tally counts each symbol s occurrences" do
  # Array#tally on a Symbol array maps each distinct element to its count.

  # Basic tally over symbol array
  puts [:a, :b, :a, :c, :a, :b].tally[:a]
  puts [:a, :b, :a, :c, :a, :b].tally[:b]
  puts [:a, :b, :a, :c, :a, :b].tally[:c]

  # Single element
  puts [:foo].tally[:foo]

  # All same
  puts [:x, :x, :x, :x].tally[:x]

  # Length of result
  puts [:a, :b, :a, :c, :a, :b].tally.length
  puts [:foo].tally.length
  puts [:x, :x, :x, :x].tally.length

  # has_key? confirms membership
  puts [:a, :b, :c].tally.has_key?(:a)
  puts [:a, :b, :c].tally.has_key?(:z)
end

part "unshift and prepend on an empty literal reduce with a seed" do
  # Array conformance
  p([].unshift(1))                              # empty-literal unshift
  p([].prepend(2, 3))
  a = []
  c = a.reduce(5, :+)                            # empty variable reduce(init, :sym)
  p c
  p([1, 2, 3].reduce(10, :+))
  p([nil, nil].all?(nil))                        # all? with a nil pattern
  p([nil, 1].all?(nil))
  p([1, nil].any?(nil))
  p([].rfind { |x| x > 0 })                      # rfind on an empty literal
  p([1, 2, 3].fetch_values(0, 5) { |i| i * 10 }) # fetch_values block fallback
  p(["a", "b"].fetch_values(1, 9) { |i| "x#{i}" })
  p([1, 2, 3].fetch_values(0, 1))                # blockless still exact
  begin
    [1, 2].fetch_values(9)
    p :no_error
  rescue IndexError
    p :index_error
  end
end

part "zip on an empty array answers empty whatever it is zipped" do
  p([].zip(["a"]))
  p([].zip([1]))
  p([].zip([1.5]))
  p([].zip([:a]))
  p([].zip([[1]]))
  p([].zip(["a"], [2]))
  a = []
  p a.zip(["x"])
  p [1, 2].zip(["a", "b"])
end
