# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a block local declaration after a semicolon shadows the" do
  # Positional parameter shapes: parenthesized destructuring, the auto-splat
  # rule, post-parameter distribution, and the trailing-comma implicit rest.

  def one(x) = yield x

  # --- Block-local declarations -----------------------------------------------
  # The names after the `;` are FRESH locals scoped to the block: they shadow
  # any enclosing local of the same name, are reset to nil on every single
  # invocation, and never write back out.
  sum = 99
  [1].each { |x; sum| sum = x }
  p sum                              # 99 -- the outer one is untouched

  # Reset per call, so this never accumulates -- `total` is nil again at the
  # top of each iteration.
  total = 42
  [1, 2, 3].each { |x; total| total = (total || 0) + x }
  p total                            # 42

  # Several at once, and alongside ordinary params.
  a = 1
  b = 2
  [0].each { |z; a, b| a = 7; b = 8 }
  p [a, b]                           # [1, 2]

  # A nested block's own block-local shadows without disturbing the outer
  # block's variable.
  r = 0
  [5].each do |i|
    [9].each { |j; r| r = j }
    r = i
  end
  p r                                # 5
end

part "an array built by from two method calls keeps its length" do
  class Item
    def initialize(tag); @tag = tag; end
    attr_reader :tag
  end
  module S
    def self.root; Item.new("R"); end
    def self.list
      [Item.new("a"), Item.new("b"), Item.new("c"),
       Item.new("d"), Item.new("e"), Item.new("f"),
       Item.new("g"), Item.new("h"), Item.new("i")]
    end
  end

  def f(table)
    i = 0
    while i < table.length
      table[i]
      i += 1
    end
  end

  bad = 0
  i = 0
  while i < 50
    combined = [S.root] + S.list
    bad += 1 if combined.length != 10
    f(combined)
    i += 1
  end
  puts bad
  puts "done"
end

part "an operator call with a splat passes each element" do
  # An operator method called with a splat (`a.+(*rest)`, or a send that
  # names one) takes the splat's elements as its arguments: one is the
  # operand, none or two raise ArgumentError.
  def try(label)
    p [label, yield]
  rescue => e
    p [label, e.class, e.message]
  end

  def add(a, *rest) = a.+(*rest)
  def eq(a, *rest) = a.==(*rest)
  def cmp(a, *rest) = a.<=>(*rest)
  def lt(a, *rest) = a.<(*rest)
  def between(a, *rest) = a.between?(*rest)
  def shift(a, *rest) = a.<<(*rest)

  try("add one") { add(3, 4) }
  try("add strings") { add("a", "b") }
  try("add none") { add(1) }
  try("add two") { add(1, 2, 3) }
  try("eq one") { eq(1, 1) }
  try("eq none") { eq(1) }
  try("cmp one") { cmp(2, 3) }
  try("cmp none") { cmp(2) }
  try("lt float") { lt(2.5, 3) }
  try("lt two") { lt(2, 3, 4) }
  try("between") { between(5, 1, 9) }
  try("between one") { between(5, 1) }
  try("shift") { shift([1], 2) }
  try("shift none") { shift([1]) }
  try("public_send") { 3.public_send(*[:+, 4]) }
  try("send none") { 3.send(*[:+]) }
  try("with a block") { 3.+(*[4]) { :ignored } }
  rest = [10]
  try("literal receiver") { 1.+(*rest) }
  try("array literal splat") { 1.+(*[2, 3]) }
end

part "arg forwarding fixed callee" do
  # Forwarding preserves both channels when the callee mixes a flexible channel
  # with a fixed positional or keyword parameter.
  def rest_and_fixed_kw(*a, k: 0) = [a, k]
  def forward_to_rest_and_fixed_kw(...) = rest_and_fixed_kw(...)
  p forward_to_rest_and_fixed_kw(1, 2, k: 9)
  p forward_to_rest_and_fixed_kw(3)

  def fixed_pos_and_kwrest(x, **k) = [x, k]
  def forward_to_fixed_pos_and_kwrest(...) = fixed_pos_and_kwrest(...)
  p forward_to_fixed_pos_and_kwrest(4, extra: 8)
