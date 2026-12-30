# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a hash default block runs for a missing key and not for a" do
  h = Hash.new { |hash, key| "missing: #{key}" }
  puts h[:a]
  puts h[:b]
  h[:c] = "set"
  puts h[:c]
  puts h[:d]

  counts = Hash.new { |hsh, k| 0 }
  counts[:x] = 5
  puts counts[:x]
  puts counts[:y]

  d = Hash.new { |hsh, key| key.to_s.length }
  puts d["hello"]
  puts d["hi"]
end

part "allocate on a value class" do
  # `Class#allocate` on a value class -- the gap this promotes.
  #
  # Only 2 of zr's 98 native classes declared a blank value, so `Regexp`,
  # `Mutex` and `Queue` all refused where ruby allocates, and `MatchData` gave
  # the wrong refusal (`TypeError` for a name ruby `undef`s, which is a
  # `NoMethodError`). Every row here now matches ruby.
  #
  # The blank Regexp is the interesting one: it is UNINITIALIZED rather than
  # empty, so `#source` refuses. A blank that quietly answered `""` would be
  # a pattern matching everything -- a wrong answer, not a missing one.

  def t(l); r=(begin; yield.inspect; rescue Exception=>e; "#{e.class}: #{e.message}"; end); puts format("%-22s %s", l, r); end
  t("Regexp.allocate")   { Regexp.allocate.class }
  t("Regexp source")     { Regexp.allocate.source }
  t("Mutex.allocate")    { Mutex.allocate.class }
  t("Queue.allocate")    { Queue.allocate.class }
  t("Proc.allocate")     { Proc.allocate.class }
  t("MatchData.allocate"){ MatchData.allocate.class }
  t("String.allocate")   { String.allocate }
  t("Array.allocate")    { Array.allocate }
  t("Hash.allocate")     { Hash.allocate }
  t("Time.allocate")     { Time.allocate.class }
end

part "class const as value" do
  # A class constant referenced as a value (not as the receiver of
  # `.new` / a class method call) is a Class object:
  #
  #   c = Row
  #   puts c.to_s   # Row
  #
  # The Class value goes through a local, and through an ivar.
  #
  # Other examples check the rest of the Class surface:
  #   - `.name` / `.inspect` / `.==` / `.!=` on Class values.
  #   - Module distinction (Module vs Class kind).
  #   - Dispatch through a Class-typed local (`c.new(...)`).
  #   - is_a?(Klass-typed-variable), case/when on Class values.
  #   - Ancestors / .superclass / `.<` / `.<=`.

  class Row
    attr_accessor :x
  end

  class Article < Row
  end

  # Local assignment from a class constant.
  c = Row
  puts c.to_s                   # Row

  # Same shape with a subclass.
  d = Article
  puts d.to_s                   # Article

  # Store a Class value in an ivar and read it back through an
  # instance method.
  class Holder
    attr_accessor :klass
  end

  h = Holder.new
  h.klass = Row
  puts h.klass.to_s             # Row
  h.klass = Article
  puts h.klass.to_s             # Article
end

part "class hierarchy" do
  # Class hierarchy of user classes: .superclass, .ancestors, and
  # `<` / `<=`. Modules, dynamic is_a? and case-when on Class are
  # in other examples; this one stays on user-class inheritance.

  class A
  end

  class B < A
  end

  class C < B
  end

  # .superclass goes up one step.
  puts B.superclass.to_s  # => A
  puts C.superclass.to_s  # => B
  # A's superclass is Object per CRuby.
  puts A.superclass == Object ? "A-root-ok" : "A-root-bad"

  # .ancestors returns an Array of Class and Module values. Iterate
  # and concatenate the names.
  def names_of(arr)
    out = ""
    arr.each do |klass|
      out += "," unless out.length == 0
      out += klass.to_s
    end
    out
  end

  puts names_of(C.ancestors)  # => "C,B,A,Object,Kernel,BasicObject"
  puts names_of(A.ancestors)  # => "A,Object,Kernel,BasicObject"

  # `<` / `<=` -- proper / non-proper subclass.
  puts (C < A) ? "C<A" : "C!<A"
  puts (C <= A) ? "C<=A" : "C!<=A"
  puts (A < A) ? "A<A" : "A!<A"
  puts (A <= A) ? "A<=A" : "A!<=A"
  puts (A < C) ? "A<C" : "A!<C"
