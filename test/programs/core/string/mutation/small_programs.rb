# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a bang mutator on an empty string answers the receiver not" do
  p (+"").reverse!
  p (+"").succ!
  p (+"").next!
  p (+"a").reverse!
end

part "array sum concat init" do
  # Array#sum with a String or Array initial value folds by concatenation.
  p ["a", "b", "c"].sum("")
  p ["b", "c"].sum("a:")
  p [[1], [2], [3]].sum([])
  p [[1], [2]].sum([0])
  p [1, 2, 3].sum(0.5)
  p [1, 2, 3].sum
end

part "chomp writes back to the receiver and a frozen literal" do
  # String#chomp! on a mutable String changes the receiver in place.
  # Frozen string literals raise FrozenError.
  s = String.new("hello\n")
  s.chomp!
  puts s.to_s

  s2 = String.new("hi\r\n")
  s2.chomp!
  puts s2.to_s

  # upcase! / downcase! / strip! / lstrip! / rstrip! also mutate.
  u = String.new("abc")
  u.upcase!
  puts u.to_s

  t = String.new("  spaces  ")
  t.strip!
  puts t.to_s
end

part "concat boxed source" do
  # A boxed source for #concat: the element read out of a nested array is an
  # array at run time, and #concat appends its elements.
  g = [[1, 2], [3, 4]]
  p g.each_with_object([]) { |r, acc| acc.concat(r) }
  acc2 = []
  g.each { |r| acc2.concat(r) }
  p acc2
  s = ["a", "b"]
  out = []
  [s].each { |r| out.concat(r) }
  p out
  p [1, 2].concat([3, 4])
end

part "concat mixes strings and codepoints and no argument at all" do
  # String#concat accepts any number of arguments (appended left to right);
  # `<<` is the single-argument operator spelling.
  s = "a"
  s.concat("b", "c", "d")
  puts s

  t = "greet"
  t << "-" << "world"
  puts t

  # Integer arguments append the corresponding codepoint's character.
  u = "n"
  u.concat(0x61, 0x62)
  puts u

  # No arguments is a no-op that returns the receiver.
  puts "unchanged".concat

  # Mixed string and codepoint arguments.
  v = "x"
  v.concat("y", 0x7A, "!")
  puts v
end

part "concat takes any number of arguments and an integer" do
  s = "a"
  s.concat("b", "c", "d")
  puts s
  t = "x"
  t << "y" << "z"
  puts t
  u = "n"
  u.concat(65, 66)
  puts u
  puts "keep".concat
end

part "element assignment splices in place" do
  s = +"héllo wörld"
  s[1] = "E"; p s
  s[0, 3] = "日本"; p s, s.encoding, s.valid_encoding?
  s[-5..] = "!"; p s
  s["!"] = "?!?"; p s
  begin; s[/(ll)/, 1] = "LL"; rescue => e; p e.class; end
  p s
  t = +"abc"; t[1, 1] = t; p t
  u = +"x"; 20.times { |i| u[u.bytesize, 0] = "ab#{i}" }; p u, u.bytesize
  b = ("\0" * 16).b; b[4, 4] = [0xdeadbeef].pack("L<"); p b.bytes
  begin; b[0, 0] = "é"; p b.encoding, b.bytesize; rescue => e; p e.class; end
  ascii = +"plain"; ascii[0] = "ü"; p ascii, ascii.encoding
  begin; "frozen".freeze[0] = "x"; rescue => e; p e.class; end
  begin; bin = "\xff".b.dup; bin[0, 0] = "é"; p bin, bin.encoding; rescue => e; p e.class, e.message; end
  begin; x = +"é"; x[0, 0] = "\xff".b; p x; rescue => e; p e.class, e.message; end
  v = +"hello"; p v.insert(2, "XY"), v.insert(-1, "!"), v.insert(0, v)
  w = +"abc"; w[3, 0] = "d"; w[1, 5] = ""; p w
  begin; (+"ab")[5] = "x"; rescue => e; p e.class, e.message; end
  e = "".encode("UTF-16LE"); e[0, 0] = "a".encode("UTF-16LE"); p e.bytes
end

part "lines splits on a given separator and prepend inserts" do
  # String#lines / #each_line take an optional separator and a chomp: keyword.
  p "one\ntwo\nthree".lines
  p "one\ntwo\nthree".lines(chomp: true)
  p "a\r\nb\r\n".lines(chomp: true)     # default sep also strips a preceding \r
  p "a|b|c".lines("|")

  seen = []
  "red\ngreen\nblue\n".each_line(chomp: true) { |line| seen << line.upcase }
  p seen

  # String#prepend accepts any number of strings, inserted in order at the front.
  greeting = "world"
  greeting.prepend("hello, ", "dear ")
  p greeting
end

part "lines with chomp strips a crlf and each line yields the" do
  p "a\nb\nc".lines
  p "a\nb\nc".lines(chomp: true)
  p "a\r\nb\r\nc\r\n".lines(chomp: true)
  p "a-b-c".lines("-")
  collected = []
  "x\ny\n".each_line(chomp: true) { |l| collected << l }
  p collected
  t = "world"
  t.prepend("hello ", "big ")
  p t
end

part "str chomp paragraph mode" do
  # String#chomp edge cases: no-arg strips ONE separator,
  # paragraph mode (chomp("")) strips trailing \r\n/\n sequences
  # but not standalone \r.

  # No-arg chomp: one separator
  puts "hello\r\n".chomp.inspect
  puts "hello\n".chomp.inspect
  puts "hello\r".chomp.inspect
  puts "hello\r\n\r\n".chomp.inspect
  puts "hello".chomp.inspect

  # Paragraph mode
  puts "hello\r\n".chomp("").inspect
  puts "hello\n".chomp("").inspect
  puts "hello\r".chomp("").inspect
  puts "hello\r\n\r\n".chomp("").inspect
end

part "strip nul" do
  # strip/lstrip/rstrip remove the NUL byte (CRuby strips "\0\t\n\v\f\r ").
  # Embedded NUL needs a heap string (literals truncate at \0); build via pack.
  s = [0, 104, 105, 0].pack("C*")          # "\0hi\0"
  p s.strip.bytes
  p s.lstrip.bytes
  p s.rstrip.bytes
  mid = [0, 0, 104, 0, 105, 0].pack("C*")  # "\0\0h\0i\0" -- interior NUL survives
  p mid.strip.bytes
  # normal strings unchanged
  p "  hi  ".strip
  p "\tx\n".strip
  p "ab  ".rstrip
  p "  ab".lstrip
end

part "upcase answers nil when nothing changed and sum and chr" do
  s = "abc"; p s.upcase!; p s; p s.upcase!
  t = "  hi  "; t.strip!; p t
  u = "hello"; u.reverse!; p u
  v = "a b c"; v.gsub!(" ", "-"); p v
  w = "az"; w.succ!; p w
  p "hello".sum
  p "hello".chr
end
