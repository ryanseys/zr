# A call site keeps the method of the last classes that it saw. Each site
# here meets methods of every kind in turn: a def, a reader, a writer, a
# struct's member, a method of the core, one from define_method, an alias,
# method_missing. It also meets wrong counts of arguments, and methods that
# change while the site runs.

class Reads
  attr_reader :v
  attr_accessor :w

  def initialize(v) = @v = v
end

class Defines
  def v = :def
  def w = :def_w
  def w=(x)
    @got = [:def_w=, x]
  end
  attr_reader :got
end

Pair = Struct.new(:v, :w)
Point = Data.define(:v)

class Dynamic
  define_method(:v) { :define_method }
  define_method(:w=) { |x| @seen = [:block, x] }
end

class Missing
  def method_missing(name, *args) = [name, args]
  def respond_to_missing?(*) = true
end

class Aliased
  attr_writer :raw
  alias v frozen?
  alias w= raw=
  alias w object_id
end

class Rest
  def v(*args, k: 1, &blk) = [args, k, blk]
end

class Optional
  def v(a = 5, b = a + 1) = [a, b]
end

def read(o) = o.v
def write(o, x) = (o.w = x)

things = [Reads.new(1), Defines.new, Pair.new(2, 3), Point.new(4), Dynamic.new, Missing.new, Aliased.new, Rest.new, Optional.new, Reads.new(nil)]
3.times { things.each { |o| p read(o) } }
writers = [Reads.new(1), Defines.new, Pair.new(2, 3), Dynamic.new, Missing.new, Aliased.new]
2.times { writers.each { |o| p write(o, [o.class]) } }
p writers[0].w, writers[1].got, writers[2].w

# An instance variable that nothing set, one that is set later, and objects
# of one class with their variables in another order.
class Order
  attr_reader :a, :b, :c

  def initialize(first)
    if first
      @a = 1
      @b = 2
    else
      @b = 3
      @a = 4
    end
  end

  def set(c) = @c = c
end

def abc(o) = [o.a, o.b, o.c]
orders = [Order.new(true), Order.new(false)]
2.times { orders.each { |o| p abc(o) } }
orders[1].set(9)
2.times { orders.each { |o| p abc(o) } }

# Structs with more members than a cell holds, with instance variables of
# their own, frozen ones, and a subclass with a method of a member's name.
Wide = Struct.new(*(1..40).map { |i| :"m#{i}" })
def ends(s) = [s.m1, s.m40]
wide = Wide.new(*1..40)
2.times { p ends(wide) }
class Pair
  def note(x) = @note = x
end
def v_w(s) = [s.v, s.w]
noted = Pair.new(5, 6)
2.times { p v_w(noted) }
noted.note(:x)
2.times { p v_w(noted) }
class Loud < Pair
  def v = "loud #{super}"
end
[noted, Loud.new(7, 8), noted].each { |s| p v_w(s) }
cold = Pair.new(1, 2).freeze
[Pair.new(3, 4), cold, Reads.new(1).freeze].each do |o|
  p write(o, :new)
rescue FrozenError => e
  puts e.message.sub(/0x\h+/, "0x")
end

# A wrong count of arguments, for each kind.
def none(o) = o.v
def one(o) = o.v(1)
def four(o) = o.v(1, 2, 3, 4)
kinds = [Reads.new(1), Defines.new, Pair.new(2, 3), Dynamic.new, Missing.new, Aliased.new, Rest.new, Optional.new]
2.times do
  kinds.each do |o|
    p one(o)
  rescue ArgumentError => e
    puts "#{o.class}: #{e.message} at #{e.backtrace.first[/:(\d+):in (.*)/]}"
  end
  kinds.each do |o|
    p four(o)
  rescue ArgumentError => e
    puts "#{o.class}: #{e.message}"
  end
end

# Aliases that give a writer the name of a reader, and a reader the name of
# a writer.
class Crossed
  attr_accessor :z
  alias read z=
  alias put= z
end
def crossed_read(o) = o.read
def crossed_put(o) = (o.put = 5)
2.times do
  p crossed_read(Crossed.new)
rescue ArgumentError => e
  puts e.message
end
2.times do
  p crossed_put(Crossed.new)
rescue ArgumentError => e
  puts e.message
end

# Methods that change between two calls of one site, and in the call.
def speak(o) = o.speak(1)
class Speaker
  def speak(x) = [:first, x]
end
speaker = Speaker.new
2.times { p speak(speaker) }
class Speaker
  def speak(x)
    Speaker.class_eval { def speak(x) = [:third, x] }
    [:second, x, __method__]
  end
end
3.times { p speak(speaker) }
class Speaker
  attr_accessor :speak
end
begin
  speak(speaker)
rescue ArgumentError => e
  puts e.message
end
class Speaker
  remove_method :speak
end
begin
  speak(speaker)
rescue NoMethodError => e
  puts e.message.sub(/0x\h+/, "0x")
end
def speaker.speak(x) = [:own, x]
2.times { p speak(speaker) }
p((speak(Speaker.new) rescue $!.class))

# Methods of the core at one site, with none to four arguments and a block.
def size_of(x) = x.size
[[1, 2], "abc", { a: 1 }, 1..4, 7, Struct.new(:size).new(:member)].each { |x| p size_of(x) }
def centered(s, n, pad) = s.center(n, pad)
p centered("a" + "b", 9, "x" + "y"), centered("abc", 4, "-")
def cut(x, a, b) = x.slice(a, b)
p cut("hello", 1, 3), cut([1, 2, 3, 4], 1, 2)
begin
  cut({ a: 1 }, :a, :b).then { |h| p h }
  cut(5, 1, 2).then { |n| p n }
rescue NoMethodError => e
  puts e.message
end
def tr(s, a, b) = s.tr(a, b)
p tr("hello", "el", "ip")
def mapped(x) = x.map { |y| y * 2 }
p mapped([1, 2]), mapped(1..3)
def wrong(s) = s.center
begin
  wrong("a")
rescue ArgumentError => e
  puts e.message, e.backtrace.map { |l| l[/in (.*)/, 1] }
end
