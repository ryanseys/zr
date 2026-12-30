# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a class held in a variable dispatches its class methods" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- dispatching over a class held in a variable ----------------------------
  # The receiver isn't a literal constant here, so this can't be a direct call
  # -- it dispatches on the class value at runtime.
  class HandlerA
    def self.run(x) = "A:#{x}"
  end
  class HandlerB
    def self.run(x) = "B:#{x}"
  end

  [HandlerA, HandlerB].each { |h| puts h.run(1) }

  current = HandlerA
  puts current.run(2)
  current = HandlerB
  puts current.run(2)
end

part "case when value type classes" do
  # `when Rational` / `when Complex` (and Regexp, Proc, Time) match values of
  # that class, and `Klass === value` agrees.
  def kind(v)
    case v
    when Integer then :int
    when Rational then :rat
    when Complex then :cpx
    when Regexp then :re
    when Proc then :pr
    else :other
    end
  end
  p kind(3)
  p kind(Rational(1, 2))
  p kind(Complex(1, 2))
  p kind(/x/)
  p kind(proc { 1 })
  p kind("s")

  def numeric?(v)
    case v
    when Numeric then :num
    else :other
    end
  end
  p numeric?(Rational(1, 2))
  p numeric?(Complex(1, 2))
  p numeric?(2**80)
  p numeric?(1.5)
  p numeric?("s")

  def flags(v)
    [v.is_a?(Rational), v.is_a?(Complex), v.is_a?(Numeric), v.is_a?(Regexp),
     Rational === v, Complex === v, Regexp === v]
  end
  p flags(Rational(1, 2))
  p flags(Complex(1, 2))
  p flags(/x/)
  p flags(3)
end

part "class new override supers into a runtime parent" do
  # A `super` in an override installed via a `Class.new(Parent)`
  # block reaches the parent's method, when the parent is a runtime class. The
  # override forwards args and composes the parent's result.

  base = Class.new do
    def greet(n)
      "hi #{n}"
    end
  end
  sub = Class.new(base) do
    def greet(n)
      super(n) + "!"
    end
  end
  p sub.new.greet("x")
end

part "class ordering unrelated nil" do
  class Animal; end
  class Dog < Animal; end
  class Cat < Animal; end

  p Dog < Cat
  p Dog <= Cat
  p Cat > Dog
  p Cat >= Dog
end

part "default initialize copy" do
  class Plain
    attr_accessor :v
    def initialize(v); @v = v; end
  end
  a = Plain.new(1)
  a.send(:initialize_copy, Plain.new(5))
  p a.v
  p Plain.new(1).respond_to?(:initialize_copy, true)
  class WithIC
    attr_accessor :w
    def initialize(w); @w = w; end
    def initialize_copy(o); super; @w = o.w * 2; end
  end
  b = WithIC.new(3).dup
  p b.w
  p WithIC.new(1).respond_to?(:initialize_copy, true)
end

part "dot class reflects every receiver kind" do
  class Widget
  end
  module Helper
  end

  w = Widget.new
  puts w.class
  puts w.class == Widget
  puts w.class.name
  puts 5.class
  puts "s".class
  puts [].class
  puts nil.class
  puts true.class
  puts 1.5.class
  puts :sym.class
  puts (1..2).class
  puts({}.class)
  puts Helper.class
  puts Widget.class
  puts Class.class
  puts Widget.class == Class
end

part "dynamic class new defaults" do
  # `table[key].new` -- the receiver is a Class value read out of a container, so
  # the construction switches on its runtime id. The zero-argument form now also
  # reaches a constructor whose parameters are all optional, filling each with
  # its default the way a statically-known `Klass.new` does.

  class A
    def initialize(n = 3)
      @n = n
    end

    def val
      @n
    end
  end

  class B
    def initialize(n = 7)
      @n = n
    end

    def val
      @n * 2
    end
  end

  table = { "a" => A, "b" => B }
  ["a", "b"].each do |k|
    klass = table[k]
    obj = klass.new
    p obj.val
  end

  p table["a"].new.val
end

part "dynamic class new fed back" do
  # `s.class.new(**h)` on a receiver known only at run time makes a new
  # instance of that class. A statically typed receiver gives the same result.
  S = Struct.new(:o, :b, :st, keyword_init: true)

  def bump(s) = s.class.new(**s.to_h.merge(b: s.b + 1))
  def rep(es, from) = es.reduce(from) { |st, _e| bump(st) }

  x = S.new(o: "a", b: 0, st: :open)
  p rep([1], x).to_h

  # feeding the result back works, and each step alone works too
  y = bump(x)
  p y.class
  p y.b
  p y.to_h
  p bump(y).to_h
  p bump(bump(x)).to_h

  # a reassigning loop is the same shape as the reduce
  z = x
  2.times { z = bump(z) }
  p z.to_h

  # the statically typed receiver keeps working
  p x.class.new(**x.to_h.merge(b: 9)).to_h

  # and a plain class, not just a Struct
  class P
    attr_reader :n
    def initialize(n)
      @n = n
    end
  end

  def grow(p) = p.class.new(p.n + 1)
  q = grow(P.new(1))
  p q.n
  p grow(q).n
end

part "same leaf class name in two namespaces stays distinct" do
  module A1
    class Widget
      def tag
        "a"
      end
    end
  end

  module B1
    class Widget
      def tag
        "b"
      end
    end
  end

  puts A1::Widget.new.tag
  puts B1::Widget.new.tag
end

part "self inside a class body is the class object" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- `self` is the class object ---------------------------------------------
  class Foo
    def self.who
      self
    end
  end
  p Foo.who
  p Foo.who == Foo
  p Foo.who.name
  p Foo.who.new.class
end
