# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "block forward nilcheck" do
  # Forwarding `&block` into a callee that nil-checks the forwarded block.
  # The combination (forward + nil-check) compiles and runs.

  def inner(&blk) = (blk ? blk.call : 0)
  def outer(&blk) = inner(&blk)

  puts outer { 7 }          # block forwarded through: 7
  puts outer                # no block given: forwarded nil, inner's check -> 0

  def wrap(&b) = inner(&b)
  puts wrap { 6 * 7 }       # value flows through the forwarded block: 42

  # anonymous block forwarding (`&`)
  def anon(&) = inner(&)
  puts anon { 5 }           # 5
  puts anon                 # 0

  # receiver-form: an instance method forwarding into a nil-checking sibling
  # (distinct method names to avoid an unrelated implicit-self resolution quirk)
  class Runner
    def run_inner(&blk) = (blk ? blk.call : -1)
    def run_outer(&blk) = run_inner(&blk)
  end
  r = Runner.new
  puts r.run_outer { 8 }    # 8
  puts r.run_outer          # nil forwarded -> -1
end

part "block param distribution" do
  def m(a)
    yield a
  end
  p(m([1, 2]) { |a, | a })
  p(m([1, 2]) { |a, *b, c, d| [a, b, c, d] })
  p(m([1, 2]) { |a=5, b=4, c=3| [a, b, c] })
  p(m([1, 2]) { |a=5, b, c, d| [a, b, c, d] })
  p(m([1]) { |a, b=5, c=6, d, e| [a, b, c, d, e] })
  p(m([1, 2]) { |a, b=5, c=6, d, e| [a, b, c, d, e] })
  p(m([1, 2, 3]) { |a, b=5, c=6, d, e| [a, b, c, d, e] })
  p(m([1, 2, 3, 4]) { |a, b=5, c=6, d, e| [a, b, c, d, e] })
  p(m([1, 2, 3, 4, 5]) { |a, b=5, c=6, d, e| [a, b, c, d, e] })
  p(m([1, 2, 3, 4, 5, 6]) { |a, b=5, c=6, d, e| [a, b, c, d, e] })
  p(m([1, 2, 3, 4, 5]) { |a, *b, c| [a, b, c] })
  p(m([1, 2, 3]) { |*a, b| [a, b] })
  def m2(x, y, z)
    yield x, y, z
  end
  p(m2(1, 2, 3) { |a, *b, c| [a, b, c] })
  p(m2(1, 2, 3) { |a, b=9, c| [a, b, c] })
end

part "closure capture float" do
  # A closure that captures a float-typed outer variable: the capture rides a
  # native double cell, so reads, writes, and compound-assignment all work. (A
  # proc that also takes a float parameter is still rejected, since float proc
  # arguments ride the truncating int slot.)

  # mutate a captured float accumulator across several calls
  def running_total
    total = 0.0
    add_half = -> { total += 0.5 }
    add_half.call
    add_half.call
    add_half.call
    total
  end
  puts running_total

  # read-only capture of a float
  def scaled
    factor = 2.5
    scale = -> { factor * 10.0 }
    scale.call
  end
  puts scaled

  # capture mutated inside the proc, then read back in the enclosing scope
  def accumulate
    acc = 1.0
    bump = -> { acc *= 2.0 }
    bump.call
    bump.call
    acc
  end
  puts accumulate

  # int and float captures coexisting in one proc
  def mixed
    n = 0
    sum = 0.0
    step = -> { n += 1; sum += 1.5 }
    step.call
    step.call
    "#{n}/#{sum}"
  end
  puts mixed
end

