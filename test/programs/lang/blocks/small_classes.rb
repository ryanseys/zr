# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a block argument converts through method missing" do
  # `&obj` converts with to_proc as rb_check_funcall calls it: a
  # method_missing answers when obj has no to_proc, and a to_proc that
  # gives no Proc is a TypeError.
  class Missing
    def method_missing(*) = proc { "method_missing" }
    def call = [1].map(&self)
  end
  p Missing.new.call
  class NotProc
    def to_proc = 1
    def call = [1].map(&self)
  end
  begin
    NotProc.new.call
  rescue TypeError => e
    p e.message
  end
  begin
    [1].map(&Object.new)
  rescue TypeError => e
    p e.message
  end
end

part "an empty ruby2 keywords hash from a splat stops autosplat" do
  # A flagged Hash at the end of a yield's splat is keywords, also when it
  # is empty, so a block that takes keywords spreads no lone Array
  # (Bug #19759). A block that takes none still spreads it.
  def yielder(splat) = yield(*splat)
  p yielder([[:a, :b]]) { |a, b, **| [a, b] }
  p yielder([[:a, :b], Hash.ruby2_keywords_hash({})]) { |a, b, **| [a, b] }
  p yielder([[:a, :b], Hash.ruby2_keywords_hash({c: 1})]) { |a, b, **| [a, b] }
  p yielder([[:a, :b], Hash.ruby2_keywords_hash({})]) { |a, b| [a, b] }
  p yielder([[:a, :b], Hash.ruby2_keywords_hash({})]) { |a, b, k: 1| [a, b] }
  pr = proc { |a, b, **| [a, b] }
  p pr.call(*[[:a, :b], Hash.ruby2_keywords_hash({})])
  def y2(*a) = yield(*a, **{})
  p y2([:a, :b]) { |a, b, **| [a, b] }
end

part "block arg constant callable" do
  # `&SOME_LAMBDA` forwards a callable the same way `&some_lambda` does: a
  # constant read is as deterministic and side-effect-free as a local one. Only
  # locals and ivars were accepted, so the constant form was refused outright.
  DOUBLE = ->(x) { x * 2 }
  p [1, 2, 3].map(&DOUBLE)

  TO_S = ->(x) { x.to_s }
  p [1, 2].map(&TO_S)
  p [1, 2, 3].select(&->(x) { x > 1 })

  BIG = ->(x) { x > 2 }
  p [1, 2, 3, 4].select(&BIG)
  p [1, 2, 3, 4].reject(&BIG)
  p [3, 1, 2].sort_by(&DOUBLE)
  p [1, 2, 3].each(&DOUBLE)

  module M
    F = ->(x) { x + 1 }
  end
  p [1, 2].map(&M::F)

  # the local and ivar forms keep working
  f = ->(x) { x * 3 }
  p [1, 2].map(&f)
end

part "block forward block arg" do
  # `&proc_var` argument forwarding (`def m(&b); g(&b); end`).
  #
  # `&expr` in call argument position (`g(&block)`) passes the proc as
  # the block of the call, at every forwarding call site. It is not a
  # positional argument. The rows cover a self call (Site A), a call on
  # a typed receiver (Site B) and a receiverless call.

  # 1. Site A (self-call) &proc_var forwarding.
  class Forwarder
    def outer(&block)
      inner(&block)
    end

    def inner(&block)
      block.call
    end
  end

  Forwarder.new.outer { puts "1-self-amp" }

  # 2. Site B (typed-receiver) &proc_var forwarding — outer captures
  #    &block, then forwards it to a different receiver's method.
  class Sink
    def receive(&block)
      block.call
    end
  end

  class Source
    def relay(sink, &block)
      sink.receive(&block)
    end
  end

  Source.new.relay(Sink.new) { puts "2-recv-amp" }

  # 3. Top-level (receiverless) `&proc_var` forwarding.
  def outer_top(&block)
    inner_top(&block)
  end

  def inner_top(&block)
    block.call
  end

  outer_top { puts "3-top-amp" }

  puts "done"
end

