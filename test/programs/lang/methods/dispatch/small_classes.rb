# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a method answering an object of its own class widens where" do
  # A call on a receiver of more than one class can reach a user method AND a
  # builtin one, so the call's result must hold what either one returns:
  # `Chain#join` answering a Chain gives the Chain, `def to_i = "seven"` gives
  # the String, and `def empty? = 0` gives 0 -- 0 is truthy in Ruby.
  #
  # A user method whose return agrees with the builtin keeps the concrete type.
  # This program walks the names one by one.

  class B_join
    def join(*p) = "seven"
  end

  def p_join(v)
    v.join("b")
  end

  # the reproduction: a method that answers an object of its own class, reached
  # through a widened receiver, with the receiver's own arm running (@asked is 1)
  class Chain
    def initialize(text)
      @text = text
      @asked = 0
    end

    attr_reader :asked

    def to_s = @text

    def join(*parts)
      @asked += 1
      parts.reduce(self) { |acc, part| Chain.new("#{acc}/#{part}") }
    end
  end

  def joined(value)
    value.join("b")
  end

  chain = Chain.new("/tmp")
  p "#{joined(chain)}"
  p chain.asked
  p joined(["x", "y"])
end

part "call op write poly recv" do
  # `recv.attr op= value` where the receiver is only known as a poly value
  # (doom: `sector.ceiling_height -= speed` on a sector pulled out of a hash).
  class Sector
    attr_accessor :height, :count, :name, :flags
    def initialize(height, count, name, flags)
      @height = height
      @count = count
      @name = name
      @flags = flags
    end
  end

  # widen: routing the instance through a hash value leaves the local poly-typed
  def pick(h)
    h[:sector]
  end

  # mixed int/float heights and int/nil flags widen those ivars themselves,
  # doom-style
  h = { sector: Sector.new(64.0, 3, "lift", 1), other: Sector.new(8, 1, "door", nil) }
  obj = pick(h)

  obj.height -= 1.5
  puts obj.height
  obj.count += 2
  puts obj.count
  obj.height *= 2
  puts obj.height
  obj.count *= 5
  puts obj.count
  obj.height /= 4.0
  puts obj.height
  obj.count -= 1
  puts obj.count
  obj.name += "!"
  puts obj.name
  # bitwise op on a widened (boxed) slot
  obj.flags |= 6
  puts obj.flags
  # string += with a poly rhs (mixed-value hash lookup)
  mix = { s: "?", n: 1 }
  obj.name += mix[:s]
  puts obj.name
  puts h[:sector].height
  puts h[:sector].count
  puts h[:sector].name
  puts h[:sector].flags
end

part "nil default param widens to poly" do
  # `def f(x = nil)` should keep nil observable at the no-arg call
  # site, even when other call sites supply a non-nullable scalar
  # (symbol / int / float / bool). `f()` gives nil to `x`, not the
  # zero value of the other call sites' type, so the `x.nil?` branch
  # runs.

  def f(x = nil)
    if x.nil?
      "branch: nil"
    else
      "branch: not-nil (#{x.to_s})"
    end
  end

  puts f()
  puts f(:foo)

  def g(n = nil)
    n.nil? ? "no-int" : "int=#{n.to_s}"
  end

  puts g()
  puts g(42)
end

part "operators on dynamic operands fall through to dispatch" do
  # Operators on operands that are not Int/Float fall through to dynamic
  # dispatch: String#+, and a user class's own operator method chained
  # through an intermediate value of unknown type (`a << 1` returns
  # self; the second `<<` dispatches dynamically).

  module Cat
    def self.concat2(a, b)
      a + b
    end
  end
  puts Cat.concat2("foo", "bar")
  class Acc
    def initialize
      @items = []
    end
    def <<(item)
      @items << item
      self
    end
    def size
      @items.length
    end
  end
  a = Acc.new
  a << 1 << 2 << 3
  puts a.size
end

part "poly dispatch inherited method" do
  # Parent defines a method, child inherits it.
  # Calling the method via a poly-typed parameter must dispatch
  # to the parent's method body for both parent and child instances.

  class A
    def x
      "from-x"
    end
  end

  class B < A
  end

  def call_x(e)
    e.x
  end

  puts call_x(A.new)
  puts call_x(B.new)
end

part "poly dispatch splat args" do
  # A *rest splat method on a receiver that may be one of several user classes
  # must collect the trailing call-site arguments into an Array, exactly like
  # a call on a receiver of one known class.
  class Rel
    def where(q, *args)
      "Rel[#{q}](#{args.inspect})"
    end
  end
  class Scope
    def where(q, *args)
      "Scope[#{q}](#{args.inspect})"
    end
  end

  [Rel.new, Scope.new].each do |o|
    puts o.where("id != ?")
    puts o.where("id != ?", 5)
    puts o.where("a = ? AND b = ?", 1, "two")
    puts o.where("mixed", :sym, 3.5, nil)
  end
end

