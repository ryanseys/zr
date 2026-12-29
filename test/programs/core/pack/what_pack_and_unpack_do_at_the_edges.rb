# Values at the ends of each format, templates that stop in the middle, and
# what a buffer or a block has seen when an error comes.

def try
  yield
rescue StandardError => e
  "#{e.class}: #{e.message}"
end

# Single precision: the sign of a NaN goes, FLT_MAX is the last finite one,
# and half a unit goes to the even neighbour.
floats = [0.0, -0.0, 1.5, Float::NAN, -Float::NAN, Float::INFINITY, -Float::INFINITY, 3.4028234663852886e38, 3.4028235e38, -3.4028236e38,
          1.0 + 2.0**-24, 1.0 + 3 * 2.0**-24, 2.0 - 2.0**-24, 2.0**-126, 2.0**-126 - 2.0**-151, 2.0**-149, 2.0**-150, 2.0**-150 * 1.5, -5e-324]
floats.each { |x| puts "#{x} #{[x].pack("g").unpack1("H*")} #{[x].pack("e").unpack1("H*")} #{[x].pack("G").unpack1("H*")}" }
p %w[7f7fffff 7f800000 ff800000 7fc00000 ffa00001 00000001 807fffff 00800000 80000000].map { |hex| [[hex].pack("H*").unpack1("g")].pack("G").unpack1("H*") }
p [3, 2**70, -1].pack("dgE").unpack("dgE")

# Integers keep their low bits, whatever their size.
p [2**64 + 5, -(2**64) - 5, 2**62, -(2**62) - 1, 2**100 - 1].pack("Qq>L<s>C").bytes
p [255, 2**15, 2**31, 2**63].pack("CS>L>Q>").unpack("cs>l>q>")
p [1, 2, 3].pack("S<L>2").bytes

# `U` and `w` in every length.
points = [0, 0x7f, 0x80, 0x7ff, 0x800, 0xffff, 0x10000, 0x1fffff, 0x200000, 0x3ffffff, 0x4000000, 0x7fffffff]
p points.pack("U*").unpack("U*") == points, points.map { |n| [n].pack("U").bytesize }, points.pack("U*").encoding, [233, 233].pack("CU").encoding
numbers = [0, 127, 128, 16383, 16384, 2**35, 2**55 - 1, 2**55, 2**61, 2**62, 2**63, 2**64 - 1, 2**100]
p numbers.pack("w*").unpack("w*") == numbers, numbers.map { |n| [n].pack("w").bytesize }, "\x81\x80".unpack("w*"), "\x05\x81".unpack("wwC")
["\x80", "\xC3", "\xC3A", "\xC1\x80", "\xE0\x80\x80", "\xF0\x9F\x98", "\xFE\x80", "a\xFFb"].each { |s| p try { s.unpack("U*") }, try { s.unpack1("U*") } }

# Texts and digits.
p ["abc", "abc", "abc", "abc", "abc"].pack("a5A5Z5Z*Z2"), [nil, nil, nil].pack("a2A2Z*"), ["", ""].pack("Z*a0")
p "ab \0 \0cd\0ef".unpack("A5 a2 Z* Z3"), "ab".unpack("Z*Z*a"), "a\0\0b".unpack("Z2a*"), "x".unpack("a5A5Z5H5B9")
p ["1fG-", "1f3", "a", "1010101", "10101010 1"].pack("H*h*H5B*b*").bytes, ["", "f"].pack("H3B20").bytes
p "\x1f\xa0".unpack("H* X2 h3 X2 B9 X2 b*"), "\x1f".unpack1("B*").encoding, "\x1f".unpack1("H*").ascii_only?

# Base64: lines, and what the lenient and the strict readers take.
p ["a" * 50].pack("m"), ["abcd"].pack("m0"), ["abcdefgh"].pack("m4"), ["abcdefg"].pack("m1"), [""].pack("m"), ["ab"].pack("m").encoding
p "YWJj\nZGU=\nZg==".unpack("m"), "Y!W?JjZGU".unpack1("m"), "YWI=xyz".unpack("ma*"), "A".unpack1("m"), "".unpack("m0"), "=".unpack1("m")
["YWI=", "YWJj", "YQ==", "YR==", "YWK=", "YQ=", "YQ", "YWJj\n", "Y", "YQ==YQ=="].each { |s| p try { s.unpack1("m0") } }

# A template that runs out of bytes: nil from unpack, and the next directive from unpack1.
p "ab".unpack("Nn"), "ab".unpack("C4"), "ab".unpack1("Na"), "".unpack1("Ca"), "".unpack1("C"), "abc".unpack("n*"), "abc".unpack("n*C")
p try { "".unpack("@") }, "a".unpack("@ a"), "ab".unpack("@a"), try { "a".unpack("@2") }, try { "a".unpack("x2") }, try { "a".unpack("X") }
p "abcdef".unpack("x2 ^ a X2 ^ a @4 ^ a x* ^"), "abc".unpack1("x ^"), "abcd".unpack("@3 X* a"), try { "abcd".unpack("@1 X*") }

# An offset is converted after the template, and counts from the end if it is negative.
p "abcd".unpack("a*", offset: -2), "abcd".unpack1("a", offset: 1.9), try { "abcd".unpack("a", offset: 5) }, try { "abcd".unpack1("a", offset: -5) }
p try { "a".unpack(1, offset: nil) }, try { "a".unpack("a", offset: nil) }, "abcd".unpack1("@1a", offset: 2)

# A buffer has the bytes of the directives before an error.
buffer = +"abc"
p try { [1, 2, Object.new].pack("CCC", buffer: buffer) }, buffer
p try { [1].pack("CX9", buffer: buffer) }, buffer, [7].pack("@1C", buffer: buffer), buffer
buffer = +"é"
p [233].pack("U", buffer: buffer), buffer.encoding, [233].pack("C", buffer: buffer), buffer.encoding, buffer.valid_encoding?
p ["a"].pack("m", buffer: buffer).encoding, buffer.ascii_only?
p try { [1].pack("C", buffer: "x".freeze) }, try { [1].pack("C", buffer: 5) }, try { [buffer].pack("a", buffer: buffer) }
seen = nil
reader = Object.new
reader.define_singleton_method(:to_int) { seen = buffer.b; 9 }
buffer = +""
p [1, 2, reader].pack("nCC", buffer: buffer), seen

# A block gets each value before a later directive fails.
got = []
p try { "ab\xFF".unpack("a U U") { |v| got << v } }, got
got = []
p try { "abc".unpack("C2 X5") { |v| got << v } }, got, "abc".unpack("C5 a") { |v| got << v }, got
text = +"abc"
p try { text.unpack("C*") { text << "d" } }
