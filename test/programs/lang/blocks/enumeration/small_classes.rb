# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a block a proc and a lambda take a pair keywords and extra" do
  h = { a: 1, b: 2 }
  h.each { |pair| p pair }
  h.each { |k, v| puts "#{k}=#{v}" }
  def show(pair) = p pair
  h.each(&method(:show))

  add = proc { |a:, b:| a + b }
  p add.call(a: 1, b: 2)
  opt = proc { |x:, y: 100| [x, y] }
  p opt.call(x: 5)
  begin
    add.call(a: 1)
  rescue ArgumentError => e
    puts e.message
  end

  lam = ->(x:, y: 9) { [x, y] }
  p lam.call(x: 5)

  pr = proc { |a, b| [a, b] }
  p pr.call(1, 2, 3)
  p pr.call(1)
  p [[1, 2], [3, 4]].map { |a, b| a + b }
end

part "block2" do
  # Test block_given? and optional blocks

  def maybe_yield(x)
    if block_given?
      yield x
    else
      x * 2
    end
  end

  puts maybe_yield(5)  # 10 (no block)

  result = 0
  maybe_yield(5) do |n|
    result = n * 3
  end
  puts result  # 15

  # Method that always yields
  def each_pair(a, b)
    yield a
    yield b
  end

  total = 0
  each_pair(10, 20) do |n|
    total += n
  end
  puts total  # 30

  puts "done"
end

part "block forward proc param type" do
  def fwd_map(&b)  = ["a", "bb"].map(&b)
  def fwd_sel(&b)  = ["a", "bb"].select(&b)
  def fwd_sort(&b) = ["a", "bb"].sort_by(&b)
  def fwd_min(&b)  = ["a", "bb"].min_by(&b)
  def fwd_max(&b)  = ["a", "bb"].max_by(&b)
  def fwd_grp(&b)  = ["a", "bb"].group_by(&b)
  def fwd_cnt(&b)  = ["a", "bb"].count(&b)

  len = ->(s) { s.length }
  p fwd_map(&len)
  p fwd_sort(&len)
  p fwd_min(&len)
  p fwd_max(&len)
  p fwd_grp(&len)

  long = ->(s) { s.length > 1 }
  p fwd_sel(&long)
  p fwd_cnt(&long)

  def fwd_int(&b) = [1, 2].map(&b)
  dbl = ->(x) { x * 2 }
  p fwd_int(&dbl)

  p(["a", "bb"].map(&len))
  p(["a", "bb"].map { |s| s.length })
end

part "block tail empty literal" do
  [].then { [] }.tap { p 0 }

  p([].then { [] })
  p([1].then { [] })
  p(1.then { [] })
  p("s".then { [] })
  p([].then { {} })
  p([].then { [] }.size)
  p([].then { [] } + [1])
  p([].yield_self { [] })

  x = [].then { [] }
  p x
  p x.class

  p([].then { [1] })
  p([].tap { [] })
  p([1].map { [] })
  p([1, 2].each_with_object([]) { |e, m| m << e })

  a = [1, 2].map { [] }
  a[0] << 1
  p a

  pr = proc { [] }
  p pr.call
  l = -> { [] }
  p l.call
end

part "filter map poly receiver" do
  # filter_map on a receiver known only at run time -- a hash value, a nested
  # array element, a container read. filter_map works on such a receiver, as the
  # other collectors do. It does not raise NoMethodError:
  #
  #   {0 => [[]]}.map { |_, g| p g.filter_map{} }
  #
  # The test uses an empty block and full blocks.
  { 0 => [[]] }.map do |_, g|
    p g.filter_map {}
  end

  { 0 => [1, nil, 2] }.map do |_, g|
    p g.filter_map { |x| x }
  end

  { 0 => [1, 2, 3] }.each do |_, g|
    p g.filter_map { |x| x if x.odd? }
  end

  # a nested array element is the same shape without a hash
  [[1, nil, 2]].map { |g| p g.filter_map { |x| x } }

  # and so is a plain container read
  h = { 0 => [1, nil, 2] }
  g = h[0]
  p g.filter_map { |x| x }
  p g.filter_map {}

  # a forwarded proc reaches the runtime enumerable helper rather than a spliced
  # loop, and that surface was missing filter_map too
  f = ->(x) { x if x.odd? }
  { 0 => [1, 2, 3] }.map { |_, k| p k.filter_map(&f) }

  # the receiver really can be a Hash, and then filter_map is over its pairs
  { 0 => { a: 1, b: nil } }.map do |_, g|
    p g.filter_map { |k, v| v && k }
  end
  p({ a: 1, b: nil }.filter_map { |k, v| v && k })

  # the typed forms still answer
  p [1, nil, 2].filter_map { |x| x }
  p [1, 2, 3].filter_map { |x| x if x.odd? }