part "block kwrest param" do
  def m(a)
    yield a
  end
  p(m([1, 2]) { |*a, **k| [a, k] })
  p(m([1, 2]) { |a, b, **k| [a, b, k] })
  def m2(x, y)
    yield x, y
  end
  p(m2(1, 2) { |a, b, **k| [a, b, k] })
  def m3(a)
    yield a, x: 9, y: 8
  end
  p(m3(1) { |v, x:, **k| [v, x, k] })
end

part "block param destructure" do
  # Parenthesized block parameters destructure each array element into the nested
  # names: `|a, (b, c), d|`, `|(a, b)|`, nested `(b, (c, d))`, a named splat rest
  # `(b, *r)`, and an anonymous splat `(*)`. Works across every block-taking form.

  # each: paren param destructures the element
  [[1, [2, 3], 4]].each { |a, (b, c), d| p [a, b, c, d] }        # [1, 2, 3, 4]

  # a single fully-parenthesized param over each element
  [[1, 2], [3, 4]].each { |(a, b)| p [a, b] }                    # [1, 2] then [3, 4]

  # leading paren then a trailing plain param
  [[[1, 2], 3]].each { |(a, b), c| p [a, b, c] }                 # [1, 2, 3]

  # nested destructuring
  [[1, [2, [3, 4]]]].each { |a, (b, (c, d))| p [a, b, c, d] }    # [1, 2, 3, 4]

  # a named splat rest inside the destructure collects the tail
  [[1, [2, 3, 4]]].each { |a, (b, *r)| p [a, b, r] }             # [1, 2, [3, 4]]

  # an anonymous splat consumes-and-discards its slot
  [[1, 2, 3]].each { |a, (*), b| p [a, b] }                      # [1, 3]

  # map returns the block value with destructured params
  p([[1, 2], [3, 4]].map { |(a, b)| a + b })                     # [3, 7]

  # each_with_index with a destructured first param
  [[10, 20], [30, 40]].each_with_index { |(a, b), i| p [a, b, i] }

  # each_slice yields sub-arrays; a single |(lo, hi)| splits each slice
  p([1, 2, 3, 4].each_slice(2).map { |(lo, hi)| hi - lo })       # [1, 1]
end

part "block yield keyword param" do
  # A yielded block binds keyword params by name from the yielded kwargs hash;
  # an omitted optional keyword takes its default.
  def kw; yield(a: 1, b: 2); end
  def kwd; yield(x: 5); end
  def mixed; yield(1, k: 9); end
  kw { |a:, b:| p a + b }
  kwd { |x:, y: 10| p [x, y] }
  mixed { |n, k:| p [n, k] }
end

part "block yield optional param" do
  # A yielded block binds optional positional params to the yielded arg when
  # present, else to the declared default expression.
  def one; yield 5; end
  def two; yield 5, 99; end
  one { |a, b=10| p [a, b] }
  one { |a, b=10, c=20| p [a, b, c] }
  two { |a, b=10| p [a, b] }
  def with_arg(d); yield d; end
  with_arg(3) { |a, b=(a + 2)| p [a, b] }
end

part "cmethod self receiver" do
  class Keystore
    def self.maker
      1
    end
    def self.go
      self.maker
    end
  end
  puts Keystore.go
  class P157
    def self.base; "b"; end
  end
  class C157 < P157
    def self.go2
      self.base + "!"
    end
    def self.go3
      self.create! { |x| x * 2 }
    end
    def self.create!
      yield 21
    end
  end
  puts C157.go2
  p C157.go3
  class I157
    def val; 7; end
    def read; self.val + 1; end
  end
  p I157.new.read
end

part "combined optional rest post keyword keyword rest and block" do
  class Widget
    def build(a, b = 10, *rest, c, d: 5, **kw, &blk)
      puts a
      puts b
      puts rest
      puts c
      puts d
      puts kw[:e]
      puts blk.call
    end
  end
  Widget.new.build(1, 2, 3, 4, 5, d: 99, e: 100) { "block!" }
end

