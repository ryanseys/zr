# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "count block poly pred" do
  # count { |x| <poly value> } tests the block value for truthiness. Any value
  # works as the predicate: only nil and false count as false.
  items = [1, nil, "x", false, 2, true]
  p items.count { |x| x }              # truthy: 1, "x", 2, true -> 4
  p items.count { |x| x.nil? }         # 1
  mixed = [1, "two", 3, "four", 5]
  p mixed.count { |x| x.is_a?(Integer) }
end

part "poly proc face" do
  # The Proc face on a value read out of a container: lambda?, parameters, curry
  # and to_proc had no arm for a boxed Proc, so each raised NoMethodError.
  fs = [->(x) { x }]
  p fs[0].lambda?
  p fs[0].arity
  p fs[0].parameters
  p fs[0].curry.class
  p fs[0].to_proc.lambda?

  h = { a: ->(y) { y } }
  p h[:a].lambda?
  p h[:a].arity
  p h[:a].parameters

  ps = [proc { |z| z }]
  p ps[0].lambda?
  p ps[0].arity

  # the direct forms are unchanged
  f = ->(w) { w }
  p f.lambda?
  p f.arity
  p f.parameters
  p f.curry.class
end

part "proc call kw and lead splat" do
  # Variable-stored proc/lambda calls: keyword params bind boxed and type poly,
  # and a splat may sit anywhere among the arguments.
  f = ->(a, k:) { [a, k] }
  p(f.call(1, k: 2))
  g = ->(a, k: 9) { a + k }
  p(g.call(1))
  p(g.call(1, k: 5))
  h = ->(x, **kw) { [x, kw] }
  p(h.call(7, a: 1))
  f3 = ->(a, b, c) { a + b + c }
  rest = [2, 3]
  p(f3.call(1, *rest))
  p(f3.call(*[1, 2], 3))
  gv = ->(*xs) { xs.length }
  p(gv.call(1, *[2, 3], 4))
end

part "proc returns class" do
  # A proc whose value is a Class: the boxed result was cast to the sp_Class
  # struct through its void pointer, which is not valid C, so the program did not
  # compile. The runtime already had the reader.
  f = -> { 1.class }
  p f.call
  g = -> (x) { x.class }
  p g.call("s")
  p g.call([1])
  h = proc { String }
  p h.call
end
