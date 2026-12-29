# One `new` site takes classes whose instances the runtime makes with one
# call, and classes and calls that it does not.
Point = Struct.new(:x, :y)
Named = Struct.new(:x, :y, keyword_init: true)
Placed = Struct.new(:x, :y, keyword_init: false)
Coord = Data.define(:x, :y)
Bare = Class.new
None = Data.define

def try
  p yield
rescue ArgumentError, NoMethodError, TypeError, FrozenError => e
  puts "#{e.class}: #{e.message}"
end

def none(klass) = klass.new
def one(klass, a) = klass.new(a)
def two(klass, a, b) = klass.new(a, b)
def three(klass, a, b, c) = klass.new(a, b, c)
def by_name(klass, a, b) = klass.new(x: a, y: b)
def by_name_turned(klass, a, b) = klass.new(y: b, x: a)
def one_name(klass, a) = klass.new(y: a)
def wrong_name(klass, a) = klass.new(x: a, z: a)
def extra_name(klass, a) = klass.new(x: a, y: a, z: a)
def mixed(klass, a) = klass.new(a, y: a)
def splat(klass, args, names) = klass.new(*args, **names)

classes = [Point, Named, Placed, Coord, None]
2.times do
  classes.each do |c|
    try { none(c) }
    try { one(c, 1) }
    try { two(c, 1, [2]) }
    try { three(c, 1, 2, 3) }
    try { by_name(c, "a", :b) }
    try { by_name_turned(c, "a", :b) }
    try { one_name(c, 1.5) }
    try { wrong_name(c, 1) }
    try { extra_name(c, 1) }
    try { mixed(c, 1) }
    try { splat(c, [], {}) }
    try { splat(c, [1, 2], {}) }
    try { splat(c, [], { x: 1, y: 2 }) }
    try { splat(c, [], { "x" => 1, "y" => 2 }) }
  end
end
2.times do
  p none(Bare).class
  try { one(Bare, 1) }
  try { by_name(Bare, 1, 2) }
end

# What the object is.
c = two(Coord, 1, 2)
p c.frozen?, two(Point, 1, 2).frozen?
try { c.instance_variable_set(:@a, 1) }
p by_name_turned(Coord, 1, 2).to_h, by_name_turned(Point, 1, 2).to_a

# A class gets an `initialize` or a `new` of its own later, and the site
# sees each change.
class Late < Struct.new(:x, :y); end
class LateData < Coord; end
class LateBare; end
def both = [two(Late, 1, 2), two(LateData, 1, 2)]
p both
class Late
  def initialize(x, y) = super(y, x)
end
class LateData
  def initialize(x:, y:) = super(x: x.to_s, y: y.to_s)
end
p both
class << Late
  def new(...) = [:late, super]
end
class << LateData
  def new(*a) = [:data, a.size]
end
p both
p none(LateBare).class
class BasicObject
  private def initialize = $made = true
end
none(LateBare)
p $made
module Seen
  def initialize(*) = (super; $seen = self.class)
end
class Point
  prepend Seen
end
p two(Point, 3, 4), $seen
p Late.superclass.new(5, 6)

# A singleton class has no `new`, and an instance has the class that made
# it.
class Point
  class << self
    def of(x) = new(x, x)
  end
end
p Point.of(7)
sub = Class.new(Point) { def sum = x + y }
p two(sub, 1, 2).sum, two(sub, 1, 2).class.equal?(sub)
try { none(Point.singleton_class) }
try { none(Integer) }
$VERBOSE = nil
class NoInit
  undef_method :initialize
end
try { none(NoInit) }
