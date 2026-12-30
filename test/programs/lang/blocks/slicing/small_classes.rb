# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "block param trailing comma" do
  # `|x,|` -- a trailing comma in a block's parameter list -- means "destructure
  # the element and take the leading names, drop the rest". Prism spells the
  # comma as an ImplicitRestNode, which nothing read, so `|x,|` behaved as `|x|`
  # and bound the whole element.
  pairs = [[10, 20], [30, 40]]
  p pairs.map { |x,| x }
  p pairs.flat_map { |x,| [x] }
  p pairs.each { |x,| p x }
  p pairs.select { |x,| x > 10 }
  p pairs.each_with_object([]) { |x, acc| acc << x }

  nested = [[[[1, 2]], "yes"]]
  p nested.flat_map { |ring,| ring }
  p nested.map { |ring,| ring }
  p nested.flat_map { |ring,| ring.map { |pt| pt[0] } }

  # two names and a comma: the third value is the one dropped
  triples = [[1, 2, 3], [4, 5, 6]]
  p triples.map { |a, b,| [a, b] }

  # a plain scalar element is bound whole, not destructured away
  p [1, 2].map { |x,| x }

  # reflection: the synthesized tail is not part of the signature
  pr = proc { |x,| x }
  p pr.arity
  p pr.call([1, 2])

  # a lambda is strict about its list, and there the comma changes nothing:
  # exactly one argument, and it is not destructured
  l = lambda { |a,| a }
  p l.arity
  p l.call(1)
  p(begin; l.call(1, 2); rescue ArgumentError; "ArgumentError"; end)

  # the ordinary forms are unchanged
  p pairs.map { |x| x }
  p pairs.map { |x, y| x + y }
end

part "closure captures class value" do
  # A closure can capture a local that holds a class, also when the block is a
  # real closure and not an inlined loop. Locals can have the names of C
  # keywords (`struct`, `int`, `default`).
  rings = ""
  rings = [[1, 2], [3, 4]]

  struct = Struct.new :x, :y
  int = 5
  default = "d"

  # the reported shape: the block never runs here, but it still has to compile
  empty = ""
  empty = []
  empty.each do |ring|
    ring.sum do |lon, lat|
      struct.new lon, lat
    end
  end

  p rings.map { |r| struct.new(r[0], r[1]).x + int }
  p rings.map { |_r| default }
  p rings.map { |r| struct.new(r[0], r[1]).to_a }

  mk = struct
  p mk.new(9, 8).y

  k = String
  p rings.map { |_r| k }.first
  puts "OK"
end

part "proc numbered params" do
  # Numbered parameters (_1.._9) in first-class procs/lambdas: they surface as
  # plain local reads with no parameters node, bind boxed off the argument
  # side-channel, and count toward lambda arity.
  f = -> { _1 * 10 }
  p f.call(5)
  g = proc { _1 + _2 }
  p g.call(1, 2)
  p [1, 2, 3].map { _1 * 2 }
  h = -> { _2 }
  p h.call(7, 8)
  begin
    h.call(1)
  rescue ArgumentError
    puts "arity"
  end
end

part "yield mixed block types" do
  # One yield method called with blocks of different value types: each call
  # site carries its own block's type, also for a class method.
  class B
    def self.tx
      yield
    end
    def itx
      yield
    end
  end

  puts(B.tx { "in" })
  n = B.tx { 41 + 1 }
  p n
  B.tx { puts "side" }

  puts(B.new.itx { "istr" })
  m = B.new.itx { 7 }
  p m

  module NS
    class C
      def self.run
        yield
      end
    end
  end
  puts(NS::C.run { "scoped" })
  k = NS::C.run { 5 }
  p k
end