end

part "class hierarchy builtin" do
  # Built-in classes (Integer, String, Array, ...) as Class values.
  #
  # Coverage:
  #   - Built-in class const in value position: Integer.to_s ->
  #     "Integer".
  #   - Built-in class hierarchy: Integer < Numeric, Integer <=
  #     Object, Integer < Comparable (transitive via include).
  #   - `obj.is_a?(klass)` where obj is a primitive value and klass
  #     is a local that holds a Class.

  puts Integer.to_s            # Integer
  puts Float.to_s              # Float
  puts String.to_s             # String
  puts Array.to_s              # Array

  # Hierarchy queries on built-in classes.
  puts (Integer < Numeric) ? "int<num" : "int!<num"     # int<num
  puts (Integer <= Object) ? "int<=obj" : "int!<=obj"   # int<=obj
  puts (Integer < Comparable) ? "int<cmp" : "int!<cmp"  # int<cmp (via Numeric)
  puts (Float < Numeric) ? "flt<num" : "flt!<num"       # flt<num
  puts (String < Object) ? "str<obj" : "str!<obj"       # str<obj

  # Dynamic is_a?(klass) where klass is a Class-typed local pointing
  # at a built-in. The receiver is a primitive value.
  def check(obj, klass)
    obj.is_a?(klass)
  end

  int_klass = Integer
  str_klass = String
  num_klass = Numeric

  puts check(5, int_klass)     ? "5-int"  : "5-notint"      # 5-int
  puts check(5, str_klass)     ? "5-str"  : "5-notstr"      # 5-notstr
  puts check(5, num_klass)     ? "5-num"  : "5-notnum"      # 5-num
  puts check("hi", str_klass)  ? "hi-str" : "hi-notstr"     # hi-str
  puts check("hi", num_klass)  ? "hi-num" : "hi-notnum"     # hi-notnum
end

part "class name in cmeth" do
  # `Class#name` (and `self.name`) inside a `def self.X` body answers
  # the name of the class, a String. ActiveRecord uses it in its
  # `"#{name}.table_name must be overridden"` raise pattern.

  class Foo
    def self.who
      "I am #{name}"
    end
    def self.who_self
      "I am #{self.name}"
    end
  end

  class Bar
    def self.greet
      name + " says hi"
    end
  end

  puts Foo.who
  puts Foo.who_self
  puts Bar.greet
end

part "class name means what it means here" do
  # Whether a superclass NAME is a compile-time class or a constant holding one
  # minted at run time is a question about the site that spells it. Asking the
  # whole arena "is there a `class Error` anywhere" answers for every other site
  # too: citrus writes `module Citrus; class Error < StandardError`, toml-rb
  # writes `module TomlRB; Error = Class.new(StandardError)`, and with both
  # compiled in the second one's subclass was put on the static path, where
  # nothing defines `TomlRB::Error` at all.

  module Citrus
    class Error < StandardError; end
    class ParseError < Error; end
  end

  module TomlRB
    Error = Class.new(StandardError)
    ParseError = Class.new(Error)

    class ValueOverwriteError < Error
      def initialize(key)
        super("Key #{key.inspect} is defined more than once")
      end
    end
  end

  p TomlRB::ValueOverwriteError.new("k").message
  p TomlRB::ValueOverwriteError.superclass.equal?(TomlRB::Error)
  p TomlRB::ParseError.superclass.equal?(TomlRB::Error)
  p Citrus::ParseError.superclass.equal?(Citrus::Error)
  p TomlRB::Error.superclass
end

part "class value unified" do
  # .class yields a first-class (name-backed) Class value for every receiver
  # kind: it compares with ===/== semantics, stringifies via to_s, and a Class
  # scrutinee in when matches only Class/Module.
  p 1.class
  p "s".class
  p :sym.class
  p nil.class
  p [1].class
  p({}.class)
  p 1.class == Integer
  p "s".class.to_s
  r = case :symbol.class
      when Symbol then "bar"
      when String then "bar"
      else "foo"
      end
  p r
  x = [1, "a"]
  p x[0].class
  puts "cls: #{1.class}"
end

part "class var new arg" do
  class Point
    def initialize(x); @x = x; end
    def to_s; "P(#{@x})"; end
  end

  pt = Point
  p pt.new(7).to_s
end

