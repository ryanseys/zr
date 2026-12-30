# Every operation of a Set with every kind of Set and of operand, what a block
# may do to the Set that it walks, and which members' own methods are called.
def try(label)
  puts "#{label}: #{yield.inspect}"
rescue => e
  puts "#{label}: #{e.class}: #{e.message} (#{e.message.encoding})"
end

class Key
  attr_reader :n

  def initialize(n, log = nil) = (@n = n; @log = log)
  def hash = (@log << [:hash, @n] if @log; @n.hash)
  def eql?(other) = (@log << [:eql, @n, other.is_a?(Key) ? other.n : other] if @log; other.is_a?(Key) && @n == other.n)
  def inspect = "K#{@n}"
end

class NoHash
  def hash = raise("no hash")
  def inspect = "NoHash"
end

class Sub < Set; end
class CoreSub < Set::CoreSet; end

SETS = {
  small: Set[1, 2, 3], big: Set.new(1..50), empty: Set[], strings: Set["a", "b"], identity: Set[1, "x"].compare_by_identity,
  subclass: Sub[1, 2], core: CoreSub[1, 2, 3], frozen: Set[1, 2, 3].freeze
}
OPERANDS = {
  small: Set[2, 3, 4], array: [3, 9], range: 2..4, hash: { 1 => 2 }, empty: Set[], big: Set.new(10..70),
  identity: Set[2, 3].compare_by_identity
}
SETS.each do |n, s|
  OPERANDS.each do |m, o|
    %i[& | - ^].each { |op| try("#{n} #{op} #{m}") { r = s.__send__(op, o); [r, r.class, r.compare_by_identity?] } }
    try("#{n} by name #{m}") { %i[intersection union + difference].map { |op| s.__send__(op, o).size } }
    %i[subset? superset? proper_subset? proper_superset? disjoint? intersect?].each { |op| try("#{n} #{op} #{m}") { s.__send__(op, o) } }
    try("#{n} compared #{m}") { [s <=> o, s == o, s === o, s.eql?(o)] }
    %i[merge subtract replace].each { |op| try("#{n} #{op} #{m}") { t = s.dup; r = t.__send__(op, o); [r.equal?(t), t, t.compare_by_identity?] } }
  end
  drops = ->(x) { x.to_s > "1" }
  try("#{n} add") { t = s.dup; [t.add(9).equal?(t), t.add?(9), t.add?(10).equal?(t), t.size, t << 11 << "q", t.include?("q")] }
  try("#{n} add a String") { t = s.dup; k = +"new"; [t.add?(k).equal?(t), t.include?(k), t.dup.merge(t, [k]).size, t.dup.include?(k), (t | Set["z"]).include?(k), t.delete?(k).equal?(t), t] }
  try("#{n} delete") { t = s.dup; [t.delete(1).equal?(t), t.delete?(1), t.delete?(2).equal?(t), t] }
  try("#{n} each") { r = []; [s.each { |x| r << x }.equal?(s), r.size, r.first(3), s.each.size] }
  try("#{n} select") { [s.select(&drops), s.reject(&drops), s.filter { false }.class] }
  try("#{n} select!") { t = s.dup; [t.select! { true }, t.select!(&drops).equal?(t), t] }
  try("#{n} reject!") { t = s.dup; [t.reject! { false }, t.reject!(&drops).equal?(t), t] }
  try("#{n} keep_if") { t = s.dup; [t.keep_if { |x| x == 1 }.equal?(t), t] }
  try("#{n} delete_if") { t = s.dup; [t.delete_if { |x| x == 1 }.equal?(t), t] }
  try("#{n} map!") { t = s.dup; [t.map!(&:to_s).equal?(t), t] }
  try("#{n} groups") { [s.partition { |x| x == 1 }, s.group_by(&:class), s.classify(&:class), s.divide { |x| x.to_s.size }] }
  try("#{n} to_a") { [s.to_a, s.to_set.equal?(s), s.to_set.class, s.first, s.min_by(&:to_s), s.join("-"), s.sum { 1 }, s.count] }
  try("#{n} hash") { [s.hash == s.dup.hash, s.eql?(s.dup), s == s.dup, s.dup.frozen?, s.clone.frozen?, { s => 1 }[s.dup]] }
  try("#{n} clear") { t = s.dup; [t.clear.equal?(t), t, t.empty?, t.size] }
  try("#{n} frozen add") { s.dup.freeze.add(1) }
  try("#{n} walk adds") { t = s.dup; t.each { t.add(:new) } }
  try("#{n} walk adds what is there") { t = s.dup; t.each { |x| t.add(x) }; t.size }
  try("#{n} walk add?") { t = s.dup; t.each { |x| t.add?(x) }; t.each { t.add?(:new) } }
  try("#{n} walk deletes") { t = s.dup; t.each { |x| t.delete(x) }; t }
  try("#{n} walk merges") { t = s.dup; t.each { t.merge([1]) } }
  try("#{n} walk resets") { t = s.dup; t.each { t.reset } }
  try("#{n} walk compares by identity") { t = s.dup; t.each { t.compare_by_identity } }
  try("#{n} walk clears") { t = s.dup; r = []; t.each { |x| r << x; t.clear }; [r, t] }
  try("#{n} walk replaces") { t = s.dup; t.each { t.replace(Set[1]) } }
  try("#{n} walk breaks") { t = s.dup; r = t.each { |x| break x }; t.add(:new); [r, t.size] }
  try("#{n} walk raises") { t = s.dup; (t.each { raise "x" }) rescue nil; t.add(:new); t.size }
  try("#{n} walk copies") { t = s.dup; t.each { t.dup.add(:new) }; t.size }
  try("#{n} delete_if breaks") { t = s.dup; r = t.delete_if { |x| break x if x == 2; true }; t.add(:new); [r, t] }
  try("#{n} delete_if freezes") { t = s.dup; t.delete_if { t.freeze; true } }
  try("#{n} keep_if freezes") { t = s.dup; t.keep_if { t.freeze; false } }
  try("#{n} with itself") { t = s.dup; t.merge(t); u = s.dup; u.subtract(u); [t.size, u] }
