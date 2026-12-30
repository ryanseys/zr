# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a collection handed down two calls deep still collects" do
  class Flag; end
  class Crash
    attr_reader :flags
    def initialize
      @flags = []
      append(["--help"], @flags)
    end
    def append(names, collection)
      available = []
      names.each { available << _1 }
      add(Flag.new).tap { collection << _1 }
    end
    def add(flag) = flag
  end
  c = Crash.new
  p c.flags.size
  p c.flags[0].is_a?(Flag)
end

part "a keyword parameter after a splat takes only what is" do
  def f(*a, foo: nil); p a; p foo; end
  f("xyz", "bar")
  f("xyz", "bar", foo: 9)
  def g(a, foo: 1); p [a, foo]; end
  g(10)
  g(10, foo: 2)
  def h(*a, foo: 5, bar: 6); p [a, foo, bar]; end
  h(1, 2, 3)
  h(1, bar: 9)
end

part "a method takes a value that is a string or nil and calls a" do
  def maybe_string(flag) = flag ? "foo" : nil
  def crash(value) = value.end_with?("o")
  p crash(maybe_string(true))
  def sw(v) = v.start_with?("f")
  p sw(maybe_string(true))
end

part "a method writes a key it was handed into the hash it was" do
  def mark(h, k)
    h[k] = true
  end
  h = {}
  mark(h, :a)
  mark(h, :b)
  p h
  def put(m, k, v)
    m[k] = v
  end
  n = {}
  put(n, 7, "x")
  p n
end

part "a method writes into the hash it was handed and the caller" do
  def fill(h)
    h[1] = 100
  end
  h = {}
  fill(h)
  p h
  # also symbol key + direct-arg form
  def fill2(m)
    m[:x] = 9
    m[:y] = 8
  end
  g = {}
  fill2(g)
  p g
end

part "a promoted ivar read through reflection or interpolation" do
  # Promoted-ivar reads through reflection and formatting paths hand out safe
  # copies (never the raw handle); instance_variable_set joins the shared set.
  class W
    attr_reader :a, :b
    def initialize
      @a = +"aa"
      @b = "bb"
      t = @a
      @a << "!"
      p t
    end
  end
  w = W.new
  p w.a
  p w.instance_variable_get(:@a)
  puts "#{w.a}/#{w.b}"
  p({ x: w.a })
  p [w.a, w.b]
  p w.a.length
  p w.a == "aa!"
  s = w.a.dup
  s << "?"
  p s
  p w.a
  w.instance_variable_set(:@a, "set")
  p w.a
end

part "a reader called inside initialize reaches the ivar it was" do
  class C
    attr_reader :arr, :nums
    def initialize
      @arr = []
      @nums = []
      arr << "a"
      arr << "b"
      nums << 1
    end
  end
  c = C.new
  p c.arr
  p c.nums
  class D
    attr_accessor :mix
    def initialize
      @mix = []
      mix << 1
      mix << "s"
    end
  end
  p D.new.mix
end

part "a string reached through two readers is mutated in place" do
  class Sub
    attr_accessor :topic, :fd, :mode
    def initialize(topic, fd, mode)
      @topic = topic
      @fd = fd
      @mode = mode
    end
  end

  class App
    attr_accessor :subs
    def initialize
      @subs = [Sub.new("_", -1, 0)]
      @subs.delete_at(0)
    end

    def register(topic, fd)
      @subs << Sub.new(topic, fd, 1)
    end

    def grow_topics
      @subs[0].topic << "x" unless @subs.empty?
    end
  end

  a = App.new
  a.register(+"news", 3)
  a.grow_topics
  puts a.subs[0].topic

  subs = [Sub.new(+"local", 1, 0)]
  subs[0].topic << "!"
  subs[0].topic.upcase!
  puts subs[0].topic

  begin
    a.register("frozen-lit", 4)
    a.subs[1].topic << "x"
    puts "BUG: no raise"
  rescue FrozenError
    puts "FrozenError"
  end
end

part "an if with an empty then arm answers nil" do
  module TypedStore
    def self.parse(serialized)
      h = {}
      raw = serialized.to_s
      h["k"] = if raw == "true"
      elsif raw.length >= 2
        raw[1, raw.length - 2].to_s
      else
        raw
      end
      h
    end

    def self.write(serialized)
      parse(serialized)
    end
  end

  module Seeder
    def self.seed(stream)
      stream.write("")
    end
  end

  p TypedStore.write("abc")
  p TypedStore.write("true")
  p TypedStore.write("x")
end

part "each with object seed shadow" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_ewoss_f
    obj = 42
    out = [1, 2, 3].each_with_object([]) { |x, obj| obj.push(x * 2) }
    puts out[0]   # 2
    puts out[1]   # 4
    puts out[2]   # 6
    puts obj      # 42
  end
  t_ewoss_f
end

part "fetch nil default int lv" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_fndi_f(opts = {})
    v = opts.fetch(:k, nil)
    v.nil? ? "missing" : "found"
  end

  def t_fetch_nil_default_int_lv
    puts t_fndi_f
  end
  t_fetch_nil_default_int_lv
