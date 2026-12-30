# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a block inside a class method reads the class level x" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- class-level @x from inside a block -------------------------------------
  # The block captures `self` as the class object, so the ivar has to resolve
  # to the same storage the direct path uses.
  class Collect
    @seen = []
    def self.run
      [1, 2, 3].each { |i| @seen << i * 10 }
      @seen
    end
  end
  p Collect.run
end

part "a class body built at run time reads and writes its own" do
  # `class Adapter < parent` with a LOCAL superclass has no compile-time class to
  # lay out, so zr builds it with `Class.new(parent) { ... }`. A block is not a
  # class body in two ways ruby cares about, and zr gives class-body behavior for both:
  #
  #   * a block SHARES the enclosing local scope, where a class body has its own;
  #   * a block opens no cref, so `@@v` in one raises "class variable access from
  #     toplevel".
  #
  # sidekiq's ActiveJob adapter is built exactly this way and hits both at once.

  class AbstractAdapter
    def kind = :abstract
  end

  parent = AbstractAdapter
  callback = :OUTER_UNTOUCHED

  class Adapter < parent
    @@stopping = false

    # A body local, read from two nested blocks. Sharing the enclosing scope
    # would have clobbered the `callback` above.
    callback = -> { @@stopping = true }

    [1].each { |_| [2].each { |_| callback.call } }

    def self.stopping? = @@stopping

    def self.stop! = @@stopping = true
  end

  p Adapter.stopping?
  p callback
  p [Adapter.new.kind, Adapter.superclass]
end

part "a class method takes every parameter shape a method takes" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- full parameter shapes on a class method --------------------------------
  class Sig
    def self.m(a, b = 2, *rest, k: 9, **kw, &blk)
      [a, b, rest, k, kw, blk ? blk.call : nil]
    end
  end
  p Sig.m(1)
  p Sig.m(1, 3, 4, 5, k: 0, z: 1) { "blk" }
end

part "a class x and an instance x of one name are different" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- a class @x and an instance @x are different slots ----------------------
  # `def self.x` and `def x` are two namespaces in Ruby, and their `@x`s name
  # two different objects' storage.
  class Dual
    @x = "class-level"
    def initialize
      @x = "instance-level"
    end
    def self.x = @x
    def x = @x
  end
  p [Dual.x, Dual.new.x]
end

part "a copy of an uninitialized class stays uninitialized" do
  # A dup or clone of a class from Class.allocate is not initialized: it
  # cannot make instances until its own `initialize` gives it a superclass,
  # and it then allocates as that superclass does (rb_mod_init_copy).
  [-> { Class.allocate.dup.new }, -> { Class.allocate.clone.new }, -> { Class.allocate.new },
   -> { c = Class.allocate; c.singleton_class; c.dup.new },
   -> { Class.allocate.dup.superclass }, -> { Class.allocate.dup.allocate },
   -> { d = Class.allocate.dup; d.send(:initialize); d.new.class == d },
   -> { Class.new.dup.new.class.class },
   -> { c = Class.allocate; c.send(:initialize); [c.superclass, c.new.class == c] },
   -> { c = Class.allocate; c.send(:initialize, Array); [c.superclass, c.new.class == c, c.new.to_a] },
   -> { c = Class.allocate.dup; c.send(:initialize, String); [c.superclass, c.new("x"), c.new("y").class == c] },
   -> { c = Class.allocate.clone; c.send(:initialize, Hash); c.new.merge(a: 1) },
   -> { c = Class.allocate.dup; c.send(:initialize, Integer); c.new },
   -> { c = Class.allocate.dup; c.send(:initialize); c.send(:initialize) },
   -> { c = Class.allocate.dup.dup; c.send(:initialize, Array) { def hi = size }; c.new([1, 2]).hi },
   -> { Class.new(String).dup.new("s") + "t" },
   -> { c = Class.allocate; c.send(:initialize) { def hi = 1 }; c.new.hi }].each do |f|
    p f.call
  rescue => e
    p [e.class, e.message.sub(/0x\h+/, "XX")]
  end
end

part "a module body carries its own x the same way" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- module-level state -----------------------------------------------------
  module Counter
    @n = 0
    def self.bump = @n += 1
    def self.n = @n
  end
  Counter.bump
  Counter.bump
  p Counter.n
end

