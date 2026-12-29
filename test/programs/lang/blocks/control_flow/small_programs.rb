# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "proc call value return" do
  # `lambda {}` / `proc {}` (method-call form) record their block's return
  # type, so `.call` gives a value of that type, not an Integer.
  f = lambda { "hello" }
  puts f.call

  g = proc { "world" }
  puts g.call

  # An Array return value.
  h = lambda { [1, 2, 3] }
  p h.call

  # A rescue-bound exception value flows out through the same path.
  r = lambda { begin; raise "boom"; rescue => e; "msg:#{e.message}"; end }
  puts r.call

  # An Integer return value.
  n = proc { 42 }
  puts n.call
end

part "proc cell opassign returns new value" do
  # A stored proc/lambda whose body op-assigns a captured local must return the
  # POST-assignment value (not the stale pre-assignment slot), while the mutation
  # still persists in the captured variable.
  n = 5
  c = -> { n += 10 }
  p c.call
  p n

  m = 2
  d = proc { m *= 3 }
  p d.call
  p m

  # an inline (non-escaping) block accumulator is a separate path; keep it covered.
  acc = 0
  [1, 2, 3].each { acc += 1 }
  p acc
end

part "upto downto block" do
  # upto/downto with a block: the body must run whether or not the block declares
  # a parameter, so a no-param block (`1.upto(5) { h += 1 }`) gives 5, not 0.
  # A declared param is rebound each iteration, so
  # mutating it inside the block does not perturb the loop (CRuby semantics).
  h = 0
  1.upto(5) { h += 1 }
  puts h                      # 5

  i = 0
  1.upto(5) { |n| i += n }
  puts i                      # 15

  c = 0
  5.downto(1) { c += 1 }
  puts c                      # 5

  s = 0
  1.upto(3) { |n| n += 100; s += n }
  puts s                      # 306

  d = 0
  9.downto(7) { |n| d += n }
  puts d                      # 24
end
