require "zlib"
def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
text = (1..20_000).map { |i| (i * 7919 % 1000).to_s }.join(",")
packed = Zlib.deflate(text)
buffer = +"old"
try { out = Zlib::Inflate.new.inflate(packed, buffer: buffer); [out.equal?(buffer), out == text] }
try { inflate = Zlib::Inflate.new; first = inflate.inflate(packed[0, 500], buffer: buffer).dup; first + inflate.inflate(packed[500..], buffer: buffer) == text }
try { Zlib::Inflate.new.inflate(packed, buffer: "frozen".freeze) }
try { Zlib::Inflate.new.inflate(packed, buffer: 1) }
try { Zlib.crc32_combine(Zlib.crc32("ab"), Zlib.crc32("cde"), 3) == Zlib.crc32("abcde") }
try { Zlib.adler32_combine(Zlib.adler32("ab"), Zlib.adler32("cde"), 3) == Zlib.adler32("abcde") }
try { Zlib.crc32_combine(1, 2, -1) }
try { [Zlib.load(Zlib.dump("abc")), Zlib.inflate(Zlib.deflate("abc"))] }