part "container typing compile gaps" do
  # Three shapes that did not compile at all, each for its own reason.

  # A multiple-assignment target captured by a later block. The target lives in a
  # heap cell, and the assignment named `lv_<name>` -- a variable that was never
  # declared, with the cell sitting right beside it in the same function.
  def build
    [1, ["a", "b"], "tail"]
  end

  n, list, tail = build

  list.each do |s|
    p [n, s, tail]
  end

  # A parameter defaulting to an empty `{}`, with no key evidence at the call
  # site. The body writes String keys into it, and they stay Strings.
  def flat(node, acc = {})
    node.each { |key, value| acc[key.to_s] = value }
    acc
  end

  p flat({ "a" => 1 })
  p flat({ "b" => 2, "c" => 3 })

  # A defaulted accumulator whose key is already right stays as it is
  def tally(words, acc = {})
    words.each { |w| acc[w] = (acc[w] || 0) + 1 }
    acc
  end

  p tally(["x", "y", "x"])

  # Hash#select / #reject whose block value is only known at run time -- here the
  # block calls a Proc held as the hash value. The predicate was emitted as
  # `!(value)`, and a boxed value is a struct, which does not compile.
  checks = { "big" => ->(v) { v > 1 }, "small" => ->(v) { v < 1 } }
  p checks.reject { |_k, check| check.call(3) }.keys
  p checks.select { |_k, check| check.call(3) }.keys

  # the same predicate with an ordinary boolean block still works
  nums = { "a" => 1, "b" => 5 }
  p nums.select { |_k, v| v > 2 }.keys
  p nums.reject { |_k, v| v > 2 }.keys
end

part "defined yield reflects block presence at runtime" do
  # defined?(yield) is nil without a block, "yield" with one.

  def f
    defined?(yield)
  end
  p f
  p f { 1 }
  def g(&blk)
    defined?(yield)
  end
  p g
  p g { 42 }
end

part "initialize block param" do
  # An explicit `&blk` block parameter on initialize is threaded through .new:
  # the constructor accepts the block and forwards it, so a stored block can be
  # called later.
  class Widget
    def initialize(&blk)
      @cb = blk
    end
    def fire = @cb.call(10)
  end
  puts Widget.new { |x| x * 3 }.fire

  # block combined with a positional argument
  class Handler
    def initialize(name, &cb)
      @name = name
      @cb = cb
    end
    def run(x) = "#{@name}: #{@cb.call(x)}"
  end
  puts Handler.new("double") { |n| n * 2 }.run(21)

  # optional block: absent -> nil ivar
  class Maybe
    def initialize(&blk)
      @blk = blk
    end
    def has? = !@blk.nil?
  end
  puts Maybe.new { }.has?
  puts Maybe.new.has?
end

part "massign proc cell nil" do
  # Multi-assign of nil into a captured Proc variable sets it to nil, and the
  # closure that captured it then sees nil.
  def make
    p = proc { "orig" }
    esc = lambda { p ? p.call : "was nil" }   # captures p -> heap cell
    p, n = nil, 5                             # nil into the captured proc cell
    puts n
    esc
  end
  e = make
  puts e.call
end

part "proc called from two scopes" do
  # A proc handed to a method is called from there as well as from the scope
  # that made it. The two sites pass different types, so the params cannot be
  # pinned to the visible one.
  sink = proc { |x| x.size }

  def feed(s)
    rows = [[1], [2], [3]]
    s.call(rows)
  end

  p feed(sink)
  p sink.call([1, 2])
  p sink.call("abcd")

  double = proc { |n| n * 2 }

  def apply(f, v)
    f.call(v)
  end

  p apply(double, 21)
  p double.call(3)
end

