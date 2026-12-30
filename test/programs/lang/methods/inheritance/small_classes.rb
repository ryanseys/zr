# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a class method with a default argument takes a call that" do
  # A `def self.m` with a default argument accepts a call that omits
  # it, on a module and on a class.

  # Module form.
  module M
    def self.greet(name, msg = "default")
      name + "/" + msg
    end
  end

  puts M.greet("a")            # a/default
  puts M.greet("a", "world")   # a/world

  # Class form.
  class C
    def self.greet(name, msg = "fromcls")
      name + "/" + msg
    end
  end

  puts C.greet("b")            # b/fromcls
  puts C.greet("b", "explicit")  # b/explicit

  # A subclass inherits the class method and its default.
  class Sub < C
  end

  puts Sub.greet("c")          # c/fromcls
end

part "bare super in a define method block is refused" do
  class P; def x(*a) = a; end

  class Q < P
    def self.make(a) = define_method(:x) { super }
    make(1)
  end
  begin
    p Q.new.x
  rescue => e
    p e.class, e.message
  end

  class R < P
    def self.make(a) = define_method(:x) { |*| super }
    make(1)
  end
  begin
    p R.new.x(5)
  rescue => e
    p e.class, e.message
  end

  class V < P
    define_method(:x) { super }
  end
  begin
    p V.new.x
  rescue => e
    p e.class, e.message
  end

  # A block of a def keeps the def's arguments.
  class S < P
    def x(a) = [1].map { super }
  end
  p S.new.x(7)

  class U < P
    def x(a)
      pr = proc { super }
      pr.call
    end
  end
  p U.new.x(9)

  class T < P
    define_method(:x) { |a| super(a, 2) }
  end
  p T.new.x(3)
end

part "extend pulls in module instance methods as class methods" do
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

part "module method defined accepts the inherit flag" do
  class Foo; def bar; end; end
  p Foo.method_defined?(:bar)
  p Foo.method_defined?(:bar, true)
  p Foo.method_defined?(:nope, false)
end

part "super from an override reaches an included module method" do
  module Tagged
    def tag
      "base(#{super})"
    end
  end
  class Widget
    include Tagged
    def tag
      "widget"
    end
  end
  puts Widget.new.tag
end
