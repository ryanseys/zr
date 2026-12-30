# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "class ancestors superclass" do
  # Class#ancestors and Class#superclass over the full chain (user + builtin),
  # and Class values rendering through inspect/p. (CLASS-OBJECT.md Phase 3)
  class Animal; end
  class Dog < Animal; end

  p Dog.ancestors
  p Animal.ancestors
  p Dog.superclass
  p Integer.superclass
  p Float.superclass
  p Integer.ancestors
  p String.ancestors
  p Dog
  p Integer
  # nested in an array (poly inspect of a Class element)
  p [Dog, Animal, Integer]
  # superclass chaining
  puts Dog.superclass.superclass     # Object
  puts Integer.superclass.superclass # Object
  # <= / ancestors-driven comparisons still hold
  puts(Dog <= Animal)                # true
  puts(Dog <= Object)                # true
  puts(Integer <= Numeric)           # true
end

part "including a nested module materializes its methods" do
  module Util
    module Greet
      def hello
        "hello from nested module"
      end
    end
  end

  class Greeter2
    include Util::Greet
  end

  puts Greeter2.new.hello
end

part "module include predicate" do
  module Greetable; end
  class Person; include Greetable; end
  p Person.include?(Greetable)
  p Person.include?(Comparable)
  begin
    Person.include?(Object)
  rescue TypeError => e
    puts e.message
  end
end

part "module super into a value builtin" do
  # A module mixed into a subclass of a VALUE builtin, whose method calls
  # `super`, must reach the builtin's own method correctly. The same
  # `super` written directly in the subclass works (the second pair
  # below), so this checks reaching the builtin THROUGH a module in the
  # ancestry, not just the value-super channel itself. `DoubledArray`
  # reaches `Array#size` where `DoubledPlain` reaches a user body.

  module Doubled
    def size = super * 2
  end

  class DoubledArray < Array
    include Doubled
  end

  class Base
    def size = 5
  end

  class DoubledPlain < Base
    include Doubled
  end

  p DoubledArray.new(3).size
  p DoubledPlain.new.size

  # Written directly in the subclass, with no module in between, the same `super`
  # is fine today.
  class DirectArray < Array
    def size = super * 2
  end

  p DirectArray.new(3).size
end

part "multiple modules in one include statement resolve in given" do
  module A
    def a
      "a"
    end
  end
  module B
    def b
      "b"
    end
  end
  class C
    include A, B
  end
  c = C.new
  puts c.a
  puts c.b
end

part "subclass inherits module parent" do
  # `class Sub < Base` inside `module M` has `M::Base` as its parent,
  # so Sub keeps every field it inherits from Base.

  module M
    class Base
      def initialize(x)
        @x = x
      end
    end

    class Sub < Base
      def double
        @x * 2
      end
      def x_plus(n)
        @x + n
      end
    end

    class Plain
      def initialize
        @y = 99
      end
    end

    class PlainSub < Plain
      def boost
        @y + 1
      end
    end
  end

  s = M::Sub.new(7)
  puts s.double
  puts s.x_plus(100)

  ps = M::PlainSub.new
  puts ps.boost
end

part "three level super chain crosses a module boundary" do
  # `Parent#greet` calls `super`, reaching `Middle#greet` (an included
  # module), which itself calls `super`, reaching `GrandParent#greet` --
  # a chain of 3. The ancestors-based search of `super` works across
  # more than one hop and a mixed class/module boundary.

  class GrandParent
    def greet
      "grandparent"
    end
  end
  module Middle
    def greet
      "middle(#{super})"
    end
  end
  class Parent < GrandParent
    include Middle
    def greet
      "parent(#{super})"
    end
  end
  puts Parent.new.greet
end
