# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a matrix product built from zip and sum with a block" do
  a = [[1, 2, 3], [4, 5, 6]]
  b = [[7, 8], [9, 10], [11, 12]]
  result = Array.new(a.size) { Array.new(b.first.size, 0) }
  a.each_with_index do |row, i|
    b.transpose.each_with_index do |col, j|
      result[i][j] = row.zip(col).sum { |x, y| x * y }
    end
  end
  p result
end

part "a method that writes through an array new block s array is" do
  def setit(arr, i)
    arr[i] = 99
  end
  a = Array.new(4) { |i| i }
  setit(a, 1)
  p a

  def bump(arr)
    arr.each_index { |k| arr[k] += 1 }
  end
  b = Array.new(3) { |i| i * 10 }
  bump(b)
  p b

  # a block that returns an empty Array literal
  def push_it(arr)
    arr << 5
  end
  c = Array.new(2) { [] }
  push_it(c)
  p c
end

part "an empty range sum with a block answers the block s zero" do
  # An empty `Range#sum { block }` whose block value is a product of Floats
  # read from nested Arrays. The sum uses the block, so it is the Integer 0,
  # and the division gives a Float.
  aug = [[2.0, 3.0, 0.0]]
  x = Array.new(1, 0.0)
  s = (1...1).sum { |j| aug[0][j] * x[j] }
  x[0] = (aug[0][1] - s) / aug[0][0]
  p x
  # non-empty range sum with a block
  t = (0...2).sum { |j| aug[0][j] * 2 }
  p t
end

part "array each with object" do
  # Array#each_with_object runs the block for each element, on a mixed
  # Array and on an Array of user objects.

  # mixed element classes
  n = 0
  [1, "x"].each_with_object("") {|_e, _a| n += 1 }
  puts n

  # user objects
  class T_array_each_with_object_Bar
    def initialize(x); @x = x; end
    attr_accessor :x
  end

  m = 0
  [T_array_each_with_object_Bar.new(1), T_array_each_with_object_Bar.new(2)].each_with_object("") {|_e, _a| m += 1 }
  puts m
end

part "enumerable" do
  class T_enumerable_NumberList
    include Enumerable
    def initialize
      @data = (1..5).to_a
    end
    def each
      @data.each do |x|
        yield x
      end
    end
  end

  list = T_enumerable_NumberList.new
  total = 0
  list.each do |x|
    total += x
  end
  puts total  # 15
  puts "done"
end

part "group by keys the groups by the block s value" do
  class Graph
    def key(x) = x % 3
    def buckets = (0...6).group_by { |x| key(x) }
  end
  p Graph.new.buckets
  p (0...6).group_by { |x| x % 3 }
  p %w[a bb ccc dd].group_by { |s| s.length }
end

part "hash each param narrow" do
  # A class method whose only use of its Hash param is `h.each |k, v|`.
  # The body joins `k` and `v` into a String with `+`, for a Hash with
  # String values and for a Hash with Integer values.

  class T_hash_each_param_narrow_Encoder
    def self.from_str_hash(h)
      out = "{"
      first = true
      h.each do |k, v|
        out += "," unless first
        first = false
        out += "\"" + k + "\":\"" + v + "\""
      end
      out + "}"
    end

    def self.from_int_hash(h)
      out = "{"
      first = true
      h.each do |k, v|
        out += "," unless first
        first = false
        out += "\"" + k + "\":" + v.to_s
      end
      out + "}"
    end
  end

  puts T_hash_each_param_narrow_Encoder.from_str_hash({"name" => "alice", "city" => "NYC"})
  puts T_hash_each_param_narrow_Encoder.from_int_hash({"a" => 1, "b" => 2, "c" => 3})
end

part "instance exec passes its arguments to a basicobject s" do
  class BO < BasicObject
    def initialize; @x = 0; end
  end
  b001 = BO.new; p(b001.instance_exec(1, 2, 3) { |*xs| xs })
  b002 = BO.new; p(b002.instance_exec(9) { |*xs| xs })
  b003 = BO.new; p(b003.instance_exec(2, 3) { |a, *rest| [a, rest] })
  b004 = BO.new; p(b004.instance_exec { |*xs| xs })
end

part "map block returns nested array" do
  # `Range#map` / `Array#map` whose block returns an array
  # (1D, 2D, 3D nested). `arr[i][j][k]...` reads the right value at
  # each depth. Optcarrot builds a table this way:
  # `TILE_LUT = [...].map { (0..7).map { (0...0x10000).map { ... }
  # }.transpose }`.

  # Range#map -> an Array of Integer Arrays (2D)
  class T_map_block_returns_nested_array_M2
    def initialize
      @t = (0..2).map { |i| (0..3).map { |j| i * 10 + j } }
    end
    def read(i, j); @t[i][j]; end
  end
  m2 = T_map_block_returns_nested_array_M2.new
  puts m2.read(0, 0)   # 0
  puts m2.read(1, 2)   # 12
  puts m2.read(2, 3)   # 23

  # Integer Array map { Range#map { ... } } -> 3D
  class T_map_block_returns_nested_array_M3
    def initialize
      @t = [10, 20].map do |a|
        (0..2).map { |b| [a + b, a + b + 100] }
      end
    end
    def read(i, j, k); @t[i][j][k]; end
  end
  m3 = T_map_block_returns_nested_array_M3.new
  puts m3.read(0, 0, 0)   # 10
  puts m3.read(0, 1, 1)   # 111
  puts m3.read(1, 2, 0)   # 22
  puts m3.read(1, 2, 1)   # 122
