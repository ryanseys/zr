# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a relay s own return inside a begin returns the relay not" do
  # Through a relay that has a `return` of its own INSIDE the begin: it really
  # does catch, and must still tell the two apart.
  def both
    begin
      yield 7
      return :inner
    rescue StandardError
      :r
    end
  end
  def c7; both { |v| return v }; :no; end
  p c7
  p both { :ignored }
end

part "a return passes a relay whose begin has an ensure but no" do
  # Through a relay that has a `begin`/`ensure` -- no `return` of its own, so it
  # has nothing to catch.
  def ensured
    begin
      yield 9
    ensure
      nil
    end
    :fell
  end
  def c5; ensured { |v| return v }; :no; end
  p c5
end

part "a return passes several relays and still reaches its home" do
  def rescued
    yield 8
  rescue StandardError
    :r
  else
    :fell
  end
  def c6; rescued { |v| return v }; :no; end
  p c6
end

part "a return travels out of a block a builtin yielded to" do
  def lazily
    [1, 2, 3].lazy.map { |x| x * 2 }.each { |v| yield v }
    :fell
  end
  def c4; lazily { |v| return v }; :no; end
  p c4
end

part "a return travels out through an enumerator and through a" do
  # Through an Enumerator, and through a lazy chain.
  def three
    Enumerator.new { |y| y << 1; y << 2 }.each { |v| yield v }
    :fell
  end
  def c3; three { |v| return v }; :no; end
  p c3
end

part "a return travels out through send" do
  class Relay
    def go(&b)
      begin
        __send__(:inner, &b)
      rescue StandardError
        :r
      end
      :fell
    end
    def inner = yield(:through_send)
  end
  def c9; Relay.new.go { |v| return v }; :no; end
  p c9
end

part "a return travels out through two nested blocks and an" do
  # Through two nested blocks and an explicit `&b`.
  def two(&b)
    [1, 2].each { |x| [3, 4].each { |y| b.call(x * y) } }
    :fell
  end
  def c2; two { |v| return v }; :no; end
  p c2
end

part "a return whose home has already unwound raises" do
  # A `return` whose home has already unwound is a LocalJumpError, not a jump
  # into a dead frame.
  def escapee = proc { return :gone }
  begin
    escapee.call
  rescue LocalJumpError => e
    p [:local_jump, e.reason]
  end
end

part "a while modifier re reads the method in its condition on" do
  class Counter
    def initialize
      @n = 0
    end
    def n
      @n
    end
    def step
      @n = @n + 1
    end
    def under?(limit)
      n < limit
    end
  end
  c = Counter.new
  c.step while c.under?(5)
  puts c.n
end

part "break in a define method body returns" do
  # `define_method(:go) { break :early }` answers `:early`: the block BECAME
  # the method, so there is no yielding call left to break out of, and CRuby
  # applies its lambda rule -- `break` returns from the method. rake's
  # `define_method(:execute) { ... break if @failure ... }` (cxxproject) is
  # the corpus shape. A real `def` cannot reach this: CRuby rejects a bare
  # `break` in a method body outright.
  class Runner
    def initialize(failed) = @failure = failed

    define_method(:execute) do |arg|
      break :bailed if @failure

      "ran #{arg}"
    end

    # A bare `break` with no value answers nil, like a bare `return`.
    define_method(:blank) { break }

    # ...and a `break` still breaks the INNER call when one is written between
    # it and the method body.
    define_method(:scan) do |items|
      found = nil
      items.each do |i|
        if i > 2
          found = i
          break
        end
      end
      break :none if found.nil?

      found
    end
  end

  p Runner.new(false).execute(:job)
  p Runner.new(true).execute(:job)
  p Runner.new(false).blank
  p Runner.new(false).scan([1, 2, 5, 9])
  p Runner.new(false).scan([1, 2])

  # The singleton spelling takes the same rule.
  class Gate
    define_singleton_method(:open?) { break false }
  end
  p Gate.open?
  puts "still running"
