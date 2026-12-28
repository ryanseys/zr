# ljust, rjust and center pad UTF-16 and UTF-32 with whole characters.
%w[UTF-16LE UTF-16BE UTF-32LE].each do |name|
  text = "ab".encode(name)
  [text.ljust(5), text.rjust(5), text.center(6), text.center(7, "xy".encode(name)), text.ljust(1)].each do |padded|
    p [padded.encode("UTF-8"), padded.bytesize, padded.encoding, padded.valid_encoding?]
  end
end
begin
  "abc".encode("UTF-16LE").ljust(5, "x")
rescue => e
  p e.class, e.message
end
