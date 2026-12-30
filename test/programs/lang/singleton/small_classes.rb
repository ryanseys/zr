# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a class s singleton class is uninitialized for new and" do
  # Class#new and #allocate on a singleton class raise TypeError. A class's
  # own singleton class is never initialized, so it raises that first; the
  # singleton class of any other object is a singleton class.
  def attempt(label)
    yield
  rescue TypeError, NoMethodError => e
    puts "#{label}: #{e.class}: #{e.message}"
  end

  object_class = Object.new.singleton_class
  class_class = Class.new.singleton_class
  attempt("object new") { object_class.new }
  attempt("object allocate") { object_class.allocate }
  attempt("string allocate") { "s".singleton_class.allocate }
  attempt("class new") { class_class.new }
  attempt("class allocate") { class_class.allocate }
  attempt("String's") { String.singleton_class.allocate }
  attempt("twice") { class_class.singleton_class.allocate }
  attempt("bound new") { Class.instance_method(:new).bind_call(class_class) }
  attempt("module's") { Kernel.singleton_class.allocate }
end

part "a module that defines self name answers it and one that" do
  module Foo
    def self.name
      "custom"
    end
  end
  puts Foo.name

  module Bar
    def self.to_s
      "bar-to-s"
    end

    def self.describe
      "#{to_s}/#{name}"
    end
  end
  puts Bar.to_s
  puts Bar.name
  puts Bar.describe

  class Baz
    def self.name
      "baz-name"
    end

    def self.own
      name
    end
  end
  puts Baz.name
  puts Baz.own

  class Plain
  end
  puts Plain.name
end

part "an attr accessor in a singleton class body reads from a" do
  module Config
    class << self
      attr_accessor :env_slot
    end
    def self.fetch
      v = env_slot
      v.nil? ? "default" : v
    end
  end
  p Config.fetch
  Config.env_slot = "production"
  p Config.fetch

  class Settings
    class << self
      attr_accessor :level, :tier
    end
    def self.summary
      "#{level} / #{tier}"
    end
  end
  Settings.level = 3
  Settings.tier = "prod"
  puts Settings.summary

  # a bare local assignment stays a local
  class Mix
    class << self
      attr_accessor :slot
    end
    def self.compute
      slot = 99
      slot
    end
  end
  p Mix.compute
end

part "class methods take the full param shapes" do
  class P
    def self.m(a, b = 2, *rest, k: 9, **kw, &blk)
      [a, b, rest, k, kw, blk ? blk.call : nil]
    end
  end
  p P.m(1)
  p P.m(1, 3, 4, 5, k: 0, z: 1) { "blk" }
end

part "class shift self defines multiple class methods at once" do
  class MathUtils
    class << self
      def square(x)
        x * x
      end
      def cube(x)
        x * x * x
      end
    end
  end
  puts MathUtils.square(4)
  puts MathUtils.cube(3)
end

part "class singleton class p" do
  class C; end
  module M; end
  p C.singleton_class?
  p M.singleton_class?
end

part "immediate singleton class" do
  p nil.singleton_class
  p true.singleton_class
  p false.singleton_class
  begin
    1.singleton_class
  rescue TypeError => e
    p e.class
  end
end

part "nested singleton bodys constant is hoisted" do
  # zr hoists a `class << self` body's constant one level out, unchanged
  # since the surrogate was first minted.
  # A NESTED `class << self` body's constant hoists the same one level: ruby
  # homes it on `K.singleton_class.singleton_class`, zr on
  # `K.singleton_class`.
  #
  # The property that carries the corpus is unaffected: the `def` beside it
  # still reads it by bare name, because both live on the same class either way.
  class K
    class << self
      class << self
        SUFFIX = "!"
        def shout(s) = s + SUFFIX
      end
    end
  end
  p K.singleton_class.shout("hi")
  p K.singleton_class.singleton_class.const_defined?(:SUFFIX)
  p K.singleton_class.const_defined?(:SUFFIX)
end

part "top level def reachable from instance and class methods" do
  def helper(x)
    x + 1
  end
  class Widget
    def go
      helper(4)
    end
    def self.direct
      helper(10)
    end
  end
  puts Widget.new.go
  puts Widget.direct
end
