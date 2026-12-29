# encoding: us-ascii

# The Strings of an Array or Hash literal have the encoding of the file, or
# UTF-8 or binary for one with such an escape.
def words = ["ascii", "\u00e9", "\xff", "\x41", "", "\u{1F600}x"]
def frozen = ["ascii".freeze, "\xfe".freeze]
def table = { "ascii" => "\u00e8", "\xfe" => :"\u00e9", "\u00e9" => "\xfd" }

words.each { |s| puts [s.encoding, s.valid_encoding?, s.ascii_only?, s.bytes].inspect }
table.each { |k, v| puts [k.encoding, k.bytes, v.encoding, v.to_s.bytes, k.frozen?].inspect }
frozen.each { |s| puts [s.encoding, s.bytes, s.frozen?].inspect }
p table["ascii".encode("UTF-8")] == "\u00e8", table["\u00e9"].bytes, table["\xe9".b]

# Adjacent literals join before an interpolation, in the encoding of both.
x = 1
["a" "b#{x}", "a" "\u00e9" "b#{x}" "c" "d", "" "#{x}" "", "a#{"b"}c#{x}d" "e"].each { |s| puts [s.encoding, s.bytes].inspect }
