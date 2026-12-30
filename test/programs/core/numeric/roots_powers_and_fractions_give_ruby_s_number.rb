# Integer.sqrt takes its root from the first digits on, a Rational adds over
# what the denominators share, and a Complex on an axis or a diagonal keeps
# to them for each power.
def root?(n, r) = r * r <= n && (r + 1) * (r + 1) > n

numbers = (1..300).flat_map { |b| r = 3**b; [r, r * r - 1, r * r, r * r + 1, r * r + 2 * r, 2**b - 1, 2**b, 2**b + 1] }
puts "Integer.sqrt: #{numbers.reject { |n| root?(n, Integer.sqrt(n)) }.inspect}"
p (0..10).map { |n| Integer.sqrt(n) }, Integer.sqrt(2**62 - 1), Integer.sqrt(2**62), Integer.sqrt(10**400) == 10**200

parts = [0r, 1r, -1r, 1/2r, -1/2r, 3/4r, 5/6r, -7/12r, 10**30/7r, Rational(3, 10**25), Rational(-7, 2 * 10**25)]
parts.product(parts) { |a, b| puts [a, b, a + b, a - b].join(" ") }
p (1/2r + 1/3r).frozen?, (1/2r).instance_variables, Marshal.load(Marshal.dump(3/7r + 1/7r)), Complex(1, 2).frozen?

[0, 15, 25, -25, 149, -150, 12_345_678_901_234_567_890].each do |i|
  p [-1, -2, 0, 2, -31, -1.9].map { |digits| [i.round(digits), i.round(digits, half: :even), i.round(digits, half: nil)] }
end
[[5, [nil]], [5, ["1"]], [5, [-1, { foo: 1 }]], [15, [-1, {}]]].each do |i, (digits, options)|
  p i.round(digits, **options.to_h)
rescue StandardError => e
  puts "#{e.class}: #{e.message}"
end

[[1.0, 0.125, 2.0], [2.0, -0.75, 0.0], [1.0, 0.25, 1.375], [0.0, Float::INFINITY, 5.0], [-0.0, 0.25, 1.0]].each do |from, by, to|
  p from.step(to, by).to_a, from.step(to, by).first(3), from.step(by: by).first(2)
end

bases = [Complex(0, 1), Complex(0, -2), Complex(1, 1), Complex(-1, 1), Complex(-1.5, -1.5), Complex(1/3r, -1/3r), Complex(-0.0, 0), Complex(1, 2)]
bases.each { |z| p [2, 3, 4, 5, -1, -2, -3].map { |n| z**n } }
# Ruby warns of an exponent this wide, except on the axes.
p Complex(0, 1)**(2**64), Complex(0, -1)**(2**64 + 1), Complex(-1, 0)**(2**64 + 1)
$stderr = $stdout
p Complex(1, 2)**(2**70), Complex(1, 2)**-(2**70)

p Math.sqrt(Complex(3, -4)), Math.sqrt(Complex(-1, 0)), Math.sqrt(Complex(-1, -0.0))
p Math.log1p(2**2000) == Math.log(2**2000), Math.log1p(2**1023).finite?
