# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a per object mixin copies the method table so super and" do
  # `super` from a method mixed in through plain `obj.extend(M)`, or
  # through the `class << obj; prepend M` spelling, must resume in the
  # receiver class's own definition, and the mixed-in method must
  # outrank the class's own method even for a statically-bound call
  # site.

  module Loud
    def speak
      "LOUD(" + super + ")"
    end
  end

  class Speaker
    def speak
      "plain"
    end
  end

  # (1) `super` from an extended module.
  a = Speaker.new
  a.extend(Loud)
  p a.speak

  # (2) the extended module outranking the class's own method.
  b = Speaker.new
  b.extend(Loud)
  p b.speak

  # The same two through the `class << obj` spelling.
  c = Speaker.new
  class << c
    prepend Loud
  end
  p c.speak

  # An extend that ADDS a name (rather than overriding one) already works, and is
  # what the corpus actually needs.
  module Extra
    def extra
      "extra"
    end
  end

  d = Speaker.new
  d.extend(Extra)
  p [d.extra, d.speak, Speaker.new.respond_to?(:extra)]
end

part "class methods are inherited by a subclass with no" do
  class Base
    def self.bump
      1
    end
  end
  class Sub < Base
  end
  puts Sub.bump
end

part "extend and include can be combined on the same class" do
  module Ext
    def helper(x)
      x + 1
    end
  end
  module Inc
    def instance_helper
      "inc"
    end
  end
  class Both
    extend Ext
    include Inc
  end
  puts Both.helper(9)
  puts Both.new.instance_helper
end

part "extend class with user module makes class methods" do
  module Greeter
    def hello; "hello from #{name}"; end
  end
  class Widget
    def self.name; "Widget"; end
    extend Greeter
  end
  # And the runtime call form on a plain class:
  class Gadget; end
  module M; def tag; "tagged"; end; end
  Gadget.extend(M)
  puts Widget.hello
  puts Gadget.tag
end

part "extend layers its first module nearest" do
  # `obj.extend(A, B)` layered B nearest the object, where CRuby layers A.
  #
  # CRuby's `rb_obj_extend` (`object.c`) walks its arguments BACKWARDS -- `argc-1`
  # down to `0` -- and each `extend` inserts above the one before it, so the
  # FIRST argument ends up closest. zr's `Kernel#extend` walked forwards, which
  # reverses the chain, and with it which module wins a name both define.
  #
  # `Module#include(A, B)` has the same backwards rule and was already right;
  # only the object-side `extend` walked the wrong way.

  module A1
    def who = :a
    def only_a = :only_a
  end
  module B1
    def who = :b
    def only_b = :only_b
  end

  o = Object.new.extend(A1, B1)
  p o.singleton_class.ancestors[1, 2].map(&:to_s)
  p o.who
  p [o.only_a, o.only_b]

  class K; end
  K.extend(A1, B1)
  p K.singleton_class.ancestors[1, 2].map(&:to_s)
  p K.who

  # Two separate calls layer in call order: the LATER one wins.
  q = Object.new
  q.extend(A1)
  q.extend(B1)
  p q.singleton_class.ancestors[1, 2].map(&:to_s)
  p q.who

  # `include` was already right, and stays right.
  class M1
    include A1, B1
  end
  p M1.ancestors[1, 2].map(&:to_s)
  p M1.new.who
end

part "extend module singleton alias" do
  class Win
    class << self
      attr_reader :shown
      attr_accessor :title
      alias_method :shown?, :shown
    end

    module ClassMethods
      def check
        shown? ? "yes" : "no"
      end

      def named
        title.nil? ? "(none)" : title
      end
    end
    extend ClassMethods
  end

  p Win.check
  p Win.named
  Win.title = "hello"
  p Win.named
  p Win.shown?
  p Win.title
end
