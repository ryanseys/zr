# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "on a frozen string is the receiver and answers the value" do
  # String conformance
  a = "abc".freeze
  p((-a).equal?(a))              # frozen receiver: -@ is identity
  s0 = "x" + "y"
  f = -s0
  p f.frozen?
  p((-("a" + "b")).equal?("a" + "b"))
  s = "hi"
  p(s[0] = "Y")                  # []= consumed as a value
  p s
  t = "hi"
  v = (t[0] = "Y")
  p v
  p t
  u = "hi"
  p(u[0, 2] = "AB")
  p u
  w = "abc"
  p(w["bc"] = "XY")
  p w
  x = "abcd"
  p(x[1..2] = "Z")
  p x
  p("abc".clear)                 # clear on a literal receiver
end

part "orders two strings byte by byte" do
  # String#<=> compares byte by byte and answers -1, 0 or 1.
  puts "abc" <=> "abd"
  puts "abd" <=> "abc"
  puts "abc" <=> "abc"
  puts "ab" <=> "abc"
end

part "scan answers the captures when the pattern has groups the" do
  # String#scan returns nested arrays for capture groups.

  puts "hello world".scan(/(\w+)/).inspect
  puts "a1 b22".scan(/([a-z]+)(\d+)/).inspect
  puts "hello world".scan(/\w+/).inspect
  puts "ab ac".scan(/a(?:b|c)/).inspect
end

part "splatting a string range into an array literal spreads it" do
  # Splatting a string range into an array literal expands it into an
  # array of Strings.
  p [*"a".."e"]
  p [*"a"..."d"]        # exclusive range drops the endpoint
  p [*"x".."z", "!"]    # splat-first, then a trailing literal
  p [*" ".."&"]         # the printable-ASCII idiom from the bug report
end

part "squeeze collapses runs of the characters every argument" do
  # String#squeeze with multiple args squeezes runs of chars in the
  # intersection of the charsets.
  p "aaabbbccc".squeeze("a", "b")
  p "aaabbbccc".squeeze("a", "ab")
  p "aaabbbccc".squeeze("abc")
  p "aaabbbccc".squeeze
end

part "str array each" do
  # Array#each on a String array. The block param must shadow an outer
  # same-named Integer block param. Body skips `puts i` to keep this
  # scope-shadow case separate from the format-specifier path.

  3.times do |i|
    puts i
  end
  foo = ["a", "b", "c"]
  n = 0
  foo.each { |i| n = n + 1 }
  puts n   # 3
end

part "str each line chomp" do
  # String#each_line(chomp: true) strips trailing line endings.
  "a\nb\nc".each_line(chomp: true) { |l| p l }
  puts "---"
  "a\nb\nc".each_line { |l| p l }
  puts "---"
  "x\r\ny\r\n".each_line(chomp: true) { |l| p l }
end

part "str format arr" do
  # String#% with a String array RHS does sprintf-style formatting.
  # Integer % is still the modulo operator.

  # Single placeholder
  puts "hello, %s!" % ["world"]            # hello, world!

  # Multiple placeholders
  puts "%s and %s" % ["a", "b"]            # a and b

  # %% literal
  puts "100%% of %s" % ["coverage"]        # 100% of coverage

  # %s after literal text
  puts "[%s][%s][%s]" % ["x", "y", "z"]    # [x][y][z]

  # Extra args are ignored (matches CRuby tolerant behavior)
  puts "%s" % ["a", "b", "c"]              # a

  # Format string with no placeholders, args ignored
  puts "no formatting here" % ["x"]        # no formatting here
end

part "str index range eq" do
  # `s[i..i] == "/"` takes a Range subscript and compares the substring,
  # as `s[i] == "/"` does for one Integer index. The 2-arg
  # `s[start, len]` form works the same way.

  s = "abc/def"
  i = 3
  if s[i..i] == "/"
    puts "match"
  end

  # Range literal as the [] arg (no LV indirection).
  puts s[1..2]            # "bc"
  puts s[3..3] == "/"     # true

  # Exclusive range.
  puts s[3...4] == "/"    # true

  # `s[start, len]` 2-arg form must also fall through cleanly.
  puts s[3, 1] == "/"     # true
end

part "str lines chomp" do
  # String#lines(chomp: true) strips line endings from each line.
  # Without the chomp: keyword, line endings are preserved.

  puts "a\nb\nc".lines(chomp: true).inspect
  puts "a\nb\nc".lines.inspect
  puts "a\r\nb\r\nc\r\n".lines(chomp: true).inspect
end

part "str setbyte dup mutates" do
  # `String#setbyte` on a string that is not a literal (from .dup, +, *,
  # gsub, etc.) mutates in place.

  # Dup'd string: setbyte mutates.
  s = "ab".dup
  s.setbyte(0, 67)  # 'C'
  s.setbyte(1, 68)  # 'D'
  puts s   # CD

  # String#+ produces a fresh heap buffer too.
  s2 = "x" + "y"
  s2.setbyte(0, 90)  # 'Z'
  puts s2  # Zy
end

part "str tr empty replacement" do
  # String#tr / tr_s with empty replacement string
  # When the to-string is empty, matched characters are deleted.

  puts "abc".tr("a", "").inspect
  puts "abcdef".tr("a-c", "").inspect
  puts "aabbbccc".tr_s("ab", "").inspect
end

part "strindex" do
  s = "hello world"
  puts s[0]    # h
  puts s[6]    # w
  puts s[-1]   # d
  puts s[4]    # o
  puts "done"
end

part "strip lstrip and rstrip remove a nul along with the" do
  # String#strip / #lstrip / #rstrip remove the NUL byte along with ASCII
  # whitespace, matching CRuby.
  p "\0 abc \0".strip
  p "abc\0\0".rstrip
  p "\0\0abc".lstrip
  p "  \t\nx\r\f ".strip
  p "\0".strip
  p "no change".strip
end

part "to i reads leading digits and underscores and stops at the" do
  # CRuby's `String#to_i` accepts `_` between consecutive digits and
  # stops at the first non-digit, so "1_2_3asdf" gives 123, not 1.

  p("1_2_3asdf".to_i)
  p("-5_0".to_i)
  p("hello".to_i)
  p("  42  trailing".to_i)
  p("".to_i)
  p("0xFF".to_i)   # CRuby: 0 (only base-10 digits)
end

part "tr s translates and then squeezes the run it made" do
  # String#tr_s translates and squeezes adjacent
  # identical translated chars (untranslated runs keep their
  # duplicates).
  puts "hello".tr_s("l", "r")
  puts "aaabbbccc".tr_s("a", "x")
  # Without squeeze for comparison
  puts "hello".tr("l", "r")
  puts "aaabbb".tr_s("ab", "xy")
end

part "valid encoding is false for bytes that are not the" do
  # String#valid_encoding? — true for ASCII / well-formed UTF-8,
  # false for invalid byte sequences.
  puts "hello".valid_encoding?
  puts "".valid_encoding?
  puts "日本語".valid_encoding?
  puts "\xff\xff".valid_encoding?
  puts "abc\xc3\x28".valid_encoding?
end
