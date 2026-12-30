# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a module method extended into a class calls the class s" do
  module Factory
    def create(a, b)
      build(a, b)
    end
    def build(a, b)
      new(a, b)
    end
  end
  class Product
    extend Factory
    def initialize(a, b); @a = a; @b = b; end
    def a; @a; end
    def sum; @a + @b; end
  end
  p Product.create(1, 2).a
  p Product.create(3, 4).sum
  p Product.build(5, 6).sum
end

part "bare arg in module body" do
  # Inside a `module M` body, a bare method-name argument (`M.use(h)`,
  # where `h` resolves to `M.h`) takes the return type of `M.h`, a
  # Hash. So `opts.length` in the called method answers the Hash size.

  module M
    def self.h
      {"" => ""}
    end
    def self.use(opts)
      opts.length
    end
    M.use(h)
  end

  puts M.use(M.h)
end

part "between and clamp work on comparable objects inside a" do
  class Money
    include Comparable
    attr_reader :cents
    def initialize(c) = @cents = c
    def <=>(o) = cents <=> o.cents
  end
  arr = [Money.new(50), Money.new(150), Money.new(100)]
  p arr.select { |m| m.between?(Money.new(60), Money.new(120)) }.map(&:cents)
  p arr.map { |m| m.clamp(Money.new(80), Money.new(120)).cents }
  # not-between
  p Money.new(200).between?(Money.new(1), Money.new(10))
end

part "class shift self works inside a module" do
  module MyMath
    class << self
      def double(x)
        x * 2
      end
    end
  end
  puts MyMath.double(5)
end

part "module accessor nil check" do
  # `.nil?` on a module-singleton accessor whose value type is a
  # class constant: the call must check whether the slot has been
  # assigned, NOT dispatch a class method `.nil?` on the resolved
  # class. This is true also when only one class can be in the slot.

  class A
  end

  module Registry
    class << self
      attr_accessor :adapter
    end
  end

  def configure
    Registry.adapter = A
  end

  # Read paths -- .nil? checks whether the slot is set. It is not a
  # class method call on A.
  def check_unset
    Registry.adapter.nil?
  end

  def check_after_set
    configure
    Registry.adapter.nil?
  end

  puts check_unset ? "nil" : "set"
  puts check_after_set ? "nil" : "set"
end

part "module included modules self" do
  p Comparable.included_modules
  p Enumerable.included_modules
  module M1; end
  p M1.included_modules
end

part "module new refuses an argument" do
  [
    -> { Module.new(1) },
    -> { Module.new(1, 2) },
    -> { Module.new(1) { } },
    -> { Class.new(String, 2) },
    -> { Class.new(String) },
    -> { Module.new },
  ].each do |f|
    begin
      puts "ok #{f.call.class}"
    rescue ArgumentError => e
      puts "ArgumentError: #{e.message}"
    end
  end
end

part "poly user include value" do
  # `include?` on a poly receiver whose class defines its own: the call answers
  # the user method's value, not a true/false copy of it. A position answer of
  # `0`, which Ruby reads as truthy, stays `0`.
  class Tags
    def initialize(names)
      @names = names
      @asked = 0
    end

    attr_reader :asked

    # answers where it found the name; Ruby reads 0 as truthy
    def include?(name)
      @asked += 1
      @names.index(name)
    end
  end

  def found(value) = value.include?("ruby")

  tags = Tags.new(["ruby", "spinel"])
  p found(tags)
  p tags.asked
  p found(["ruby"])
  p found(["spinel", "ruby"])
  p found(["none"])
  p found("a ruby string")
  p found({ "ruby" => 1 })

  # a class whose include? really does answer a bool keeps the plain path
  class Bag
    def initialize(xs) = @xs = xs
    def include?(x) = @xs.length > 0 && x == "y"
  end

  def has(v) = v.include?("y")
  p has(Bag.new(["y"]))
  p has(["y"])
  p has(["n"])
end

part "replace prepend concat clear gsub and sub reach a string" do
  # In-place mutators through a poly (container-read) receiver: replace,
  # prepend, concat, clear swap or extend the shared buffer.
  arr = [+"abc"]
  arr[0].replace("xyz")
  p arr
  arr[0].prepend(">>")
  p arr
  arr[0].concat("!!")
  p arr
  arr[0].clear
  p arr
  arr2 = [+"axa"]
  arr2[0].gsub!(/x/, "Y")
  p arr2
  arr2[0].sub!(/a/, "b")
  p arr2
end
