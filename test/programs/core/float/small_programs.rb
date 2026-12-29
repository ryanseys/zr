# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "mixed integer and float arithmetic answers a float and" do
  puts 1.5 + 2
  puts 2 * 3.0
  puts 7.0 / 2
  puts 1 / 3.0
  puts 0.1 + 0.2
  puts 2.5 - 2.5
  p 1.0
  p 1e20
  p 1.0 / 3
end

part "parsing and shortest round trip printing both link into" do
  # Float parsing and shortest-round-trip printing, both linked into the binary.
  puts 0.1 + 0.2
  puts 1.0 / 3
  puts 1e300 * 10
  puts (2.0**-1074)
  puts format("%.10f", Math::PI)
  puts "3.14159".to_f
end

part "round with a half mode follows ruby s numeric c at every" do
  # Float#round with half: :down or :even uses numeric.c's round_half_down
  # and round_half_even, also with no digits. Their check after the
  # rounding takes 2**53 one down for :down, and an infinity is NaN for
  # :even, which FloatDomainError names.
  values = [0.5, 1.5, 2.5, -0.5, -1.5, -2.5, 2.675, 1.005, 0.125, 0.375,
            4503599627370495.5, 4503599627370496.5, 9007199254740992.0, 9007199254740993.0,
            -9007199254740992.0, 1e16, 1e20, 123.456, -123.456, 5e-324]
  values.each do |v|
    row = [nil, :up, :down, :even].map { |half| v.round(half: half) }
    row += [1, 2].flat_map { |digits| [:up, :down, :even].map { |half| v.round(digits, half: half) } }
    puts "#{v}: #{row.inspect}"
  end
  [Float::INFINITY, -Float::INFINITY, Float::NAN].each do |v|
    [nil, :up, :down, :even].each do |half|
      p v.round(half: half)
    rescue FloatDomainError => e
      puts "#{v} #{half.inspect}: #{e.message}"
    end
    p [1, 2].map { |digits| v.round(digits, half: :even) }
  end
end

part "rounding and complex division keep the sign of a zero" do
  # The C that rounds a Float with a half mode, and that divides by a
  # Complex, keeps the sign of a zero: a negative value that rounds to zero
  # is -0.0, and an exact 0 part added to -0.0 leaves -0.0.
  [-0.04, -0.4, -0.0004, 0.04, -0.06, -0.05].each do |v|
    p [v, v.round(1, half: :even), v.round(1, half: :down), v.round(1, half: :up), v.round(1), v.round(3, half: :even)]
  end
  p (-0.4).round(half: :even), (-0.4).round(half: :down)

  p (-0.0) / Complex(0, 1.5), 0.0 / Complex(0, -1.5), -0.0 / Complex(1, 0)
  p Complex(-0.0, 0.0) / Complex(0, 2.0), Complex(-0.0, -0.0) / Complex(2.0, 0)
  p (-0.0) / 123.456 / ((-1.5)**0.5)
  p Complex(3, 4) / Complex(1, 2), Complex(1r, 2) / Complex(3, 0), Complex(0, 1) / Complex(0, 0.5)
end