end

part "attributes undefined dsl" do
  # There is no compile-time `attributes` DSL: CRuby (and
  # zr) raise NoMethodError when the class body executes. Rescued inside
  # the body so the output is path-portable.
  class BadAttributes
    begin
      attributes "name"
    rescue NoMethodError => e
      puts "rescued: #{e.message}"
    end
  end
  puts "after"
end

part "bound method obj recv" do
  # `<obj>.method(:bar)` — bind to a receiver that's not the current
  # `self`. The Method is bound to that receiver, not to the
  # *enclosing* class's `self`.
  #
  # Note: each bound method here returns an Integer.

  class Worker
    def initialize(base)
      @base = base
    end
    def shout(x)
      @base + x
    end
  end

  # (a) bound on a local variable
  def via_local
    w = Worker.new(100)
    w.method(:shout)
  end
  puts via_local.call(42)   # 142

  # (b) bound on an ivar from another class
  class Boss
    def initialize
      @worker = Worker.new(1000)
    end
    def via_ivar
      @worker.method(:shout)
    end
  end
  puts Boss.new.via_ivar.call(99)   # 1099

  # (c) array of Methods on a non-self receiver
  def fns
    w = Worker.new(10)
    [w.method(:shout), w.method(:shout)]
  end
  fns.each {|bm| puts bm.call(7) }   # 17, 17
end

part "call op write def writer" do
  # `obj.attr op= v` when the writer is a hand-written `def attr=`: Ruby means a
  # reader call and a writer call, and the writer's body has to run.
  class Rect
    attr_reader :x, :writes
    def initialize
      @x = 0
      @writes = 0
    end

    def x=(v)
      @writes += 1
      @x = v
    end
  end

  r = Rect.new
  r.x += 1
  r.x += 2
  r.x -= 1
  p r.x
  p r.writes

  class Counted
    def initialize
      @n = 5
    end
    def n
      @n
    end
    def n=(v)
      @n = v * 10
    end
  end

  cc = Counted.new
  cc.n += 1
  p cc.n

  # the attr_accessor form still works
  class Plain
    attr_accessor :y
    def initialize
      @y = 3
    end
  end
  p2 = Plain.new
  p2.y += 4
  p p2.y
end

part "constant declared in a superclass resolves from a subclass" do
  class Base
    X = 1
  end
  class Sub < Base
    def get
      X
    end
  end
  puts Sub.new.get
end

part "def tail empty literal" do
  class A
    def items
      []
    end
    def opts
      {}
    end
    def self.defaults
      {}
    end
  end
  puts A.new.items.length
  puts A.new.opts.length
  puts A.defaults.length
  p A.new.items
  p A.new.opts
  a = A.new.items
  a << 5
  p a
  h = A.new.opts
  h["k"] = 1
  p h.length
end

part "dotdotdot leading param forward" do
  # `def f(a, ...)` binds the leading param and forwards only the rest; plain
  # `def f(...)` forwards everything.
  def g(b, c) = [b, c]
  def one_leading(a, ...) = g(...)
  p one_leading(1, 2, 3)
  def g3(x, y, z) = [x, y, z]
  def two_leading(a, b, ...) = g3(...)
  p two_leading(1, 2, 3, 4, 5)
  def plain(...) = g(...)
  p plain(9, 8)
  def gk(x, k:) = [x, k]
  def fwd_kw(a, ...) = gk(...)
  p fwd_kw(1, 2, k: 3)
end

part "fallible class body constant and method default args" do
  # `CONST = <fallible expr>` in a class body and `def m(a = <fallible>)`
  # both work: each expression is a method call that can raise.

  def source
    41
  end
  class Config
    LIMIT = [1, 2, 3].sum
  end
  def bump(a = source + 1)
    a
  end
  puts Config::LIMIT
  puts bump
  puts bump(5)