part "proc capture enclosing lambda" do
  # A proc closing over an ENCLOSING lambda/proc's variables: the
  # enclosing proc's frame owns the variable, so its prologue materializes the
  # heap cell and the inner proc captures the cell pointer. The proc's own **kw
  # param also binds (the whole trailing kwargs hash).
  g = ->(x) { ->{ x } }
  p(g.call(5).call)
  p(g.call(7).call)
  # counter factory: reassignment through the cell, one cell per outer call
  make = ->(start) { ->{ start += 1 } }
  c1 = make.call(10)
  p c1.call
  p c1.call
  c2 = make.call(100)
  p c2.call
  p c1.call
  # string capture and multi-level
  tag = ->(prefix) { ->(x) { "#{prefix}:#{x}" } }
  p tag.call("id").call(5)
  adder = ->(a) { ->(b) { a + b } }
  p adder.call(3).call(4)
  # own **kw param
  p(->(a, **kw) { [a, kw] }.call(1, x: 2))
  p(->(a, **kw) { [a, kw] }.call(1))
  opts = ->(a, **kw) { kw.length + a }
  p opts.call(1, x: 2, y: 3)
end

part "proc capture nested frame" do
  [1].each do |k|
    values = [2]
    f = ->(e) { values.include?(k) }
    p f.call(0)
  end

  [3].each do |k|
    values = [3]
    f = ->(e) { values.include?(k) }
    p f.call(0)
  end

  g = lambda {
    names = ["a"]
    f = ->(e) { names.include?(e) }
    p f.call("a")
    p f.call("b")
  }
  g.call

  %w[x y].each_with_index do |s, i|
    seen = []
    add = -> { seen << "#{s}#{i}" }
    add.call
    add.call
    p seen
  end
end

part "proc closure" do
  # Proc closures capture outer locals, and a write in the proc changes
  # the captured local.

  # Escaping closure with mutation
  def make_counter
    n = 0
    proc { n = n + 1; n }
  end

  c = make_counter
  puts c.call
  puts c.call
  puts c.call

  # Read-only escaping closure
  def make_adder(base)
    proc { |n| n + base }
  end
  add5 = make_adder(5)
  puts add5.call(3)
  puts add5.call(10)

  # Non-escaping closure with multiple captures and mutation
  def apply_twice(x)
    total = 0
    count = 0
    doubler = proc { |n| total = total + n * 2; count = count + 1 }
    doubler.call(x)
    doubler.call(x)
    puts total
    puts count
  end
  apply_twice(5)

  # Two procs capturing the same local — mutations must propagate
  def make_pair
    shared = 100
    inc = proc { shared = shared + 1 }
    inc.call
    inc.call
    shared
  end
  puts make_pair
end

part "proc curry" do
  # Proc#curry completion typing: a curried application stays a curry until it
  # reaches the proc's arity, when it realizes to the proc's (int) result -- so a
  # completed curry is a first-class int (printable with `p`, usable in
  # arithmetic), while a partial application is still a curry awaiting more args.
  add = ->(a, b) { a + b }
  sub = ->(a, b) { a - b }
  mul3 = ->(a, b, c) { a * b * c }

  # direct chains realize to int
  p add.curry[5][3]                 # 8
  p sub.curry[10][3]                # 7
  p mul3.curry[2][3][4]             # 24

  # a completed curry is an ordinary int value
  total = add.curry[10][20]
  p total + 1                       # 31
  p add.curry[2][3] * 10            # 50
  p [add.curry[1][2], add.curry[3][4]]  # [3, 7]

  # partial applications held in variables, completed later
  add5 = add.curry[5]
  p add5[3]                         # 8
  p add5[100]                       # 105

  f = mul3.curry[2]
  g = f[3]
  p g[4]                            # 24
  p f[5][6]                         # 60

  # empty curry then full application
  cc = add.curry
  p cc[10][20]                      # 30

  # .call / .() forms also complete
  p add.curry.call(7).call(8)       # 15
end