end

part "break in a while condition leaves the loop" do
  # A `while` loop is entered before its condition runs, so a `break` or
  # `next` in the condition belongs to that loop: at the top level, in a
  # method, and in a block, where it leaves the loop and not the block.
  i = 0
  p(while (i += 1; i < 3 or break :done); end)

  def f
    j = 0
    while (j += 1; j < 5 or break j * 10); end
  end
  p f

  k = 0
  p [1].map { while (k += 1; k < 2 or break :inner); end }

  n = 0
  seen = []
  while (n += 1; next if n == 2; seen << n; n < 4); end
  p seen

  m = 0
  p(until (m += 1; m > 2 and break :stopped); end)
end

part "case tail all arms return" do
  # A tail `case` whose every arm leaves the function has no value of its own.
  # The method's value comes from the `return`s, as with the if/elsif/else form
  # of the same dispatch. d3 keeps the mixed shape honest: one arm returns, the
  # others carry a value, so the case still IS the method's value.
  def d1(n)
    case n
    when 1 then return [1, 2]
    when 2 then return [3]
    else return []
    end
  end

  def d2(n)
    case n
    when 1
      return "one"
    else
      raise ArgumentError, "bad"
    end
  end

  def d3(n)
    case n
    when 1 then return "a"
    when 2 then "b"
    else "c"
    end
  end

  def d4(n)
    case n
    when 1 then return 10
    else return 20
    end
  end

  p d1(1), d1(9)
  p d2(1)
  begin
    d2(2)
  rescue ArgumentError => e
    p e.message
  end
  p d3(1), d3(2), d3(9)
  p d4(1), d4(2)
end

part "collatz" do
  def steps(n)
    count = 0
    while n != 1
      if n % 2 == 0
        n = n / 2
      else
        n = 3 * n + 1
      end
      count = count + 1
    end
    count
  end
  puts steps(27)
  puts steps(1)
  puts steps(97)
end

part "concealed class answers nil until reopened" do
  def probe? = false
  if probe?
    class Ghost
      def x = 1
    end
  end
  if defined?(Ghost)
    puts "have ghost"
  else
    puts "no ghost"
  end
  class Ghost
    def y = 2
  end
  puts defined?(Ghost)
  puts Ghost.new.y
  begin
    Ghost.new.x
  rescue NoMethodError => e
    puts "NoMethodError"
  end
end

part "heterogeneous tuple return" do
  def kv(s)
    return nil, nil if s.empty?
    return s, s
  end

  a, b = kv("x")
  p [a, b]
  c, d = kv("")
  p [c, d]

  def mixed(s)
    return 1, 1, 1 if s == "i"
    return "a", "b", "c" if s == "s"
    return nil, nil, nil
  end

  e, f, g = mixed("i")
  p [e, f, g]
  h, i, j = mixed("s")
  p [h, i, j]
  k, l, m = mixed("x")
  p [k, l, m]

  def partial(s)
    return s, 1 if s.empty?
    return s, "x"
  end

  n, o = partial("")
  p [n, o]
  q, r = partial("y")
  p [q, r]
end

part "logical value return" do
  def assert_equal(expected, actual)
    if expected != actual
      raise "logical value return mismatch"
    end
  end

  assert_equal(2, 1 && 2)
  assert_equal(nil, nil && 2)
  assert_equal(nil, false || nil)
  assert_equal(false, false && 3)
  assert_equal(true, true || nil)
  assert_equal(nil, true && nil)
  assert_equal(4, false || 4)

  puts "ok"
end

part "loop break value" do
  # A valued break out of Kernel#loop is the value of the loop -- and, when the
  # loop is a method's tail expression, of the method.
  def factor; i = 0; loop { i += 1; break i * 10 if i >= 3 }; end
  p factor
  def labelled; n = 0; r = loop { n += 1; break "done:#{n}" if n == 2 }; r; end
  p labelled
  def novalue; x = 0; loop { x += 1; break if x > 5 }; x; end
  p novalue
  def after; loop { break }; 99; end
  p after
