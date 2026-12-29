# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "array combinatorics and binary search" do
  p [1, 2, 3].combination(2).to_a
  p [1, 2, 3].combination(0).to_a
  p [1, 2, 3].combination(4).to_a
  p [1, 2, 3].permutation(2).to_a
  p [1, 2].permutation.to_a
  r = []
  [1, 2, 3].combination(2) { |c| r << c }
  p r
  p [1, 2, 3].each_index.to_a
  p [1, 2, 3, 4].bsearch { |x| x >= 3 }
  p [1, 2, 3, 4].bsearch { |x| x >= 9 }
  p [1, 2, 3, 4].bsearch_index { |x| x >= 3 }
end

part "binary string length bytes" do
  # A binary string (invalid UTF-8, e.g. a binary-mode read) counts its length in
  # bytes (Ruby ASCII-8BIT semantics), matching bytesize -- not UTF-8 codepoints.
  bin = [0x00, 0x80, 0xC0, 0xFF, 0x41, 0xFE].pack('C*')
  puts "size=#{bin.size} bytesize=#{bin.bytesize}"
  # valid UTF-8 text still counts codepoints
  txt = "abc"
  puts "txt size=#{txt.size} bytesize=#{txt.bytesize}"
  # valid *multibyte* UTF-8: size counts codepoints while bytesize counts bytes,
  # so the two must differ -- this exercises the char-count path (unlike ASCII,
  # where size == bytesize would pass either way).
  snow = "☃"          # snowman, one codepoint, three UTF-8 bytes
  puts "snow size=#{snow.size} bytesize=#{snow.bytesize}"
  acc = "café"        # "cafe" with an accent: four codepoints, five bytes
  puts "acc size=#{acc.size} bytesize=#{acc.bytesize}"
  mix = "aé☃z"   # ascii + 2-byte + 3-byte + ascii = 4 chars, 7 bytes
  puts "mix size=#{mix.size} bytesize=#{mix.bytesize}"
  # a longer binary blob
  blob = ([0xAA] * 100).pack('C*')
  puts "blob size=#{blob.size}"
end

part "euc jp encodes jis x 0212" do
  # Encoding "é" (and other Latin letters) to EUC-JP: CRuby reaches JIS X
  # 0212 (the SS3 plane -- bytes 8f ab b1); zr's encoder (encoding_rs's
  # WHATWG table, which is decode-only for JIS X 0212) refuses with
  # UndefinedConversionError. Related to but distinct from the DECIDED
  # ISO-2022-JP divergence. (Found by the
  # 2026-08-24 probe sweep.)
  p "é".encode("EUC-JP").unpack1("H*")
  p "é".encode("EUC-JP").encode("UTF-8") == "é"
end

part "pack float native and encoding directives" do
  p [1.5].pack("D").bytes
  p [1.5].pack("G").bytes
  p [3.14].pack("d").unpack("d")
  p [1].pack("l!").bytesize
  p [1].pack("i").bytesize
  p [1].pack("j").bytesize
  p ["hello world"].pack("M")
  p ["hi there folks"].pack("u").unpack("u")
  p(["hi there folks"].pack("u").unpack("u") == ["hi there folks"])
end

part "pack utf8" do
  # Array#pack("U*") encodes integer codepoints as UTF-8. The runtime
  # `U` directive was missing, so pack returned an empty string.
  p [0x1E0A].pack("U*").bytes       # E1 B8 8A
  p [0x3042].pack("U*").bytes       # E3 81 82  (HIRAGANA A)
  p [104, 105].pack("U*")           # "hi" (ASCII, 1 byte each)
  p [0x1F600].pack("U*").bytes      # F0 9F 98 80 (4-byte emoji)
  p [65, 0x3042, 66].pack("U*").bytes
  p [0x7F].pack("U*").bytes         # boundary: last 1-byte
  p [0x80].pack("U*").bytes         # boundary: first 2-byte
  p [0x800].pack("U*").bytes        # boundary: first 3-byte
  p [].pack("U*")                   # empty array -> ""
  p [97].pack("U")                  # single, no count
