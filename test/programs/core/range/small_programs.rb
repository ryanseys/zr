# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a sum block whose value comes out of a find still folds" do
  # A `sum` block whose value indexes an Array#find result is poly; the sum
  # must fold through the block.
  table = [["h", 3600], ["m", 60]]
  p ["1h", "30m"].sum { |t| t[0...-1].to_i * table.find { |l, _| l == t[-1] }[1] }
end

part "begin and end answer for a range read out of a container" do
  # begin/end on a Range read out of a poly container: the poly receiver reads
  # the sp_Range endpoints instead of returning an opaque value.
  ranges = [(1..5), (10..20)]
  p ranges[0].begin + ranges[0].end
  p ranges[1].begin
  p ranges[1].end
end

part "case in range pattern 2" do
  case 5
  in 1..10
    puts "in range"
  end
  case 15
  in 1..10
    puts "in range"
  else
    puts "out of range"
  end
end

part "count over a string range counts the values it enumerates" do
  puts ("a".."e").count
  puts ("a"..."e").count
  puts ("aa".."ad").count
end

part "count takes a block an argument or nothing" do
  p(("a".."e").count { |s| s < "c" })
  p(("a".."e").count)
  p(("a".."e").count("b"))
  p((1..5).count { |i| i.even? })
end

part "immediates and ranges are always frozen" do
  puts 1.frozen?
  puts 1.5.frozen?
  puts :sym.frozen?
  puts nil.frozen?
  puts true.frozen?
  puts (1..5).frozen?
end

part "lazy endless take while" do
  p (1..Float::INFINITY).lazy.take_while { |x| x < 5 }.to_a
  p (1..).lazy.take_while { |x| x * x < 30 }.to_a
  p (1..Float::INFINITY).lazy.map { |x| x * 3 }.take_while { |x| x < 20 }.to_a
end

part "slice removes characters not bytes" do
  s = "あいうえお"
  s.slice!(1)
  p s
  s2 = "あいうえお"
  s2.slice!(1, 2)
  p s2
  s3 = "あいうえお"
  s3.slice!(1..2)
  p s3
  r = "日本語ABC"
  r.slice!(0, 3)
  p r
  v = "あいうえお"
  removed = v.slice!(1, 2)
  p removed
  p v
  w = "café"
  w.slice!(-1)
  p w
end

part "string new array literal" do
  # `[String.new]` (and `[s]` where `s = String.new`) is an Array of
  # mutable Strings. length / push / pop / [] work on it.
  #
  # `["", String.new]` mixes a string literal and a mutable String.
  # Both elements are in the Array.

  arr = [String.new]
  puts arr.length

  s = String.new
  arr2 = [s]
  puts arr2.length

  # Mixed: literal + String.new. Both elements show up.
  mixed = ["", String.new]
  puts mixed.length
end

part "string split with limit" do
  # String#split with a positive `limit` argument caps the result at
  # `limit` elements; the last element keeps the unsplit remainder.
  p "hi!".split("", 2) == ["h", "i!"]
  p "a,b,c,d".split(",", 2) == ["a", "b,c,d"]
  p "a,b,c,d".split(",", 3) == ["a", "b", "c,d"]
  p "abc".split("", 1) == ["abc"]                     # limit=1 keeps the whole string
  p "abc".split("", 3) == ["a", "b", "c"]             # limit == #chars, exact split
  p "a,b,c".split(",", -1) == ["a", "b", "c"]         # negative limit -> full split
end