end

part "loop in value position" do
  # A `while`/`until`/`loop`/`for` written where a value is READ: the loop
  # itself is worth nil (`for` its collection), and a `break v` its own.
  r = while true
    break :val
  end
  p r
  i = 0
  q = while i < 3
    i += 1
  end
  p q
  n = 0
  z = until n >= 2
    n += 1
    break n if n == 2
  end
  p z
  f = for x in [1,2,3]
    break :early if x == 2
  end
  p f
  g = for y in [1,2]
  end
  p g
  l = loop do
    break 42
  end
  p l
  h = [1,2].map { |v| (while false; end) || v }
  p h
end

part "multi return" do
  def divmod(a, b)
    [a / b, a % b]
  end

  q, r = divmod(17, 5)
  puts q  # 3
  puts r  # 2

  # Swap
  x = 10
  y = 20
  x, y = y, x
  puts x  # 20
  puts y  # 10

  # From array literal
  a, b, c = [100, 200, 300]
  puts a  # 100
  puts b  # 200
  puts c  # 300

  # Multiple return values used in expressions
  def minmax(a, b)
    if a < b
      [a, b]
    else
      [b, a]
    end
  end

  lo, hi = minmax(42, 7)
  puts lo  # 7
  puts hi  # 42

  puts "done"
end

part "next in proc and yield" do
  # `next` leaves the BLOCK with its value. Three emission contexts: a _proc_N
  # function body (next = the proc's return), a yield-inlined block splice
  # (next = leave the do{}while(0) wrapper with the value), and a genuine loop
  # (next = plain continue -- must stay untouched).
  a = []
  -> {
    a << 1
    next
    a << 2
  }.call
  p a
  f = -> { next 42; 7 }
  p f.call
  def r(val)
    v = yield()
    val == v
  end
  p r(nil) { next }
  p r(1) { next 1 }
  p r(5) { 5 }
  g = proc { [1, 2, 3].each { |i| next if i == 2; a << i }; a.length }
  p g.call
end

part "next in then block" do
  def pick(n)
    n.then do |v|
      next [] if v.zero?
      next [v] if v < 10
      [v, v * 2]
    end
  end

  p pick(0)
  p pick(3)
  p pick(20)

  p(
    [1, 2].flat_map do |v|
      v.then do |x|
        next [] if x == 1
        [x]
      end
    end
  )

  def tally(n)
    seen = []
    n.tap do |v|
      next if v.negative?
      seen << v
    end
    seen
  end

  p tally(-1)
  p tally(7)

  h = 0.then do |v|
    next({}) if v.zero?
    { "k" => v }
  end
  p h

  s = "ab".then do |t|
    next "-" if t.empty?
    t.upcase
  end
  p s
end

part "or return expression" do
  def fetch006(h006, k006)
    v006 = h006[k006] or return
    v006
  end
  p fetch006({ a: 1 }, :a)
  p fetch006({ a: 1 }, :b)

  def g(x)
    y = x or return "none"
    "got #{y}"
  end
  p g(nil)
  p g(5)

  def h(x)
    y = x || return
    y * 2
  end
  p h(3)
  p h(nil)

  def sum_positive(a)
    t = 0
    a.each do |v|
      v > 0 or next
      t += v
    end
    t
  end
  p sum_positive([1, -2, 3])

  def first_neg(a)
    found = nil
    a.each do |v|
      v < 0 and break
      found = v
    end
    found
  end
  p first_neg([1, 2, -3, 4])
end

part "return inside while" do
  def first_over(limit)
    i = 0
    while true
      i = i + 1
      if i * i > limit
        return i
      end
    end
  end
  puts first_over(50)
  puts first_over(0)
  def early(n)
    return "neg" if n < 0
    "pos"
  end
  puts early(-1)
  puts early(1)
  def bare
    return
  end
  p bare
end