end

try("a String member") { k = +"abc"; s = Set[k]; [s.first.equal?(k), s.first.frozen?, k.frozen?] }
try("new from an Array that grows") { a = []; o = Object.new; o.define_singleton_method(:hash) { a << 5 if a.size < 3; 1 }; a << o; Set.new(a).size }
try("new with a block") { [Set.new([1, 2]) { |x| x * 2 }, Set.new(1..3) { |x| x % 2 }, Set.new([1, 2]) { break 7 }, Set.new(nil), Set.new({ a: 1 })] }
try("new with a block that clears") { a = [1, 2]; Set.new(a) { |x| a.clear; x } }
try("new from a number") { Set.new(5) }
try("initialize again") { s = Set[1]; s.send(:initialize, [2]) }
try("allocate") { s = Set.allocate; [s.size, s.empty?, s.include?(1), s.to_a, s.add(1), s.each { nil }, s == Set[1]] }
try("allocate, each and dup") { r = []; Set.allocate.each { |x| r << x }; [r, Set.allocate.dup] }
try("add without a hash") { Set[1].add(NoHash.new) }
try("include? without a hash") { Set[1].include?(NoHash.new) }
try("new without a hash") { Set.new([1, NoHash.new]) }
try("& without a hash") { Set[1] & [NoHash.new] }
{ and: :&, minus: :-, or: :|, xor: :^, subset: :subset?, equal: :==, merge: :merge, subtract: :subtract }.each do |n, op|
  try("calls of #{n}") do
    log = []
    a = Set[Key.new(1, log), Key.new(2, log)]
    b = Set[Key.new(2, log), Key.new(3, log)]
    log.clear
    [a.__send__(op, b), log]
  end
end
try("flatten") { [Set[1, Set[2, Set[3]]].flatten, Set[1].flatten!, Set[1, Set[2]].flatten!, Set[Set[1], Set[1]].size] }
try("in itself") { s = Set[1]; s << s; [s.inspect, s.hash == s.hash, s.size] }
try("flatten in itself") { s = Set[1]; s << s; s.flatten }
try("order") { [Set[3, 1, 2].sort, Set[3, 1, 2].max, Set[3, 1, 2].minmax, Set[3, 1].include?(3.0), Set[1] <= Set[1.0], Set[1] == Set[1.0]] }
try("merge keywords") { Set[1].merge(a: 1) }
try("merge many") { Set[1].merge([2], Set[3], 4..5, { a: 1 }) }
try("merge a number") { Set[1].merge(5) }
try("merge frozen") { Set[1].freeze.merge([2]) }
try("merge frozen with nothing") { Set[1].freeze.merge }
try("intersect? a number") { Set[1].intersect?(5) }
try("enumerators") do
  [Set[1, 2].each.with_index.to_a, Set[1, 2].map.with_index { |x, i| x * i }, Set[1, 2].select.size, Set[1, 2].delete_if.size,
   Set[1, 2].collect!.size, Set[1, 2].classify.size, Set[1, 2].divide.size, Set[1, 2, 3].each_slice(2).to_a]
