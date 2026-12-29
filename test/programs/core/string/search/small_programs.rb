# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "count and delete take several char sets and match rindex" do
  # `count`/`delete` take one OR MORE char-set specs (intersected, `^`
  # negation honored); `match`/`match?`/`rindex` take an optional start
  # position; `rindex` also accepts a Regexp; `each_line` an optional
  # separator; `split` an optional limit (positive caps fields, negative
  # keeps trailing empties). All oracle-verified against ruby.

  p "hello world".count("lo")
  p "hello world".count("lo", "o")
  p "hello world".count("^l", "lo")
  p "hello".rindex("l", 2)
  p "hello".rindex("l", 3)
  p "abcdabcd".rindex(/c/)
  p "hello".rindex(/l/, 2)
  p "hello".match?(/e/, 1)
  p "hello".match?(/o/, -1)
  r = "hello".match(/l/, 3); p(r && r[0])
  p "1-2-3".each_line("-").to_a
  p "a,b,c".split(",", 2)
  p "a,b,,".split(",")
  p "a,b,,".split(",", -1)
  p "a1b2c3".split(/\d/, 2)
end

part "each char walks a copy and scan and gsub raise when the" do
  s = "abc".dup
  r = []
  s.each_char { |c| r << c; s.clear }
  p r
  begin
    s = "abc".dup
    s.gsub(/./) { s.clear; "x" }
  rescue RuntimeError => e
    p e.message
  end
  begin
    s = "abc".dup
    s.scan(/./) { s << "d" }
  rescue RuntimeError => e
    p e.message
  end
end

part "index nil raises typeerror rather than reporting no match" do
  # String#index(nil) raises TypeError. "No implicit conversion" is not the
  # same as "not found", so it does not return nil.
  begin
    "hello".index(nil)
    puts "BUG: no raise"
  rescue TypeError => e
    puts "TypeError: " + e.message
  end
end

part "index takes a start offset counting from either end and" do
  p "hello world".index("o")
  p "hello world".index("o", 5)
  p "hello world".index("o", -3)
  p "hello".index("z", 2)
  p "abcabc".index(/b/, 2)
end

part "scan over a long string takes linear time" do
  # Each match's MatchData holds the text it matched. CRuby shares the
  # text's buffer with a frozen copy, so a match costs nothing for the
  # length of the text; here each match copies the whole of it, and a scan
  # over a long text is quadratic in its length.
  text = "ab " * 50_000
  p text.scan(/a/).size
  p text.gsub(/b/, "c").bytesize
  p text.split(/ /).size
end

part "str rindex position" do
  # String#rindex with position argument
  # The position limits the search to codepoint index <= pos.
  # Negative pos counts from end: effective = cl + pos.

  r = "hello".rindex("l", 2); puts r == nil ? "nil" : r
  r = "hello".rindex("l", 3); puts r == nil ? "nil" : r
  r = "hello".rindex("l"); puts r == nil ? "nil" : r
  r = "hello".rindex("h", 0); puts r == nil ? "nil" : r
  r = "hello".rindex("h", 1); puts r == nil ? "nil" : r
  r = "hello".rindex("x", 2); puts r == nil ? "nil" : r
  r = "hello".rindex("l", 10); puts r == nil ? "nil" : r
  # negative position
  r = "hello".rindex("l", -1); puts r == nil ? "nil" : r
  r = "hello".rindex("l", -2); puts r == nil ? "nil" : r
  r = "hello".rindex("l", -3); puts r == nil ? "nil" : r
  r = "hello".rindex("l", -4); puts r == nil ? "nil" : r
  r = "hello".rindex("l", -6); puts r == nil ? "nil" : r
  # empty substring
  r = "hello".rindex(""); puts r == nil ? "nil" : r
  r = "hello".rindex("", 3); puts r == nil ? "nil" : r
  r = "hello".rindex("", 10); puts r == nil ? "nil" : r
  r = "hello".rindex("", -1); puts r == nil ? "nil" : r
  r = "hello".rindex("", -6); puts r == nil ? "nil" : r
end
