# `to_i`, `hex`, `oct` and `Integer()` of short random texts, from the
# characters that a number's text can have: blanks, signs, prefixes,
# underscores and digits. The first texts of each base show in full, and
# all of them as one checksum.
RANDOM = Random.new(41)
PARTS = ["0", "0", "1", "7", "8", "9", "a", "f", "z", "Z", "_", "_", "__", " ", "\t", "\n", "\v", "\0", "+", "-",
         "0x", "0X", "0b", "0o", "0d", "0D", "00", "é", "\xff", "123456789", "fffffffffffffff", "10000000000000000",
         "9223372036854775808", "4611686018427387904", "18446744073709551616"].freeze

def sum(text) = text.each_byte.inject(7) { |sum, byte| ((sum * 31) + byte) & 0xffff_ffff }

def whole(text, base)
  Integer(text, base)
rescue ArgumentError => e
  e.message
end

[0, *2..36].each do |base|
  texts = Array.new(150) { Array.new(1 + RANDOM.rand(5)) { PARTS[RANDOM.rand(PARTS.size)] }.join }
  results = texts.map { |text| [text.to_i(base), text.hex, text.oct, whole(text, base), Integer(text, base, exception: false)] }
  puts "base #{base}: #{sum(results.inspect)}"
  texts.first(4).each_with_index { |text, i| puts "  #{text.inspect}: #{results[i].inspect}" }
end

# Long runs of digits, with and without underscores.
[10, 7, 16, 2, 36].each do |base|
  [18, 19, 20, 21, 63, 64, 65, 300, 5000].each do |count|
    digits = Array.new(count) { RANDOM.rand(base).to_s(base) }.join
    split = digits.scan(/.{1,7}/).join("_")
    number = digits.to_i(base)
    puts "#{count} digits in base #{base}: #{sum(number.to_s(16))} #{split.to_i(base) == number} #{"-#{split}__1".to_i(base) == -number}"
  end
end