part "an implicit self call in a class method resolves against" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- an implicit-self call resolves against the RECEIVER --------------------
  # `new` and `name` below are sends to `self`, and `self` is whichever class
  # was called -- not the one whose body the method was written in.
  class Shape
    def self.build = new
    def self.label = "a #{name}"
  end
  class Circle < Shape; end

  p Shape.build.class
  p Circle.build.class               # Circle, not Shape
  p Circle.label

  module Greeter
    def greet = "hello from #{name}"
  end
  class English
    extend Greeter
  end
  p English.greet                    # names English, not Greeter
end

part "an x written in a class body belongs to the class object" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- @x on the class object -------------------------------------------------
  # A bare `@x = ...` in a class body seeds it; `def self.x` reads it.
  class Registry
    @items = []
    @count = 0

    def self.add(x)
      @items << x
      @count += 1
      self          # so calls chain
    end

    def self.items = @items
    def self.count = @count
  end

  Registry.add("a").add("b").add("c")
  p Registry.items
  p Registry.count

  # Reading one never written is nil -- no NameError (that's `@@x`'s rule, not
  # this one).
  class Quiet
    def self.probe = @never_written
  end
  p Quiet.probe
end

part "case when with class candidates checks instance ancestry" do
  # `Module#===` is real Ruby's instance-of check, so `when Integer` works.

  class Widget
  end

  [5, "s", Widget.new, nil].each do |v|
    case v
    when Integer then puts "int"
    when String then puts "str"
    when Widget then puts "widget"
    else puts "other"
    end
  end
end

part "class case eq" do
  class Animal; end
  class Dog < Animal; end
  class Cat; end
  d = Dog.new
  p(Animal === d)
  p(Cat === d)
  p(Dog === d)
  p(Comparable === 5)
end

part "class defines its own new" do
  # `def self.new` is an ordinary class method: `.new` dispatches to it, and its
  # `super` reaches `Class#new`'s allocate-then-`initialize`. rubygems'
  # `Gem::Package::TarWriter` uses the shape to offer a block form that closes.
  class Writer
    def self.new(io)
      w = super
      return w unless block_given?
      begin
        yield w
      ensure
        w.close
      end
      nil
    end

    def initialize(io) = @io = io
    attr_reader :io
    def close = @io = :closed
  end

  p Writer.new(:handle).io
  p(Writer.new(:handle) { |w| p w.io })

  # A subclass inherits the wrapper, and `super` still lands on the allocator.
  class Sub < Writer
    def initialize(io)
      super
      @extra = true
    end
    attr_reader :extra
  end
  s = Sub.new(:sub)
  p [s.class, s.io, s.extra]
  p(Sub.new(:sub) { |w| p w.class })

  # `self.new` may answer something that isn't an instance at all.
  class Maker
    def self.new(*) = :not_an_instance
  end
  p Maker.new
  p Maker.new(1, 2)

  # A block handed to a plain `.new` whose `initialize` ignores it is no error.
  class Plain
    def initialize(v) = @v = v
    attr_reader :v
  end
  p(Plain.new(7) { raise "never called" }.v)
end

part "class phase2 name eq" do
  # `.name`, `.inspect`, `.==`, `.!=`, `.eql?` on a Class value:
  #
  #   - `.name` / `.inspect` give the bare class name, like `.to_s`.
  #   - `.==` / `.eql?` compare the class, and `.!=` is the negation.
  #
  # Coverage:
  #   - .name / .inspect on a class literal and through obj.class.
  #   - == / != / eql? between class literals, mixing with subclass,
  #     and through obj.class chains.
  #   - .class on a subclass instance gives the subclass.

  class Row
    attr_accessor :id
    def initialize
      @id = 0
    end
  end

  class Article < Row
  end

  # Direct class literal.
  puts Row.name                 # Row
  puts Article.inspect          # Article

  # Through obj.class.
  r = Row.new
  a = Article.new
  puts r.class.name             # Row
  puts a.class.inspect          # Article

  # Equality / inequality / eql?
  puts (Row == Row).to_s        # true
  puts (Row == Article).to_s    # false
  puts (Row != Article).to_s    # true
  puts (Row != Row).to_s        # false
  puts Row.eql?(Row).to_s       # true
  puts Row.eql?(Article).to_s   # false

  # Through obj.class chains.
  puts (r.class == Row).to_s            # true
  puts (r.class == Article).to_s        # false
  puts (a.class != Row).to_s            # true
  puts (a.class == Article).to_s        # true
  puts r.class.eql?(Row).to_s           # true
end

