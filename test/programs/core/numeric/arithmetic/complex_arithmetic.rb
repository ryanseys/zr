# Complex arithmetic. Operators and display for the common cases match CRuby.
a = Complex(1, 2)
b = Complex(3, -1)
puts a
puts a.inspect
p a
p Complex(2, 3)
puts(a + b)
puts(a - b)
puts(a * b)
puts(a ** 2)
puts(a ** 3)
puts(-a)
puts(+a)
puts a.conjugate
puts a.conj
puts a.abs
puts(Complex(3, 4).abs)
puts(a == Complex(1, 2))
puts(a == b)
puts(a != b)
puts "c=#{a} sum=#{a + b}"
puts(2 + Complex(0, 3))
puts(1 + 2i)
puts(5 - Complex(1, 1))
puts(Complex(2, 0) == 2)
puts(Complex(8, 4) / Complex(2, 0))
puts(Complex(6, 2) / 2)
def cadd(x, y); x + y; end
puts(cadd(Complex(1, 1), Complex(2, 2)))

# Zeros of both signs and exact parts beside Float parts: with a real
# number from both sides, and with each other.
parts = [0, -0.0, 1.5, -1/2r]
shown = ->(v) { v.is_a?(Complex) ? "#{v.real.inspect}|#{v.imaginary.inspect}" : v.inspect }
numbers = parts.product(parts).map { |real, imaginary| Complex(real, imaginary) }
numbers.each do |z|
  puts "#{shown[z]}: " + parts.map { |x| %i[+ - * /].flat_map { |op| [(z.public_send(op, x) rescue $!.class), (x.public_send(op, z) rescue $!.class)] }.map(&shown).join(" ") }.join(", ")
  puts "  " + numbers.each_slice(5).map(&:first).map { |other| %i[+ - * /].map { |op| shown[(z.public_send(op, other) rescue $!.class)] }.join(" ") }.join(", ")
  puts "  " + [0r, 1r].map { |x| shown[(x**z rescue $!.message)] }.join(" ")
end
p [Complex(-1, 0), Complex(0, 1), Complex(0, -1), Complex(-0.0, 0), Complex(-1, -0.0), Complex(0, -0.0)].map(&:arg)
