# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a literal backslash is one character and an escape" do
  # Literal backslash preservation — the original bug: "\\n" is two
  # bytes (backslash + n) in Ruby source-level escape, and length is 2.
  puts "\\n".length     # 2
  puts "a\\nb".length   # 4
  puts "\\\\".length    # 2

  # Standard runtime escape sequences must still work alongside the
  # fix — "\n" is one newline byte, "\t" tab, "\r" CR, "\"" quote.
  puts "\n".length      # 1
  puts "\t".length      # 1
  puts "\r".length      # 1
  puts "\"".length      # 1
  puts "a\nb".length    # 3

  # Mixed escapes — literal backslash AND a real newline in the same
  # string. "a\\nb\nc" = a, \, n, b, <newline>, c → length 6.
  puts "a\\nb\nc".length
end

part "a nul byte in a literal is one character of the string not" do
  # A string literal with an embedded NUL byte reports the full
  # length, and .bytes iterates all bytes, also the ones after the NUL.
  puts "hello\0world".length
  puts "hello\0world".bytes.length
  puts "a\0b\0c".length
  puts "\0\0\0".length
end

part "a root scoped class constant is the receiver for its own" do
  p(::Integer === 7)
  p(::Integer === "x")
  p(::String === "a")
  p(::Float === 1.5)
  p(::Symbol === :s)
end

part "a single integer subscript past the end answers nil" do
  # `"hello"[20]` (single-int index past the end) returns nil in CRuby,
  # not "". So a `.nil?` check (or any `== nil` comparison) answers true.
  puts "hello"[20].nil?     # true
  puts "hello"[5].nil?      # true (at end of string, single-int index)
  puts "hello"[0].nil?      # false (in bounds)
  puts "hello"[4].nil?      # false (last char)
  puts "hello"[0]           # "h"
  puts "hello"[4]           # "o"
  puts "hello"[-1]          # "o" (negative index normalizes)
  puts "hello"[-99].nil?    # true (past start)
end

part "a subscript takes an endless or beginless range" do
  # `s[1..]` (Ruby 2.6+ endless range) gives the substring from index 1
  # to the end. CRuby returns "id" for ":id"[1..], as a router does when
  # it strips the leading `:` from a `:id` pattern segment.
  #
  # A missing endpoint means the matching end of the string:
  #   - missing left  -> 0  (s[..k] == s[0..k])
  #   - missing right -> -1 (s[k..] == s[k..-1])
  # The exclusive flag has no effect on the missing endpoint (CRuby
  # semantics: `s[1..]` == `s[1...]` == `s[1..-1]`).

  s = "hello"

  # Endless from inclusive lower bound.
  puts s[1..]      # ello
  puts s[1...]     # ello  (CRuby treats endless ... same as ..)
  puts s[-2..]     # lo

  # Beginless to inclusive upper bound.
  puts s[..2]      # hel
  puts s[...2]     # he   (exclusive upper)

  # The Sam Ruby repro shape: strip the leading char.
  pp = ":id"
  puts pp[1..]     # id
end

part "an empty pattern matches between every pair of characters" do
  # String#gsub with empty pattern inserts the
  # replacement between every character (and at the start/end).
  puts "hello".gsub("", "x")
  puts "abc".gsub("", "-")
end

part "ascii only is true only when every byte is under 128" do
  # String#ascii_only? : true iff every byte is 7-bit ASCII.
  p "hello".ascii_only?
  p "héllo".ascii_only?
  p "".ascii_only?
  p "abc123!".ascii_only?
  p "あ".ascii_only?
end

part "chomp takes the separator to remove" do
  # String#chomp with an explicit separator argument strips that
  # suffix, not the default newline.
  puts "hello!".chomp("!").inspect
  puts "hello\n".chomp.inspect
  puts "hello\r\n".chomp.inspect
  puts "hello".chomp("!").inspect
  puts "hello\n\n".chomp("").inspect
end

part "chop removes the last character and a whole crlf" do
  # basic
  puts "hello".chop

  # crlf removed together
  puts "hello\r\n".chop

  # newline only
  puts "hello\n".chop

  # empty string
  puts "".chop

  # single char
  puts "x".chop

  # already no trailing newline
  puts "abc".chop
end

part "codepoints answers one number a character" do
  # String#codepoints returns an Integer array of UTF-8
  # codepoints (not bytes).
  puts "hello".codepoints.inspect
  puts "あ".codepoints.inspect
  puts "".codepoints.inspect
end

part "delete removes the characters every argument names" do
  # String#delete with multiple args deletes the intersection of the
  # charsets (each arg is a charset spec).
  p "hello".delete("l", "o")
  p "hello".delete("lo", "l")
  p "hello".delete("l", "h", "e")
  p "hello".delete("el", "ello")
  p "hello".delete("l")
  p "hello".delete("^l")
end

part "each line into each with object builds a hash of the split" do
  r = "a=b\nc=d".each_line.each_with_object({}) do |raw, config|
    key, value = raw.split("=", 2)
    config[key] = value
  end
  p r
end

part "empty string to sym" do
  # Empty-string interning: "".to_sym and the :"" literal must resolve to the
  # same symbol id (an empty symbol once broke the C build).
  p("".to_sym == :"")
  p(:"" == "".to_sym)
  p("abc".to_sym == :abc)
  p("".to_sym.to_s == "")
end

part "flat map flattens one level whatever the block answers" do
  p (1..3).flat_map { |x| x * 2 }
  p (1..3).flat_map { |x| [x, x] }
  p (1..4).flat_map { |x| x.even? ? [x, x] : x }
  p ("a".."c").flat_map { |s| s.upcase }
  p (1..3).collect_concat { |x| x + 1 }
  p [10, 20].flat_map { |x| x / 10 }
end

part "format fills each directive from its one argument" do
  # `"fmt" % value` (the single-value form of String#%) formats the one
  # value.

  puts "%d" % 42
  puts "%05d" % 7
  puts "%.2f" % 3.14159
  puts "%s!" % "hello"
end

part "lines keeps the separator on every line but a last one" do
  # Tests String#lines preserves trailing newline on each piece (CRuby semantics).
  p "hello\nworld\n".lines
  p "hello\nworld".lines
  p "single line".lines
  p "".lines
  p "\n\n\n".lines
  puts "hello\nworld\n".lines.length
  puts "hello\nworld\n".lines[0]
  puts "hello\nworld\n".lines[1]
end

part "match takes a string pattern and inspect escapes a control" do
  # String conformance
  p("hello".match?("l"))              # match? String pattern
  p("hello".match?("z"))
  p("hello".match("l").class)
  p("hello".match("z").class)
  p("a".gsub("a", "\\\\").bytes)      # doubled backslash collapse
  p("ab".gsub("a", "[\\&]"))
  p("a.b".sub(".", "\\\\"))
  p("\x02".inspect)                   # control byte -> \uNNNN
  p("\e".inspect)
  p("\a\b\t\n\v\f\r".inspect)
  p("\x00\x1c\x7f".inspect)
  begin                                # negative codepoint RangeError
    s = "a"; s << -1
    p :no_error
  rescue RangeError => e
    p e.class
  end
end