part "class self declares the readers for a class level x" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- `class << self` -- the idiomatic declaration ---------------------------
  # `attr_accessor` there generates `def self.handler; @handler; end`, so it is
  # class-level ivars all the way down.
  module Plugin
    class << self
      attr_accessor :handler
      attr_reader :registered

      def register(h)
        @registered ||= []
        @registered << h
        self.handler = h
      end
    end
  end

  Plugin.register("first")
  Plugin.register("second")
  p Plugin.handler
  p Plugin.registered
end

part "class superclass" do
  class A
  end

  class B < A
  end

  class C
    def foo
      1
    end
  end

  puts A.superclass
  puts B.superclass
  puts C.superclass
end

part "defined classifies syntactic form" do
  x = 5
  puts(defined?(x))
  puts(defined?(1 + 1))

  class Foo
    def check
      @bar = 1
      puts(defined?(@bar))
    end
  end
  Foo.new.check
end

part "initialize dup and initialize clone are private in a class" do
  # initialize_dup and initialize_clone are private wherever the class
  # body is, as initialize and initialize_copy are.
  [1].each do
    class Copied
      def initialize_dup(other) = super
      def initialize_clone(other, freeze: nil) = super
    end
  end
  p [Copied.private_method_defined?(:initialize_dup), Copied.private_method_defined?(:initialize_clone)]
end

part "instance variable get and its siblings reach a class" do
  # Class-level state: `self` inside a class method, and the instance
  # variables of the CLASS OBJECT itself.
  #
  # The one rule everything here follows from: in a class method (or a class
  # body), `self` is the class object. So `@x` there is that object's own ivar
  # -- a different thing from both `@@x` and an instance's `@x` -- and an
  # implicit-self call is a send to whichever class was actually called.

  # --- reflection over a class object's ivars ---------------------------------
  class Reflect
    @a = 1
  end
  p Reflect.instance_variable_get(:@a)
  p Reflect.instance_variable_get("@a")     # a String name works too
  p Reflect.instance_variable_get(:@absent) # nil, not an error
  p Reflect.instance_variable_set(:@b, 2)   # answers the VALUE
  p Reflect.instance_variables
  p Reflect.instance_variable_defined?(:@a)
  p Reflect.instance_variable_defined?(:@absent)

  begin
    Reflect.instance_variable_get(:a)       # no leading @
  rescue NameError => e
    puts "NameError: #{e.message}"
  end
end

part "interpolating a string built by string new and prints its" do
  # String interpolation of a method that returns a String built by
  # `String.new` + `<<` prints the text of the string. The shape comes from
  # the roundhouse view code, which turns `io << x; io << y` runs into
  # `io << "...#{y}..."`.

  module M
    def self.make
      s = String.new
      s << "hello"
      s
    end
  end

  puts "[#{M.make}]"
end

part "nested classes reopen through both definition forms" do
  module Store
    class Item
      def tag
        "tagged"
      end
    end
  end

  module Store
    class Item
      def more
        "reopened nested"
      end
    end
  end

  class Store::Item
    def qual
      "qualified reopen"
    end
  end

  i = Store::Item.new
  puts i.tag
  puts i.more
  puts i.qual
end

part "new on a class with no initialize rejects arguments" do
  # `Object#initialize` takes none, so passing any is an ArgumentError --
  # it was silently DROPPING them and constructing happily. Rescuable and
  # raised at runtime (plan G1), covering both the static `.new` path and
  # the dynamic one through a class-valued variable.

  class Bare; end
  begin
    Bare.new(1, 2)
  rescue ArgumentError => e
    puts "ArgumentError: #{e.message}"
  end
  k = Bare
  begin
    k.new(9)
  rescue ArgumentError => e
    puts "dyn: #{e.message}"
  end
  p Bare.new.class
end

part "poly join value type receiver" do
  # `v.join(", ")` on a value of unknown type calls the user class's own
  # `join` when v is a P, and Array#join when v is an Array.
  #
  # Nothing here passes a P to `show`: a small class with no mutator is
  # a special case, and the example must keep P that way.

  class P
    def initialize(b)
      @b = b
    end

    def join(part)
      P.new(@b + "/" + part)
    end

    def to_s
      @b
    end
  end

  def show(v)
    v.join(", ")
  end

  puts show([1, 2])
  puts show(["a", "b"])
  puts P.new("x").join("y").to_s
end

part "user negation methods" do
  class Neg
    def initialize(b); @b = b; end
    def !; !@b; end
    def !=(o); "custom-ne"; end
  end
  p(!Neg.new(false))
  p(Neg.new(true) != Neg.new(true))
end
