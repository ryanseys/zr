# What a Range covers, its size and its ends, with ends and values of every
# kind. An object's `<=>` prints itself, so the output shows who is asked.
def t
  p yield
rescue StandardError => e
  puts "#{e.class}: #{e.message}"
end
def try
  value = yield
  { true => "t", false => "f" }.fetch(value) { value.inspect }
rescue StandardError => e
  $messages << e.message
  e.class.name[0, 3]
end
$messages = []
class V
  include Comparable
  attr_reader :n
  def initialize(n) = @n = n
  def <=>(o) = (print "<#{n}"; o.is_a?(V) ? n <=> o.n : nil)
  def succ = V.new(n + 1)
  def inspect = "V#{n}"
end
class W < V
  def <=>(o) = o.is_a?(V) ? (n <=> o.n) * 2.5 : "x"
end
BIG = 2**70
ENDS = [nil, 0, 5, 2.5, BIG, 5r, "a", "c", :a, V.new(1), V.new(4), W.new(2), Float::INFINITY].freeze
VALUES = [nil, 0, 1, 5, -3, 4.5, 5.0, Float::NAN, BIG, BIG - 1, 9/2r, "a", "b", "bb", :a, V.new(2), W.new(3), Object, 2..3, 1..5, (1..), 2.5..3.5].freeze
ENDS.product(ENDS, [true, false]).filter_map { |low, high, open| Range.new(low, high, open) rescue nil }.each do |r|
  covers = VALUES.map { |v| try { r.cover?(v) } + try { r === v } }
  others = [try { r.size }, try { r.min }, try { r.max }, try { r.first }]
  others << try { r.include?(VALUES[5]) } if r.begin.is_a?(Numeric) || r.end.is_a?(Numeric)
  puts "#{r.inspect} #{covers.join(" ")} | #{others.join(" ")}"
end
puts $messages.uniq
t { (1..3).first(2) }
t { (1..).first(2) }
t { (1..3).first(-1) }
t { (1..3).first(1, 2) }
t { (1..3).first(1, 2, 3) }
t { (1..3).first("a") }
t { (1..3).min(2) }
t { (1..3).max(2) }
t { (1..3).min { |a, b| b <=> a } }
t { (1..3).max { |a, b| b <=> a } }
t { (1..5).min(2) { |a, b| b <=> a } }
t { (1..5).max(2) { |a, b| b <=> a } }
t { (1...5.5).max }
t { (1.5...5).max }
t { (1..).max }
t { (1..).min }
t { (1..5).clamp(2, 3) }
t { (1..5).clamp(..3) }
t { (1..5).clamp(3, 2) }
t { (1..5).clamp(2...4) }
t { (1..5).overlap?(5..6) }
t { (1...5).overlap?(5..6) }
t { (1..5).count }
t { (1..5).count(3) }
t { (1..5).count(&:even?) }
t { (1..).count }
t { (0..2**62).size }
t { (-(2**62)..2**62 - 1).size }
t { (-(2**62)...2**62 - 1).size }
t { (1.0..5).size }
t { (1..5.5).size }
t { (1..Float::NAN).size }
t { (1...5.0).size }
t { ("a".."z").size }
t { (V.new(1)..V.new(3)).size }
t { Range.allocate.cover?(1) }
t { Range.allocate === 1 }
t { Range.allocate.size }
class RS < Range
  def each = (yield 7; yield 8; yield 9)
end
t { RS.new(1, 3).first(2) }
t { RS.new(1, 3).first }
t { RS.new(1, 3).min }
t { RS.new(1, 3).min(2) }
t { RS.new(1, 3).cover?(2) }
t { RS.new(1, 3).size }
t { [3, 1, 2].max(2) }
t { [3, 1.5, 2r].min(2) }
t { %w[b a c].minmax }
t { [3, "a"].minmax }
t { [3, nil].each_slice(1).map(&:first).each_entry.max }
t { %w[b a c].each_entry.max(2) }
t { [1.0, Float::NAN].each_entry.max }
t { [[1, 2], [1, 3]].each_entry.min }
t { [V.new(3), V.new(5), V.new(2)].each_entry.minmax }
t { [V.new(3), V.new(5), V.new(2)].each_entry.max }
t { [W.new(3), W.new(5), W.new(2)].each_entry.min }
t { [W.new(3), 5].each_entry.min }
t { {b: 1, a: 2}.max }
t { {b: 1, a: 2}.min_by { |k, v| v } }
t { (1..10).each_entry.minmax_by { |x| -x } }
class Integer
  def <=>(o) = 0
end
t { (1..3).cover?(9) }
t { (1..3) === 9 }
t { (1..3).include?(9) }
t { (1..3).min }
t { (3..1).min }
t { [1, 2, 3].each_entry.max }
t { (1..3).size }
class Float
  def <=>(o) = nil
end
t { (1.0..3.0).cover?(2.0) }
t { (1.0..3.0) === Float::NAN }
