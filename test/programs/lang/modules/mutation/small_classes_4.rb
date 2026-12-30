# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "extend puts a module s instance methods on the class" do
  class Animal
    def speak
      "generic"
    end
  end

  module MathHelpers
    def double(x)
      x * 2
    end
  end

  class Calc
    extend MathHelpers
  end
  puts Calc.double(21)
end

part "prepend keeps a subclass own def over a parent overlay" do
  module Marker
    def tag = :marker
  end

  class Parent
    def label
      raise NotImplementedError
    end
    [:x].each { |n| define_method(:"dyn_#{n}") { n } }
  end

  class Child < Parent
    def label = :child
  end

  Child.prepend(Marker)
  c = Child.new
  p c.label
  p c.tag
  p Child.ancestors.first(3)
  p Child.instance_method(:label).owner
end

part "prepend super chain" do
  # A prepended super walks through C's own body
  # down to the parent class. MRO is M -> C -> P; M's super -> C's
  # body; C's body's super -> P's body.
  module M
    def hi
      "M(" + super + ")"
    end
  end

  class P
    def hi
      "p"
    end
  end

  class C < P
    def hi
      "c(" + super + ")"
    end
    prepend M
  end

  puts C.new.hi
end