end

part "isa scalar arm dead" do
  # `x.is_a?(UserClass)` with a numeric receiver is statically false, so the arm
  # is dead -- and it is the only place the call in it comes from. Without
  # dropping it, `Int64.new(0)` (an Integer argument) made the emitter meet
  # `value.value` on an Integer and refuse the program.

  class Int64
    MASK64 = 0xFFFFFFFFFFFFFFFF
    attr_reader :value

    def initialize(value = 0)
      if value.is_a?(Int64)
        @value = value.value
      else
        v = value.to_i
        @value = v & MASK64
        @value -= (1 << 64) if @value & (1 << 63) != 0
      end
    end

    def /(other)
      b = other.value
      return Int64.new(0) if b == 0
      Int64.new(@value / b)
    end

    def %(other)
      b = other.value
      return Int64.new(0) if b == 0
      Int64.new(@value - (self / other).value * b)
    end

    def to_i
      @value
    end
  end

  a = Int64.new(17)
  b = Int64.new(5)
  p (a / b).to_i
  p (a % b).to_i
  p Int64.new(a).to_i
end

part "kwargs" do
  # Test keyword arguments and splat

  def greet(name:, greeting: "Hello")
    puts greeting
    puts name
  end

  greet(name: "world")
  greet(name: "Ruby", greeting: "Hi")

  # Rest args (splat)
  def sum(*nums)
    total = 0
    nums.each do |n|
      total += n
    end
    total
  end

  puts sum(1, 2, 3)    # 6
  puts sum(10, 20)     # 30
end

part "kwargs double splat" do
  # `foo(**h)` — double-splat a sym-keyed hash into the callee's
  # keyword params. Only the single-arg shape is wired here
  # (no positional + splat mixing); the splat hash must be
  # sym-keyed (sym_int/sym_str/sym_poly).
  def foo(a:, b:)
    puts "a=#{a} b=#{b}"
  end
  h = {a: 1, b: 2}
  foo(**h)

  def bar(x:, y:, z:)
    puts "#{x},#{y},#{z}"
  end
  h2 = {x: 10, y: 20, z: 30}
  bar(**h2)
end

part "kwsplat forward defaults" do
  # Forwarding **opts into a method with optional keyword parameters must apply
  # the callee's defaults for keys absent from the forwarded hash -- a bare hash
  # lookup returns nil and silently drops the default.
  def target(a:, b: 99, c: "hi")
    [a, b, c]
  end
  def forward(**opts) = target(**opts)

  p forward(a: 1)
  p forward(a: 1, b: 2)
  p forward(a: 1, c: "yo")
  p forward(a: 1, b: 5, c: "z")

  def tagged(x:, tag: :none) = [x, tag]
  def ftag(**opts) = tagged(**opts)
  p ftag(x: 10)
  p ftag(x: 10, tag: :set)

  # a literal keyword combined with a forwarded splat
  def mixed(**opts) = target(a: 0, **opts)
  p mixed(b: 7)
end

part "method" do
  def double(x)
    x * 2
  end

  # Direct call for type inference
  puts double(1)   # 2

  m = method(:double)
  puts m.call(5)   # 10
  puts m.call(10)  # 20

  def add_ten(x)
    x + 10
  end

  puts add_ten(0)  # 10

  a = method(:add_ten)
  puts a.call(3)   # 13

  puts "done"
end

