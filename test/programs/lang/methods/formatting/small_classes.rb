# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a private class method is checked the same way a private" do
  # Ruby decides visibility from the SHAPE of the call, not from the value the
  # receiver holds. `vm_call_method` runs no check at all for an implicit
  # receiver, for the literal `self` keyword, or for `send` (all FCALL); every
  # other explicit receiver is checked.
  #
  # zr enforced that only where the receiver's class was known at compile time.
  # A dynamic call skipped it entirely, so `1.puts("x")` printed, `"ab".initialize`
  # answered nil, and a private method reached through a local that merely HELD
  # self went through.

  def try(label)
    v = yield
    puts "#{label} => #{v.inspect}"
  rescue NoMethodError => e
    puts "#{label} !! #{e.class}: #{e.message}"
  end

  class R
    def on_self = self.helper
    def bare = helper

    # A local holding `self` is an ordinary explicit receiver. Only the `self`
    # KEYWORD is exempt, which is why this one raises and `on_self` does not.
    def through_local
      me = self
      me.helper
    end

    def on_other(o) = o.helper
    private def helper = :helped
  end

  # A private CLASS method is checked the same way.
  class Factory
    def self.build = :built
    def self.make_via_self = self.build
    private_class_method :build
  end
  try("Factory.make_via_self") { Factory.make_via_self }
  try("Factory.build") { Factory.build }
  try("Factory.send(:build)") { Factory.send(:build) }
end

part "double splat nil" do
  # `**nil` in a call is ruby's "pass no keywords" spelling -- a no-op, both as
  # a literal and through a nil-valued variable. zr lowers every `**expr` splat
  # through a to-Hash conversion, so it raises TypeError ("no implicit
  # conversion of nil into Hash") before the call happens.
  def kw(a, b: 2, **rest)
    [a, b, rest]
  end

  puts kw(1, **nil).inspect
  h = nil
  puts kw(2, **h).inspect
end

part "empty method returns nil" do
  # An empty method body implicitly returns nil.
  def f; end
  puts f.nil?
  def g
  end
  x = g
  puts x.nil?
  puts f.inspect
end

part "generic sends" do
  puts 10.to_s
  puts 10.to_s(2)
  puts 3.7.floor
  puts 3.2.ceil
  puts -5.abs
  puts 10.gcd(4)
  puts 255.to_s(16)
  puts 5.between?(1, 10)
  puts 1.zero?
  puts 7.even?
  puts 7.odd?
  p 3.14.round
  p 10.divmod(3)
end

part "kwargs param" do
  # KeywordRestParameterNode -- def f(**kw)
  #
  # Declares a method that captures all keyword arguments into a single
  # Symbol-keyed Hash. Other examples read kw in the body (kw[:key],
  # kw.length); this test verifies the declaration alone compiles and the
  # existing **nil form still works.
  #
  # Forwarding usage (**kw → another method's **kw slot) is exercised by
  # test/forwarding_args.rb, which routes through cluster A3 + B1.

  # Declaration compiles; body never reads kw, so no kwargs runtime path
  # is needed. Validates that the param does not change a call that
  # passes no kwargs.
  def silent(a, **kw)
    a + 1
  end
  puts silent(2).to_s   #=> 3

  # `def f(**nil)` is the explicit "rejects keyword args" form.
  # Verifies the existing NoKeywordsParameterNode handling still works
  # after the parser's PARAMETERS_NODE flattener gained the keyword_rest
  # emission (cluster A1).
  def strict(a, b, **nil)
    a + b
  end
  puts strict(2, 3).to_s   #=> 5
end

part "kwrest does not fill optional" do
  # A method taking `**kwrest` takes every keyword the call passed, so none of
  # them is a positional hash argument: after the keywords-only call, the
  # optional positional stays nil.
  def inner(event = nil, **filters)
    puts "nil?=#{event.nil?} keys=#{filters.keys.inspect}"
  end
  inner(key_down: :escape)
  inner(:sym, key_down: :escape)
  inner(nil, key_down: :escape)
  def on(event = nil, **filters)
    if event.nil?
      "keywords"
    else
      "positional #{event.inspect}"
    end
  end
  puts on(key_down: :escape)
  puts on(:quit)
