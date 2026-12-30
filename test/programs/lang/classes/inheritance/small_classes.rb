# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "bare super forwards rest and keyword params" do
  class C
    def count(*nums)
      nums.length
    end
  end

  class D < C
    def count(*nums)
      super * 10
    end
  end

  puts D.new.count(1, 2, 3)

  class E
    def kw(a:, b: 2)
      "a=#{a} b=#{b}"
    end
  end

  class F < E
    def kw(a:, b: 2)
      "got " + super
    end
  end

  puts F.new.kw(a: 1, b: 9)
end

part "bare super forwards the current methods own params" do
  # Bare `super` (no parens) forwards the CURRENT method's own already-
  # bound parameter values positionally -- also unbound before this fix
  # (same root cause as the explicit-args case above).

  class Animal
    def initialize(name)
      @name = name
    end
    def name
      @name
    end
  end

  class Dog < Animal
    def initialize(name)
      super
      @greeting = "woof from #{name}"
    end
    def greeting
      @greeting
    end
  end

  d = Dog.new("Rex")
  puts d.name
  puts d.greeting
end

part "bare super from anonymous splat" do
  class A
    def m(a = 1, *rest, k: 2, **kw) = [a, rest, k, kw]
  end

  class B < A
    def m(*) = super
  end

  p B.new.m(9, k: 3, z: 4)
end

part "built in hierarchy extension classes are real and ancestor" do
  # `KeyError < IndexError` -- exercises the extended built-in hierarchy
  # (an addition beyond the original minimal foundation).

  begin
    raise KeyError, "missing"
  rescue IndexError => e
    puts "caught KeyError via IndexError: #{e.send(:message)}"
  end
end

part "class reflection builtins" do
  p Enumerator.name
  p Enumerator.ancestors
  Pt = Struct.new(:x)
  p Pt.name
  p Pt.ancestors
  p Pt.superclass
  p Rational.name
  p Regexp.name
  p Complex.ancestors
  p Range.ancestors
  p Complex.superclass
  p Integer.ancestors
  p Symbol.ancestors
end

part "cmethod super" do
  class Foo
    def self.base
      100
    end
    def self.greet(name)
      "hello #{name}"
    end
    def self.tag(pfx = "t")
      pfx + "-foo"
    end
  end
  class Bar < Foo
    def self.base
      super * 10
    end
    def self.greet(name)
      super(name.upcase) + "!"
    end
    def self.tag(pfx = "t")
      super
    end
  end
  class Baz < Bar
    def self.base
      super + 1
    end
  end
  p Foo.base
  p Bar.base
  p Baz.base
  p Bar.greet("matz")
  p Bar.tag
  p Bar.tag("x")
end

part "defined super reports super" do
  # `defined?(super)` answers "super" when a super method exists from the
  # current method's position and nil when none does. It does not answer
  # "method", because `super` is not a plain method reference.
  class DefBase
    def probe
      defined?(super).inspect
    end
  end

  class DefKid < DefBase
    def probe
      defined?(super).inspect
    end
  end

  puts DefKid.new.probe
  puts DefBase.new.probe
end

part "immediate builtin subclass defines but cannot instantiate" do
  # A user subclass of an IMMEDIATE builtin (D3): the DEFINITION is allowed --
  # `superclass`/`ancestors`/`is_a?` resolve -- but there are no instances, so
  # `MyInt.new` raises CRuby's exact `NoMethodError`.

  class MyInt < Integer; end
  puts MyInt.superclass
  puts MyInt.ancestors.include?(Integer)
  puts MyInt.ancestors.include?(Numeric)
  begin
    MyInt.new
  rescue => e
    puts "#{e.class}: #{e.message}"
  end
  class MySym < Symbol; end
  begin; MySym.new; rescue => e; puts e.class; end
end

part "inherited cmethod self class" do
  # A class method a subclass inherits runs with self = that subclass: CRuby's
  # `def self.bench_name; self.name; end` answers the subclass's name. The
  # defining class's name was folded in at compile time, so a subclass that did
  # not override the method reported the base class.

  class Base
    def self.bench_name
      name.to_s
    end

    def self.describe
      "<#{bench_name}>"
    end

    def label
      self.class.bench_name
    end
  end

  class Sub < Base
    def self.bench_name
      "sub!"
    end
  end

  class Sub2 < Base
  end

  def pick(f)
    f ? Sub.new : Sub2.new
  end

  p pick(true).label
  p pick(false).label
  p Sub2.bench_name
  p Sub.describe
  p Sub2.describe
end

part "super reaches the root initialize" do
  # `super` reaching the root `initialize` -- what every chain bottoms out on,
  # and what makes the ordinary `include SomeMixin` + `super` idiom work. It
  # does not raise "no superclass method 'initialize'": the runtime `super`
  # finds the builtin BasicObject#initialize. Arity 0 is enforced, and
  # `initialize` stays private to reflection.

  module Greet
    def initialize
      super
      @greeted = true
    end
    def greeted?; @greeted; end
  end
  class Person
    include Greet
  end
  p Person.new.greeted?

  class Strict
    def initialize(x); super; end
  end
  begin
    Strict.new(1)
  rescue ArgumentError => e
    p e.message
  end

  class Ok
    def initialize(x); super(); @x = x; end
    attr_reader :x
  end
  p Ok.new(42).x

  p Object.new.respond_to?(:initialize)
  p Object.new.respond_to?(:initialize, true)
end