part "curry constant lambda" do
  # `curry` walks the chain back to the base proc to learn its arity, which is
  # how it knows which application completes it. The walk resolves a lambda held
  # in a CONSTANT as well as one held in a LOCAL, so the last application of a
  # curried constant gives the result, not another Proc.
  F = ->(a, b) { a + b }
  p F.curry[1][2]
  p F.curry.(1).(2)
  p F.curry[1].call(2)
  p F.curry[1, 2]

  # a local copied from the constant resolves through it
  G = F
  p G.curry[1][2]
  g = F
  p g.curry[1][2]

  # the argument type is irrelevant, and so is the arity
  R = ->(r, v) { r.cover?(v) }
  p R.curry[(1..9)][5]
  S = ->(a, b, c) { a + b + c }
  p S.curry[1][2][3]
  p S.curry[1, 2][3]
  T = ->(a) { a * 2 }
  p T.curry[21]

  # a partial application is still a Proc
  p F.curry[1].class
  p F.curry.class

  # and the local-held lambda keeps working
  f = ->(a, b) { a + b }
  p f.curry[1][2]
end

part "def in class new block yields" do
  # A `def` in expression position (a `Class.new` block) threads its
  # block too.

  k = Class.new do
    def run
      yield 10
    end
  end
  puts k.new.run { |x| x * 2 }
end

part "defined yield no block" do
  # defined?(yield) must reflect whether the current method actually received a
  # block: nil when called without one, "yield" when a block is present.
  def f
    defined?(yield)
  end
  p f                 # no block -> nil
  p f { 1 }           # block    -> "yield"

  # routed through a helper that conditionally yields, to exercise the lowered
  # __yblk__ runtime path rather than a fully-inlined block.
  def g(&blk)
    defined?(yield)
  end
  p g                 # nil
  p g { 42 }          # "yield"
end

part "destructured names are capturable by escaping blocks" do
  # A destructured name is an ordinary local: an escaping block captures it by
  # reference, so a write inside the block is visible after it returns. This
  # regressed once already -- `captures::own_param_names` kept its own copy of
  # the param-name walk and didn't know about destructures, so the name was
  # classified as a block-own local and silently read `nil`.

  def capture((a, b))
    bump = -> { a += 10 }
    bump.call
    [a, b]
  end
  p capture([1, 2])

  def collect((x, y))
    out = []
    [1, 2].each { |i| out << (x * i + y) }
    out
  end
  p collect([10, 1])
end

part "empty block body iterators" do
  # `{ }` and `{ nil }` are the same block, and CRuby answers accordingly. The
  # iterators each read the block body's TAIL to type their result. An empty body
  # gives nil, so each call works and does not report the METHOD as undefined.
  p [].filter_map {}
  p [1, 2].filter_map {}
  p [1, 2].select {}
  p [1, 2].reject {}
  p [1, 2].find {}
  p [1, 2].detect {}
  p [1, 2].flat_map {}
  p [1, 2].group_by {}
  p [1, 2].partition {}
  p [1, 2].take_while {}
  p [1, 2].drop_while {}
  p [1, 2].map {}
  p [1, 2].each {}
  p [1, 2].each_with_index {}
  p [1, 2].each_with_object([]) {}
  p [1, 2].count {}
  p [1, 2].all? {}
  p [1, 2].any? {}
  p [1, 2].none? {}

  # a nil body is a VALUE in a predicate slot, not the absence of one: `void _tN`
  # is not a declaration, so `select { nil }` never compiled either
  p [1, 2].select { nil }
  p [1, 2].reject { nil }
  p [1, 2].map { nil }
  p [1, 2].count { nil }

  # sum accumulates BOXED here: the answer is the init for an empty receiver and
  # a TypeError for a non-empty one, never nil -- typing it nil folded the call
  # away and printed "nil" for `[].sum {}`
  p [].sum {}
  begin
    p [1].sum {}
  rescue TypeError => e
    p e.class
  end

  # the same through other receivers
  p({ a: 1 }.filter_map {})
  p({ a: 1 }.group_by {})
  p (1..3).filter_map {}
  p (1..3).select {}
end

