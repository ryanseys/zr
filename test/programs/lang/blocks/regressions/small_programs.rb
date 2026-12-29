# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a composed lambda built by reduce calls and passes as a" do
  pl = [->(x) { x * x }, ->(x) { x + 1 }].reduce(:>>)
  p pl.call(3)
  p [1, 2, 3].map(&pl)

  pl2 = [->(x) { x + 1 }, ->(x) { x * 2 }].reduce(:<<)
  p pl2.call(3)
  p [1, 2, 3].map(&pl2)
end

part "a composed lambda passes as a block through" do
  p([1, 2, 3].map(&(->(x) { x + 1 } >> ->(x) { x * 2 })))
  p([1, 2, 3].map(&(->(x) { x + 1 } << ->(x) { x * 2 })))
  f = ->(x) { x + 1 }
  g = ->(x) { x * 2 }
  p([1, 2, 3].map(&(f >> g)))
  h = f >> g
  p([1, 2, 3].map(&h))
  p([1, 2, 3].map(&f))
end

part "a duped or cloned proc is a new object that shares the" do
  pr = proc { |x| (x || 0) + 1 }
  d = pr.dup
  p d.equal?(pr)
  p d.call(41)
  c = pr.clone
  p c.equal?(pr)
  p c.call(1)
  n = 0
  inc = proc { n += 1 }
  inc.dup.call
  inc.call
  p n
  lam = lambda { |a| a * 2 }
  p lam.dup.lambda?
  p lam.dup.call(21)
end

part "a lambda may reassign its own parameter even to another" do
  f = ->(s) { s = s[1..]; s }
  p f.call("abc")
  f2 = ->(a, b) { a = a + 1; b = b * 2; [a, b] }
  p f2.call(1, 2)
  pr = proc { |s| s = s.to_s; s }
  p pr.call(5)
end

part "a lambda read out of an array calls with the argument it" do
  callbacks = []
  callbacks << ->(e) { p e }
  callbacks << ->(e) { p e * 10 }
  callbacks.each { |cb| cb.call(5) }

  # string arg through a poly-param proc read from a container
  fns = []
  fns << ->(s) { p s.upcase }
  fns.each { |f| f.call("hi") }
end

part "a parenthesised proc or lambda passes as a block through" do
  blk = proc { |x| x * 2 }
  p [1, 2].map(&(blk))
  p [1, 2, 3].select(&(proc { |x| x.odd? }))
  lam = ->(x) { x + 1 }
  p [1, 2].map(&(lam))
  p [3, 1, 2].sort_by(&(proc { |x| -x }))
end

part "composing a lambda with a proc makes a lambda only when" do
  f = proc { |x| x + 1 }
  g = proc { |x| x * 2 }
  l = lambda { |x| x + 10 }
  h = f >> g
  p h.lambda?
  p h.arity
  p h.call(3)
  p (l >> f).lambda?
  p (f << l).lambda?
  p (l << f).lambda?
  pr = proc { |a, b| a }
  p pr.curry.lambda?
  p l.curry.lambda?
end

part "map block string new" do
  # `.map { String.new }` answers an Array of mutable Strings, as the
  # literal `[String.new]` does.

  xs = [1, 2, 3]

  # Block returns String.new directly.
  result = xs.map { |x| String.new }
  puts result.length

  # Block returns a local that holds a mutable String.
  result2 = xs.map { |x| s = String.new; s << "v"; s }
  puts result2.length
end

part "next inside a proc answers with the value it is given" do
  p(proc { next 5 }.call)
  p(proc { |x| next x * 2 }.call(4))
  p([1,2,3].map { |x| next x + 1 })
  pr = proc { |x| next 0 if x < 0; x }
  p pr.call(-3)
  p pr.call(3)
end

part "reduce and reduce compose an array of lambdas either way" do
  fns = [->(x) { x + 1 }, ->(x) { x * 2 }]
  combined = fns.reduce(:>>)
  p combined.call(3)
  back = fns.reduce(:<<)
  p back.call(3)
  p [1, 2, 3].reduce(:+)
  p [1, 2, 3].reduce(:*)
end

part "reduce composes an array of lambdas into one" do
  fns = [->(x) { x + 1 }, ->(x) { x * 2 }]
  composed = fns.reduce(->(x) { x }) { |acc, f| ->(x) { f.call(acc.call(x)) } }
  p composed.call(5)

  more = [->(x) { x + 1 }, ->(x) { x * 2 }, ->(x) { x - 3 }]
  c2 = more.reduce(->(x) { x }) { |acc, f| ->(x) { f.call(acc.call(x)) } }
  p c2.call(10)
  p c2.call(0)
end

part "symbol to proc answers a lambda of arity 2" do
  p :upcase.to_proc.arity
  p :+.to_proc.arity
  s = :upcase
  p s.to_proc.arity
  p :upcase.to_proc.call("ab")
  p :+.to_proc.call(4, 5)
  p ["x", "y"].map(&:upcase)
  p :upcase.to_proc.lambda?
end
