# String#to_f, Float(), String#to_i and Integer() of a decimal text. The runtime
# reads up to 19 digits with one long multiplication, and leaves a text that
# this cannot decide, such as one near the middle of two Floats, to the exact way.
def answers(text)
  [text.to_f, Float(text, exception: false), text.to_i, Integer(text, exception: false), (Float(text) rescue $!.message), (Integer(text) rescue $!.message)]
end
["", " ", "0", "-0", "+0", "00", "-0.0", "1", "-1", "+1", "1.", ".5", "-.5", "1.5", "1.e3", "1e", "1e+", "1e3", "1E3", "1e-3", "1e+3", "1_000", "1__0", "_1", "1_", "1_.5", "1._5", "1.5_5",
 "1e1_0", "1e_1", " 12 ", "\t12\n", "\v12", "12\0", "1 2", "12x", "x12", "0x1A", "0x1.8p3", "-0x10", "0x", "0b11", "0o17", "017", "08", "1e400", "-1e400", "1e-400", "2.2250738585072014e-308",
 "2.225073858507201e-308", "4.9e-324", "2.4703282292062327e-324", "2.4703282292062328e-324", "1.7976931348623157e308", "1.7976931348623159e308", "9007199254740993", "9007199254740992.5",
 "9223372036854775807", "9223372036854775808", "4611686018427387903", "4611686018427387904", "-4611686018427387904", "-4611686018427387905", "18446744073709551615", "18446744073709551616",
 "0.1", "0.30000000000000004", "123456789012345678", "1234567890123456789012", "0.000000000000000000000000000001", "100000000000000000000000", "Infinity", "NaN", "1,5", "1.5.5", "--1", "+-1", "é1", "1é",
 "8.5e22", "9.5e22", "1e22", "1e23", "7.2057594037927933e16", "5e-324", "3e-324", "2e-324", "1.00000000000000011102230246251565404", "1.00000000000000011102230246251565405"].each do |text|
  puts "#{text.inspect} #{answers(text).inspect}"
end
# With a sign in front, to_f reads a hexadecimal number too.
p(["-0x10", "+0x10", "-0x1.8p3", " -0x10", "-0xA_0", "-0x1p-3", "-0x", "-0xg", "-0x10p", "-0x10pz", "-0x10p+", "-0x10.", "-0x10.8", "-0x10._8", "-0x1_0", "-0x1__0", "-0x_1", "-0x1p1_0",
   "-0x1p1_a", "-0x1_0p4", "-0x10 ", "-0x10 5", "-0x.8", "-0x.", "-0x.p1", "-0x.p", "-0x10.p4", "-00x10", "-0X1F", "-0x1Fg", "-0x1.8.5", "-0x1P4", "+0x0", "-0x0", "-0x0p5", "-0x1f\0002",
   "-0xffffffffffffffff", "-0x1.fffffffffffff8", "-0x1p2000", "-0x1p-2000", "--0x1", "-0x1e5", "-0b11", "- 0x1", "-0x1p1.5"].map(&:to_f))
utf16 = "1.5".encode("UTF-16LE")
p (utf16.to_f rescue $!), (Float(utf16) rescue $!), (Integer(utf16) rescue $!), "1.5".b.to_f, "\xff1".to_f, "1\xff".to_f, (Float("1\xff") rescue $!.message)
p Integer("12", 3), Integer("12", 16), Integer("z", 36), Integer("0x1f", 16), Integer(" 42 "), Integer("4_2"), (Integer("12", 1) rescue $!.message), (Integer("12", 37) rescue $!.message)
p Integer(12.9), Integer("12", exception: false), Integer(nil, exception: false), (Integer(nil) rescue $!.message), Float(3), Float(2**70), (Float(nil) rescue $!.message), (Float("") rescue $!.message)

# What converts itself: a String of a subclass, an object with to_str or to_f.
class Text < String; def to_f = raise("not asked"); def to_i = raise("not asked"); end
class Written; def to_str = "2.5"; end
class Whole; def to_int = 7; def to_i = 8; end
p Float(Text.new("1.5")), Integer(Text.new("15")), (Float(Written.new) rescue $!.message), (Integer(Written.new) rescue $!.message), Integer(Whole.new), (Float(Whole.new) rescue $!.message)

# A row stands for 200 random texts of one kind.
RANDOM = Random.new(20)
def double = loop { [RANDOM.rand(2**64)].pack("Q").unpack1("D").then { |d| return d if d.finite? } }
def middle
  d = double.abs
  x = d.to_r + ((d.next_float.to_r - d.to_r) / 2)
  e = Math.log10(x).floor - 18
  "#{(x / (Rational(10)**e)).round + RANDOM.rand(-1..1)}e#{e}"
rescue FloatDomainError
  "1e308"
end
KINDS = {
  whole: -> { RANDOM.rand(10**RANDOM.rand(1..19)).to_s },
  point: -> { "#{RANDOM.rand(10**RANDOM.rand(1..9))}.#{RANDOM.rand(10**RANDOM.rand(1..10))}" },
  shortest: -> { double.to_s },
  exponent: -> { "#{RANDOM.rand(10**RANDOM.rand(1..19))}e#{RANDOM.rand(-345..310)}" },
  middle: -> { middle },
  places: -> { format("%.#{RANDOM.rand(17)}f", RANDOM.rand * (10**RANDOM.rand(-3..6))) },
  digits: -> { format("%.#{RANDOM.rand(18)}e", double) },
  broken: -> { double.to_s.then { |s| s.insert(RANDOM.rand(s.size + 1), ["_", "0", "x", "e", ".", "-", " "].sample(random: RANDOM)) } }
}.freeze
def bits(x) = x.is_a?(Float) ? [x].pack("G").unpack1("Q>") : x.to_i
KINDS.each do |kind, text|
  4.times do
    digest = 0
    200.times { answers(text.call).first(4).each { |x| digest = ((digest * 31) + bits(x)) % 1_000_000_007 } }
    puts "#{kind}: #{digest}"
  end
end