end
try("Arrays as members") { r = []; Set[[1, 2]].each(&->(a) { r << a }); Set[[1, 2]].each { |a, b| r << [a, b] }; r }
try("an Array for a lambda of two") { Set[[1, 2]].each(&->(a, b) { [a, b] }) }
try("divide by two") { Set[1, 2, 4, 6, 7].divide { |a, b| (a - b).abs == 1 } }
try("marshal") { s = Marshal.load(Marshal.dump(Set[1, "a", [2]])); [s, s.class, Marshal.load(Marshal.dump(Sub[1])).class] }
try("dup and change") { a = Set[1, 2]; b = a.dup; b << 3; a.delete(1); [a, b] }
try("case") { [3, 4].map { |x| Set[1, 2, 3] === x } }
try("a member that changes") { a = [1]; s = Set[a]; a << 2; [s.include?(a), s.delete(a).size, s.reset.include?(a), s.delete_if { true }.size] }

class OwnAdd < Set::CoreSet
  def add(x) = super(x.to_s)
end

class OwnEach < Set::CoreSet
  def each = yield(:mine)
end
try("own add") { [OwnAdd[1, 2], OwnAdd.new([1]), OwnAdd.new([1]).add(3), OwnAdd.new([1]).merge([4]), OwnAdd.new([1]).map! { |x| x }] }
try("own each") { s = OwnEach[1, 2]; [s.to_a, s.map { |x| x }, s.size, s | [3], s.first] }

class OwnCopy < Set
  def initialize_copy(_) = (puts "copy of #{size}, frozen #{frozen?}"; super)
end
try("own initialize_copy") { a = OwnCopy[1, 2]; b = a.clone; b << 3; [a, b] }

# A copy starts empty, and is not yet initialized.
class NoCopy < Set
  def initialize_copy(_) = nil
end
try("no initialize_copy") { a = NoCopy[1, 2]; b = a.dup; c = a.clone; b << 3; [a, b, c, c.size, b.include?(1), c.frozen?] }
try("initialize a copy") { s = Set.new([1]).dup; s.send(:initialize, [2]); [s, (s.send(:initialize, [3]) rescue $!)] }
try("initialize again") { Set.new([1]).send(:initialize, [2]) }
try("initialize_copy") { [Set[1, 2].send(:initialize_copy, Set[5]), (Set[1, 2].send(:initialize_copy, [1]) rescue $!)] }
try("initialize_copy frozen") { Set[1, 2].freeze.send(:initialize_copy, Set[5]) }
try("replace frozen") { Set[1, 2].freeze.replace([5]) }

# Each operation asks a member for its hash as often as ruby does, also when
# one side is empty.
class Asked
  LOG = []
  attr_reader :n

  def initialize(n) = @n = n
  def hash = (LOG << @n; @n.hash)
  def eql?(other) = (LOG << [@n, other.n]; @n == other.n)
  def inspect = "A#{@n}"
end
ASKING = {
  include?: ->(s) { s.include?(Asked.new(2)) }, add?: ->(s) { s.add?(Asked.new(2)) }, add: ->(s) { s.add(Asked.new(2)) },
  delete: ->(s) { s.delete(Asked.new(2)) }, delete?: ->(s) { s.delete?(Asked.new(2)) }, subtract: ->(s) { s.subtract([Asked.new(2)]) },
  subtract_set: ->(s) { s.subtract(Set[Asked.new(2)]) }, minus: ->(s) { s - [Asked.new(2)] }, and: ->(s) { s & [Asked.new(2)] },
  and_set: ->(s) { s & Set[Asked.new(2)] }, or: ->(s) { s | [Asked.new(2)] }, xor: ->(s) { s ^ [Asked.new(2), Asked.new(3)] },
  xor_set: ->(s) { s ^ Set[Asked.new(2), Asked.new(3)] }, intersect?: ->(s) { s.intersect?(Set[Asked.new(2)]) },
  disjoint?: ->(s) { s.disjoint?([Asked.new(2)]) }, subset?: ->(s) { s <= Set[Asked.new(2)] }, superset?: ->(s) { s >= Set[Asked.new(2)] },
  equal: ->(s) { s == Set[Asked.new(2)] }, keep_if: ->(s) { s.keep_if { false } }, delete_if: ->(s) { s.delete_if { true } }
}
[[], [1], [2], [1, 2, 3]].each do |members|
  ASKING.each do |name, work|
    set = Set.new(members.map { |n| Asked.new(n) })
    Asked::LOG.clear
    answer = work.call(set)
    puts "#{members} #{name}: #{answer.inspect} #{set.inspect} #{Asked::LOG.inspect}"
  end
end
