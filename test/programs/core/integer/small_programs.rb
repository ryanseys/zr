# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a power of two raised is a shift" do
  # A power of two raised to a large exponent is a shift, so a result of
  # millions of bits takes no long multiplication.
  x = 4**40_000_000
  p x.bit_length
  p x == 1 << 80_000_000
  p (-2)**5, (-2)**6, 8**3, 1**10, 0**5
  p (4r**20) == 4**20, (1 / 4r)**3
  begin
    4r**400_000_000_000_000_000_000
  rescue ArgumentError => e
    p e.message
  end
end

part "arithmetic and compare" do
  puts 1 + 2
  puts 7 - 10
  puts 6 * 7
  puts 7 / 2
  puts -7 / 2
  puts 7 % 3
  puts 2 ** 10
  puts (1 + 2) * 3
  puts 1 < 2
  puts 2 < 1
  puts 3 <= 3
  puts 3 >= 4
  puts 5 == 5
  puts 5 == 6
  puts 1 == 1.0
  puts 1.5 < 2
  puts "a" == "a"
  puts "a" == "b"
  puts 2 > 1.5
end

part "bignum math" do
  # Arbitrary-precision integers: the bignum library is linked and the results
  # are exact.
  puts (2**200).to_s
  puts (3**64) / 7
  puts 100.downto(1).reduce(:*).to_s.length
  puts (10**30 + 1) % 97
end

part "chr checks its range before its argument count" do
  # Integer#chr reads itself as an unsigned int before it counts its
  # arguments, so a value out of range raises RangeError first.
  [-> { (2**64).chr }, -> { 300.chr(1, 2) }, -> { -1.chr(1, 2) }, -> { 65.chr(1, 2) }, -> { (2**64).chr("x") }, -> { 300.chr }].each do |c|
    p c.call
  rescue => e
    p [e.class, e.message]
  end
  p 200.chr, 65.chr, 0x3042.chr("UTF-8")
end

part "overflow to bignum" do
  x = 9223372036854775807
  puts x + 1
  puts x * 2
  puts 0 - x - x
  puts x + 1 - 1
end

part "pow checks and float powers follow ruby s order" do
  # Integer#** of a Float answers a zero exponent, a base of 0 and a base of
  # 1 before C's pow, so 0 ** NaN is 0.0. Integer#pow(b, m) checks b's type,
  # b's sign, then m's type, and answers 0**b before it reads a zero m.
  [0, 1, -1, 2, -2, 2**70].each do |base|
    p [base, [0.0, -0.0, Float::NAN, -1.0, 0.5, Float::INFINITY].map { |e| (base**e).to_s }]
  end
  [[0, 2, 0], [0, 0, 0], [3, 2, 0], [3, -1, []], [3, 1.5, 2], [0, -1, 0], [2, 2, -3], [3, 2, 2**70], [-2, 3, 0], [3, -1, 0]].each do |a, b, m|
    p [a, b, m, a.pow(b, m)]
  rescue StandardError => e
    p [a, b, m, e.class, e.message]
  end
end

part "shift by 64 or more moves every bit" do
  # A shift count past the word moves every bit out; the machine's own
  # shift would take the count mod 64.
  p 5 << -64, -5 << -64, 5 << -63, -5 << -63, 5 << -62, 8 << -2, 1 << -1
  p 5 >> 64, -5 >> 64, 5 >> 63, -5 >> 62, 8 >> 2
  p 5 << -(2**70), -5 << -(2**70)
end

part "size counts the bytes of a bignum s magnitude" do
  # Integer#size is a word for a fixnum and the bytes of a bignum's
  # magnitude, so a negative bignum counts as its absolute value does.
  [
    0, 7, -1, 2**62 - 1, -(2**62),
    2**62, -(2**62) - 1, 2**63 - 1, 2**63, -(2**63), -(2**63) - 1,
    2**64 - 1, 2**64, -(2**64), -(2**64) + 1, -(2**64) - 1,
    2**100, -(2**100), 2**128, -(2**128), 2**200, -(2**200) - 1,
  ].each { |n| puts "#{n}: #{n.size}" }

  values = [2**64, 1, -(2**64), 2**70 - 2**70, -(2**128)]
  p values.map(&:size)
  p (2**70 - (2**70 - 7)).size, (-(2**70) + 2**70 - 3).size
end
