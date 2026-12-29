# callcc returns the continuation, and a call goes back through it: from
# later in the same frame, after the method that captured it returned,
# and in the middle of a block. The warning callcc gives names the
# extension's own file, so stderr goes nowhere.
$stderr.reopen(IO::NULL)
require "continuation"
p defined?(callcc), Continuation
x = 0
c = callcc { |k| k }
x += 1
p [x, c.class]
c.call(:done) if c.is_a?(Continuation)
p c
def gen
  r = callcc { |k| return [k, 1] }
  [nil, r]
end
k, v = gen
p v
k.call(5) if k
arr = []
cont = nil
[1, 2, 3].each do |i|
  callcc { |cc| cont = cc } if i == 2
  arr << i
end
cont.call if arr.size < 5
p arr
p callcc { |cc| cc.call(1, 2) }
# A method's locals keep their newest values, whether or not the method
# has a block.
def mark = callcc { |back| $back = back }
def count(left)
  mark
  left -= 1
  $back.call if left > 0
  left
end
p count(3)
# A call also goes back into a core method that ended. The method finds
# what it had then: its text, its arguments, its catch, and the objects
# that it is in.
class Item
  def hash = (mark; 1)
  def eql?(other) = (mark; true)
  def ==(other) = (mark; true)
  def <=>(other) = (mark; 0)
  def inspect = (mark; "item")
  def to_s = inspect
  def method_missing(name, *args) = (mark; [name, args.size])
  def respond_to_missing?(*) = false
end
Pair = Struct.new(:left, :right)
Spot = Data.define(:x, :y)
def twice
  passes = 0
  result = yield
  passes += 1
  GC.start
  Array.new(50) { "other bytes" * 50 }
  $back.call if passes < 2
  [passes, result]
rescue RuntimeError, TypeError => e
  [passes, e.message]
end
one = Item.new
two = Item.new
long = "text" * 100
p twice { [long, one, two].inspect.class }
p twice { [Pair.new(one, two), Spot.new(x: one, y: two)].inspect.class }
p twice { [[one], [two]].join(long).class }
p twice { format("%s and %p", one, two).class }
p twice { [[one, two]].hash == [[two, one]].hash }
p twice { one.missing(1, 2, 3) }
p twice { [].push(long.size, *[mark && 1, long.size]) }
p twice { catch(:out) { mark; [1].each { throw :out, :thrown } } }
p twice { { 1 => 2 }.each { mark } }
# ruby refuses to go on with these.
p twice { [[one]] == [[two]] }.size
p twice { [[one]].eql?([[two]]) }.size
p twice { [[one]] <=> [[two]] }.size
p Kernel.callcc { |back| back.call(3) }
p((callcc rescue $!))
p((Continuation.allocate rescue $!))
