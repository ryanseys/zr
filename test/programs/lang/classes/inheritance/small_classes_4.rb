# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "super arguments" do
  class Animal
    def initialize(name)
      @name = name
    end

    def name
      @name
    end
  end

  class Dog < Animal
    def initialize(name, breed)
      super(name)
      @breed = breed
    end

    def breed
      @breed
    end
  end

  class Puppy < Animal
    def initialize(name)
      super
      @greeting = "woof from #{name}"
    end

    def greeting
      @greeting
    end
  end

  d = Dog.new("Rex", "Lab")
  puts d.name
  puts d.breed

  pup = Puppy.new("Fido")
  puts pup.name
  puts pup.greeting
end

part "super in non initialize" do
  # `super` in a non-`initialize` instance method calls the parent's
  # method of the same name, found up the parent chain. The result
  # has the type that the parent's method returns.

  class A
    def value
      10
    end

    def doubled(x)
      x * 2
    end
  end

  class B < A
    def value
      super         # bare super forwards no args
    end

    def doubled(x)
      super(x) + 1  # explicit super(arg) -> A.doubled(x) + 1
    end
  end

  class C < B
    def value
      super + 5     # B.value calls A.value (10) -> 10 + 5 = 15
    end
  end

  b = B.new
  puts b.value.to_s       # 10
  puts b.doubled(3).to_s  # 6 + 1 = 7

  c = C.new
  puts c.value.to_s       # 15
end

part "super object initialize" do
  # `super()` from an initialize no ancestor defines reaches Object's, which
  # takes no arguments and does nothing. It was answered with a NoMethodError.

  class Base
    def run(i)
      i
    end
  end

  class Child < Base
    def initialize(n = 3)
      super()
      @n = n
    end

    def val
      @n
    end
  end

  class Child2 < Base
    def initialize
      super
      @m = 1
    end

    def val
      @m
    end
  end

  p Child.new.val
  p Child.new(9).val
  p Child2.new.val
end