end

part "map range recv array block" do
  # `Range#map { array_block }` gives an Array of Arrays, not a Range.
  # So the result can be indexed `arr[i][j]` directly. A second ivar
  # holds a plain Integer Array.

  class T_map_range_recv_array_block_C
    def initialize
      # Block returns an Integer Array — outer is an Array of Arrays.
      @rows = (0...3).map { |i| [i, i * 10] }
      # Separate ivar for a plain Integer Array.
      @flat = [10, 20, 30]
    end

    def show
      @rows.each { |row| row.each { |v| puts v } }
      @flat.each { |v| puts v }
    end
  end

  T_map_range_recv_array_block_C.new.show
  # Expected:
  #   0 / 0 / 1 / 10 / 2 / 20 (each row's elements)
  #   10 / 20 / 30 (flat)
end

part "multi arg block call" do
  # Multi-argument `block.call(a, b, ...)` on the proc-object path.
  #
  # Each positional argument reaches its block param, not only the
  # first one.

  # 1. Basic: forwarded `&block` invoked with 2 args.
  class T_multi_arg_block_call_App
    def run(&block)
      block.call(10, 20)
    end
  end

  T_multi_arg_block_call_App.new.run { |a, b| puts a + b }

  # 2. 3-arg block.call.
  class T_multi_arg_block_call_Wider
    def go(&block)
      block.call(1, 2, 3)
    end
  end

  T_multi_arg_block_call_Wider.new.go { |x, y, z| puts x + y + z }

  # 3. Same proc invoked twice with different concrete args.
  class T_multi_arg_block_call_Twice
    def both(&block)
      block.call(100, 1)
      block.call(200, 2)
    end
  end

  T_multi_arg_block_call_Twice.new.both { |a, b| puts a * b }

  # 4. 0-param block called with one arg. Extra arg is silently dropped
  # (matches CRuby semantics).
  class T_multi_arg_block_call_Drop
    def go(&block)
      block.call(99)
    end
  end

  T_multi_arg_block_call_Drop.new.go { puts "called" }
end

part "multi write map block" do
  # `A, B = arr.map { block }` is destructuring assignment where
  # each LHS target receives one element of the mapped array.
  # Here the block returns an Integer Array, so each constant holds an
  # Integer Array.

  class T_multi_write_map_block_C
    # Outer map produces an Array of Arrays (each element is an Integer
    # Array from `to_a`).
    P, Q = [3, 5].map { |n| (0...n).to_a }
  end

  # P and Q are Arrays, so `.length` and `[]` work on them.
  puts T_multi_write_map_block_C::P.length   # 3
  puts T_multi_write_map_block_C::P[0]       # 0
  puts T_multi_write_map_block_C::P[1]       # 1
  puts T_multi_write_map_block_C::P[2]       # 2
  puts T_multi_write_map_block_C::Q.length   # 5
  puts T_multi_write_map_block_C::Q[3]       # 3
  puts T_multi_write_map_block_C::Q[4]       # 4
end

part "nested proc interp capture" do
  # Nested blocks that capture a variable through string interpolation
  # inside a block that itself captures the same variable.
  #
  # LocalVariableReadNode("i") is nested under
  #   InterpolatedStringNode → EmbeddedStatementsNode → body
  # and each block sees the last value of `i`.

  class T_nested_proc_interp_capture_Defer
    def initialize
      @cnt = 0
    end

    def add(&blk)
      if @cnt == 0
        @blk0 = blk
      elsif @cnt == 1
        @blk1 = blk
      else
        @blk2 = blk
      end
      @cnt += 1
      nil
    end

    def call
      @blk2.call
      @blk1.call
      @blk0.call
    end
  end

  class T_nested_proc_interp_capture_Runner
    def self.with_deferred(&outer)
      d = T_nested_proc_interp_capture_Defer.new
      outer.call(d)
      d.call
    end
  end

  T_nested_proc_interp_capture_Runner.with_deferred do |d|
    i = 1
    d.add { puts "first #{i}" }
    i += 1
    d.add { puts "second #{i}" }
    puts "mid"
    i += 1
    d.add { puts "third #{i}" }
  end
end

part "proc hash value" do
  # An ivar set to `{}` takes a captured `&block` proc as a value.

  class T_proc_hash_value_Registry
    def initialize
      @builtins = {}
    end

    def define_builtin(name, &block)
      @builtins[name] = block
    end
  end

  r = T_proc_hash_value_Registry.new
  r.define_builtin("x") { 1 }
  puts "ok"
end

part "sum with a block over objects rounds to the places asked" do
  # An object whose ivar comes from a destructured-pair block param, summed via a
  # block and rounded.
  class Shape
    def initialize(s) = @s = s
    def area = @s * 3.14
  end

  shapes = [["a", 2], ["b", 3]].map { |_, s| Shape.new(s) }
  p shapes.sum { |x| x.area }.round(2)
end

part "super with block" do
  # `super { ... }` from a child method passes a literal block to the
  # parent, so `yield` inside the parent body runs the block.
  class T_super_with_block_Parent
    def test
      yield
    end
  end

  class T_super_with_block_Child < T_super_with_block_Parent
    def test
      super { puts "from child" }
    end
  end

  T_super_with_block_Child.new.test
end
