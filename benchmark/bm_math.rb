# frozen_string_literal: true

# Math, Float, Integer and random-number operations, one loop each. The
# output is the same on every machine: a sum of floats prints ten digits,
# not the last ones, which depend on the libm.
#
# With an argument (`./bm_math ns`) the program prints the nanoseconds of
# each operation instead, with its loop.
TIMES = !ARGV.empty?
N = 200_000

def clock = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID, :nanosecond)

# Runs the block and prints its result, or its time for each of `n` steps.
def report(name, n)
  start = clock
  result = yield
  if TIMES
    printf("%-22s %9.1f\n", name, (clock - start) / n.to_f)
  else
    puts "#{name}: #{result.is_a?(Float) ? format("%.10g", result) : result}"
  end
end

# The sum of the block's values for `n` floats from 0.5 up.
def floats(name, n = N)
  report(name, n) do
    x = 0.5
    sum = 0.0
    n.times do
      sum += yield(x)
      x += 1.3e-6
    end
    sum
  end
end

# The sum of the block's values for the integers below `n`.
def integers(name, n = N)
  report(name, n) do
    sum = 0
    n.times { |i| sum += yield(i) }
    sum
  end
end

floats("x") { |x| x }
floats("sqrt") { |x| Math.sqrt(x) }
floats("sin") { |x| Math.sin(x) }
floats("cos") { |x| Math.cos(x) }
floats("exp") { |x| Math.exp(x) }
floats("log") { |x| Math.log(x) }
floats("log10") { |x| Math.log10(x) }
floats("cbrt") { |x| Math.cbrt(x) }
floats("tanh") { |x| Math.tanh(x) }
floats("gamma") { |x| Math.gamma(x) }
floats("atan2") { |x| Math.atan2(x, 0.7) }
floats("hypot") { |x| Math.hypot(x, 0.7) }
floats("x**1.7") { |x| x**1.7 }
floats("x**2") { |x| x**2 }
floats("round(2)") { |x| x.round(2) }
floats("round(15)", N / 10) { |x| x.round(15) }
floats("round half even") { |x| x.round(2, half: :even) }

texts = Array.new(1000) { |i| (0.1234567 + (i * 0.0012345678)).to_s }
floats("Float#to_s") { |x| x.to_s.size }
integers("String#to_f") { |i| texts[i % 1000].to_f }
integers("Float()") { |i| Float(texts[i % 1000]) }

big = 3**4000
integers("i") { |i| i }
integers("Integer.sqrt") { |i| Integer.sqrt(i) }
integers("Integer.sqrt big", N / 100) { |i| Integer.sqrt(big + i) & 1023 }
integers("fdiv big", N / 10) { |i| big.fdiv(big + i) }
integers("Integer#round(-2)") { |i| i.round(-2) }
integers("gcd") { |i| i.gcd(360_360) }
integers("pow(e, m)") { |i| i.pow(65_537, 1_000_000_007) }

third = Rational(1, 3)
integers("Rational#+") { |i| (Rational(i, 7) + third).numerator }

turn = Complex(0.6, 0.8)
report("Complex#*", N) do
  z = Complex(1.0, 0.0)
  N.times { z *= turn }
  z.abs
end

values = Array.new(1000) { |i| i * 0.1 }
report("sum of floats", N) { Array.new(N / 1000) { values.sum }.last }
report("Float#step", N) do
  sum = 0.0
  0.0.step(by: 0.5, to: (N - 1) * 0.5) { |x| sum += x }
  sum
end

random = Random.new(42)
integers("rand") { random.rand }
integers("rand(100)") { random.rand(100) }
report("shuffle", N) { (N / 1000).times.reduce((0...1000).to_a) { |a, _| a.shuffle(random: random) }.first }
