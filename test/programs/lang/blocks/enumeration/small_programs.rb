# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "curry block and zero arg" do
  add001 = ->(a, b) { a + b }.curry[10]
  p [1, 2, 3].map(&add001)
  p(->() { 5 }.curry.call)
  c002 = ->() { 5 }.curry
  p c002.call
  p c002[]
  mul = ->(a, b) { a * b }.curry
  p [1, 2, 3].select(&mul[1]).class
  p [4, 5].map(&->(a, b) { a * b }.curry[3])
end

part "empty literal block param" do
  # An unused block parameter over an empty literal has no element type to infer
  # from. The block does not run, and the call gives the receiver.
  p([].each_with_index { |x, i| p i })
  p([1, 2].each_with_index { |x, i| p [x, i] })
  p([].each_with_index { |x, i| p x })
  p([].each { |x| p x })
  p([].map { |x| x })
  h = {}
  p(h.each_with_index { |pair, i| p i })
end

part "empty literal unused block param" do
  p([].map { |x| 1 })

  p([].each_with_object([]) { |x, a| a })     # => []
  p([].each_with_object(0) { |x, a| a })      # => 0
  p([].each_with_object("s") { |x, a| a })    # => "s"
  p([].each_with_object([]) { |_x, a| a })    # => []

  p([].map { |x| x })                             # => []
  p([1].map { |x| 1 })                            # => [1]
  a = []; p(a.map { |x| 1 })                      # => []
  p([].each { |x| 1 })                            # => []
  p([].each_with_object([]) { |x, a| a << x })    # => []
  p([1].each_with_object([]) { |x, a| a })        # => []
  p([].each_with_index { |x, i| i })              # => []

  p([].select { |x| 1 })
  p([].reject { |x| true })
  p([].flat_map { |x| [1] })
  p([].each_with_index { |x, i| 1 })
  p([].sort_by { |x| 1 })
  p({}.map { |k, v| 1 })
  p([].map { |x| x })
  p([1, 2].map { |x| 1 })
end

part "nested block captures own local" do
  # A nested escaping closure that captures the ENCLOSING block's own local
  # (not just the block param). That local must become a shared cell, declared
  # once. The inner closure reads the value, not nil.

  adders = []
  [1, 2, 3].each do |n|
    base = n * 100          # the block's own local
    adders << -> { base + n }
  end
  p adders.map(&:call)      # [101, 202, 303]

  # The own local is mutated after the capturing closures are built, and every
  # closure observes the final value through the shared cell.
  procs = []
  [10, 20].each do |k|
    acc = 0
    procs << -> { acc }
    acc = k + 1
    procs << -> { acc }
  end
  p procs.map(&:call)       # [11, 11, 21, 21]
end

part "poly map empty block" do
  p({1 => [2]}.map { |k, g| g.map {} })

  box = [[2, 3]]
  p(box.map { |g| g.map {} })
  p(box.map { |g| g.map { |x| } })

  nested = [["a"], ["b", "c"]]
  p(nested.map { |g| g.map {} })
  p(nested.map { |g| g.map { |s| s.upcase } })
end

part "proc source location var" do
  # Proc#source_location resolves through a local whose sole write is a proc
  # literal. --no-line-map zeroes lines, so assert structure only.
  a = ->(x) { x }
  p a.source_location.is_a?(Array)
  p a.source_location.length
  b = proc { 1 }
  p b.source_location.is_a?(Array)
end