part "method compose container" do
  fs001 = [->(x001) { x001 + 1 }]
  m001 = 2.method(:*)
  c001 = m001 >> fs001[0]
  p c001.call(4)

  fs002 = [->(x002) { x002 + 1 }]; m002 = 2.method(:*); p((m002 >> fs002[0]).call(4))  # Ruby: 9
  fs003 = [->(x003) { x003 + 1 }]; m003 = 2.method(:*); p((m003 << fs003[0]).call(4))  # Ruby: 6

  fs004 = [->(x004) { x004 + 1 }, ->(x004b) { x004b * 3 }]; id004 = ->(x004c) { x004c }
  p(fs004.reduce(id004, :>>).call(4))   # Ruby: 15

  fs006 = [->(x006) { x006 + 1 }]
  id006 = ->(x006b) { x006b }
  c006 = id006 >> fs006[0]
  p c006.call(4)                                   # => 5
  p((id006 << fs006[0]).call(4))                   # => 5
  m007 = 2.method(:*)
  p((m007 >> ->(x007) { x007 + 1 }).call(4))       # => 9
  fs008 = [->(x008) { x008 + 1 }, ->(x008b) { x008b * 3 }]
  id008 = ->(x008c) { x008c }
  p(fs008.inject(id008) { |a008, b008| a008 >> b008 }.call(4))   # => 15
  p(fs008.reduce(:>>).call(4))                                   # => 15

  fs = [->(x) { x * 2 }, ->(x) { x + 3 }]
  p(fs.reduce(->(x) { x }, :<<).call(2))
  m = 3.method(:+)
  h = { f: ->(x) { x * 10 } }
  p((m >> h[:f]).call(1))
  p((m << h[:f]).call(1))
end

part "method extended" do
  class Animal
    def speak(sound) = "#{sound}!"
  end
  class Dog < Animal
  end

  d = Dog.new
  m = d.method(:speak)

  # owner walks to the defining ancestor, not the receiver's class
  p m.owner
  p m.original_name

  # composition: (m >> f).call(x) == f(m.call(x))
  shout = ->(s) { s.upcase }
  p (m >> shout).call("woof")
  p (m << shout).call("woof")

  # a Method composes with another Method too
  add1 = 1.method(:+)
  double = ->(n) { n * 2 }
  p (add1 >> double).call(10)

  # equality: same receiver + same method are ==, different receivers are not
  p d.method(:speak) == d.method(:speak)
  p Dog.new.method(:speak) == Dog.new.method(:speak)
  p m.hash == d.method(:speak).hash

  # curry a multi-arg Method
  class Adder
    def add3(a, b, c) = a + b + c
  end
  cm = Adder.new.method(:add3)
  p cm.curry[1][2][3]

  # UnboundMethod owner / original_name
  um = Dog.instance_method(:speak)
  p um.owner
  p um.original_name
  p um.bind(Dog.new).call("bark")
end

part "repeated optional parameter default writes the name" do
  # CRuby compiles an optional parameter's DEFAULT as an assignment to the NAME,
  # not to the slot -- so a repeated `_`'s later default overwrites the local the
  # FIRST `_` owns, which is the one every read answers. zr bound each slot
  # independently, so a later default was invisible.
  def both_default(_ = 1, _ = 2) = _
  p [both_default, both_default(9), both_default(9, 8)]
  def req_then_opt(_, _ = 5) = _
  p [req_then_opt(1), req_then_opt(1, 2)]
  def lead(a, _ = 2, _ = 3) = [a, _]
  p [lead(0), lead(0, 7), lead(0, 7, 8)]
  def three(_ = 1, _ = 2, _ = 3) = _
  p [three, three(9), three(9, 8), three(9, 8, 7)]
  # a default that reads an earlier parameter
  def reads(a, _ = a, _ = a + 1) = [a, _]
  p [reads(5), reads(5, 6), reads(5, 6, 7)]
  # named (non-underscore) duplicates are a SyntaxError in ruby, so only `_`
  # shapes exist. A single optional is unchanged.
  def single(a = 4) = a
  p [single, single(1)]
end

part "splat heterogeneous call" do
  # Call sites of a `def f(*args)` method pass args of different types.
  # `args` holds each value with its own type, so `puts x.to_s` prints
  # the Strings as Strings, not as large Integers.

  def test_splat(*args)
    args.each { |x| puts x.to_s }
  end

  test_splat(1, 2, 3)
  test_splat("a", "b")
end
