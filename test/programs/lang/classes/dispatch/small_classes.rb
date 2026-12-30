# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "boxed arg int parameter" do
  # A value with no static type reaching a builtin parameter that takes an
  # Integer must be unboxed to that Integer. An empty array literal as a
  # parameter default is the shortest way to
  # produce one: the parameter has no element type, so a read of it answers the
  # polymorphic accessor's boxed value.
  def bytes_of(bytes: [])
    s = String.new("\xFF\xFF\xFF\xFF")
    4.times { |i| s.setbyte(i, bytes[i]) }
    s.bytes
  end
  p bytes_of(bytes: [1, 2, 3, 4])

  def string_ops(a: [])
    s = "hello world"
    [s.byteslice(a[0], a[1]),
     s.byteslice(a[0]),
     s.rindex("l", a[2]),
     s.split("o", a[1]),
     "ff".to_i(a[3])]
  end
  p string_ops(a: [1, 3, 8, 16])

  def array_ops(a: [])
    arr = [1, 2, 3, 4]
    combos = arr.combination(a[1]).to_a.length
    perms = arr.permutation(a[1]).to_a.length
    rot = [1, 2, 3].rotate!(a[0])
    dropped = [9, 8, 7].delete_at(a[0])
    [combos, perms, rot, dropped, arr.dig(a[0])]
  end
  p array_ops(a: [1, 2])

  def num_ops(a: [])
    [1234.round(a[0]), Integer.sqrt(a[1])]
  end
  p num_ops(a: [-2, 17])

  # A split with a limit inside a block form takes the same route.
  def split_limit(a: [])
    out = []
    "a,b,c,d".split(",", a[0]).each { |part| out << part }
    out
  end
  p split_limit(a: [2])
end

part "class basicobject superclass" do
  p BasicObject.superclass
  v = BasicObject.superclass; p v
  p BasicObject.superclass.nil?
  p Object.superclass
  p Object.superclass.nil?
  # nullable class value works through a variable-held receiver too
  w = BasicObject
  p w.superclass
  p w.superclass.nil?
  # and boxed into a container / walked up a user chain to the root
  p [Object.superclass, BasicObject.superclass]
  class A; end
  class B < A; end
  p B.superclass.superclass.superclass.superclass
end

part "kernel method answers a method that reports its name and" do
  # Kernel#method returns a Method object (not Integer 0). .class and
  # .name dispatch; for a top-level user method, .call works too.
  m = method(:puts)
  puts m.class
  puts m.name

  def dbl(x)
    x * 2
  end
  d = method(:dbl)
  puts d.class
  puts d.name
  puts d.call(21)
end

part "mega" do
  # Test megamorphic dispatch (3+ types)

  class Dog
    def speak; "Woof!"; end
    def name; "Dog"; end
  end

  class Cat
    def speak; "Meow!"; end
    def name; "Cat"; end
  end

  class Bird
    def speak; "Tweet!"; end
    def name; "Bird"; end
  end

  def make_noise(animal)
    puts animal.speak
  end

  make_noise(Dog.new)   # Woof!
  make_noise(Cat.new)   # Meow!
  make_noise(Bird.new)  # Tweet!

  # Also test with name method
  def identify(animal)
    puts animal.name
  end

  identify(Dog.new)   # Dog
  identify(Cat.new)   # Cat
  identify(Bird.new)  # Bird

  puts "done"
end

part "poly array eq all nil literal" do
  # `<mixed array> == [nil, nil, ...]` shape. The RHS literal is an
  # array of nils, not of zeros, and == compares elements. As in
  # CRuby, `Array.new(N) == [nil] * N` is true.
  p Array.new(3) == [nil, nil, nil]   # true
  p Array.new(0) == []                # true (empty arrays)
  p Array.new(2) == [nil, nil]        # true
  p Array.new(3) != [nil, nil, nil]   # false
end

part "poly builtin arm container read" do
  # A call on a receiver of unknown type, where a user class also defines the
  # method name. The builtin arm gives the builtin's own answer (here
  # Hash#values), and the user arm gives the user method's answer. It takes one
  # user definition to see it.
  class Flash
    def initialize
      @h = { "a" => "b" }
    end

    def values = @h.values
    def keys = @h.keys
    def to_a = @h.to_a
  end

  def vals(x) = x.values
  def ks(x) = x.keys
  def entries(x) = x.to_a

  p vals(Flash.new)
  p vals({ a: 1 })
  p ks(Flash.new)
  p ks({ "c" => 2 })
  p entries(Flash.new)
  p entries({ "c" => 2 })
