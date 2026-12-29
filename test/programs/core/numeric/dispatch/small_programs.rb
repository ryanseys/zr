# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "complex poly arith" do
  # Arithmetic and abs/abs2/magnitude on a Complex read out of an Array.
  xs = [Complex(1, 2), Complex(3, -4)]
  c = xs.first
  p (c + Complex(5, 5))
  p (c - Complex(1, 1))
  p (c * 2)
  p (c * Complex(2, 1))
  p (Complex(4, 2) == xs.first * Complex(2, 0) + Complex(2, 2))
  p (c + 3)
  p c.abs
  p c.abs2
  p c.magnitude
  p xs.reduce(Complex(0, 0)) { |a, z| a + z }
  p xs.map { |z| z.abs }
end

part "poly to c flags" do
  x = nil
  p(x.to_c)
  p(nil.to_c)
  y = 5
  p(y.to_c)
  z = 1.5
  p(z.to_c)
end

part "promote poly overflow" do
  # A poly-typed integer (a heterogeneous-array element) whose arithmetic
  # overflows int64 auto-promotes to bigint under --int-overflow=promote.
  arr = [4000000000000000000, "x"]
  x = arr[0]
  puts(x * 3)
  puts(x + x + x)
  y = arr[0]
  puts(y * y)
end
