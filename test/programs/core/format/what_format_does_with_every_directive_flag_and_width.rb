# A plain template goes through one loop in the runtime, and one with an odd
# part goes the long way. Both write what ruby's sprintf.c writes.
def try = yield.then { |v| v.is_a?(String) ? v : v.inspect } rescue "#{$!.class}: #{$!.message}"

FLAGS = ["", "-", "+", " ", "0", "#", "-+", "+0", " 0", "#0", "-#", "+ #0"].freeze
SIZES = ["", "1", "9", ".0", ".3", "9.4", "12.0"].freeze

# One line for each directive and value: a checksum of the text of every flag
# with every size, as the texts would be 130 KB.
def table(kinds, values)
  kinds.each do |kind|
    sums = values.map do |v|
      text = FLAGS.flat_map { |f| SIZES.map { |s| format("%#{f}#{s}#{kind}", v) } }.join("|")
      "#{v.inspect} #{text.each_byte.inject(7) { |sum, b| ((sum * 31) + b) & 0xffff_ffff }.to_s(16)}"
    end
    puts "#{kind}: #{sums.join(", ")}"
  end
end

table(%w[d i u], [0, 42])
table(%w[d], [-7, 2**62, -(2**62) - 1, 10**20, 3.99, -0.5, "0x1f", 7r])
table(%w[x X o b B], [0, 255, -255, 2**70, -(2**70)])
table(%w[f e E g G], [0.0, -0.0, 1.5, -123.456, 1e-7, 2.5e20, 1e100, 0.1 + 0.2, 3, 2**80, Float::INFINITY, -Float::NAN])
table(%w[a], [1.0, -0.15625, 0.0])
table(%w[s], ["", "abc", "héé", :sym, nil, [1, "a"], 1.5])
table(%w[c], ["x", "é", 65, 233])
table(%w[p], [nil, "a\n", [1]])

# The digits of ruby's dtoa, which reads one half as the C does.
p [50.555, 0.5, 1.5, 2.5, 1.005, 8.345, 0.045, 1e15 + 0.5, 4503599627370497.5, 9.995, 99.995].map { |x| [format("%.0f", x), format("%.1f", x), format("%.2f", x), format("%.3e", x), format("%.2g", x)] }
p format("%.20f", 0.1), format("%.19f", 0.1), format("%.17g", 0.1), format("%.30e", 1 / 3.0), format("%.3f", 1e19), format("%f", 9.3e18), format("%.10f", 1e18)

# Names, positions and stars.
p format("%<a>05d %{a}|%<b>-6s|%{b}", a: 3, b: "xy"), format("%2$s %1$s", "a", "b"), format("%*d|%-*d|%.*f", 5, 1, 5, 2, 2, 1.239), format("%*d", -4, 7)
p try { format("%<a>d", b: 1) }, try { format("%<a>d", 1) }, try { format("%<a>s %s", { a: 1 }) }, try { format("%s %<a>s", { a: 1 }) }, try { format("%1$s %s", 1) }, try { format("%s %1$s", 1) }
p format("%{a}", Hash.new { |_, k| "new #{k}" }), try { "%{x}" % [{ x: 1 }] }, "%s %s" % [1, 2], "%s" % nil, "%s" % [[1, 2]], "%p" % [nil], "%d%%" % 5, "%%", "%" "%c" % "é"

# What is left over, missing or wrong.
p try { format("%d", nil) }, try { format("%d", "x1") }, try { format("%d") }, try { format("%d %d", 1) }, try { format("%y", 1) }, try { format("%") }, try { format("%5") }, try { format("a%\nb") }, try { format("a%\0b") }
p try { format("%f", "1.5x") }, try { format("%f", nil) }, format("%f", "1_0.5"), try { format("%d", Float::NAN) }, try { format("%c", -1) }, try { format("%c", "") }, try { format("%c", nil) }, try { format("%.1.1f", 1) }, try { format("%5 5d", 1) }
p try { format("%99999999999d", 1) }, try { format("%.99999999999f", 1) }, try { format("%*d", 2**40, 1) }, try { format(nil) }, try { format }, format("%d %d", 1, 2, 3)
begin
  was, $DEBUG = $DEBUG, true
  p try { format("%d", 1, 2) }
ensure
  $DEBUG = was
end

# Encodings: the template's, unless an argument needs its own.
p format("%s".encode("US-ASCII"), "é").encoding, format("%s", "\xFF".b).encoding, format("%s".b, "é").encoding, format("é%s", "a".encode("EUC-JP")).encoding, format("%s", "あ".encode("EUC-JP")).encoding
p try { format("é%s", "あ".encode("EUC-JP")) }, format("%5s|%-5s|%.2s", "é", "é", "éàü"), format("%c%c", 0x3042, "あい"), format("%.1s", "e\u0301"), format("%s", "\xFF").valid_encoding?, try { format("\xFF%d", 1) }

# An object's own to_s, to_str, to_i and inspect, asked once each and in order.
class Told
  def initialize(name) = @name = name

  { to_s: "text", to_i: 7, to_int: 8, inspect: "#<told>" }.each { |m, v| define_method(m) { print("#{@name}.#{m} "); v } }
end
puts format("%s %d %p %s", Told.new(:a), Told.new(:b), Told.new(:c), Told.new(:d))
puts format("%<x>s %<x>s", x: Told.new(:e)), format("%s", Class.new { def to_s = 5 }.new).gsub(/0x\h+/, "XX")
class Integer
  def to_s(*) = "mine"
end
puts format("%d %s", 5, 5), "%s" % 5
