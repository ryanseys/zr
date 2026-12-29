# Array#== and #eql? call an element's method only for a pair of different
# objects. An array that such a call makes longer or shorter is not equal.
class Loud
  attr_reader :log
  def initialize(name, log, answer = true, &act) = (@name, @log, @answer, @act = name, log, answer, act)
  def ==(other) = answer(:==, other)
  def eql?(other) = answer(:eql?, other)
  def answer(how, other)
    @log << [@name, how, other]
    @act&.call
    @answer
  end
end

log = []
a = [1, "s", Loud.new(:x, log), 2.0, Loud.new(:y, log)]
p a == [1, "s", 10, 2.0, 20], log
log.clear
p a.eql?([1, "s", 10, 2.0, 20]), log
log.clear
p a == a, a == a.dup, log
p a == [2, "s", 10, 2.0, 20], a == [1, "t", 10, 2.0, 20], log
p a == [1, "s", 10, 2, 20], log
log.clear
p a.eql?([1, "s", 10, 2, 20]), log
log.clear

one = [0]
short = [Loud.new(:x, log) { short.pop }, 5]
p short == [1, 5], short.size
long = [Loud.new(:x, log) { long << 6 }, 5]
p long == [1, 5], long.size
other = [1, 5]
p [Loud.new(:x, log) { other << 9 }, 5] == other, other
other = [1, 5]
p [Loud.new(:x, log) { other[1] = 7 }, 5] == other, other
same = [1, 5]
mine = [Loud.new(:x, log) { mine[1] = 5.0 }, 8]
p mine == same, mine.size

# An array in itself, and a comparison in a comparison.
r = [1]
r << r
s = [1]
s << s
begin
  p r == s
rescue SystemStackError
  puts "too deep"
end
p r == r, r == [1, r], [r] == [r]
nan = Float::NAN
p [nan] == [nan], [nan] == [0.0 / 0.0], [0.0] == [-0.0], [0.0].eql?([-0.0]), [1] == [1.0], [1].eql?([1.0])
p [2**70] == [2**70], [2**70].eql?([2**70]), [1r] == [1], [1i] == [1], [:a] == ["a"]
p ["a"] == ["a".encode("UTF-16LE")], ["a".b] == ["a"], ["é".b] == ["é"], ["é".b].eql?(["é"])
class Str < String
  def ==(other) = :yes
end
p [Str.new("q")] == ["r"], ["r"] == [Str.new("q")], [Str.new("q")].eql?(["q"])
to_ary = Object.new
def to_ary.to_ary = [1]
def to_ary.==(other) = [:asked, other]
p [1] == to_ary, [[1]] == [to_ary]