part "empty block param shadow" do
  # A block with an EMPTY body still binds its parameters, so a parameter that
  # shadows an outer local still needs its own slot. The inner and outer
  # parameters can have different types.

  # the first shape: the inner parameter is an array, the outer one an element
  # of the flat_map source
  [].flat_map do |a|
    [].map{}.tap do |a|
    end
  end
  p [1, 2].flat_map { |a| [3, 4].map { |x| x }.tap { |a| }.size.times.to_a }

  # an empty-bodied block whose parameter shadows an outer local of another type
  s = "outer"
  [7].each do |s|
  end
  p s
  n = 5
  %w[a b].each_with_index do |n, i|
  end
  p n

  # the same for a rest parameter and for a block-local, which are renamed on the
  # same pass
  r = 1
  [[8, 9]].each do |*r|
  end
  p r
  q = "keep"
  [1].each do |x; q|
  end
  p q

  # the empty block's own value is still nil, and tap still answers its receiver
  p([1].each { |z| })
  p([5, 6].tap { |z| })
  p([1, 2].map { |z| })
end

part "external singleton def yields its call site block" do
  obj = Object.new
  def obj.greet
    yield "world"
  end
  puts obj.greet { |x| "hello #{x}" }
  def obj.maybe
    block_given? ? yield(5) : "none"
  end
  puts obj.maybe
  puts obj.maybe { |n| n * 100 }
end

part "massign captured proc cell" do
  def make
    p = proc { "orig" }
    esc = lambda { p.call }   # captures p by reference -> p lives in a heap cell
    q = proc { "new" }
    p, n = q, 5               # multi-assign into the captured proc local
    puts n
    esc
  end
  e = make
  puts e.call                 # reads the reassigned p through the closure
end

part "module nested reopen yield" do
  module NS
    class Base
      def self.ping
        "ping"
      end
    end
  end

  module NS
    class Base
      def self.transaction
        yield
      end
      def self.compute
        yield
      end
    end
  end

  puts NS::Base.ping
  puts(NS::Base.transaction { "inside" })
  v = NS::Base.transaction { "assigned" }
  puts v
  n = NS::Base.compute { 41 + 1 }
  p n
end

part "named block parameter can be called explicitly" do
  # A `&block` parameter can be called with `blk.call`.

  class Foo
    def bar(&blk)
      blk.call(5)
    end
  end
  puts Foo.new.bar { |x| x * 2 }
end

part "param referenced only inside an escaping block is" do
  # `n` (a method param) appears ONLY inside the escaping block. It is
  # the method param, not a local of the block. Oracle: 11, 12.

  class Pair
    def each(&blk)
      blk.call(1)
      blk.call(2)
      self
    end
    def add_all(n)
      each { |x| puts x + n }
    end
    def mapped(&blk)
      result = []
      each { |x| result << blk.call(x) }
      result
    end
  end
  Pair.new.add_all(10)
  puts Pair.new.mapped { |x| x * 3 }.length
end

part "proc" do
  # Test &block, Proc.new, proc, Proc#call

  # &block parameter — receive block as Proc
  def apply(x, &block)
    block.call(x)
  end

  puts apply(5) { |n| n * 2 }  # 10

  # Store block in variable
  def make_doubler
    proc { |n| n * 2 }
  end

  doubler = make_doubler
  puts doubler.call(7)  # 14

  # Proc.new
  adder = Proc.new { |n| n + 10 }
  puts adder.call(5)  # 15

  # Pass proc to method
  def transform(x, fn)
    fn.call(x)
  end

  puts transform(3, doubler)  # 6

  # Method with &block forwarding
  def with_logging(x, &blk)
    puts "before"
    result = blk.call(x)
    puts "after"
    result
  end

  with_logging(42) do |n|
    puts n
  end
  # before, 42, after

  puts "done"
end

part "proc arg object" do
  class Wrapper
    def initialize(val)
      @val = val
      @extra = []  # force heap allocation (pointer ivar)
    end

    def value
      @val
    end
  end

  def pass(&block)
    w = Wrapper.new(77)
    block.call(w)
  end

  pass { |w| puts w.value }
end
