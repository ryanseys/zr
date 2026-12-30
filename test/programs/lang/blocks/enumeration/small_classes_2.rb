# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "lambda in escaping block" do
  # A lambda defined INSIDE an escaping block (a stored Proc) captures
  # variables like any other closure.

  # Each closure in `makers` builds and immediately calls a lambda that closes
  # over the closure's own parameter.
  makers = [1, 2, 3].map do |n|
    -> { n * 10 }
  end
  p makers.map(&:call)          # [10, 20, 30]

  # A lambda nested inside a stored block that closes over an enclosing-method
  # local (a shared cell), mutated between calls.
  def build
    total = 0
    adder = ->(x) { total += x }
    [adder, -> { total }]
  end
  add, get = build
  add.call(5)
  add.call(7)
  p get.call                    # 12

  # A lambda returned from within an iterator block, capturing the block param.
  squares = (1..3).map { |i| -> { i * i } }
  p squares.map(&:call)         # [1, 4, 9]
end

part "named block param can be forwarded to another call" do
  # `c` is a `New`-assigned LOCAL inside `go`, not a parameter or an
  # implicit-self call target -- see the self-capture test's comment for
  # why (both are separate, pre-existing, unrelated gaps).

  class Collector
    def each_num(a, b)
      yield a
      yield b
    end
  end
  class Relay
    def go(a, b, &blk)
      c = Collector.new
      c.each_num(a, b, &blk)
    end
  end
  total = 0
  Relay.new.go(3, 4) { |n| total += n }
  puts total
end

part "proc as block arg" do
  def run001(&b001); b001.call(3); end
  tri001 = ->(x) { x * 3 }
  p run001(&tri001)

  def run002(&b002); b002.call(3); end
  pr002 = proc { |x| x * 3 }
  p run002(&pr002)

  def sq003(n) = n * n
  def run003(&b003); b003.call(3); end
  p run003(&method(:sq003))

  def run004(&b004); b004.call(3); end
  p run004(&->(x) { x * 3 })

  def run005; yield 3; end
  tri005 = ->(x) { x * 3 }
  p run005(&tri005)

  def twice(&b); [b.call(1), b.call(2)]; end
  p twice(&->(x) { x + 10 })

  def each_of(a, &b); a.each { |x| b.call(x) }; end
  out = []
  each_of([1, 2, 3], &->(x) { out << x * 2 })
  p out
end

part "singleton class object yields inside class shift obj" do
  obj = Object.new
  class << obj
    def each_pair
      yield 1
      yield 2
      block_given? ? "done" : "noblock"
    end
  end
  collected = []
  r = obj.each_pair { |n| collected << n }
  p collected
  puts r
end
