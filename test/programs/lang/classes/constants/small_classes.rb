# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "bare constant still falls back to the top level from" do
  MAX_ITEMS = 5
  class Config
    LIMIT = 3
    def show
      puts LIMIT
      puts MAX_ITEMS
    end
  end
  Config.new.show
end

part "class allocate builtin var" do
  # Class#allocate on builtin classes yields the class's empty value, and a
  # variable-held class (builtin or user) dispatches like the constant.
  # A user allocate skips initialize.
  p String.allocate
  p Array.allocate
  p Hash.allocate
  class Widget
    def initialize; @x = 1; end
  end
  w = Widget
  p w.allocate.class
  s = String
  p s.allocate
  p Widget.allocate.class
end

part "class const defined" do
  # Class#const_defined? answers at compile time from the flat constant/class
  # registry (the same namespace a constant read resolves against).
  class Foo
    CONST = 1
  end
  o = Foo.new
  p o.class.const_defined?(:CONST)
  p o.class.const_defined?(:NOPE)
  p Foo.const_defined?(:CONST)
  p Foo.const_defined?("CONST")
  p Foo.const_defined?(:Foo)
end

part "class constant path read" do
  # `ClassName::CONST` reads a class-scoped constant from outside the class.

  class User
    MAX_NAME_LENGTH = 20
  end

  puts User::MAX_NAME_LENGTH    # 20

  # Mixed reads: class const, module const, top-level const all
  # accessible via the same path forms.
  TOP = 1

  module Site
    ROOT = 2

    class Page
      LIMIT = 3
    end
  end

  puts TOP                      # 1
  puts Site::ROOT               # 2
  puts Site::Page::LIMIT        # 3
end

part "class var builtin new" do
  # A local statically holding one builtin class constant dispatches like the
  # constant itself.
  k = Array
  p k.new(3, 0)
  h = Hash
  p h.new(9)[:missing]
  s = String
  p s.new("ab")
  k2 = Integer
  p k2.name
end

part "constants resolve through the superclass chain" do
  class Base2
    LIMIT = 5
  end

  class Sub2 < Base2
    def l
      LIMIT
    end
  end

  puts Sub2.new.l
end

part "nested classes define dispatch and resolve lexical" do
  module Store
    DEFAULT = 10

    class Item
      def price
        DEFAULT
      end
    end

    class Errors
      class NotFound
        def msg
          "not found"
        end
      end
    end
  end

  puts Store::Item.new.price
  puts Store::Errors::NotFound.new.msg
  puts Store::DEFAULT
end

part "top level scoped constant names the builtin class" do
  # `::Integer` (and other `::Name` top-level anchors) resolve to the builtin
  # class in every position: is_a?/kind_of?/instance_of? arguments, `===`
  # receivers, and as a first-class Class value.

  p 5.is_a?(::Integer)
  p "x".is_a?(::String)
  p 3.14.kind_of?(::Numeric)
  p 5.instance_of?(::Integer)
  p(::Integer === 7)
  p(::String === "a")
  p ::Integer
  p ::Array.new(2, 0)
end