end

part "include and index use where uniq uses eql" do
  class Point
    attr_reader :x
    def initialize(x) = @x = x
    def ==(o) = o.is_a?(Point) && @x == o.x
  end
  pts = [Point.new(1), Point.new(2), Point.new(3)]
  p pts.include?(Point.new(2))
  p pts.include?(Point.new(9))
  p pts.index(Point.new(3))
  p pts.index(Point.new(9))
  # uniq / Hash keys use eql? (identity for a class defining only ==), not ==
  p [Point.new(1), Point.new(1), Point.new(2)].uniq.map(&:x)
end

part "int eq nil strict" do
  # In CRuby `0 == nil` is false -- only nil equals nil. A stored 0,
  # also a 0 read from a Hash, is not nil, so `v != nil` is true.

  # Pure int (no hash)
  v = 0
  puts (v == nil).inspect   # false
  puts (v != nil).inspect   # true

  w = 5
  puts (w == nil).inspect   # false
  puts (w != nil).inspect   # true

  # Float / bool same.
  f = 0.0
  puts (f == nil).inspect   # false
  puts (f != nil).inspect   # true

  b = false
  puts (b == nil).inspect   # false

  # Hash<String,Int> stored 0 case reports != nil correctly.
  h = {}
  h["x"] = 0
  h["y"] = 5
  vx = h["x"]
  vy = h["y"]
  puts (vx == nil).inspect  # false
  puts (vx != nil).inspect  # true
  puts (vy == nil).inspect  # false
  puts (vy != nil).inspect  # true

  # Symmetric: nil == int is also false.
  puts (nil == 0).inspect   # false
  puts (nil != 0).inspect   # true
end

part "integer chr and string chr both answer a one character" do
  def hexd(n)
    n < 10 ? ("0".getbyte(0) + n).chr : ("A".getbyte(0) + n - 10).chr
  end

  def pct(byte)
    "%" + hexd(byte >> 4) + hexd(byte & 15)
  end

  p pct("=".getbyte(0))
  p pct("&".getbyte(0))
  x = [61, "a"]
  v = x[0]
  p v.chr
  s = x[1]
  p s.chr
end

part "iterator says whether the calling method was given a" do
  def has_block? = iterator?
  p(has_block? { 1 })
  p(has_block?)
  def hb2
    iterator? ? "yes" : "no"
  end
  p(hb2 { })
  p(hb2)
end

part "kw nil default string call" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_kw_show(x: nil)
    puts x
  end

  def t_kw_nil_default_string_call
    t_kw_show(x: "hi")
    t_kw_show(x: nil)
  end
  t_kw_nil_default_string_call
end

part "local or and write" do
  # `LocalVariableOrWriteNode` (`a ||= b`) and
  # `LocalVariableAndWriteNode` (`a &&= b`) parse as their own
  # AST nodes — distinct from `LocalVariableOperatorWriteNode`
  # (which carries `+`, `-`, `*`, etc. via a binary_operator field).
  # Without dedicated parser cases the prism nodes were dropped on
  # the floor, so `a ||= b` produced no C output.

  # (1) Statement-form ||=
  a = nil
  a ||= 10
  puts a       # 10
  a ||= 99     # already truthy → no-op
  puts a       # 10

  # (2) Statement-form &&=
  b = 5
  b &&= b + 1
  puts b       # 6
  c = nil
  c &&= 99     # nil → no-op
  puts c.nil? ? "nil" : c.to_s   # nil

  # (3) Expression-form ||=
  x = nil
  y = (x ||= 7)
  puts x       # 7
  puts y       # 7

  # (4) Expression-form &&=
  p = 3
  q = (p &&= p * 2)
  puts p       # 6
  puts q       # 6
end

part "no keywords param" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_nkp_add(a, b, **nil)
    a + b
  end

  def t_no_keywords_param
    puts t_nkp_add(1, 2)
    puts t_nkp_add(10, 20)
  end
  t_no_keywords_param
end

part "numbered block params" do
  # Numbered block params (`_1`) and Ruby 3.4 implicit `it`.
  #
  # `_1` was already supported via Prism's NumberedParametersNode + a
  # regular LocalVariableReadNode at the use site. Implicit `it` (Ruby
  # 3.4) was emitted as PM_IT_PARAMETERS_NODE / PM_IT_LOCAL_VARIABLE_READ_NODE
  # which the codegen had no handler for. spinel_parse now lowers both
  # to their `_1` equivalents so the codegen reuses the existing path.

  # 1. `_1` over an int array — each.
  [1, 2, 3].each { puts _1 }
  # 1
  # 2
  # 3

  # 2. `_1` over a map+each chain.
  [10, 20].map { _1 * 2 }.each { puts _1 }
  # 20
  # 40

  # 3. `it` over an int array — each with arithmetic.
  [1, 2, 3].each { puts it * 2 }
  # 2
  # 4
  # 6

  # 4. `it` over a map+each chain.
  [10, 20, 30].map { it * 2 }.each { puts it }
  # 20
  # 40
  # 60

  # 5. `it` mixed with arithmetic and comparison.
  [1, 2, 3, 4].select { it > 2 }.each { puts it }
  # 3
  # 4

  # 6. `it` over a string array.
  ["alice", "bob"].each { puts it }
  # alice
  # bob
