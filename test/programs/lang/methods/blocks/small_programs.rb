# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "proc compose method operand" do
  # Proc#>> / #<< with a Method operand composes through Method#to_proc, whose
  # trampoline publishes its boxed result, so the intermediate value has the
  # correct type.
  inc = ->(x) { x + 1 }
  dbl = 2.method(:*)
  g = (inc >> dbl)
  p(g.call(4))
  p((dbl >> inc).call(4))
  p((inc << dbl).call(4))
  half = ->(x) { x * 10 }
  p((dbl >> half).call(3))
end

part "proc destructured parameters" do
  p(->((a, b)) {}.parameters)
  p(proc { |(a, b)| }.parameters)
  p(->(x, (a, b)) {}.parameters)
  p(->((a, b)) {}.call([1, 2]))
  p(->(x) {}.call(3))
  p(->(x) { x }.parameters)
  p(->((a, b)) { a + b }.call([1, 2]))
  p(proc { |(a, b)| b }.call([3, 4]))
end

part "proc parameters lambda kw" do
  # Proc#parameters(lambda:) forces the reporting view: true reports plain
  # positionals as :req, false as :opt, nil follows the receiver's own nature.
  # Defaulted positionals stay :opt in every view, and rest/key/block kinds
  # never change. Numbered params on a lambda report :req, not :opt.
  p proc { |x, y| }.parameters
  p proc { |x, y| }.parameters(lambda: true)
  p ->(x, y) {}.parameters
  p ->(x, y) {}.parameters(lambda: false)
  p proc { |x, y=1| }.parameters(lambda: true)
  p ->(x, y=1) {}.parameters(lambda: false)
  p proc { |a, *r, k: 1, &b| }.parameters(lambda: true)
  p proc { |x| }.parameters(lambda: nil)
  pr = proc { |x, y| }
  p pr.parameters(lambda: true)
  p lambda { _1 }.parameters
  p proc { _1 + _2 }.parameters(lambda: true)
end

part "proc parameters reflect the signature" do
  p proc { |x, y| }.parameters
  p lambda { |x, y| }.parameters
  p proc { |a, b = 1, *c, d, k:, m: 2, **n, &blk| }.parameters
  p ->(a, b) { }.parameters
  p proc { |*| }.parameters
  p proc { |**| }.parameters
end

part "proc parameters source names" do
  # `Proc#parameters` reports the names the PROGRAM wrote, never names that the
  # compiler makes.
  #
  # A block parameter can have the same name as an outer local. Each kind
  # (positional, rest, keyword, keyword-rest and block) still reports the
  # source name, and the name is never empty.
  #
  # The implicit rest that a trailing comma makes (`|a,|`) is not a parameter
  # that Ruby reports.
  p(->((a, b)) {}.parameters)
  p(proc { |a, *b| }.parameters)
  p(->(a, b = 1, *c, d:, e: 2, **f, &g) {}.parameters)
  p(proc { |a, b = 1, *c, d:, e: 2, **f, &g| }.parameters)
  a = 1; b = 2; c = 3; d = 4; e = 5; f = 6; g = 7
  p(proc { |a, b = 1, *c, d:, e: 2, **f, &g| }.parameters)
  p([a, b, c, d, e, f, g])
  p(lambda { |x, (y, z)| }.parameters)
  p(proc { |*| }.parameters)
  p(proc { |a, | }.parameters)
  p(proc { }.parameters)
end
