# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "index and include find no match inside a double byte" do
  %w[GBK CP949 GB18030 Shift_JIS Big5].each do |enc|
    s = "\xA0z".b.force_encoding(enc)
    s = "\x81z".b.force_encoding(enc) unless s.valid_encoding?
    z = "z".force_encoding(enc)
    p [enc, s.valid_encoding?, s.length, s.index(z), s.include?(z), s.rindex(z)]
  end
end

part "issue posix alpha class ascii only" do
  # The POSIX bracket class `[[:alpha:]]` (and presumably its siblings) only
  # matches ASCII letters in zr's regex engine -- CRuby's onig engine matches
  # any Unicode letter (e.g. "e" with an accent) against `[[:alpha:]]`.
  p "café".match?(/\A[[:alpha:]]+\z/)
  p "abc".match?(/\A[[:alpha:]]+\z/)
  p "é".match?(/[[:alpha:]]/)
end

part "issue word char class ascii scope" do
  # `\w` in a regex should only match ASCII word characters ([a-zA-Z0-9_]) by
  # default in CRuby's onig engine, excluding accented/Unicode letters. zr's
  # `\w` is Unicode-aware and matches "e" with an accent too.
  p "café bar".scan(/\w+/)
end

part "regexp invalid byte match" do
  begin
    "\xff".force_encoding("UTF-8") =~ /a/
    p :no_raise
  rescue ArgumentError => e
    p e.class
  end
end

part "regexp unicode escape" do
  # A \u escape in a regexp names one character: /µ/ does not match the text
  # "u00b5", and /\u{3042}/ is not a quantifier on `u`.
  p("µ" =~ /µ/ ? true : false)
  p("u00b5" =~ /µ/ ? true : false)
  p("µ" =~ /[µ]/ ? true : false)
  p("あ" =~ /\u{3042}/ ? true : false)
  p("ab" =~ /\u{61 62}/ ? true : false)
  p("abb".match(/\u{61 62}+/)[0])
  p("aaa".match(/a+/)[0])
  p("a" =~ /[\u{61 62}-z]/ ? true : false)
  p("y" =~ /[\u{61 62}-z]/ ? true : false)
  p("A" =~ /A/i ? true : false)
  p("a" =~ /A/i ? true : false)
  p "aあb".gsub(/\u{3042}/, "-")

  ["\\u", "\\u6", "\\u{}", "\\u{ }", "\\u{d800}", "\\u{110000}", "\\u{0000061}", "\\u{61,62}"]. each do |src|
    begin
      Regexp.new(src)
      puts "#{src}: ok"
    rescue => e
      puts "#{src}: #{e.class}"
    end
  end
end

part "string byteindex" do
  # String#byteindex/#byterindex return BYTE offsets (not codepoint indices),
  # with byte-offset start/pos arguments; nil on miss.
  p "abcabc".byteindex("b")
  p "abcabc".byteindex("b", 2)
  p "café".byteindex("f")
  p "café".byteindex("é")
  p "hello".byteindex("z")
  p "hello".byteindex("")
  p "abcabc".byterindex("b")
  p "abcabc".byterindex("b", 3)
  p "café".byteindex("f", -2)
  p "aaa".byteindex("a", 1)
end
