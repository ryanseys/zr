# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "proc anonymous rest" do
  # `|*|` (anonymous rest) accepts any arity in a lambda; the arity check keys
  # on rest PRESENCE, not on it having a name.
  l = lambda { |*| 1 }
  p l.call(2, 3, 4)
  p l.call
  pr = proc { |*| 7 }
  p pr.call(1)
end

part "proc curry reflection" do
  c = ->(a, b) { a + b }.curry
  p(c.arity)
  p(c.lambda?)
  p(c.class)
end

part "proc new with a block is that block" do
  p Proc.new { |x| x * 2 }.call(4)
  p Proc.new { |a, b| [a, b] }.arity
  p Proc.new {}.lambda?
end
