# The writes of an `initialize`, one after the other: each name once or
# more, some in a branch, on a new object, an old one, one that already has
# some of the names, and one that is frozen.
class Point
  attr_reader :x, :y, :list, :table

  def initialize(x, y = x)
    @x = x
    @y = y
    @list = []
    @table = {}
    @name = "p#{x}"
    @self = self
    @x = y if y == 0
    if x == 1
      @one = [x, y]
      @two = {x => 1, a: [@x, y]}
    else
      @other = nil
      @one = :none
    end
    @x = @x
  end

  def again(...) = initialize(...)

  def state = instance_variables.map { |n| n == :@self ? equal?(@self) : [n, instance_variable_get(n)] }
end

a = Point.new(1, 2)
b = Point.new(3)
c = Point.new(4, 0)
[a, b, c].each { |o| p o.state }
p a.list.equal?(b.list), a.table.equal?(c.table)
a.list << 1
p Point.new(1, 2).list

a.again(7, 8)
p a.state
b.again(1, 1)
p b.state

# On an object that already has a name of the middle, from allocate.
d = Point.allocate
d.instance_variable_set(:@list, :early)
d.again(5, 6)
p d.state

class Point3 < Point
  attr_reader :z

  def initialize(x, y, z)
    @z = z
    super(x, y)
    @w = z
  end
end

p Point3.new(1, 2, 3).state
p Point3.new(3, 2, 1).state

class Twice
  def initialize(v)
    @a = v
    @b = v + 1
    @a = v + 2
    @c = @a
    @b = [@b, v]
    @a, @d = @d, @a
  end
end

p Twice.new(1).then { |t| t.instance_variables.map { |n| [n, t.instance_variable_get(n)] } }
p Twice.new(5).then { |t| t.instance_variables.map { |n| [n, t.instance_variable_get(n)] } }

# The first value runs any code. The names that it writes come first.
class Nested
  def initialize
    @first = fill
    @second = 2
    @third = 3
  end

  def fill
    @third = :early
    @fourth = 4
    :filled
  end
end

n = Nested.new
p n.instance_variables.map { |v| [v, n.instance_variable_get(v)] }

class Frozen
  def initialize(v)
    @a = v
    @b = 1
  end
end

f = Frozen.allocate.freeze
begin
  f.send(:initialize, 1)
rescue FrozenError => e
  puts e.message.sub(/0x\h+/, "0x")
  p e.receiver.equal?(f), e.backtrace_locations.first.lineno
end
p f.instance_variables

# An Array and a module.
class List < Array
  def initialize(v)
    @a = v
    @b = [v]
    super()
    push(v)
  end
  attr_reader :a, :b
end
2.times { |i| p List.new(i).then { |l| [l, l.a, l.b, l.instance_variables] } }

class Kit < Module
  def initialize(v)
    @a = v
    @b = [v]
    super() { define_method(:kit) { v } }
  end
  attr_reader :a, :b
end
2.times { |i| p Kit.new(i).then { |k| [k.a, k.b, k.instance_variables, Object.new.extend(k).kit] } }

# Enough objects that some get old between two writes.
class Tree
  attr_reader :left, :right, :depth

  def initialize(depth)
    @depth = depth
    @left = depth > 0 ? Tree.new(depth - 1) : nil
    @right = depth > 0 ? Tree.new(depth - 1) : nil
    @tag = [depth]
  end

  def total = @tag[0] + (@left ? @left.total + @right.total : 0)
end
p Tree.new(14).total