part "poly dispatch yielding method" do
  # A polymorphic (untyped) receiver's method dispatch enumerates every user
  # class defining that method name. A class whose definition *yields* is inlined
  # at its call sites and never emitted as a standalone function, so the dispatch
  # must drop its `case` arm instead of calling an absent symbol (which would
  # dangle at link). Here `Cache#fetch` yields and is never the actual receiver;
  # `Flash#fetch` is a plain method. The poly receiver below (read out of an
  # array, so its static type is the top type) reaches a `fetch` dispatch that
  # enumerates both -- only the linkable arm may be emitted.
  class Cache
    def fetch(key, opts = {})
      yield
    end
  end

  class Flash
    def fetch(key, default = nil)
      default
    end
  end

  arr = []
  h = {}
  h["x"] = "1"
  arr << h
  sub = arr[0]
  puts sub.fetch("x", "0").to_s
  puts sub.fetch("absent", "default").to_s
end

part "poly face nilable param" do
  # A parameter that may also receive nil boxes its value, and the boxed face has
  # to answer the names the real class does: Hash#key, the Array#fill mutator, and
  # the two-argument String#index/#rindex.
  def hash_key(x) = x.key(1)
  def arr_fill(x) = x.fill(9)
  def str_index(x) = x.index("b", 2)
  def str_rindex(x) = x.rindex("b", 3)
  def str_index_miss(x) = x.index("z", 1)

  p hash_key(true ? { "a" => 1 } : nil)

  a = [1, 2, 3, 4]
  p arr_fill(true ? a : nil)
  p a   # fill mutates the receiver, not a copy

  p str_index(true ? "abcabc" : nil)
  p str_rindex(true ? "abcabc" : nil)
  p str_index_miss(true ? "abcabc" : nil)
end

part "poly predicate dispatch" do
  # all?/any?/none?/one? on a POLY receiver (a value the analyzer can only type
  # as poly, here a heterogeneous hash get) dispatch over the boxed array at
  # runtime instead of raising "undefined method for poly".
  h = { "nums" => [1, 2, 3], "label" => "x" }
  vals = h["nums"]
  p vals.all? { |v| !v.nil? }
  p vals.any? { |v| v.nil? }
  p vals.none? { |v| v.nil? }
  p vals.one? { |v| !v.nil? }
end

part "poly predicate method dispatch" do
  # all?/any?/none?/one? on a POLY receiver whose elements are used via a METHOD
  # DISPATCH (a struct element's reader) inside the block, not just a direct
  # predicate on the block param. `c.key` dispatches by the element's class --
  # the shape a real object list (e.g. a reconciler's child nodes) takes.
  class Item
    def initialize(k)
      @k = k
    end

    def key = @k
  end
  h = { "items" => [Item.new("a"), Item.new(nil)], "label" => "x" }
  items = h["items"]
  p items.all? { |c| !c.key.nil? }
  p items.any? { |c| c.key.nil? }
  p items.none? { |c| c.key.nil? }
  p items.one? { |c| c.key.nil? }
end

part "poly user each index" do
  # A blockless index enumerator call on a receiver of more than one class.
  # When a user class owns the name, the call runs the user method, with its
  # side effects. An Array receiver still answers an Enumerator.
  class Rows
    def initialize
      @seen = []
    end

    attr_reader :seen

    def each_index
      @seen.push(:ran)
      [7]
    end
  end

  def indices(v) = v.each_index

  r = Rows.new
  got = indices(r)
  p r.seen
  p got.to_a
  got.each { |x| p x }

  p indices([1, 2]).to_a
  p indices(["a", "b", "c"]).to_a

  class Pairs
    def each_with_index
      ["p"]
    end
  end

  def pairs(v) = v.each_with_index
  p pairs(Pairs.new).to_a
  p pairs([1, 2]).to_a

  # with no user class in sight the enumerators are what they were
  p [1, 2, 3].each_index.to_a
  p [1, 2].each_with_index.to_a
end

part "poly zero arg container reduction" do
  # `arr.sum` on a receiver only known at run time, where a USER class owns the
  # name too (`Node#sum`). The dispatch switch covers user classes only, so a
  # real Array fell through to the NoMethodError default.

  class Node
    def initialize(v)
      @v = v
    end

    def sum
      @v
    end
  end

  class Table
    attr_accessor :total, :lo, :hi
    def initialize(*args)
      if args.size == 1 && args[0].is_a?(Array)
        frequencies = args[0]
        @total = frequencies.sum
        @lo = frequencies.min
        @hi = frequencies.max
      else
        @total = 0
        @lo = 0
        @hi = 0
      end
    end
  end

  t = Table.new([3, 1, 2])
  p t.total
  p t.lo
  p t.hi
  p Table.new.total
  p Node.new(5).sum
end

part "top level def is callable from a class body and a class" do
  # `self` in a class body/class method is the CLASS OBJECT, so
  # implicit-self dispatch, such as calling a top-level `def`, must
  # resolve correctly against the class object itself.

  def helper(tag)
    "helped-#{tag}"
  end
  class AtBody
    RESULT = helper("body")
  end
  class Factory
    def self.build
      helper("class-method")
    end
  end
  puts AtBody::RESULT
  puts Factory.build
end

part "virtual dispatch void override empty base" do
  # Empty void base body, overridden in a subclass: the implicit-self call from
  # the base method must still reach the subclass override.
  class Base
    def run; validate; end
    def validate; end
  end
  class Sub < Base
    def validate; puts "sub-ran"; end
  end
  Sub.new.run
end
