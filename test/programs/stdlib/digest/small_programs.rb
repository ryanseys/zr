require "digest"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "digest length and block length answer per algorithm and" do
  # Digest output and internal block sizes.
  p Digest::MD5.new.digest_length
  p Digest::SHA1.new.digest_length
  p Digest::SHA256.new.digest_length
  p Digest::SHA512.new.digest_length
  p Digest::SHA256.new.block_length
  p Digest::SHA512.new.block_length

  # == compares by raw digest (another Digest) or hexdigest (a String).
  a = Digest::SHA256.new; a.update("hello")
  b = Digest::SHA256.new; b.update("hello")
  p(a == b)
  p(a == Digest::SHA256.hexdigest("hello"))
  p(a == "not the digest")

  # Digest.hexencode hex-encodes bytes without hashing.
  p Digest.hexencode("Hi!")
end

part "sha 256 answers ruby for every length across a block and" do
  data = (0...4096).map { |i| ((i * 131) + (i >> 5)) & 255 }.pack("C*") * 700
  rows = (0..200).map { |n| Digest::SHA256.hexdigest(data.byteslice(0, n))[0, 6] }
  rows.each_slice(12) { |row| puts row.join(" ") }
  puts Digest::SHA256.hexdigest(data)
  digest = Digest::SHA256.new
  at = 0
  [1, 63, 64, 65, 127, 4096, 100_003].cycle do |take|
    break if at >= data.bytesize

    digest << data.byteslice(at, take)
    at += take
  end
  puts digest.hexdigest == Digest::SHA256.hexdigest(data)
  puts Digest::SHA256.digest("").unpack1("H*")
end

part "the class form and update and base64digest all answer what" do
  puts Digest::SHA256.hexdigest("abc")
  puts Digest::MD5.hexdigest("")
  d = Digest::SHA256.new
  d << "a"; d.update("bc")
  puts d.hexdigest
  puts Digest::SHA256.base64digest("abc")
end

part "the extension links so native code in the binary computes" do
  # The digest extension links: the hash is computed by native code in the
  # binary.
  puts Digest::SHA256.hexdigest("zr")
  puts Digest::MD5.hexdigest("")
  d = Digest::SHA1.new
  d << "a"
  d << "b"
  puts d.hexdigest
end
