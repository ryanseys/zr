# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a block passed to a constructor is called once per element" do
  class Pool
    def initialize(size)
      @free = []
      i = 0
      while i < size
        @free.push(yield)
        i += 1
      end
    end
    def first
      @free[0]
    end
    def count
      @free.length
    end
  end

  counter = 0
  p = Pool.new(2) do
    counter += 1
    "handle-#{counter}"
  end
  puts p.first
  puts p.count

  class Acc
    def initialize(n)
      @vals = []
      i = 0
      while i < n
        @vals.push(yield(i))
        i += 1
      end
    end
    def all
      @vals
    end
  end

  a = Acc.new(3) { |x| x * 10 }
  puts a.all.inspect
end

part "block nil fill" do
  # An unfilled int-typed block/proc param holds the SP_INT_NIL sentinel.
  # Collected into an array and inspected it must render as nil, not the
  # raw INT64_MIN sentinel.

  # Trailing param left unfilled -> nil inside the returned array.
  p proc { |a, b| [a, b] }.call(1)

  # A bare unfilled param still renders nil on its own (don't regress).
  p proc { |a, b| a }.call(1)

  # Multiple unfilled params.
  p proc { |a, b, c| [a, b, c] }.call(7)

  # Block passed through a method param so the call is not constant-folded.
  def run(&blk) = blk.call(1)
  p run { |a, b| [a, b] }
end

part "block with more params than yielded values nil fills" do
  # `puts` on `nil` prints an empty line -- real Ruby's own behavior, and
  # avoids `Object#inspect` (a separate, unrelated, unimplemented method).

  class Collector
    def each_one(a)
      yield a
    end
  end
  Collector.new.each_one(1) { |a, b| puts a; puts b }
end

part "forwarding params forward positionals keywords and block" do
  # `...` is real now (G3): it desugars to internal `*__fwd_rest,
  # **__fwd_kw, &__fwd_blk` params referenced by the call-site `...`.

  def target(a, b, mode: "m")
    r = yield if block_given?
    "#{a}/#{b}/#{mode}/#{r.inspect}"
  end
  def fwd(...)
    target(...)
  end
  puts fwd(1, 2, mode: "z") { "blk" }
end

part "iter block autosplat" do
  # A flat multi-param block over an array of arrays auto-splats each element
  # across the params (CRuby block semantics) in every element-loop method,
  # not just each/map: filter_map/count/any?/all?/one?/find/take_while/
  # drop_while/partition too.
  DIRS = [[10, 1], [20, 2], [30, 3]]

  puts DIRS.filter_map { |a, b| a + b if a > 15 }.inspect
  puts DIRS.count { |a, b| a > 15 }
  puts DIRS.any? { |a, b| b > 2 }
  puts DIRS.all? { |a, b| b > 0 }
  puts DIRS.none? { |a, b| b > 9 }
  puts DIRS.one? { |a, b| a == 20 }
  puts DIRS.find { |a, b| a > 15 }.inspect
  puts DIRS.take_while { |a, b| a < 25 }.inspect
  puts DIRS.drop_while { |a, b| a < 25 }.inspect
  puts DIRS.partition { |a, b| a > 15 }.inspect
  puts DIRS.select { |a, b| a > 15 }.inspect
  puts DIRS.reject { |a, b| a > 15 }.inspect
  puts DIRS.min_by { |a, b| -a }.inspect
  puts DIRS.sort_by { |a, b| -a }.inspect
  puts DIRS.flat_map { |a, b| [a, b] }.inspect

  # group_by buckets keyed by a runtime-computed bool: exercises both the
  # autosplat and boxed-bool key equality (Hash#inspect spacing differs across
  # CRuby versions, so print the buckets instead)
  g = DIRS.group_by { |a, b| b.odd? }
  puts g[true].inspect
  puts g[false].inspect

  # a bare `next` mid-block filters the element out (the Game of Life shape:
  # neighbours = DIRECTIONS.filter_map with bounds checks + hash read)
  cells = {}
  5.times { |x| cells[x.to_s] = x * 10 }
  picked = [[-1, 0], [1, 0], [9, 9]].filter_map do |dx, dy|
    nx = 2 + dx
    if nx < 0 || nx >= 5
      next # out of bounds
    end
    cells[nx.to_s]
  end
  puts picked.inspect

  # boxed bool as a hash key must be equal to itself across separate boxings
  h = {}
  h[1.odd?] = 1
  h[3.odd?] = h[1.odd?] + 10
  h[2.odd?] = 100
  puts h.size
  puts h[true]
  puts h[false]
