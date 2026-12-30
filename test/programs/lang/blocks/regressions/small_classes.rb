# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a bare forwards the block to another constructor" do
  class Foo
    def initialize = @hash = {}
    def empty? = @hash.empty?
  end
  class Crash
    def self.fn(&) = new(&).fn
    def initialize = yield (@foo = Foo.new)
    def fn = @foo.empty?
  end
  p Crash.fn {}
end

part "a block whose tail is a local answers the object that" do
  class A; def id; 1; end; end
  class B; def id; 2; end; end
  def txn; r = yield; r; end
  def ba; txn { t = A.new; t }; end
  def bb; txn { t = B.new; t }; end
  x = ba; y = bb; puts x.id; puts y.id

  class C; def id; 3; end; end
  def one; txn { u = C.new; u }; end
  puts one.id
end

part "a lambda that returns a local written inside its own block" do
  def seq(parsers)
    ->(s) {
      rest = s
      parsers.each { |pp| out = pp.call(rest); rest = out[1] }
      rest
    }
  end

  lit = ->(str) { [str[0], str[1..]] }
  r = seq([lit]).call("abc")
  p r          # Ruby: "bc"
  p r.class    # Ruby: String
end

part "a recursive method passes its block down with" do
  def hanoi(n, from, to, via, &block)
    return if n.zero?
    hanoi(n - 1, from, via, to, &block)
    yield [from, to]
    hanoi(n - 1, via, to, from, &block)
  end

  moves = []
  hanoi(2, :a, :c, :b) { |m| moves << m }
  p moves
end

part "a value read out of a container keeps every method its" do
  ranges = [(1..3)]
  p ranges[0].to_a
  p [->(x) { x }].map(&:arity)                     # Ruby [1]
  [["a", "b"]].each { |k, v| puts "#{k.ljust(3)}." } # Ruby "a  ."
  p (0...3).map { |n| n }.each_cons(2).map { |a, b| (a ^ b).to_s(2) }
                                                   # Ruby ["1","11"]
  [[1, 2], [3, 4]].last.map! { |x| x * 10 }        # Ruby [30,40]
  t = Time.new(2026, 7, 21, 9, 30); p [t][0].hour  # Ruby 9
  def r(state); state.merge(x: 1); end
  acc = [{}]; acc << r(acc.last)                    # Ruby {x:1}
end

part "all any none and one take a pattern over an enumerable" do
  class Nums
    include Enumerable
    def initialize(*xs); @xs = xs; end
    def each; @xs.each { |x| yield x }; end
  end

  n = Nums.new(1, 2, 3)
  p n.all?(1..3)
  p n.any?(2..2)
  p n.none?(2..2)
  p n.one?(2..2)
  p Nums.new("a", "b").all?(/a|b/)
  p Nums.new("a", "b").any?(/a/)
end

part "array last and first are receivers a call can be chained" do
  # Calling a Proc obtained via Array#last: `.last` must be a self-contained
  # expression (not a g_pre decl) so it works as the receiver of a following
  # `.call`.
  pipe = [->(x) { x * 2 }, ->(x) { x + 1 }]
  p pipe.last.call(6)
  p pipe.first.call(6)
  fns = [->(a, b) { a + b }, ->(a, b) { a * b }]
  p fns.last.call(3, 4)
end

part "local hash cross type widen" do
  # A `[]=` write of another type on a non-empty hash literal widens
  # the local's hash type, so the store accepts the new value. For
  # example, `m = {"a" => "1"}; m["k"] = 42` stores the Integer 42.
  #
  # A write whose key and value types fit the hash keeps the narrow
  # hash type.

  # str_str_hash → str_poly_hash via int value
  m = {"a" => "1"}
  m["k"] = 42
  puts m.length          # 2
  puts m["a"]            # "1"
  puts m["k"]            # 42

  # str_int_hash → str_poly_hash via string value
  n = {"x" => 10, "y" => 20}
  n["z"] = "thirty"
  puts n.length          # 3
  puts n["x"]            # 10
  puts n["z"]            # "thirty"

  # sym_int_hash → sym_poly_hash via string value
  o = {a: 1, b: 2}
  o[:c] = "three"
  puts o.length          # 3
  puts o[:a]             # 1
  puts o[:c]             # "three"

  # sym_str_hash unchanged when same value-type written
  p = {x: "one", y: "two"}
  p[:z] = "three"
  puts p.length          # 3
  puts p[:y]             # two

  # str_str_hash unchanged when same value-type written -- the widening
  # arm only fires on a real key/value mismatch, so consistent writes
  # stay on the narrow variant.
  q = {"a" => "1"}
  q["b"] = "2"
  puts q.length          # 2
  puts q["b"]            # "2"
end
