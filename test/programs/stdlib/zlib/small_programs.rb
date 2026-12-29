require "zlib"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "crc32 and adler32 answer what ruby answers with and" do
  puts Zlib.crc32("abc")
  puts Zlib.adler32("abc")
  puts Zlib.crc32("abc", 100)
end

part "deflate and inflate round trip at every level and inflate" do
  # deflate / inflate round-trip (and inflate is byte-compatible with any zlib).
  text = "The quick brown fox jumps over the lazy dog. " * 3
  compressed = Zlib.deflate(text)
  p compressed.encoding.name
  p Zlib.inflate(compressed) == text
  p Zlib.inflate(compressed).length

  # Compression levels 0 (store) .. 9 (best) all round-trip.
  p [0, 1, 6, 9].map { |lvl| Zlib.inflate(Zlib.deflate(text, lvl)) == text }

  # gzip / gunzip round-trip.
  gz = Zlib.gzip(text)
  p Zlib.gunzip(gz) == text

  # inflate can read a stream produced by another zlib implementation.
  external = [120, 156, 203, 72, 205, 201, 201, 87, 40, 207, 47, 202, 73, 1, 0, 26, 11, 4, 93].pack("C*")
  p Zlib.inflate(external)
end

part "the compressor writes ruby s own bytes on every target" do
  # zlib on every target: the compressor writes ruby's bytes there too.
  text = ("wasm and native agree " * 30) + (0..127).to_a.pack("C*")
  [1, 6, 9].each do |level|
    puts "#{level}: #{Zlib::Deflate.deflate(text, level).unpack1("H*")}"
  end
  raw = Zlib::Deflate.new(6, -15).deflate(text, Zlib::FINISH)
  puts "raw: #{raw.bytesize} #{Zlib.crc32(raw)}"
  puts Zlib::Inflate.new(-15).inflate(raw) == text
end
