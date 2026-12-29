# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "an encode result is valid without a scan as in ruby" do
  # ruby holds that a transcoded String is never broken (str_encode_associate
  # scans it as ASCII-8BIT), so the result of an encode is valid even where
  # the target's own reading of its bytes is not: "é" in Big5-HKSCS is
  # 88 6D, and a lead byte under 0xA1 makes no Big5 character.
  %w[Big5-HKSCS Big5-UAO CP951 Big5 EUC-JP Shift_JIS].each do |name|
    text = "aé日"
    out = begin
      text.encode(name)
    rescue EncodingError => e
      p [name, e.class]
      next
    end
    again = out.dup.force_encoding(name)
    p [name, out.bytes.map { _1.to_s(16) }, out.valid_encoding?, again.valid_encoding?, out.encode("UTF-8") == text]
  end
  # The same encoding, or an ASCII-only text, is not transcoded: it keeps
  # what a scan says.
  broken = "\x88\x6d".dup.force_encoding("Big5-HKSCS")
  p broken.encode("Big5-HKSCS").valid_encoding?
  p "abc".encode("Big5-HKSCS").valid_encoding?, "abc".encode("Big5-HKSCS").ascii_only?
  p "é".encode("UTF-16LE").valid_encoding?
end

part "force encoding symbol argument" do
  begin
    (+"x").force_encoding(:a)
  rescue TypeError => e
    p e.class
  end
end

part "string append as bytes int" do
  # String#append_as_bytes accepts Integer byte values (100 -> "d") as well as
  # Strings, and a mix of both.
  a = "abc"; a.append_as_bytes(100, 101); p a
  b = "x"; b.append_as_bytes("y", 122); p b
  c = "".dup; c.append_as_bytes(72, 73); p c
end

part "string encode newline option" do
  # `String#encode`'s newline-rewrite options are ignored: zr returns the
  # input unchanged for `newline: :cr`/`:crlf` and the `cr_newline:`/
  # `crlf_newline:` spellings, where ruby rewrites the newlines.
  # `universal_newline: true` already agrees. (Found by the 2026-08-24
  # probe sweep.)
  p "a\nb".encode("UTF-8", newline: :cr)
  p "a\nb".encode("UTF-8", newline: :crlf)
  p "a\nb".encode("UTF-8", crlf_newline: true)
  p "a\r\nb".encode("UTF-8", universal_newline: true)
end

part "string encoding" do
  # `.encoding` returns the string's encoding as an Encoding value.

  puts "hello".encoding
  puts "x".encode.encoding
  puts "y".b.encoding
  puts "hello".encoding.class
  puts "hello".encoding.name
end

part "string plus concatenates raw bytes under the compatibility" do
  s = 181.chr + "\n"
  p s.encoding
  p s.bytes
  a = "x".encode("US-ASCII")
  p (a + "y").encoding
  p ("y" + a).encoding
  p ("abc" + 200.chr).encoding
end

part "string replace adopts the sources bytes and encoding" do
  # ruby's `rb_str_replace` copies the source's bytes AND encoding onto the
  # receiver -- no transcoding, whatever encoding the receiver was born with.
  b = +"seed"
  b.replace("h\xC3\xA9".b)
  p [b.encoding.to_s, b.bytes]

  x = +"seed"
  x.replace("hi".b)
  p [x.encoding.to_s, x.bytes]

  u = +"".b
  u.replace("héllo")
  p [u.encoding.to_s, u.bytesize]

  f = (+"seed").replace("h\xC3\xA9".b)
  p [f.force_encoding("UTF-8"), f.bytes]
end

part "string scrub with a block" do
  # `String#scrub` ignores its BLOCK: zr substitutes the default replacement
  # where ruby yields each invalid byte run and splices the block's result.
  # The no-argument and string-argument forms agree. (Found by the 2026-08-24
  # probe sweep.)
  p "a\xFFb".scrub { |c| "<#{c.unpack1('H*')}>" }
  p "\xC3(ok".scrub { |c| "[#{c.bytes.join(',')}]" }
end

part "string shovel appends bytes and codepoints in the" do
  # `"".b << 181` is the single raw byte 0xB5; a UTF-8 receiver encodes
  # the codepoint (an emoji is 4 bytes); a binary append composes.

  b = "".b
  b << 181
  p b.bytes
  u = +"xy"
  u << 0x1F600
  p u.bytesize
  c = 180.chr
  c << 5.chr
  p c.bytes
end
