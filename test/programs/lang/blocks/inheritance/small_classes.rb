# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "bare super in a block forwards the methods block" do
  # A bare `super` written inside a BLOCK forwards the enclosing method's block
  # to the parent, exactly as one written directly in the method body does.
  # The method's parameters also go to the parent.
  #
  # CRuby yields the block through both `super`s and prints the collected
  # values.
  class Base
    def each_thing
      yield 1
      yield 2
      :base_done
    end
  end

  class Nested < Base
    def each_thing
      [1].map { super }.first
    end
  end

  acc = []
  p Nested.new.each_thing { |v| acc << v }
  p acc

  # The same through two closures, as a real gem does it.
  class Deeper < Base
    def each_thing
      [1].map { [2].map { super }.first }.first
    end
  end

  acc2 = []
  p Deeper.new.each_thing { |v| acc2 << v * 10 }
  p acc2
end

part "super forwards positional splat double splat and block" do
  # `super(first, *rest)`, `super(**opts)`, and `super(*args, &block)` all
  # forward through the runtime arg vector -- the splat/double-splat/block-
  # pass shapes a plain call carries, now available at a `super` site too.

  class A
    def m(a, b, c) = "#{a}-#{b}-#{c}"
    def kw(x:, y:) = "#{x}/#{y}"
    def each(*a) = a.each { |v| yield v }
  end
  class B < A
    def m(first, *rest) = super(first, *rest)
    def kw(**opts) = super(**opts)
    def each(*args, &block) = super(*args, &block)
  end
  puts B.new.m(1, 2, 3)
  puts B.new.kw(x: 7, y: 9)
  B.new.each(10, 20) { |v| puts v }
end

part "super with a literal block drives the parents yield" do
  class Parent
    def run
      yield
    end
    def each_twice
      yield 1
      yield 2
    end
  end
  class Child < Parent
    def run
      super { "from-child" }
    end
    def each_twice
      super { |v| puts "got #{v}" }
    end
  end
  puts Child.new.run
  Child.new.each_twice
end
