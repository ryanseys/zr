require "tmpdir"
Dir.mktmpdir do |dir|
  path = File.join(dir, "bom")
  File.binwrite(path, "\xEF\xBB\xBFabc\ndef\n")
  File.open(path, "r:bom|utf-8") do |io|
    first = io.read
    p io.rewind, io.pos, io.read == first
    p io.seek(0), io.pos, io.read(3)
    p io.seek(4), io.read(2)
    io.pos = 0
    p io.gets
  end
  File.open(path, "r:bom|utf-8:utf-16le") { |io| p io.read.encode("UTF-8"), io.rewind, io.gets.encode("UTF-8") }
  File.binwrite(path, "\xFF\xFEa")
  File.open(path, "rb:bom|utf-8") { |io| p io.external_encoding, io.read, io.pos }
  File.binwrite(path, "plain")
  File.open(path, "r:bom|euc-jp") { |io| p io.external_encoding, io.read, io.rewind, io.pos }
end