end

part "numbered params destructure" do
  # Multi-arg numbered block params (`_1`, `_2`, ...) destructure the
  # yielded sub-array: `_1` does not bind to the whole element.
  # CRuby ref: arity-N blocks over a single Array argument auto-destructure.

  # Plain int-tuple sub-arrays - max=2 destructure
  [[1, 10], [2, 20], [3, 30]].each { puts "#{_1}=#{_2}" }

  # Three-element sub-arrays exercise _3
  [[1, 2, 3], [10, 20, 30]].each { puts "#{_1}-#{_2}-#{_3}" }

  # Sum of paired elements via destructured slots in `.each`
  total = 0
  [[1, 100], [2, 200], [3, 300]].each { total = total + _1 + _2 }
  puts total

  # Two-stage: outer each with _1+_2, inner reuse outside the block
  running = 0
  [[10, 1], [20, 2], [30, 3]].each { running = running + _1 - _2 }
  puts running

  # Short sub-array: the yielded element is shorter than the block's
  # max numbered param, so the missing param is nil. This test adds
  # `_2` only when `_2` is not nil. `_2` is mentioned in the block, so
  # the block destructures at least 2 params.
  short_total = 0
  [[1], [2, 20], [3, 30]].each { short_total = short_total + _1 + (_2.nil? ? 0 : _2) }
  puts short_total
end

part "on an ivar array in initialize keeps what it accumulated" do
  class MyClass
    attr_reader :switches
    def initialize(opts)
      @switches = []
      @switches += opts
      @switches += []
      @more = [1]
      @more += [2, 3]
    end
    attr_reader :more
  end
  obj = MyClass.new(["--name", "-n"])
  p obj.switches
  p obj.more
end

part "optional string param method" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_osp_parse(source, file_path = nil)
    if file_path
      puts file_path.length
    else
      puts source.length
    end
  end

  def t_optional_string_param_method
    t_osp_parse("abc", "name.rb")
    t_osp_parse("abc")
    t_osp_parse("longer", "another_name.rb")
  end
  t_optional_string_param_method
end

part "poly box int array" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_pbia_kind_of(a)
    a.nil? ? "nil" : "something"
  end

  def t_poly_box_int_array
    puts t_pbia_kind_of(Object.new)
    puts t_pbia_kind_of([1, 2, 3])
  end
  t_poly_box_int_array
end

part "poly or returns value" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_porv_pick(a, b)
    a || b
  end

  def t_porv_pick_int(a, b)
    a || b
  end

  def t_poly_or_returns_value
    puts t_porv_pick(nil, "fallback")
    puts t_porv_pick("actual", "fallback")
    puts t_porv_pick_int(0, 5)
    puts(nil || "direct")
  end
  t_poly_or_returns_value
end

part "reduce folds through a class s own operator" do
  class Money
    attr_reader :cents
    def initialize(c) = @cents = c
    def +(o) = Money.new(@cents + o.cents)
    def to_s = "$#{@cents}"
  end
  xs = [Money.new(1), Money.new(2), Money.new(4)]
  p xs.reduce(Money.new(0)) { |a, x| a + x }.to_s
  p [1r, 2r].reduce(0r) { |a, x| a + x }
  p [1, 2, 3].reduce(0) { |a, x| a + x }
  p [Complex(1, 1), Complex(2, -1)].reduce(Complex(0, 0)) { |a, x| a + x }
end

part "str poly hash merge" do
  # `Hash#merge` on a String-keyed hash with mixed value types.
  #
  # Coverage:
  #   - mixed-value seed + Integer-valued override.
  #   - mixed-value seed + String-valued override.
  #   - mixed-value seed + mixed-value override.
  #
  # This test does not cover an argument whose Hash kind is only
  # known at run time.

  h = { "a" => 1, "b" => "two" }  # mixed values
  m = h.merge({ "c" => 3 })       # Integer-valued arg
  puts m.length                    # 3
  puts m["a"] == 1 ? "a-ok" : "a-bad"
  puts m["c"] == 3 ? "c-ok" : "c-bad"

  # String-valued override of a mixed-value recv.
  h2 = { "x" => 1, "y" => "two" }
  m2 = h2.merge({ "z" => "three" })
  puts m2.length                   # 3
  puts m2["z"] == "three" ? "z-ok" : "z-bad"

  # mixed-value override of a mixed-value recv.
  h3 = { "p" => 1, "q" => "two" }
  extra = { "r" => 3, "s" => "four" }
  m3 = h3.merge(extra)
  puts m3.length                   # 4
end
