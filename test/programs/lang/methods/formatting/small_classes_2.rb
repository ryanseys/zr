# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a private method answers a receiverless call and self as" do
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

  try("R.new.on_self") { R.new.on_self }
  try("R.new.bare") { R.new.bare }
  try("R.new.through_local") { R.new.through_local }
  try("R.new.on_other(R.new)") { R.new.on_other(R.new) }
  try("R.new.helper") { R.new.helper }
  try("R.new.send(:helper)") { R.new.send(:helper) }
  try("R.new.__send__(:helper)") { R.new.__send__(:helper) }
  try("R.new.public_send(:helper)") { R.new.public_send(:helper) }
  try("R.new.respond_to?(:helper)") { R.new.respond_to?(:helper) }
  try("R.new.respond_to?(:helper, true)") { R.new.respond_to?(:helper, true) }
end

part "kwarg only call leading optional" do
  # The whole-program shape: NO call site anywhere supplies the leading optional
  # positionally. The keyword goes to the declared keyword only, and the
  # optional keeps its default. A companion call that passes the positional
  # would hide a fault here, so each shape has its own example.
  class A
    def self.f(a = nil, k: :default)
      "a=#{a.inspect} k=#{k.inspect}"
    end
  end
  puts A.f(k: 1)
end

part "method object kwargs" do
  class Calc
    def kw(a, b: 2); a + b; end
    def opt(a, b = 1); a + b; end
    def initialize(base = 0); @base = base; end
    def add(n); @base + n; end
  end
  p Calc.new.method(:kw).call(1, b: 5)
  p Calc.new.method(:kw).call(1)
  p Calc.new.method(:opt).call(1)
  p Calc.new.method(:opt).call(1, 9)
  um = Calc.new(1).method(:add).unbind
  p um.bind(Calc.new(10)).call(5)
  p um.arity
  p um.owner.to_s
  p um.bind_call(Calc.new(2), 3)

  module Greet
    def hi(n); "hi #{n}"; end
  end
  class Person
    include Greet
  end
  um2 = Greet.instance_method(:hi)
  p um2.arity
  p um2.bind(Person.new).call("x")
end

part "middle splat param" do
  # A middle *splat parameter (def f(a, *b, c)) must collect the inner
  # args and leave the trailing fixed param(s) for the args after the
  # splat.

  def g(a, *b, c); [a, b, c]; end
  puts g(1, 2, 3, 4).inspect
  puts g(10, 20, 30).inspect
  puts g(100, 200).inspect          # empty splat, c=200

  def h(a, b, *c, d, e)
    [a, b, c, d, e]
  end
  puts h(1, 2, 3, 4, 5, 6, 7).inspect
end

part "user defined operator methods can be defined and" do
  # A user class can define a method whose name is an operator (`+`, `<=>`,
  # `[]`, ...), and a call with that operator goes to it. The Integer and
  # Float operators do not test the defining side, so this example does.

  class Vector
    attr_reader :x, :y
    def initialize(x, y)
      @x = x
      @y = y
    end
    def +(other)
      Vector.new(@x + other.x, @y + other.y)
    end
    def <=>(other)
      (@x * @x + @y * @y) <=> (other.x * other.x + other.y * other.y)
    end
    def to_s
      "(#{@x}, #{@y})"
    end
  end
  v1 = Vector.new(1, 2)
  v2 = Vector.new(3, 4)
  v3 = v1 + v2
  puts v3.to_s
  puts(v1 <=> v2)
  puts(v2 <=> v1)
  puts(v1 <=> v1)
end
