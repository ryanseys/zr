# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "inspect writes a control byte as a byte in an encoding" do
  # In an encoding that is not Unicode, inspect writes a control byte as a
  # byte, not as a Unicode escape.
  %w[EUC-JP Shift_JIS GBK CESU-8].each do |e|
    p "\x00\x07\x1b\x7f\n\\u0000a".dup.force_encoding(e).inspect
  end
end

part "the unicode case mapping and normalization tables reach" do
  # Unicode case mapping and normalization tables reach the binary's data.
  puts "straße".upcase
  puts "İSTANBUL".downcase
  puts "ǆ".upcase, "ǆ".capitalize
  puts "ABC".swapcase
  puts "é" == "é".unicode_normalize(:nfc)
end

part "unicode normalize reached through a symbol block" do
  p ["é", "Å"].map(&:unicode_normalize)
  p ["é"].map(&:unicode_normalized?)
  p ["é"].map { |s| s.public_send(:"unicode_#{"normalize"}", :nfd) }.map(&:length)
end
