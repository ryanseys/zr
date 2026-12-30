# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "inheritance super chain" do
  class Animal
    def speak
      puts :generic
    end
  end

  class Dog < Animal
    def speak
      super
      puts :woof
    end
  end

  Dog.new.speak
end

part "inherited factory cmethod site" do
  class Base
    def self.build
      rec = new
      yield rec
      rec
    end
  end
  class Keystore < Base
    def key=(v); @key = v; end
    def key; @key; end
    def self.upsert(k)
      build do |kv|
        kv.key = k
      end
    end
  end
  puts Keystore.upsert("traffic").key

  class Base2
    def self.build
      rec = new
      yield rec if block_given?
      rec
    end
    def self.direct
      build { |r| r.tag }
    end
    def tag; "base"; end
  end
  class Mid2 < Base2
    def tag; "mid"; end
  end
  class Leaf2 < Mid2
    def name=(v); @name = v; end
    def name; @name; end
    def self.upsert(k)
      self.build do |kv|
        kv.name = k
      end
    end
  end
  p Base2.direct.tag
  p Leaf2.upsert("x").name
  mid = Mid2.build { |r| r.tag }
  p mid.tag
end

part "inherited initialize default arg" do
  class A
    def some_virtual_method
      1
    end
  end

  class B < A
    def initialize(arg = some_virtual_method)
      @arg = arg
    end
    def arg; @arg; end
  end

  class C < B
  end

  p C.new.arg
  p B.new.arg
  p C.new(7).arg
end

part "super with empty parens passes no arguments" do
  # `super()` and bare `super` mean OPPOSITE things: the parens form
  # passes nothing, so the parent's optional takes its default.

  class G
    def greet(name = "anon")
      "hi #{name}"
    end
  end

  class H < G
    def greet(name)
      super() + "!"
    end
  end

  puts H.new.greet("bob")
end