end

part "kwrest does not type optional" do
  def a(x = nil, **kw)
    puts "x=#{x.inspect} kw=#{kw.inspect}"
  end

  a(k: 1)
  a
  a(7)
  a({ h: 3 }, k: 4)

  def b(x = :none, **kw)
    puts "b x=#{x.inspect} kw=#{kw.inspect}"
  end

  b(z: 9)
  b

  def c(x = nil, **kw)
    if x
      puts "c truthy #{x}"
    else
      puts "c falsy #{x.inspect}"
    end
  end

  c(q: 2)
  c("here")
end

part "method in container" do
  class Calc
    def initialize(b); @b = b; end
    def add(n); @b + n; end
  end
  ms = [Calc.new(3).method(:add)]
  p ms[0].class
  p ms[0].name
  p ms[0].owner.to_s
  p ms[0].receiver.class.to_s
  p ms[0].parameters
  p ms[0].arity
  p ms[0].call(1)
  p ms[0].unbind.class
  p ms[0].to_proc.call(1)
  h = { a: Calc.new(3).method(:add) }
  p h[:a].name
  p h[:a].call(2)
end

part "method owner module" do
  module Greet
    def hello; "hi"; end
  end
  class Person
    include Greet
  end
  m = Person.new.method(:hello)
  p m.owner
  p Person.instance_method(:hello).owner
  class Plain2; def own; 1; end; end
  p Plain2.new.method(:own).owner
  p Person.new.method(:hello).inspect.include?("Greet")
end

part "nullable" do
  # Test nullable types (T|nil without full poly overhead)
  def find_name(arr, target)
    result = nil
    i = 0
    while i < arr.length
      if arr[i] == target
        result = "found:" + target.to_s
      end
      i = i + 1
    end
    result
  end

  r = find_name([10, 20, 30], 20)
  if r.nil?
    puts "not found"
  else
    puts r
  end

  r2 = find_name([10, 20, 30], 99)
  if r2.nil?
    puts "not found"
  else
    puts r2
  end
end

part "op method shift" do
  # User-defined << / >> dispatch to the class method, not a raw C shift.
  class Buf
    def initialize
      @s = ""
    end
    def <<(x)
      @s = @s + x
      self
    end
    def >>(x)
      @s = x + @s
      self
    end
    def to_s
      @s
    end
  end
  b = Buf.new
  b << "hi"
  b << "!"
  b >> "["
  puts b.to_s
  # Builtin << still works.
  a = []
  a << 1
  a << 2
  puts a.length
  s = "x"
  s << "y"
  puts s
end

part "recv method splat" do
  # Splatting an array into a user-object method call `obj.f(*args)`. Free-function
  # splat already worked; this covers the receiver-method dispatch path.
  class C
    def add3(a, b, c); a + b + c; end
    def join2(a, b); "#{a}-#{b}"; end
    def opt(a, b = 10, c = 20); a + b + c; end
    def show(a, b, c); [a, b, c].inspect; end
  end

  o = C.new
  nums = [1, 2, 3]
  puts o.add3(*nums)            # 6 -- whole-array splat
  puts C.new.add3(*nums)       # 6 -- splat on a fresh receiver
  rest = [2, 3]
  puts o.add3(1, *rest)        # 6 -- leading positional + splat

  parts = ["x", "y"]
  puts o.join2(*parts)         # x-y -- string elements

  puts o.opt(*[1])             # 31 -- optional params fall back to defaults
  puts o.opt(*[1, 2])          # 23
  puts o.opt(*[1, 2, 3])       # 6

  mixed = [1, "two", :three]
  puts o.show(*mixed)          # [1, "two", :three] -- mixed/poly elements

  # wrong element count raises ArgumentError with CRuby's message
  begin
    o.add3(*[1, 2])
  rescue ArgumentError => e
    puts "AE: #{e.message}"
  end
end
