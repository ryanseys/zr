# max, min, sum, inject, index, include?, count, delete and join walk plain
# elements by themselves, and send for any other. Each order of the two gives
# ruby's answer.

def try
  yield
rescue StandardError => e
  "#{e.class}: #{e.message}"
end

big = 2**64
nan = Float::NAN
lists = {
  ints: [3, -1, 7, 7, 0], words: [2**62 - 1, 1, 2**62 - 1], bigs: [big, 1, -big, big + 1], floats: [1.5, -0.0, 0.0, 3.25],
  mixed: [1, 1.0, big, 2.5, 3r], nans: [nan, 1.0], ends: [1.0, nan, 2], infinite: [Float::INFINITY, 1.0, -Float::INFINITY], huge: [Float::INFINITY, 1, 2.0],
  long: [0.1] * 10, cancel: [1e100, 1.0, -1e100], strings: %w[b a c a], symbols: %i[b a c], one: ["x"], empty: [], odd: [1, "a"], arrays: [[2], [1, 5], [1]], nils: [nil],
}
lists.each do |name, list|
  puts "#{name}: #{try { list.max.inspect }} #{try { list.min.inspect }} #{try { list.minmax.inspect }} #{try { list.sum.inspect }} #{try { list.sum(0.0).inspect }} #{try { list.inject(:+).inspect }} #{try { list.inject(1, :+).inspect }}"
end
p %w[a b].sum(""), [[1], [2]].sum([]), [1, 2].sum(1r), [1, 2.5].sum(big), [0.1, 0.2, 0.3].sum, [0.1, 0.2, 0.3].inject(:+), [3, 0.1, 0.2].sum, [1, 2i].sum
p [1.0, 1, 1r].max, [1, 1.0].min, [0.0, -0.0].max, [-0.0, 0.0].min, %w[a a].max.equal?(nil), [3, 1, 2].max(2), [3, 1, 2].min(2), %w[aa b].max { |a, b| a.size <=> b.size }

# Equality: a number equals another kind, a NaN only itself, a String one of its bytes and encoding.
same = nan
mix = [1, 2.0, big, same, "é", "é".b, :a, nil, false, big.to_f]
p mix.index(1.0), mix.index(2), mix.index(big), mix.index(big + 0), mix.index(same), mix.index(Float::NAN), mix.index("é"), mix.index("é".b), mix.index("e"), mix.index(nil), mix.index(false)
p mix.include?(1r), mix.count(1), mix.count(big.to_f), mix.count("é"), ["a", "a".encode("UTF-16LE")].count("a"), mix.count(nil), mix.dup.delete(2), mix.dup.delete("é"), mix.dup.delete(:b), mix.dup.delete(5) { |x| [x] }
list = [1, 2, 1.0, 3, 1]
p list.delete(1), list, [].delete(1), try { [1].freeze.delete(1) }, [1].freeze.delete(2)

# A program's own ==, <=> and + run, with ruby's receiver and in its order.
class Loud
  attr_reader :n

  def initialize(n) = @n = n
  def ==(other) = (print "#{n}==#{other.inspect} "; other == n)
  def <=>(other) = (print "#{n}<=>#{other.n} "; n <=> other.n)
  def +(other) = (print "#{n}+#{other.inspect} "; Loud.new(n + (other.is_a?(Loud) ? other.n : other)))
  def coerce(other) = [Loud.new(other), self]
  def inspect = "L#{n}"
end
a, b, c = Loud.new(3), Loud.new(1), Loud.new(2)
p [a, b, c].max, [a, b, c].min, [1, 2, a].sum, [a, b].inject(:+), [1.5, a].sum
p [1, a, 3].index(3), [a, 3].include?(3), [b, 1, c].count(1), [1, c, 2].delete(2), [5, 3].index(a), [5, 3].include?(a)

# A String's subclass has its own order and equality.
class Upside < String
  def <=>(other) = -super
  def ==(other) = other.to_s.size == size
end
p [Upside.new("a"), Upside.new("b")].max, ["a", Upside.new("b")].max, [Upside.new("b"), "a"].max, ["ab"].index(Upside.new("xy")), [Upside.new("xy")].index("ab")

# Elements that go while the walk runs.
gone = [Loud.new(1), 2, 3]
def (gone[0]).==(other) = (@list.clear; false)
gone[0].instance_variable_set(:@list, gone)
p gone.index(3), gone

# Then the operators of Integer, Float and String are the program's.
class Integer
  alias old_cmp <=>
  def <=>(other) = -old_cmp(other)
end
p [1, 3, 2].max, [1, 3, 2].min, [1, 2.0].max, [big, 1].max, [1.5, 2.5].max
class Integer
  alias <=> old_cmp
  alias old_plus +
  def +(other) = old_plus(other).old_plus(1)
end
p [1, 2, 3].sum, [1, 2, 3].inject(:+), [1, 2, 3].sum(0.0), [1.5, 2].inject(:+)
class Integer
  alias + old_plus
  alias old_eq ==
  def ==(other) = other.is_a?(Integer) && old_eq(other)
end
p [1, 1.0].count(1), [1.0].index(1), [1].index(1.0)
class Integer
  alias == old_eq
end
class String
  alias old_cmp <=>
  def <=>(other) = size.old_cmp(other.size)
end
p %w[ccc a bb].max, %w[ccc a bb].min
