# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "an integer directive truncates a float toward zero and" do
  # An integer pack directive truncates a Float toward zero (CRuby coerces
  # through an exact Integer, so a value past the i64 range wraps modulo
  # 2**64 rather than saturating); NaN/Infinity raise FloatDomainError.

  p [1.5].pack("C*").bytes
  p [-3.75, 200.9].pack("c2").unpack("c2")
  p [2.0e19].pack("Q").unpack1("Q")
  p [-2.0e19].pack("q").unpack1("q")
  p [1.0e300].pack("Q").unpack1("Q")
  begin; [Float::NAN].pack("C"); rescue FloatDomainError => e; puts "nan: #{e}"; end
  begin; [-Float::INFINITY].pack("q"); rescue FloatDomainError => e; puts "inf: #{e}"; end
end

part "array pack returns string" do
  arr = [72, 105]
  result = arr.pack("C*")
  puts result.length
  puts result
end

part "array pack string unpack" do
  # Array#pack and String#unpack with the common
  # numeric/string format specifiers.
  puts "ABC".unpack("C*").inspect
  puts [65, 66, 67].pack("C*")

  # Multi-spec format.
  puts [255, 0x1234].pack("Cn").bytes.inspect
  puts "\xff\x12\x34".unpack("Cn").inspect

  # String specs.
  puts ["hello", 42].pack("a5N").bytes.length    # 5 + 4 = 9
  puts "hello\x00\x00\x00*".unpack("a5N").inspect
end

part "every core directive round trips and the result s encoding" do
  # Array#pack / String#unpack across the integer, string, base64, hex,
  # BER and UTF-8 directives. Verified against ruby.

  p [65, 66, 67].pack("C*")
  p [258].pack("v").bytes
  p [258].pack("S>").bytes
  p [-1].pack("l").bytes
  p "\x00\x00\x00\x01".unpack("N")
  p "\xff\xff\xff\xff".unpack("l")
  p "\xff\xff\xff\xff".unpack("L")
  p ["hi"].pack("a5").bytes
  p ["hi"].pack("A5").bytes
  p "abc\0de".unpack("Z*")
  p ["hello world"].pack("m")
  p "aGVsbG8=\n".unpack("m")
  p ["ff01"].pack("H*").bytes
  p [300].pack("w").bytes
  p [12354].pack("U")
  p "あ".unpack("U*")
  p [65].pack("C").encoding
  p [12354].pack("U").encoding
end

part "m m w h u and the modifiers read and write as pack c does" do
  p "abc=\r\ndef".unpack("M"), "==41".unpack("M")
  p ["x" * 10].pack("m1"), ["g"].pack("H"), ["z"].pack("H*"), ["1"].pack("B16")
  p "\x80".unpack("w"), "\x01\x80".unpack("w*"), "abc".unpack("@*a"), "abc".unpack("a@*a")
  p "\xED\xA0\x80".unpack("U"), [1, 2].pack("C#c\nC")
  ["YW=j", "YWI=YWI=", "ab=c"].each do |s|
    s.unpack("m0")
  rescue ArgumentError => e
    p e.message
  end
  [-> { "\xC0\x80".unpack("U") }, -> { "\xC2".unpack("U") }, -> { [1].pack("C_") }, -> { [1].pack("%") }, -> { ["1.5"].pack("d") }, -> { ["1"].pack("w") }].each do |f|
    f.call
  rescue ArgumentError, RangeError, TypeError => e
    p [e.class, e.message]
  end
  begin
    [1].pack("S<>")
  rescue RangeError => e
    p e.message
  end
end

part "the native size quoted printable and uuencode directives" do
  # Array#pack / String#unpack: float, native-size, quoted-printable, uuencode.

  # IEEE-754 floats: D/d/E doubles, G big-endian double, F/f/e single, g BE single.
  p [1.5].pack("D").bytes
  p [1.5].pack("G").bytes
  p [1.5].pack("F").bytes
  p [3.14].pack("d").unpack("d")
  p [1.0, 2.0, 3.0].pack("E*").unpack("E*")

  # Native-size modifiers: l!/L! widen to a native long; i/I and j/J are new.
  p [1].pack("l!").bytesize
  p [1].pack("i").bytesize
  p [1].pack("j").bytesize
  p [1].pack("l_").bytesize

  # Quoted-printable (M) and uuencode (u), plus their round-trips.
  p ["hello world"].pack("M")
  p ["a=b c"].pack("M")
  p "caf=C3=A9=\n".unpack("M")
  p ["hello"].pack("u")
  p ["The quick brown fox"].pack("u")
  p ["hello world foo"].pack("u").unpack("u")
end

part "unpack bit string directives" do
  p "abcd".unpack("B8")
  p "abcd".unpack("b8")
  p "abcd".unpack("B*").first.length
end

part "unpack offset keyword starts mid string" do
  # `unpack`/`unpack1` accept `offset:`; `offset == bytesize` yields the
  # empty tail (nil), past-the-end raises, negative raises.

  pair = [1.5, 2.25].pack("G2")
  p pair.unpack1("G", offset: 8)
  p pair.unpack("G", offset: 8)
  p "abc".unpack("C", offset: 3)
  begin; "abc".unpack("C", offset: 5); rescue ArgumentError => e; puts e.message; end
  begin; "abc".unpack("C", offset: -1); rescue ArgumentError => e; puts e.message; end
end

part "unpack skip and position directives" do
  p "abcd".unpack("x2a*")
  p "abc".unpack("@1a*")
  p "abc".unpack("a1@0a1")
end
