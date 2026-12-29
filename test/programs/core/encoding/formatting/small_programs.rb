# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "broken and binary strings inspect with hex escapes" do
  # A byte that isn't a character in the string's encoding renders as
  # \xNN, and the cross-encoding equality rule keeps ASCII-only strings
  # equal across encodings. Cross-checked against ruby.

  p "abc".b == "abc"
  p "abc".b.encoding
  s = "\xff\x80".b
  p s.valid_encoding?
  puts s.inspect
  puts "caf\xe9".force_encoding("ISO-8859-1").inspect
end

part "carrier character reads as more than one code point" do
  # The carriers' own encodings hold characters that stand for more than
  # one code point: a flag is two regional letters, and a keycap is a digit
  # with a mark after it. One character in, two out, so a table of code
  # points is not enough to read them.
  [["SJIS-KDDI", "\xF3\x48"], ["SJIS-SoftBank", "\xF2\xD9"], ["SJIS-DoCoMo", "\xF9\x85"]].each do |name, bytes|
    text = bytes.dup.force_encoding(name)
    up = text.encode("UTF-8")
    p [name, text.length, up.length, up.codepoints.map { |point| format("U+%04X", point) }]
  end
end

part "encode to the same encoding" do
  # `str.encode(enc)` where str is ALREADY in enc is a no-op in ruby -- no byte
  # validation happens, invalid bytes ride through untouched. zr runs the
  # transcoder anyway and raises InvalidByteSequenceError on the bad bytes.
  s = "\xFF\xFE".dup.force_encoding("UTF-8")
  r = s.encode("UTF-8", "UTF-8")
  puts r.bytes.inspect
  puts r.encoding

  t = "ok".encode("UTF-8")
  puts t
end

part "format binary precision and twos complement negatives" do
  # %b honors precision (min digits, disabling the 0-flag) and renders
  # negatives in CRuby's infinite two's-complement ".." notation, switching
  # to signed magnitude under a sign flag.

  p("%08b" % 10)
  p("%.8b" % 5)
  p("%#010b" % 10)
  p("%05.3b" % 0)
  p("%b" % -5)
  p("%.8b" % -5)
  p("%010b" % -5)
  p("%#010b" % -5)
  p("%+b" % -5)
  p("%+08b" % -5)
end

part "inspect of a lone shift jis lead byte" do
  %w[Shift_JIS Windows-31J SJIS-DoCoMo MacJapanese EUC-JP].each do |enc|
    p [enc, "\xA4".b.force_encoding(enc).inspect, "a\x81".b.force_encoding(enc).inspect]
  end
end

part "issue symbol loses encoding" do
  # A Symbol remembers the encoding of the String it came from, so
  # `str.to_sym.to_s` answers that encoding and those bytes.
  #
  # Ruby interns by BYTES plus encoding -- `:"caf\xE9"` in ISO-8859-1 and the
  # same bytes in UTF-8 are two different symbols.
  #
  # Each row pins the round trip for one non-UTF-8 encoding.
  {
    "latin1" => "caf\xE9 x".dup.force_encoding("ISO-8859-1"),
    "binary" => "caf\xE9 x".dup.force_encoding("ASCII-8BIT"),
    "koi8"   => "\xC1\xC2 x".dup.force_encoding("KOI8-R"),
    "eucjp"  => "\xA4\xA2\xA4\xA4 x".dup.force_encoding("EUC-JP"),
  }.each do |k, s|
    back = s.to_sym.to_s
    puts "#{k}\t#{back.encoding} #{back.bytes.inspect}"
  end
end

part "string lshift int codepoint" do
  # `s << int` appends the UTF-8 character with that codepoint (per
  # MRI), not the decimal digits of the integer.
  s = String.new("hello")
  s << 33
  puts s.inspect
  s2 = String.new("ab")
  s2 << 12354
  puts s2.inspect
end

part "string scrub" do
  # String#scrub replaces invalid UTF-8 bytes with the given
  # replacement (or U+FFFD by default).
  puts "\xff".scrub("?")
  puts "a\xffb".scrub("?")
  puts "valid".scrub("?")
  # Default replacement (U+FFFD = "\xEF\xBF\xBD") is 3 bytes.
  puts "\xff".scrub.bytes.inspect
end

part "symbol inspect nonascii" do
  p :café
  p :café.inspect
  v = :café; p v
  p :λ
  p :"a b"
  p :"1a"
  p :"😀"
  p :café.upcase
  h = { café: 1 }
  p h
end
