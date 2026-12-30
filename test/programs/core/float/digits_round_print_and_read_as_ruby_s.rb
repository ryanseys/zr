# The kernel rounds to 15 to 18 places from the exact product, writes a Float
# from the shortest digits, and reads up to 60 digits, all in words. Each
# checksum is over many numbers, and the lines under it are the edges.
random = Random.new(48)
sum = ->(texts) { texts.join(" ").sum(48) }
numbers = Array.new(2000) do |i|
  case i % 5
  when 0 then random.rand * 10**random.rand(-6..9)
  when 1 then -random.rand
  when 2 then random.rand(1 << 20) / 1024.0
  when 3 then [random.rand(0x7FF << 52)].pack("Q").unpack1("D")
  else random.rand(1 << random.rand(1..60)).to_f
  end
end
puts sum.(numbers.map(&:to_s))
puts numbers.count { |x| [x].pack("D") != [x.to_s.to_f].pack("D") }

(14..19).each do |n|
  rounded = numbers.first(500).flat_map do |x|
    [x.round(n), x.round(n, half: :even), x.round(n, half: :down), x.floor(n), x.ceil(n)]
  end
  puts "#{n} #{sum.(rounded)}"
end
p 0.5.round(15), -1e-20.round(16), 1e-20.ceil(15), -1e-20.floor(16), 100.12345678901235.round(15)
# The quotient's bits past the 64th are dropped, and the rest is a tie.
p(-0.8212036316094526.floor(16), -0.21045602206399383.floor(17))
# Halves: only a number with few bits has one.
p (2**-16 + 0.5).round(15), (2**-16 + 0.5).round(15, half: :even), (2**-16 + 0.5).round(15, half: :down)

p 1e15, 999_999_999_999_999.0, 1e16, 1234567890123456.7, 9_007_199_254_740_993.0, 1e22, 1e23
p 0.0001, 0.00001234, -0.0, 5e-324, 1.7976931348623157e308, -1.5e-10, 1e100

# 2**53 + 1 is between two doubles. A digit far behind it decides.
["9007199254740993", "9007199254740993.0000000000000000000000001", "9007199254740992.9999999999999999999999999",
 "0.#{"0" * 30}12345678901234567890123", "-12345678901234567890123.5e-3", "1#{"0" * 59}", "1#{"0" * 80}",
 "123456789012345678901234567890e-400", "123456789012345678901234567890e400"].each do |text|
  p [text.to_f, Float(text)]
end
