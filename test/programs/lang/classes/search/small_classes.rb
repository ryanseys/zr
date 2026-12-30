# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "case when class" do
  # `case obj when ClassConst` on a receiver that can hold values of
  # different classes. Module#=== is equivalent to `arg.is_a?(recv)`,
  # so each arm tests the class of the value and its ancestors.
  #
  # Coverage:
  #   - Class match against a receiver that carries primitives.
  #   - Multiple primitive class arms in one case.
  #   - else clause.

  def describe(v)
    case v
    when Integer
      "int"
    when String
      "string"
    when Float
      "float"
    when Symbol
      "symbol"
    else
      "other"
    end
  end

  puts describe(42)
  puts describe("hello")
  puts describe(3.14)
  puts describe(:sym)
  puts describe(nil)
end

part "case when qualified class" do
  # `case obj when Mod::Klass`: a qualified constant (`Mod::Klass`) in
  # a `when` arm matches the same way as a plain constant.

  module Mod
    class Klass
      def initialize(v); @v = v; end
      def get; @v; end
    end
    class Other
      def initialize(v); @v = v; end
      def get; @v; end
    end
  end

  k = Mod::Klass.new(1)
  result = case k
           when Mod::Klass then "match"
           when Mod::Other then "other"
           else "neither"
           end
  puts result

  # A plain (non-namespaced) class in a `when` arm.
  class Plain
    def initialize; @x = 1; end
  end
  p_inst = Plain.new
  result2 = case p_inst
            when Plain then "plain"
            else "?"
            end
  puts result2
end

part "class literal constructors" do
  # `Array[...]` and `Range.new(...)` are the constructor spellings of the
  # `[...]` and `(a..b)` literals. They desugar to the literal, so
  # what has to hold is that they type and behave as one -- including the
  # element type an array literal carries, and the exclusive form of a range.
  p Array[1, 2, 3]
  p Array[]
  p Array["a", "b"]
  p Array[1.5, 2.5]
  p Array[[1, 2], [3, 4]]

  a = Array[3, 1, 2]
  p a.sort
  p a.length
  p a.push(9)
  p a.map { |x| x * 2 }
  p a.sum

  p Range.new(1, 3).to_a
  p Range.new(1, 3, true).to_a
  p Range.new(1, 3, false).to_a
  p Range.new("a", "c").to_a
  p Range.new(1, 5).sum
  p Range.new(1, 3).include?(2)
  p Range.new(1, 3) == (1..3)
  p Range.new(1, 3, true) == (1...3)

  r = Range.new(2, 4)
  t = 0
  r.each { |i| t += i }
  p t

  # the sibling constructors that already worked stay working
  p Hash[[[:a, 1]]]
  p Array.new(3, 0)
  p [1, 2, 3]
  p (1..3).to_a
end

part "class values" do
  class Shape
    def initialize(name)
      @name = name
    end

    def name
      @name
    end
  end

  class Circle < Shape
  end

  factory = Circle
  c = factory.new("round")
  puts c.name
  puts c.class
  puts c.class == Circle
  puts c.is_a?(Shape)
  puts c.instance_of?(Shape)
  puts Circle.ancestors.include?(Shape)

  [1, "one", :one, nil, factory].each do |v|
    puts v.class
  end

  case c
  when Circle
    puts "circle branch"
  end
end

part "is a answers a class from its list of superclasses" do
  # `is_a?` with a class argument answers from the receiver's list of
  # superclasses.
  class A; end
  class B < A; end
  class C < B; end
  module M; end
  class D < C; include M; end

  c = C.new
  d = D.new
  p [c.is_a?(A), c.is_a?(B), c.is_a?(C), c.is_a?(D), c.is_a?(M), c.is_a?(Object), c.is_a?(BasicObject)]
  p [d.is_a?(A), d.is_a?(C), d.is_a?(D), d.is_a?(M), d.is_a?(Comparable), d.kind_of?(Kernel)]
  p [A === c, C === c, D === c, M === d, Class === c, Module === C, Class === C]
  s = c.singleton_class
  p [c.is_a?(s), C.new.is_a?(s), s.is_a?(Class), C.is_a?(Class), C.is_a?(Module), C.is_a?(A)]

  begin
    c.is_a?(3)
  rescue TypeError => e
    p [e.class, e.message]
  end
  p [1.is_a?(Integer), 1.is_a?(Comparable), nil.is_a?(NilClass), :s.is_a?(Symbol), 1.5.is_a?(Float), 1.instance_of?(Integer), 1.instance_of?(Numeric)]
  case c
  when D then p :d
  when B then p :b
  end
  begin
    raise IOError, "x"
  rescue StandardError => e
    p [e.is_a?(IOError), e.is_a?(StandardError), e.class.ancestors.index(StandardError)]
  end
end

part "predicate class arg" do
  # any?/all?/none?/one? with a Class pattern match by ===; grep(Class)
  # filters, including over typed arrays where the answer is static.
  p [1, 2, 3].all?(Integer)
  p [1, 2, 3].any?(String)
  p [1, "a"].all?(Integer)
  p [1, "a"].any?(String)
  p [1, 2].none?(String)
  p [1, "a", 2].one?(String)
  p [1, 2, 3].grep(Integer)
  p ["a", 1, "b"].grep(String)
  p [1, 2.5, "x"].grep(Numeric)
  p [1, 2, 3].any?(2)
end
