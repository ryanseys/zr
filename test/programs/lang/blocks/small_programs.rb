# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "and compose a lambda and a proc alike" do
  f = -> (x) { x * 2 }
  g = -> (x) { x + 1 }
  puts (f << g).call(3)
  puts (f >> g).call(3)

  p1 = proc { |x| x * 2 }
  p2 = proc { |x| x + 1 }
  puts (p1 << p2).call(3)
  puts (p1 >> p2).call(3)
end

part "curry compose" do
  add001 = ->(a, b) { a + b }.curry
  c001 = add001[1] >> ->(x001) { x001 * 10 }
  p c001.call(4)

  add002 = ->(a, b) { a + b }.curry; p((add002[1] >> ->(x002) { x002 * 10 }).call(4))  # Ruby: 50
  c003 = ->(a) { a + 1 }.curry; p((c003 >> ->(x003) { x003 * 10 }).call(4))            # Ruby: 50
  c004 = ->(a) { a + 1 }.curry; p((c004 << ->(x004) { x004 * 10 }).call(4))            # Ruby: 41

  add005 = ->(a, b) { a + b }.curry
  p add005[1][2]                                                   # => 3
  p add005[1].call(2)                                              # => 3
  c006 = ->(x006) { x006 + 1 } >> ->(x007) { x007 * 10 }
  p c006.call(4)                                                   # => 50
  p((->(x008) { x008 + 1 } >> ->(x009) { x009 * 10 }).call(4))     # => 50

  mul = ->(a, b) { a * b }.curry
  inc = ->(x) { x + 1 }
  p((inc >> mul[3]).call(4))
  p((mul[2] << inc).call(4))
  p(mul[2][5])
end

part "lambda call dot call and bracket syntax" do
  add = ->(x, y) { x + y }
  puts add.call(3, 4)
  puts add.(3, 4)
  puts add[3, 4]

  square = lambda { |x| x * x }
  puts square.call(5)

  incr = -> (n = 1) { n + 1 }
  puts incr.call
  puts incr.call(10)
end

part "lambda keyword call" do
  l = ->(k: 5) { k }
  p(l.call(k: 9))
  p(l.call)
  p(->(a, k:) { [a, k] }.call(1, k: 2))
end

part "lambda nested emit" do
  # Nested proc literals: the emitter must not splice the inner _proc_ function
  # into the middle of the outer one (both built into the same buffer before).
  f = -> { -> { 41 }.call + 1 }
  puts f.call
  g = proc { -> { "in" }.call + "ner" }
  puts g.call
end

part "parenthesized block params destructure their slot" do
  # A parenthesized parameter destructures the value bound to its slot --
  # `|(a, b)|`, mixed with plain params, and nested arbitrarily deep. Lowered
  # as the multi-assignment it is (see `hir::Params::destructures`).

  [[1, 2], [3, 4]].each { |(a, b)| p [a, b] }
  [[1, [2, 3], 4]].each { |a, (b, c), d| p [a, b, c, d] }
  [[[1, 2], 3]].each { |(a, b), c| p [a, b, c] }
  [[1, [2, [3, 4]]]].each { |a, (b, (c, d))| p [a, b, c, d] }
end

part "proc call splat" do
  pr = ->(a, b, c) { a + b + c }
  args = [1, 2, 3]
  p(pr.call(*args))
  p(pr[*args])
  p(pr.(*args))
  p(pr.yield(*args))
  s = ->(x, y) { "#{x}-#{y}" }
  p(s.call(*["a", "b"]))
  add = proc { |a, b| a + b }
  p(add.call(*[4, 5]))
end

part "proc case eq" do
  even = ->(x) { x.even? }
  puts(even === 4)
  puts(even === 3)
  r = case 5
  when even then "even"
  else "odd"
  end
  puts r
end

part "proc case eq value" do
  # Proc#=== answers the proc's return value; a case/when only cares about its
  # truthiness, so both readings agree there but a direct call does not.
  double = ->(x) { x * 2 }
  p(double === 5)
  pred = ->(x) { x > 3 }
  p(pred === 5)
  p(pred === 1)
  v = 5
  case v
  when ->(x) { x > 3 } then puts "big"
  else puts "small"
  end
  box = [->(x) { x.to_s }, 1]
  f = box[0]
  p(f === 7)
end

part "proc compose container" do
  fs001 = [->(x) { x + 1 }]
  id001 = ->(x) { x }
  c001 = id001 >> fs001[0]
  p c001.call(4)
  h = { f: ->(x) { x * 2 } }
  c003 = id001 >> h[:f]
  p c003.call(3)
  p (id001 >> fs001[0]).call(1)
end

part "proc pattern from container" do
  tbl001 = { even: ->(x) { x.even? } }
  p(case 4 when tbl001[:even] then "y" else "n" end)
  tbl002 = { even: ->(x) { x.even? } }; p(tbl002[:even] === 4)
  arr003 = [->(x) { x.even? }]; p(arr003[0] === 4)
  l = ->(x) { x.odd? }
  p(case 3 when l then "o" else "e" end)
  p(Integer === 3)
  p((1..5) === 3)
end

part "procs own block param receives the call site block" do
  # A proc/lambda that declares its own `&block` parameter receives the
  # block passed to its `#call` -- the block rides the closure's third
  # parameter into the body, where `b.call`/`b.nil?` reflect it. Covers a
  # Proc-typed receiver (the lambda literal, a fast-path `#call`), a Poly
  # local (`f`/`g`, the dynamic `Proc#call` builtin), a blockless call
  # (binds nil), and a passed block that captures an enclosing local.

  p(->(&b) { b.call(9) }.call { |x| x + 1 })
  f = ->(&b) { b.nil? ? "none" : b.call(1) }
  p f.call
  p(f.call { |x| x * 100 })
  g = ->(a, &b) { a + b.call(a) }
  p(g.call(5) { |x| x * 2 })
  base = 50
  p(->(&b) { b.call(3) }.call { |x| base + x })
end

part "splat into a proc or lambda receiver" do
  add3 = ->(a, b, c) { a + b + c }
  args = [1, 2, 3]
  p add3.call(*args)
  p add3[*args]
  p add3.(*args)
  p add3.yield(*args)
  prc = proc { |a, b| a * b }
  p prc.call(*[4, 5])
end

part "to enum size without block" do
  p [1, 2].to_enum(:each).size
  p 3.times.to_enum.size
  p [1, 2].enum_for(:each) { 99 }.size
end
