# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "escaping block capturing self via explicit self dot" do
  # Before `HirNode::SelfRef` existed, an escaping block could only ever
  # capture `self` implicitly via a bare `@ivar` reference --
  # `self.method_name` is another way a block needs the same capture (see
  # `analyze::captures`'s new `SelfRef` arm). Also exercises implicit-self
  # dispatch (`each_num(a, b)`, no receiver) from inside the SAME method
  # that constructs the escaping block.

  class Collector
    def initialize(tag)
      @tag = tag
    end

    def tag
      @tag
    end

    def each_num(a, b)
      yield a
      yield b
    end

    def run(a, b)
      each_num(a, b) { |n| puts "tag=#{self.tag}:#{n}" }
    end
  end

  Collector.new("x").run(1, 2)
end

part "method param destructure" do
  # def m((a, b)) destructures an array argument across the parenthesized
  # parameter, like block parameters do.
  def m((a, b))
    a + b
  end
  p m([1, 2])
  x = m([10, 20])
  p x
  def mixed(pre, (a, b), post)
    "#{pre}:#{a}#{b}:#{post}"
  end
  p mixed(1, [2, 3], 4)
  def rest3((a, *r))
    [a, r]
  end
  p rest3([1, 2, 3])
end

part "post params fill from the front when underfull" do
  # Post params fill left-to-right from whatever the lead/optional/rest slots
  # left behind, nil-padding the tail -- they are anchored to the END of the
  # argument list only when there are enough values to reach them.

  def one(x) = yield x
  one([1, 2]) { |a, *b, c, d| p [a, b, c, d] }
  one([1, 2, 3, 4, 5]) { |a, *b, c| p [a, b, c] }
  one([1, 2]) { |a, b = 5, c = 6, d, e| p [a, b, c, d, e] }
  one([1, 2, 3, 4, 5]) { |a, b = 5, c = 6, d, e| p [a, b, c, d, e] }
end

part "proc method wave10" do
  pr = proc { |a, b = 1, *c, d:, e: 2, **f, &g| }
  p pr.parameters
  la = ->(a, b = 1) {}
  p la.parameters
  def m117(x); x * 2; end
  mo = method(:m117)
  pc = mo.to_proc
  p pc.call(5)
  add = proc { |a, b| a + b }
  p add.yield(1, 2)
  # bound method to_proc
  class C2116
    def initialize(n); @n = n; end
    def scale(x); x * @n; end
    def label(s); "#{s}:#{@n}"; end
  end
  obj = C2116.new(3)
  sp = obj.method(:scale).to_proc
  p sp.call(7)
  lp = obj.method(:label).to_proc
  p lp.call("id")
  # string-returning top-level
  def greet(name); "hello #{name}"; end
  gp = method(:greet).to_proc
  p gp.call("matz")
  p gp.arity
  p gp.lambda?
  # parameters edge: anonymous + numbered
  p proc { |*| }.parameters
  p proc { |**| }.parameters
  p ->(a, *, &blk) {}.parameters
  np = proc { _2 }
  p np.parameters
  # post params
  p ->(a, *m, z) {}.parameters
  # builtin operator bound method: __bam wrapper with self-carried param
  bm = 5.method(:+)
  p bm.call(3)
  bp = bm.to_proc
  p bp.call(10)
  p bp.arity
  sm = "ab".method(:*)
  p sm.call(2)
end

part "splat value positions" do
  # Splat in value positions: `break *x` / `next *x` build an array (nil -> [],
  # array -> itself, scalar -> [v]); `when *arr` is membership of the splatted
  # array (literal or variable), on both statement and value-position cases.
  a = while true; break *[1, 2]; end
  p a
  b = while true; break *nil; end
  p b
  c = while true; break *1; end
  p c
  def r(v)
    x = yield
    v == x
  end
  p r([1]) { next *1 }
  p r([]) { next *nil }
  p r([2, 3]) { next *[2, 3] }
  def cat(x)
    case x
    when *['a', 'b', 'c'] then "letter"
    when *[1, 2, 3] then "number"
    else "other"
    end
  end
  p cat('b')
  p cat(2)
  p cat(:z)
  lst = [10, 20]
  case 20
  when *lst then puts "in list"
  else puts "not"
  end
end

part "yield self method return" do
  module M
    def self.go
      yield
    end
  end
  puts M.go { 7 }

  class K
    def self.twice
      yield + yield
    end
  end
  puts K.twice { 5 }

  module W
    def self.wrap
      "[" + yield + "]"
    end
  end
  puts W.wrap { "hi" }
  puts W.wrap { "hi" }.to_s
  v = M.go { 7 }
  puts Integer(v)
end

part "yield value returns from method" do
  def f
    yield
  end

  def factory_init(size)
    free = []
    i = 0
    while i < size
      free.push(yield)
      i += 1
    end
    free
  end

  def double_yield
    yield * 2
  end

  puts f { 99 }

  result = factory_init(3) { 42 }
  puts result.length
  puts result[0]
  puts result[1]
  puts result[2]

  puts double_yield { 21 }
end
