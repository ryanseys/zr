# Array#uniq, uniq!, |, &, -, union, difference and intersect? hash an
# element once each time ruby's hidden Set adds, finds or deletes it, and
# not at all where both arrays are short (16 or fewer) and compare by
# eql?. uniq of one element is a copy, with no call of the block.
$hashes = 0

class K
  attr_reader :v

  def initialize(v) = @v = v

  def hash
    $hashes += 1
    @v.hash
  end

  def eql?(other) = other.is_a?(K) && @v.eql?(other.v)
  def inspect = "K(#{@v.inspect})"
end

def ks(n, mod = n) = (0...n).map { |i| K.new(i % mod) }

def calls
  $hashes = 0
  result = yield
  [result.is_a?(Array) ? result.size : result, $hashes]
end

p calls { [K.new(1), K.new(2), K.new(1), K.new(1.0), K.new(2), 3].uniq }
p calls { ks(1).uniq }, calls { ks(2).uniq }, calls { ks(40, 7).uniq }
p calls { ks(40, 7).uniq! }, calls { ks(7).uniq! }, calls { ks(1).uniq! }
p calls { ks(8) | ks(8) }, calls { ks(9) | ks(8) }, calls { ks(40, 7) | ks(30, 5) }
p calls { ks(16) & ks(16) }, calls { ks(17) & ks(3) }, calls { ks(40, 7) & ks(30, 5) }
p calls { ks(100) - ks(16) }, calls { ks(100) - ks(17) }, calls { ks(16) - ks(100) }
p calls { ks(10).union(ks(3), ks(3)) }, calls { ks(10).union(ks(7)) }
p calls { ks(20).difference(ks(17), ks(3)) }, calls { ks(16).difference(ks(17)) }
p calls { ks(16).intersect?(ks(16)) }, calls { ks(17).intersect?(ks(3)) }, calls { ks(3).intersect?(ks(17)) }
p calls { ks(20).intersection(ks(20), ks(2)) }

yielded = []
p [K.new(1)].uniq { |x| yielded << x }, yielded
p [1, 2, 3, 4].uniq(&:odd?), [1, 1].uniq!, [1, 2].uniq!
words = %w[b a b c a]
p words.uniq, words.uniq.map(&:frozen?), (words | %w[d]).last.frozen?
big = (1..20).map(&:to_s)
p (big | big).size, (big & big.reverse).first(3), (big - big.first(18)), big.intersect?(%w[20 x])
p [1, 1.0, 1r] | [1.0], [1, 1.0] & [1.0, 1], [0.0, -0.0].uniq, [Float::NAN, Float::NAN].uniq.size

# In which order the elements are asked, `==` or `eql?` aside.
class Ask
  LOG = []
  attr_reader :n

  def initialize(n) = @n = n
  def hash = (LOG << "h#{@n}"; @n % 3)
  def eql?(other) = (LOG << "#{@n}=#{other.is_a?(Ask) ? other.n : other.inspect}"; other.is_a?(Ask) && @n == other.n)
  def inspect = "A#{@n}"
end

def asks(count, from) = (0...count).map { |i| Ask.new(from + (i % 5)) }

[3, 20].product([3, 20]) do |size, other|
  %i[| & - intersect? union difference intersection].each do |name|
    Ask::LOG.clear
    result = asks(size, 0).public_send(name, asks(other, 2))
    puts "#{name} #{size} #{other} #{result.inspect} #{Ask::LOG.size}: #{Ask::LOG.first(40).join(" ")}"
  end
end
%i[uniq uniq!].each do |name|
  Ask::LOG.clear
  puts "#{name} #{asks(20, 0).public_send(name).inspect} #{Ask::LOG.join(" ")}"
end

# What an element or an operand raises, and Arrays that change on the way.
class Bad
  def hash = raise("no hash")
  def eql?(_) = raise("no eql")
  def inspect = "Bad"
end

class Gives
  def to_ary = 5
end

def try
  p yield
rescue StandardError => e
  puts "#{e.class}: #{e.message}"
end

try { [Bad.new, 1] | [2] }
try { [1, 2] | [Bad.new] }
try { [1, 2, Bad.new] & [1, 2, 3] }
try { [Bad.new] - [1] }
try { [Bad.new] - [] }
try { [Bad.new].uniq }
try { [Bad.new, 1].uniq }
try { [1, 2].uniq { raise "in the block" } }
try { [1, 2, 3].uniq { break :out } }
try { [1] | 5 }
try { [1] & nil }
try { [1] - "x" }
try { [1] | Gives.new }
try { [1].union([2], 3) }
try { [1].difference([2], :x) }
try { [1].intersect?(2..3) }
try { [1].intersection([1], 2) }

class Changes
  def initialize(array, how) = (@array = array; @how = how)
  def hash = (@how.call(@array); 1)
  def eql?(_) = (@how.call(@array); false)
  def inspect = "C"
end

grow = ->(array) { array << 99 if array.size < 40 }
[grow, :clear.to_proc, :pop.to_proc].each do |how|
  make = -> { [1, 2, 3].tap { |array| array.insert(1, Changes.new(array, how), Changes.new(array, how)) } }
  try { make.call | [3] }
  try { [3] | make.call }
  try { make.call & [7, 1, 2, 3] }
  try { [7, 1, 2, 3] & make.call }
  try { make.call - [7, 1, 2, 3] }
  try { make.call.uniq }
  try { make.call.uniq! }
  try { make.call.uniq { |x| how.call([1]); x } }
end

class Integer
  def eql?(other) = (puts "eql #{self} #{other}"; super)
end

try { [1, 2] | [2, 3] }
try { [1, 2] & [2, 3] }
try { [1, 2] - [2, 3] }
try { [1, 2, 1].uniq }
