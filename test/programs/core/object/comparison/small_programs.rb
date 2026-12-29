# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bool case equality" do
  # TrueClass#=== / FalseClass#=== is case equality: true only when the
  # argument is a boolean with the same value.
  p(true === true)
  p(true === false)
  p(true === 1)
  p(false === false)
  p(false === true)
  x = true
  p(x === true)
  p(x === false)
end

part "count uses equality" do
  # Enumerable#count(item) counts elements EQUAL to its argument; the predicates
  # take a pattern and match with ===. A class argument shows the difference.
  h = { a: 1, b: 2 }
  p h.count(Array)
  p h.count([:a, 1])
  p h.any?(Array)
  p h.none?(Array)
  p h.one?(Array)
  xs = [[1], [2], 3]
  p xs.count(Array)
  p xs.count([1])
  p xs.any?(Array)
  p [1, 2, 2].count(2)
  p [1, 2, 2].count(Integer)
end

part "issue method object equality" do
  # Method#== compares receiver IDENTITY (`equal?`) as well as the bound method
  # entry, so two Methods over two distinct String receivers are unequal even
  # though both call the same String#upcase.
  m1 = "abc".method(:upcase)
  m2 = "abc".method(:upcase)
  p m1 == m2
end

part "more truthies nil compare" do
  # A corpus of `<container_op> == nil` predicates that CRuby
  # answers as true. A typed array or hash can give nil for an
  # out-of-range index or a missing key, even when every element
  # is an Integer. Each shape below checks the Ruby condition:
  #   arr[i] / arr.delete_at(i) -> (i < 0 || i >= len)
  #   arr.first / arr.last / arr.pop -> (len == 0)
  #   arr.find_index(x) -> !arr.include?(x)
  #   hash[k] -> !hash.has_key?(k)
  #   regex.match(s) -> !regex.match?(s)
  #
  # Plus `Array.new.instance_of?(Array)` is TRUE: every Array
  # kind (of Integer, of String, etc.) is `Array`; the same holds
  # for Hash kinds.

  p ([1, 2, 3][99] == nil)          # 01
  p Array.new.instance_of?(Array)   # 02
  p ([1, 2].delete_at(3) == nil)    # 03
  p ([].first == nil)               # 04
  p ([].last == nil)                # 05
  p ([].pop == nil)                 # 06
  p ([1, 2].find_index(3) == nil)   # 07
  p ({0 => 0}[5] == nil)            # 08
  p (/xyz/.match("abxyc") == nil)   # 09
end

part "value type identity" do
  a = Complex(2, 3)
  p a == Complex(2, 3)
  p a.eql?(Complex(2, 3))
  p a.equal?(a)
  r = Rational(1, 2)
  p r == Rational(1, 2)
  p r.equal?(r)
  g = (1..3)
  p g == (1..3)
  p g.eql?(1..3)
  p g.equal?(g)
end