end

part "poly class dispatch" do
  # `.class` on a value of unknown type gives its runtime class, for
  # each element of a heterogeneous array.
  a = [1, "hello", 2.0, :sym, nil, true, false]
  puts a[0].class
  puts a[1].class
  puts a[2].class
  puts a[3].class
  puts a[4].class
  puts a[5].class
  puts a[6].class
end

part "poly dispatch long class name" do
  # The boxed receiver's cast is built into a fixed buffer that both the call and
  # g_self read. At 64 bytes a long class name truncated
  # `(sp_Long... *)_t2.v.p` to `..._t2.v`, and the C build stopped on an
  # identifier that does not exist. snprintf truncates silently, so nothing said
  # so until the generated C would not compile.

  class PolyDispatchReceiverWithAnExceedinglyLongClassNameForTheBuffer
    def initialize(n)
      @n = n
    end

    def size
      @n
    end

    def process(x)
      x + @n
    end
  end

  class AnotherPolyDispatchReceiverWhoseNameIsAlsoWellPastSixtyFourBytes
    def size
      2
    end

    def process(x)
      x * 2
    end
  end

  def sized(v) = v.size
  def run(v, x) = v.process(x)

  p sized(PolyDispatchReceiverWithAnExceedinglyLongClassNameForTheBuffer.new(7))
  p sized(AnotherPolyDispatchReceiverWhoseNameIsAlsoWellPastSixtyFourBytes.new)
  p sized([1, 2, 3])
  p run(PolyDispatchReceiverWithAnExceedinglyLongClassNameForTheBuffer.new(3), 4)
  p run(AnotherPolyDispatchReceiverWhoseNameIsAlsoWellPastSixtyFourBytes.new, 4)
end

part "poly dispatch multilevel inheritance" do
  # Three-level inheritance (Base -> Child -> GrandChild) plus a
  # Sibling. All inherit #greet from Base without overriding it.
  # Calling via a poly-typed parameter must dispatch correctly for
  # every level in the chain.

  class Base
    def greet
      "hello"
    end
  end

  class Child < Base
  end

  class GrandChild < Child
  end

  class Sibling < Base
  end

  def call_greet(e)
    e.greet
  end

  puts call_greet(Base.new)
  puts call_greet(Child.new)
  puts call_greet(GrandChild.new)
  puts call_greet(Sibling.new)
end

part "poly int bitops auto unify" do
  # Same operator-site auto-unbox, but for bit operators (`<<`,
  # `>>`, `&`, `|`, `^`), with an Integer receiver and an argument
  # of unknown type.

  # Heterogeneous array of [user-class-with-[], Integer array] —
  # the outer `arr[i]` gives a value of unknown type, and `[j]` on
  # it also gives a value of unknown type.
  class Bits
    def [](i); [0xff, 0x0a, 0x10][i]; end
  end

  arr = [Bits.new, [0xff, 0x0a, 0x10]]

  # Each `arr[k][j]` is `int + poly` style: addr is int, the
  # heterogeneous dispatch result is statically poly.
  puts(1   << arr[1][1])     # 1 << 0x0a = 1024
  puts(0xf0 & arr[1][0])     # 0xf0 & 0xff = 0xf0 = 240
  puts(0x05 | arr[1][1])     # 0x05 | 0x0a = 0x0f = 15
  puts(0xff ^ arr[1][2])     # 0xff ^ 0x10 = 0xef = 239
  puts(arr[1][1] >> 1)       # 0x0a >> 1 = 5
end

part "poly recv to i user" do
  class Money
    def initialize(cents)
      @cents = cents
    end

    def to_i
      @cents
    end

    def to_f
      @cents / 100.0
    end
  end

  # a mixed poly container: the user conversion and the builtin one both answer
  [Money.new(250), 7, "9", 3.7].each do |v|
    p v.to_i
    p v.to_f
  end

  # a poly slot whose user method returns a value that outgrew Integer
  class Big
    def initialize(v)
      @v = v
    end

    def to_i
      @v & 0xFFFFFFFFFFFFFFFF
    end
  end

  def pick(f)
    f ? Big.new(-5) : nil
  end

  p pick(true).to_i
  p(-5 & 0xFFFFFFFFFFFFFFFF)
  p(-1 | 0xFFFFFFFFFFFFFFFF)
  p(-2 & (2**70 - 1))
  p "big=#{2**80}"
end