part "redo in an argument or an element runs the block again" do
  # `redo` starts the block again also from inside an argument, an element,
  # a piece of a string or an assignment's value, where some values of the
  # expression are already there.
  def two(a, b) = [a, b]
  n = 0
  p([1].map { |x| n += 1; two(x, (redo if n < 3; n)) })
  n = 0
  p([1].map { |x| n += 1; [x, (redo if n < 3; n), 4] })
  n = 0
  p([1].map { |x| n += 1; "#{x}#{redo if n < 3; n}" })
  n = 0
  p([1].map { |x| n += 1; { x => (redo if n < 3; n) } })
  n = 0
  [1].each { |x| n += 1; a, b = x, (redo if n < 3; n); p [a, b] }
  n = 0
  [1].each { |x| n += 1; begin; two(1, (redo if n < 3; n)); ensure; p [:ensure, n]; end }
  i = 0
  while i < 2
    i += 1
    n += 1
    p two(i, (redo if n < 6; n))
  end
  n = 0
  [1].each { |x| n += 1; two(1, begin; redo if n < 3; n; ensure; p [:inner, n]; end) }
  n = 0
  [1].each { |x| n += 1; two(*[1], *(redo if n < 3; [n])).then { |v| p v } }
  n = 0
  [1].each { |x| n += 1; x.then { |y| two(y, y) } + two(1, begin; raise "x"; rescue; redo if n < 3; n; end); p n }

  # A block that a `break` also leaves, in a method that does nothing else.
  def once_more
    i = 0
    1.times do
      break if i > 1
      i += 1
      two(1, (redo if true; 2))
    end
    i
  end
  p once_more
end

part "safe nav block family" do
  # `v&.<enumerable> { }` on a nil receiver answers nil. The element-loop
  # lowerings walk the receiver without looking at the call operator, so they ran
  # on the very nil the guard exists to stop.
  def pick(n) = n > 0 ? [1, 2, 4, 5] : nil

  def probe(v)
    [v&.map { |x| x },
     v&.flat_map { |x| x },
     v&.select { |x| x > 2 },
     v&.reject { |x| x > 2 },
     v&.filter_map { |x| x if x > 2 },
     v&.partition { |x| x > 2 },
     v&.group_by { |x| x > 2 },
     v&.sort_by { |x| -x },
     v&.min_by { |x| -x },
     v&.count { |x| x > 2 },
     v&.sum { |x| x },
     v&.each { |x| x },
     v&.each_with_index { |x, i| x }]
  end

  p probe([1, 2, 4, 5])
  p probe(nil)
end

part "splat delete and block tail iter" do
  # Hash#delete with a splatted argument list: the splat gives the one key.
  k001 = [:a]
  h001 = { a: 1 }
  h001.delete(*k001)
  p h001

  k002 = [:a]
  p({ a: 1 }.delete(*k002))

  h003 = { a: 1 }
  v003 = h003.delete(*k002)
  p v003

  # An iterator in the tail position of a BLOCK: a receiver-returning iterator
  # gives its receiver as the value of the block.
  def y001
    yield({ "a" => 1 })
  end
  p(y001 { |h| h.each { |k, v| nil } })

  def y002
    yield([1, 2])
  end
  p(y002 { |a| a.each { |x| nil } })

  def y003
    yield(1..2)
  end
  p(y003 { |r| r.each { |x| nil } })

  def y004
    yield(2)
  end
  p(y004 { |n| n.times { |i| nil } })

  # consuming it explicitly inside the block kept working
  def y005
    yield({ "a" => 1 })
  end
  p(y005 { |h| r = h.each { |k, v| nil }; r })
end

part "top level def called from a lambda" do
  def base
    40
  end
  f = ->(x) { base + x }
  puts f.call(2)
end

part "top level def with block and yield" do
  def twice
    yield 1
    yield 2
  end
  twice { |i| puts "got #{i}" }
end

part "toplevel kwrest block param" do
  class App
    def initialize(title:, body:)
      @title = title
      @body = body
    end

    def render
      puts @title
      @body.call
    end
  end

  # Top-level def combining `**kwrest` with `&block`, passing the block local
  # as a kwarg to a `.new` call site.
  def app(title = nil, **_chrome, &block)
    App.new(title: title || "default", body: block)
  end

  app("hello") { puts "ran" }.render
end
