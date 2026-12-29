# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "float step block" do
  # Float#step yields floats, so a step of 0.5 does not truncate
  # to 0.
  result = []
  1.0.step(3.0, 0.5) { |x| result << x }
  puts result.inspect

  # int step still works
  out = []
  1.step(7, 2) { |i| out << i }
  puts out.inspect

  # float step argument widens int recv to float
  result2 = []
  1.step(3.0, 0.5) { |x| result2 << x }
  puts result2.inspect
end

part "integer step no limit" do
  # Integer#step with no limit iterates until the block breaks.
  r = 1.step { |i| break i if i > 3 }
  p r
  n = 0
  5.step { |i| n += i; break if i >= 8 }
  p n
end

part "proc curry collects arguments and each step is reusable" do
  add = ->(a, b, c) { a + b + c }
  p add.curry[1][2][3]
  p add.curry[1, 2][3]
  step = add.curry[10]
  p step[1][2]
  p step[3][4]
  p add.curry.arity
  p add.curry.lambda?
  p proc { |a, b| a * b }.curry[3][4]
end