end

part "forwarded block to iterator" do
  def run001(&b001); [1, 2].map(&b001); end
  tri001 = ->(x001) { x001 * 3 }
  p run001(&tri001)

  def run002(&b002); [1, 2].map(&b002); end
  pr002 = proc { |x002| x002 * 3 }; p run002(&pr002)   # Ruby: [3, 6]
  def sq003(n003) = n003 * 3
  def run003(&b003); [1, 2].map(&b003); end
  p run003(&method(:sq003))                            # Ruby: [3, 6]

  def run004(&b004); [1, 2].map(&b004); end
  p run004 { |x004| x004 * 3 }         # => [3, 6]
  def run005(&b005); b005.call(3); end
  tri005 = ->(x005) { x005 * 3 }
  p run005(&tri005)                    # => 9
  p run005(&proc { |x006| x006 * 3 })  # => 9
  def sq007(n007) = n007 * n007
  p run005(&method(:sq007))            # => 9
  def run008; yield 3; end
  p run008(&tri005)                    # => 9
end

part "it works through a real escaping proc" do
  class Collector
    def each_num(a, b)
      yield a
      yield b
    end
  end
  Collector.new.each_num(7, 8) { puts it + 1 }
end

part "lambda escaping inside an escaping block" do
  # A lambda literal nested inside a stored (escaping) block works like any
  # other escaping closure.

  makers = [1, 2, 3].map do |n|
    -> { n * 10 }
  end
  p makers.map(&:call)

  def build
    total = 0
    adder = ->(x) { total += x }
    [adder, -> { total }]
  end
  add, get = build
  add.call(5)
  add.call(7)
  p get.call

  squares = (1..3).map { |i| -> { i * i } }
  p squares.map(&:call)
end

part "map result widened by composition" do
  # A local assigned a `map` whose block value type widens LATE. Composing the
  # same method with `>>` widens its parameters to poly -- the composition's
  # intermediate value is only known at run time -- so its return widens too and
  # the map builds a poly array. The local takes that wider type too.
  #
  # The test uses `&method(:m)` and also a literal block that calls the same
  # method.
  def double(n) = n * 2

  v = [1, 2, 3].map(&method(:double))
  p v
  p (method(:double).to_proc >> ->(x) { x + 1 }).call(3)

  def triple(n) = n * 3
  w = [1, 2, 3].map { |x| triple(x) }
  p w
  p (method(:triple).to_proc << ->(x) { x + 1 }).call(3)

  # each statement alone, with no composition
  def quad(n) = n * 4
  p [1, 2, 3].map(&method(:quad))
  p method(:quad).to_proc.call(3)

  # and an ordinary typed map keeps its kind
  z = [1, 2, 3].map { |x| x * 2 }
  p z
  p z.sum
end

part "multi yield map param" do
  class Pairs
    include Enumerable
    def each; yield :a, 1; yield :b, 2; end
  end
  p(Pairs.new.map { |x001| x001 })

  p(Pairs.new.map { |k002, v002| [k002, v002] })   # => [[:a, 1], [:b, 2]]
  p(Pairs.new.select { |x003| true })              # => [[:a, 1], [:b, 2]]
  p(Pairs.new.find { |x004| true })                # => [:a, 1]
  p(Pairs.new.sort_by { |x005| x005.to_s })        # => [[:a, 1], [:b, 2]]
  p(Pairs.new.count)                               # => 2
  Pairs.new.each { |x006| p x006 }                 # => :a then :b
  def y007; yield :a, 1; end
  p(y007 { |x007| x007 })                          # => :a
end

part "yield inside a nested block literal drives the enclosing" do
  # `yield`/`block_given?` lexically inside a block literal refers to the
  # ENCLOSING METHOD's own block (a block has no implicit block of its
  # own). The inner block yields to the block of the method call.
  # Oracle-verified.

  class Foo
    def helper(x)
      yield x
    end
    def bar
      helper(1) { yield }
    end
    def baz
      [1, 2].map { |v| yield v }
    end
    def has_block
      [1].each { return block_given? }
    end
  end
  p(Foo.new.bar { "from-outer" })
  p(Foo.new.baz { |v| v * 10 })
  p Foo.new.has_block
  p(Foo.new.has_block {})
end