end

part "random urandom binary length" do
  # Random.urandom hands back binary bytes, so #length is the byte count. This
  # holds also when the bytes happen to spell valid UTF-8 -- true of about 1.5%
  # of 4-byte draws.
  p 2000.times.any? { Random.urandom(4).length != 4 }
  p 2000.times.any? { Random.urandom(4).bytesize != 4 }
  p 2000.times.any? { Random.urandom(4).bytes.size != 4 }
  p 2000.times.any? { Random.urandom(4).chars.size != 4 }
  p 2000.times.any? { Random.urandom(4).size != 4 }
  p Random.urandom(0).length
  p Random.urandom(32).length
  s = Random.urandom(8)
  p s.length == s.bytesize
  p s.dup.length == 8
  p s[0, 8].bytesize
end

part "sjis softbank converts an emoji to utf8 softbank" do
  s = "\xF9\x41".b.force_encoding("SJIS-SoftBank")
  r = s.encode("UTF8-SoftBank")
  p [r.b, r.encoding]
  p s.encode("UTF8-SoftBank").encode("SJIS-SoftBank").b
end

part "string byteslice" do
  # String#byteslice: byte-indexed substring. Negative start counts from
  # the end. (Out-of-range yields "" like slice, not CRuby's nil, so it is
  # not exercised here.)
  puts "hello".byteslice(0, 3)
  puts "hello".byteslice(1, 3)
  puts "hello".byteslice(-2, 1)
  puts "hello".byteslice(1)
  puts "hello".byteslice(0, 5)
  puts "hello".byteslice(2, 100)
end

part "string nul bytes" do
  # Embedded NUL bytes survive frozen-string operations (dedup / .freeze): the
  # 0xf1 frozen marker carries the real byte length, so nothing truncates at NUL.
  s = "a\u0000b"
  p s.bytesize
  p(s == "a\u0000c")
  p(s == "a\u0000b")
  d = s.dedup
  p d.bytesize
  p(d == s)
  p("a\u0000b".dedup.equal?("a\u0000b".dedup))
  f = "x\u0000y".freeze
  p f.bytesize
  h = { s => 1 }
  h["a\u0000c"] = 2
  p h.size
end

part "string search binary" do
  # String#include?/#index/#rindex must be byte-oriented and NUL-transparent:
  # Strings can carry embedded NULs (pack, socket reads), and a search does not
  # stop at the first NUL.
  z = [0].pack("C*")
  s = "user" + z + "app" + z + "tail"
  puts s.include?("app" + z)   # needle contains a NUL
  puts s.include?("tail")      # plain needle after the haystack's first NUL
  puts s.index("tail")
  puts s.index("app")
  puts s.rindex("app")
  # ordinary (NUL-free) searches are unchanged
  puts "hello world".include?("lo wo")
  puts "hello world hello".index("hello", 3)
  puts "hello world hello".rindex("hello")
  puts "café テスト".index("テスト")
end

part "string times repeats raw bytes keeping the encoding" do
  r = 180.chr * 3
  p r.bytes
  p r.encoding
  p ("ab" * 2)
end

part "string upto and byte indexing methods" do
  p "a8".upto("b1").to_a
  r = []
  "a".upto("e") { |x| r << x }
  p r
  p "hello".byteindex("l")
  p "hello".byteindex("l", 3)
  p "hello".byterindex("l")
  p "hello".byterindex("l", 2)
  p "hello".byteslice(1, 3)
  p "café".byteslice(0, 3)
  p "hello".byteslice(-2, 2)
  p "hello".byteslice(10)
end

part "symbol multibyte length" do
  # Symbol#length / #size count characters, not bytes, for multibyte
  # symbol names.
  p :αβγ.length
  p :café.size
  p :abc.length
  p :"".size rescue p :abc.size
end
