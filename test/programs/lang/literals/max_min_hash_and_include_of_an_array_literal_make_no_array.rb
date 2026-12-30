# `[a, b].max`, `.min`, `.hash` and `.include?(x)` on an Array literal are
# one instruction in ruby: no Array and no call of the method, until a
# program redefines one of the four. Each site here runs in a method, many
# times, with values of each kind.
class Ordered
  attr_reader :n
  def initialize(n) = @n = n
  def <=>(other)
    LOG << "#{n}<=>#{other.respond_to?(:n) ? other.n : other.inspect}"
    other.respond_to?(:n) ? n <=> other.n : nil
  end
  def ==(other)
    LOG << "#{n}==#{other.respond_to?(:n) ? other.n : other.inspect}"
    other.respond_to?(:n) && n == other.n
  end
  def inspect = "O#{n}"
end
LOG = []

module Sites
  module_function

  def max2(a, b) = [a, b].max
  def min2(a, b) = [a, b].min
  def max3(a, b, c) = [a, b, c].max
  def min4(a, b, c, d) = [a, b, c, d].min
  def max5(a, b, c, d, e) = [a, b, c, d, e].max
  def least(a) = [a, 5].min
  def most(a) = [0.5, a].max
  def one(a) = [a].max
  def same_hash?(a, b) = [a, b].hash == Array.new(1, a).push(b).hash
  def in_two?(a, b, x) = [a, b].include?(x)
  def in_symbols?(x) = %i[red green blue].include?(x)
  def in_numbers?(x) = [1, 2, 3].include?(x)
  def in_words?(x) = %w[get put post].include?(x)
  def in_mixed?(x) = [1, "two", :three, nil, 4.0].include?(x)
  def in_frozen?(x) = ["a".freeze, "b".freeze].include?(x)
  def in_many?(x) = %i[a b c d e f g h i j k l].include?(x)
  def in_none?(x) = [].include?(x)
  def branch(x) = %i[red green].include?(x) ? "yes" : "no"
end

def show(name, *args)
  LOG.clear
  answer = begin
    Sites.send(name, *args).inspect
  rescue => e
    "#{e.class}: #{e.message}"
  end
  puts "#{name}(#{args.map(&:inspect).join(", ")}) #{answer}#{" #{LOG.join(" ")}" unless LOG.empty?}"
end

big = 2**70
nan = Float::NAN
values = [1, 2, -7, big, -big, 1.5, -2.25, nan, 1e300, "b", "a", :s, nil, Ordered.new(1), Ordered.new(2)]
values.product(values) { |a, b| show(:max2, a, b); show(:min2, a, b) }
show(:max3, 3, 1, 2)
show(:max3, 1, 2, 3)
show(:max3, 1, 2.5, big)
show(:max3, "x", "z", "y")
show(:max3, 1, nil, 2)
show(:max3, Ordered.new(2), Ordered.new(3), Ordered.new(1))
show(:min4, 4, 3, 2, 1)
show(:min4, 1, 1.0, 1, 1.0)
show(:min4, 1.0, 1, 1.0, 1)
show(:min4, Ordered.new(1), Ordered.new(1), Ordered.new(0), Ordered.new(0))
show(:max5, 1, 5, 3, 4, 2)
show(:max5, 1.0, 5.0, 3.0, 4.0, 2.0)
show(:max5, 1, 5, 3, "4", 2)
[3, 5, 7, 5.0, 4.5, big, nil].each { |v| show(:least, v) }
[0, 0.5, 1, 0.25, nan, big].each { |v| show(:most, v) }
values.each { |v| show(:one, v) }

p(Sites.min2(-0.0, 0.0), Sites.max2(0.0, -0.0), Sites.min2(0.0, -0.0))
strings = %w[p q].map(&:dup)
p Sites.max2(*strings).equal?(strings[1])

keys = [1, big, 2.5, "text", :name, nil, true, [1, [2]], [1, 2], { a: 1 }, Object.new, String, 1..2, Struct.new(:a).new(1)]
p(keys.product(keys).all? { |a, b| Sites.same_hash?(a, b) })
p [1, 2].hash == [1.0, 2].hash, Sites.same_hash?(0.0, -0.0)

[1, 2, 2.0, big, nil, Ordered.new(1), "1", 1r].each { |x| show(:in_two?, 1, 2, x) }
show(:in_two?, nan, 1, nan)
show(:in_two?, nan, 1, 0.0 / 0.0)
show(:in_two?, "a", "b", "b")
show(:in_two?, Ordered.new(1), Ordered.new(2), Ordered.new(2))
show(:in_two?, Ordered.new(1), Ordered.new(2), 3)
show(:in_two?, 3, 4, Ordered.new(3))

