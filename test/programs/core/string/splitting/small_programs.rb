# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "chunk slice float" do
  # Block-based slicing/chunking materialized via .to_a on Float-element
  # arrays and on an empty (untyped) array literal.

  p([1.0, 2.0, 4.0, 5.0].slice_when { |x, y| y - x > 1.0 }.to_a)
  p([1.0, 2.0, 4.0].chunk_while { |x, y| y - x <= 1.0 }.to_a)
  p([1.0, 2.0, 4.0].slice_before { |x| x > 3.0 }.to_a)
  p([1.0, 2.0, 4.0].slice_after { |x| x > 1.5 }.to_a)
  p([1.0, 1.0, 2.0].chunk { |x| x }.to_a)
  p([].chunk { |x| x }.to_a)
  p([].slice_when { |x, y| x < y }.to_a)
end

part "each char with a block answers the receiver and yields" do
  # String#each_char with a block returns the receiver
  # (not nil and not 0).
  s = "hello".each_char {}
  puts s

  # Inside the block, characters are yielded.
  out = []
  "abc".each_char { |c| out.push(c) }
  puts out.inspect

  # Multi-byte UTF-8 chars are yielded as whole code points.
  mb_chars = []
  "héllo".each_char { |c| mb_chars.push(c) }
  puts mb_chars.length
  puts mb_chars.inspect
end

part "each line takes a separator and yields the pieces with it" do
  z001 = []; "1-2-3".each_line("-") { |l001| z001 << l001 }; p z001
  p("1-2-3".each_line("-").to_a)
  z2 = []; "a\nb\n".each_line { |l| z2 << l }; p z2
end

part "each line yields each line with its newline the last one" do
  # String#each_line yields each line WITH its trailing newline
  # (CRuby behaviour). Last line keeps no newline only when the
  # source itself didn't end with one.
  "hello\nworld".each_line { |line| puts line.inspect }

  # Source with trailing newline — last yielded line includes it.
  "a\nb\n".each_line { |line| puts line.inspect }

  # Single line, no newline.
  "only".each_line { |line| puts line.inspect }

  # Empty input — block never fires.
  out = []
  "".each_line { |line| out.push(line) }
  puts out.length
end

part "split by a pattern with capture groups splices the" do
  # Split with a regex that has capture groups splices
  # the matched groups into the result between segments.
  puts "hello world".split(/(\s+)/).inspect
  # Without a capture group, behaviour unchanged.
  puts "hello world".split(/\s+/).inspect
  # Multiple capture groups: each captured substring is spliced
  # in, in group-index order.
  puts "a1b2c3d".split(/(\d)/).inspect
end

part "split keeps leading and embedded empties but drops" do
  puts "a,b,,c".split(/,/)
  puts "---"
  puts ",a,b".split(/,/)
  puts "---"
  puts "a1b2c3".split(/\d/)
end

part "split on whitespace keeps nul inside a word" do
  # awk-style split breaks on space and \t through \r only: a NUL stays
  # inside its word, while strip takes NUL off the ends.
  p "a\0b".split(" "), "a\0 b".split(" "), " a\v b\fc\r\n".split(" ")
  p "\0a\0".strip, "\0 a".lstrip, "a \0".rstrip
  p "x y z".split(" ", 2), " x  y ".split(" ", 2), "  x y  ".split(" ", -1)
  p "one".split(" ", -1), " a b ".split(" ", 3), " a b ".split(" ", 4), "   ".split(" ", -1)
end

part "str split space dynamic limit" do
  # A single-space separator selects Ruby's whitespace mode even when the
  # separator is held in a variable or an explicit limit is supplied.
  sep = " "
  p " one two  three ".split(sep)
  p " one two  three ".split(sep, 0)
  p " one two  three ".split(sep, 1)
  p " one two  three ".split(sep, 2)
  p " one two  three ".split(sep, -1)
  p "   ".split(sep, 0)
  p "   ".split(sep, 2)
  p "   ".split(sep, -1)
  p "trail   ".split(sep, 3)

  out = []
  "  a   b c ".split(sep, 2) { |piece| out << piece }
  p out
end

part "str split space whitespace" do
  # String#split(" ") is whitespace-split mode (CRuby special case)
  # Strips leading whitespace, collapses consecutive whitespace.

  # split(" ") is whitespace mode
  puts "  hello  world  ".split(" ").inspect
  puts "a  b".split(" ").inspect
  # no-arg split is also whitespace mode
  puts "  hello  world  ".split.inspect
  # split(",") is literal mode (preserves empty fields)
  puts "a,,b".split(",").inspect
end

part "str split trailing empty" do
  # String#split without limit drops trailing empty strings
  # String#split(sep, -1) keeps them (CRuby default vs no-limit behavior).
  # String#split(sep, 0) is "no limit" and drops trailing empties too;
  # only a negative limit keeps them.

  puts "a,b,c,".split(",").inspect
  puts "a,b,c,,,".split(",").inspect
  puts "a,b,c".split(",").inspect
  puts "a,b,c,".split(",", -1).inspect
  puts "a,b,c,".split(",", 0).inspect
  puts "a,b,c,,".split(",", 0).inspect
  puts "a,b,c,".split(",", 2).inspect
end

part "upto walks the succ sequence to its argument inclusive" do
  # String#upto walks successive strings (the same succ-based sequence a
  # String range produces) from the receiver to the argument inclusive,
  # yielding each to the block. The block-less form materializes the
  # sequence as an array.
  count = 0
  "a".upto("e") { |c| count += 1 }
  puts count

  out = ""
  "x".upto("z") { |c| out += c }
  puts out

  # multi-character carry
  multi = ""
  "ay".upto("bb") { |c| multi += c + "," }
  puts multi

  # block-less form materializes to an array
  puts "a".upto("c").to_a.join("-")
end
