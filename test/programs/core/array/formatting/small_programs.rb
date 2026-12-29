# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a chained call on repeated permutation computes the real" do
  # The chain on repeated_permutation gives the real value. It does not
  # crash and does not quietly print "[]".
  begin
    puts [1, 2].repeated_permutation(2).to_a.inspect
  rescue NoMethodError
    puts "raised NoMethodError"
  end
  puts "after"
end

part "a far negative index answers nil rather than reading below" do
  # a[-100] on a 3-element array gives nil and does not crash.
  # An index far past either end reads no memory outside the array.

  a = [1, 2, 3]
  # These give nil.
  a[-100]
  a[100]
  puts a[-1]
  puts a[2]

  sa = ["a", "b", "c"]
  puts sa[-100].inspect
  puts sa[100].inspect

  fa = [1.0, 2.0, 3.0]
  fa[-100]
  fa[100]
  puts fa[-1]
  puts fa[1]
end

part "at answers nil past the end for an integer array and for a" do
  # Array#at returns nil for an out-of-range index. This is true for an
  # Integer array and for a Float array. `== nil`, `.nil?` and inspect
  # all see the nil.

  p([1, 2, 3, 4, 5, 6].at(99) == nil)        #=> true
  p [1, 2, 3].at(99)                          #=> nil
  p [1, 2, 3].at(1)                           #=> 2
  p [1, 2, 3].at(-1)                          #=> 3
  p([1, 2, 3].at(99).nil?)                    #=> true
  p([1, 2, 3].at(1).nil?)                     #=> false
  p ["a", "b"].at(5)                          #=> nil

  # In-bounds results still behave as plain scalars in arithmetic.
  puts [10, 20, 30].at(1) + 5                 #=> 25
  puts [1.5, 2.5].at(0) + 1.0                 #=> 2.5

  # Float out-of-range.
  p([1.5, 2.5].at(9) == nil)                  #=> true
  p [1.5, 2.5].at(9)                          #=> nil
  puts "done"
end

part "empty int array min max" do
  # `min` and `max` of an empty array give nil, and inspect shows "nil".

  # `[1].first(0)` gives an empty array of Integer elements.
  a = [1].first(0)
  puts a.min.inspect
  puts a.max.inspect

  # Non-empty: unchanged.
  b = [3, 1, 4, 1, 5, 9, 2, 6]
  puts b.min
  puts b.max
end

part "int array tally" do
  # Array#tally on an Integer array maps each distinct element to its
  # count. The result is a Hash from Integer to Integer.
  result = [1, 2, 2, 3, 3, 3].tally
  puts result[1]
  puts result[2]
  puts result[3]
  puts result.length
  puts result.inspect
  puts result.has_key?(2)
  puts result.has_key?(99)
  # A missing key gives nil, as in CRuby, so `== 0` is false.
  puts result[99] == 0
end

part "product answers the cartesian product of two arrays" do
  # Array#product on two Integer arrays gives the Cartesian product.
  puts [1, 2].product([3, 4]).inspect
  puts [1, 2, 3].product([10, 20]).inspect
  # Empty other → empty product.
  puts [1, 2].product([]).inspect
end

part "repeated permutation defers argument check" do
  p [3, 1, 2].repeated_permutation("l").inspect
  p [3, 1, 2].repeated_permutation(nil).inspect
end

part "to s print and interpolation all use the inspect form and" do
  p [1, 2].to_s
  print [1, 2]; puts
  puts "i #{[1, 2]}"
  puts [1, 2]
  p({ a: 1 }.to_s)
end