given = [:red, :blue, :pink, "red", 1, 3, 4, 3.0, 1r, 2**64, nil, true, "get", "GET", "post", "two", :three, 4, 4.0, :a, :l, :m, "a", "b", Ordered.new(3)]
%i[in_symbols? in_numbers? in_words? in_mixed? in_frozen? in_many? in_none? branch].each do |name|
  given.each { |x| show(name, x) }
end

# An object with `to_str` can get the Strings of the literal, new ones each
# time.
class Texty
  def to_str = "put"
  def ==(other)
    (@seen ||= []) << other
    other << "!" unless other.frozen?
    false
  end
  def seen = @seen
end
t = Texty.new
3.times { Sites.in_words?(t) }
p t.seen, t.seen.map(&:frozen?), t.seen.map(&:object_id).uniq.size
class Sub < String; end
p Sites.in_words?(Sub.new("put")), Sites.in_words?("p\u00fct".encode("UTF-16LE"))

# Errors stand at the line of the literal, with no frame of the method.
def failing(a, b)
  [a,
   b].max
end
def lost(a) = [a, 1].include?(BasicObject.new)
begin
  failing(1, "x")
rescue ArgumentError => e
  puts e.message, e.backtrace.first(2)
end
class Raising
  def ==(o) = raise("no ==")
  def hash = raise("no hash")
  def <=>(o) = raise("no <=>")
end
[[:max2, 1], [:min2, 1], [:same_hash?, 1], [:in_two?, 1, 7]].each do |name, *rest|
  Sites.send(name, Raising.new, *rest)
rescue => e
  puts e.message, e.backtrace.first(2)
end
p lost(1)

# The value stays for the collector while Ruby code compares it.
class Heavy < Ordered
  def <=>(other)
    GC.start
    n <=> other.n
  end
  def hash = (GC.start; n.hash)
  def ==(other) = (GC.start; n == other.n)
end
p Sites.max3(Heavy.new(1), Heavy.new(3), Heavy.new(2)), Sites.in_two?(Heavy.new(1), Heavy.new(3), Heavy.new(3)), Sites.same_hash?(Heavy.new(1), "z")

# A TracePoint hears no call of the four, and hears those that they make.
heard = []
trace = TracePoint.new(:call, :c_call) { |tp| heard << [tp.event, tp.method_id] }
a, b = Ordered.new(1), Ordered.new(2)
trace.enable do
  Sites.max2(1, 2)
  Sites.max2(a, b)
  Sites.max2(1, 2.5)
  Sites.in_symbols?(:red)
  Sites.in_two?(1, 2, 3.5)
end
p heard

# Values of `[a, b].max` go on as Floats or Integers, and a loop keeps the
# best one.
def clamp(x) = [[x, 0.0].max, 1.0].min
def levenshtein(a, b)
  row = (0..b.size).to_a
  a.each_char.with_index(1) do |c, i|
    before, row[0] = row[0], i
    b.each_char.with_index(1) do |d, j|
      before, row[j] = row[j], [row[j] + 1, row[j - 1] + 1, before + (c == d ? 0 : 1)].min
    end
  end
  row.last
end
def best(values)
  most = values.first
  i = 0
  while i < values.size
    most = [most, values[i]].max
    i += 1
  end
  most
end
def total(n)
  sum = 0.0
  n.times { |i| sum += [i * 0.5, 3.0].min }
  sum
end
p [-1.0, 0.25, 2.5, 3, -2].map { |x| clamp(x) }
p levenshtein("kitten", "sitting"), levenshtein("", "abc"), levenshtein("saturday", "sunday")
p best([3, 9, 2]), best([1.5, 0.5, 2.5]), best([1, 2.5, 2**65]), best(%w[b c a])
p total(20)

# Redefined, each site sends.
class Array
  alias old_max max
  def max(*) = "my max of #{inspect}"
end
show(:max2, 1, 2)
show(:max3, 1, 2, 3)
show(:min2, 1, 2)
show(:in_numbers?, 2)
class Array
  alias max old_max
end
show(:max2, 1, 2)
module Mine
  def include?(x) = "my include? of #{x.inspect} in #{inspect}"
  def hash = 42
  private def min = 0
end
Array.prepend(Mine)
show(:in_numbers?, 2)
show(:in_symbols?, :red)
show(:in_words?, "put")
show(:in_two?, 1, 2, 3)
show(:same_hash?, 1, 2)
show(:min2, 1, 2)
show(:max2, 3, 4)
