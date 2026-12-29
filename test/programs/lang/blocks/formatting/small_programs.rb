# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "multi arg lambda" do
  # `->(a, b) { a + b }` and longer-arity lambdas: every param is a formal
  # param, and the call passes every arg.

  add = ->(a, b) { a + b }
  puts add.call(3, 4).to_s        # 7

  mul3 = ->(a, b, c) { a * b * c }
  puts mul3.call(2, 3, 5).to_s    # 30

  quad = ->(a, b, c, d) { a + b + c + d }
  puts quad.call(1, 2, 3, 4).to_s # 10

  # 1-arg lambda.
  double = ->(x) { x * 2 }
  puts double.call(21).to_s       # 42

  # Comparison
  gt = ->(a, b) { a > b }
  puts gt.call(5, 3).to_s         # true
  puts gt.call(2, 9).to_s         # false
end

part "proc introspection" do
  # Proc#arity, #lambda?, and #parameters.

  p = Proc.new { |a, b| }
  puts p.arity
  puts p.lambda?
  puts p.parameters.inspect

  l = lambda { |a, b| }
  puts l.arity
  puts l.lambda?
  puts l.parameters.inspect
end

part "safe nav with block" do
  # A block on a safe-navigation call (`recv&.m { ... }`): nil short-circuits
  # before the block is entered, else the block rides the ordinary dispatch.
  a = [1, 2, 3]
  puts a&.map { |x| x * 2 }.inspect
  b = nil
  puts (b&.each { |x| puts x }).inspect
  h = {}
  [[:a, 1], [:b, 2]].each { |k, v| h[k] = v }
  puts h&.select { |_, v| v > 1 }.inspect
end
