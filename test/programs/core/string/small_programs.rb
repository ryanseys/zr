# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a lone caret in tr is a character" do
  # `^` negates a set of tr, delete, count and squeeze only when more
  # follows it.
  p "a^c".tr("^", "x"), "abc".tr("^", "x"), "a^c".delete("^"), "a^c".count("^"), "a^^c".squeeze("^")
  p "aabbc".tr("^b", "é"), "aabbc".tr_s("^b", "x"), "abcabc".tr_s("a-c", "é"), "aabbc".tr_s("ab", "xx")
  p "a^b".tr("b^", "xy"), "a-b".tr("-", "+"), "a^b".delete("^b")
end

part "a long run of digits parses in every base" do
  # String#to_i and Integer() read a run of digits longer than one chunk
  # in every base, with a sign, upper case and underscores.
  (2..36).each do |base|
    digits = "0123456789abcdefghijklmnopqrstuvwxyz"[0, base]
    text = (digits[1..] + digits[0]) * ((100 / base) + 3)
    n = text.to_i(base)
    grouped = text.chars.each_slice(3).map(&:join).join("_")
    puts [base, n.bit_length, n.to_s(base) == text, "-#{text}".to_i(base) == -n,
          text.upcase.to_i(base) == n, grouped.to_i(base) == n, Integer(text, base) == n].join(" ")
  end
  p ("12" * 40).to_i(3)
  p Integer("1" * 40, 3)
  p "#{'2' * 17}x".to_i(3)
  p "#{'2' * 18}3".to_i(3)
  p "  +#{'7' * 30}".to_i(8)
end

part "answers the receiver itself so the expression value and a" do
  # String#<< returns the receiver itself (identity), not a copy.
  # The mutable-buffer receiver appends in place; the expression value and a
  # subsequent read of the variable are the same object.
  s = "a"
  p((s << "b").equal?(s))
  p s
  p((s.concat("e")).equal?(s))
  p s
  t = "x"
  u = "y"
  t << "z"
  p t.equal?(u)          # distinct buffers stay distinct
  p s.upcase.equal?(s)   # a non-mutating transform is a new object
end

part "catch string tag" do
  begin
    catch("str") { throw "str", :s }
  rescue UncaughtThrowError => e
    p e.class
  end
end

part "hash strstr merge" do
  a = { "O" => "Off-topic", "" => "Cancel" }
  b = a.merge({ "Q" => "Low Quality" })
  puts b.length
  p b["Q"]
  p a.length
  c = a.merge({ "O" => "Override" })
  p c["O"]
  p c.length
end

part "itself tap and then each answer the receiver" do
  s = "hello"
  puts s.itself.equal?(s)
  puts s.tap { |x| x }.equal?(s)
  puts s.then { |x| x }.equal?(s)
end

part "lines of a wide string with a broken last character" do
  # ruby 4.1: String#lines on a UTF-32 or UTF-16 string whose last
  # character is cut gives the lines it can find, with no piece past the end.
  p "AB".force_encoding("UTF-32LE").lines("B".force_encoding("UTF-32LE")).to_a
  p "AB".force_encoding("UTF-32LE").lines("B".force_encoding("UTF-32LE"), chomp: true).to_a
  p "ABC".force_encoding("UTF-16LE").lines("C".force_encoding("UTF-16LE")).map(&:bytes)
  p "A\0\n\0B".force_encoding("UTF-16LE").lines.map(&:bytes)
end

part "padding a wide encoding counts characters" do
  # ljust, rjust and center pad UTF-16 and UTF-32 with whole characters.
  %w[UTF-16LE UTF-16BE UTF-32LE].each do |name|
    text = "ab".encode(name)
    [text.ljust(5), text.rjust(5), text.center(6), text.center(7, "xy".encode(name)), text.ljust(1)].each do |padded|
      p [padded.encode("UTF-8"), padded.bytesize, padded.encoding, padded.valid_encoding?]
    end
  end
  begin
    "abc".encode("UTF-16LE").ljust(5, "x")
  rescue => e
    p e.class, e.message
  end
end

part "plain string raise is caught by an explicit runtime error" do
  begin
    raise "just a string"
  rescue RuntimeError => e
    puts "caught runtime: #{e.send(:message)}"
  end
end

part "ruby engine name" do
  p RUBY_ENGINE
  p RUBY_ENGINE.is_a?(String)
  p(RUBY_ENGINE == "spinel")
end

part "str count multi arg" do
  # String#count with multiple args computes intersection of charsets
  # Each additional arg further restricts which chars to count.

  # single arg
  puts "hello world".count("lo")
  # two args (intersection of "lo" and "o" = just "o")
  puts "hello world".count("lo", "o")
  # two args with no intersection
  puts "hello world".count("l", "o")
  # two args with negation
  puts "hello world".count("^l", "lo")
end

part "str oct prefix" do
  # String#oct with prefix auto-detection.
  # CRuby's oct handles 0x (hex), 0b (binary), 0o (explicit octal),
  # 0 (implicit octal), and bare digits (base 8). So "0xff".oct is 255,
  # not 0.

  p "0xff".oct      # hex prefix: 255
  p "0b101".oct     # binary prefix: 5
  p "0o77".oct      # explicit octal: 63
  p "77".oct        # bare digits base-8: 63
  p "010".oct       # implicit octal: 8
end

part "str ord empty" do
  # String#ord on empty string should raise ArgumentError, not return 0.
  begin
    "".ord
    puts "BUG: no raise"
  rescue ArgumentError => e
    puts "ArgumentError: " + e.message
  end

  # Normal ord still works
  p "A".ord
  p "a".ord
end