part "def self inside class self is unreachable" do
  # A `def self.x` written INSIDE `class << self` defines a method on the
  # singleton's OWN singleton -- `K.singleton_class.x` -- and it is NOT a class
  # method of `K`.
  #
  # `class << self`'s body is retagged onto the enclosing class, so a plain `def`
  # there becomes a class method (see `zr-singleton-model`). Retagging a
  # `def self.x` the same way put it one level too low, which was two divergences
  # from one drop: `K.x` answered where ruby raises NoMethodError, and
  # `K.singleton_class.x` was undefined.
  #
  # The level it belongs to has no compile-time namespace in zr, and needs
  # none: a singleton class is an ordinary OBJECT at run time, so the def is a
  # per-object singleton method on it -- exactly what `class << obj` already
  # spells, through the same `define_singleton_method` lowering. `class << obj`
  # had the same hole and takes the same route.
  #
  # The wider sweep is `tests/singleton_chain_dispatch_sweep.rb`.

  class K
    class << self
      def hi = "class method"
      def self.meta = "meta"
    end
  end
  p K.hi
  begin
    p K.singleton_class.meta
  rescue NoMethodError => e
    p e.class.to_s
  end
end

part "nil value class union" do
  # `nil | W` where W would otherwise be a value-layout class: any nil
  # witness on a W-typed slot disqualifies the value layout (a by-value
  # struct has no nil), falling back to the pointer form whose NULL-nil
  # machinery narrows as usual. Each shape below was a miscompile
  # (`return 0` into a struct return) or would be.
  class W
    def initialize(v); @v = v; end
    def year; @v; end
  end

  # return nil | W
  def maybe(s)
    return nil if s.nil?
    W.new(70)
  end
  a = maybe("x")
  puts a.nil? ? "nil" : a.year.to_s
  puts maybe(nil).nil?

  # ternary arm nil
  def pick(f)
    f ? W.new(1) : nil
  end
  p pick(true).nil?
  p pick(false).nil?

  # local seeded nil then assigned
  w = nil
  w = W.new(3) if maybe("x")
  puts w.nil? ? "nil" : w.year.to_s

  # optional param defaulting nil
  def show(x = nil)
    x.nil? ? "none" : "got " + x.year.to_s
  end
  puts show
  puts show(W.new(9))
end

part "qualified class ruby name" do
  # A nested class whose leaf name is a builtin's is qualified internally
  # (`Brainfuck__Array`) so it cannot be mistaken for the builtin. Its
  # Ruby-visible name is still `Brainfuck::Array`, through every spelling.

  module Brainfuck
    class Array
      def self.bench_name
        name.to_s
      end
      def label
        self.class.name
      end
    end
  end

  p Brainfuck::Array.bench_name
  p Brainfuck::Array.new.label
  p Brainfuck::Array.name
end

part "qualified reopen keeps nesting" do
  # A class first seen through a compact `module A::B::C` definition still
  # resolves bare enclosing names from a NESTED reopen's body: CRuby's
  # nesting is per definition site, and the nested site carries the full
  # chain (rspec-core's formatters.rb opens `module RSpec::Core::Formatters`
  # compact while base_formatter.rb nests the same module around
  # `Formatters.register self`).
  module Outer
    module Core
    end
  end
  module Outer::Core::Fmt
    def self.register(k) = (@r ||= []) << k
    def self.registered = @r
  end
  module Outer
    module Core
      module Fmt
        class Base
          Fmt.register self.name
        end
      end
    end
  end
  p Outer::Core::Fmt.registered
end

part "visibility change in a reopened class" do
  # Visibility is positional: `private :name` in a REOPENED class body applies
  # from that point in program order, and calls made while the method was still
  # public succeed. zr's analyze folds visibility into one order-insensitive
  # table (the later `private` is visible to reflection from the start), and
  # compiled static call sites never re-check visibility at all -- so the
  # explicit-receiver call after the reopen still succeeds where ruby raises
  # NoMethodError.
  class Toggler
    def pub
      "pub"
    end
  end

  t = Toggler.new
  puts t.pub
  puts Toggler.public_method_defined?(:pub).inspect

  class Toggler
    private :pub
  end

  begin
    t.pub
  rescue NoMethodError => e
    puts "after reopen: #{e.class}"
  end
  puts Toggler.public_method_defined?(:pub).inspect
  puts Toggler.private_method_defined?(:pub).inspect
end