end

part "new with block no block param" do
  # `Klass.new { ... }` where `initialize` declares no block parameter. Ruby runs
  # the block through `Proc.new`/`block_given?` and otherwise ignores it; zr's
  # static `.new` path passes it as a second argument to an `initialize` whose
  # generated signature has no block slot, so the generated program does not
  # compile.
  class Bag
    def initialize(**kw)
      @kw = kw
    end

    def show = @kw.inspect
  end

  p Bag.new(a: 1) { :ignored }.show
end

part "setter yields assigned value" do
  # The value of a setter call, `obj.x = v`: the argument as written, in value
  # position, at a method's tail, and through a receiver whose class is only
  # known at run time, for hand-written writers and attr_writer alike.
  # CRuby generated the expectations.
  class Node
    attr_reader :label, :weight
    attr_accessor :tag
    def initialize; @label = ""; @weight = 0; @tag = nil; end
    def label=(v); @label = v.to_s; :ignored; end
    def weight=(v); @weight = v; 99; end
    def set_weight(v); self.weight = v; end        # tail position, hand-written
    def set_tag(v); self.tag = v; end              # tail position, attr_accessor
  end

  n = Node.new
  p(n.label = 42)          # the Integer as written, not the String stored
  p n.label
  p(n.weight = 7)
  x = (n.weight = 8); p x
  y = n.weight = 20; p y
  p n.set_weight(10)
  p n.set_tag(11)
  p(n.weight = nil)
  p(n.weight = "s")
  p(n.tag = [1, 2])
  n.weight = 13; p n.weight   # statement position stores as before

  # a receiver whose class is only known at run time
  r = [Node.new, "x"][0]
  p(r.weight = 5)
  p(r.tag = 6)
  def poly_tail(o); o.weight = 7; end
  p poly_tail(r)
  def poly_tail_attr(o); o.tag = 8; end
  p poly_tail_attr(r)
  p(r.weight = nil)
  p(r.label = 3.5)
  p r.label
  w = (r.weight = "poly-str"); p w
  begin
    q = [Node.new, "x"][1]
    q.weight = 1
  rescue NoMethodError => e
    puts "NoMethodError: #{e.message[0, 25]}"
  end
end

part "yield fills the block s missing parameters with nil" do
  def show2
    yield
  end
  show2 { |a, b| puts "a=#{a.inspect} b=#{b.inspect}" }

  def show3
    yield 1
  end
  show3 { |a, b, c| puts "a=#{a.inspect} b=#{b.inspect} c=#{c.inspect}" }

  def multi
    yield 1, 2
    yield 3
  end
  multi { |p, q| puts "p=#{p.inspect} q=#{q.inspect}" }

  def one
    yield 10
  end
  one { |x, y| puts x.nil?; puts y.nil? }
end

part "yield into local divergent" do
  # A yield-inlined method assigning its yield to a LOCAL, called with blocks of
  # divergent value types: the local must be a boxed carrier so each site boxes
  # its own value (it settled the local from the first site otherwise).
  module NS
    class Base
      def self.ping = "ping"
    end
  end
  module NS
    class Base
      def self.transaction
        result = yield
        result
      end
    end
  end
  a = NS::Base.transaction { "str" }
  b = NS::Base.transaction { 42 }
  puts a
  puts b

  # a body that further consumes the yielded local
  class W
    def self.wrap
      r = yield
      "[#{r.inspect}]"
    end
  end
  p W.wrap { "s" }
  p W.wrap { 7 }
  p W.wrap { [1, 2] }
end
