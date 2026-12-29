# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "clamp nil open bounds" do
  # clamp(lo, hi) accepts nil for an open (unbounded) side on Integer and Float
  # receivers: a nil lo skips the lower comparison, a nil hi the upper.
  p 5.clamp(1, nil)
  p 0.clamp(1, nil)
  p 5.clamp(nil, nil)
  p 12.clamp(nil, 9)
  p 5.0.clamp(1.0, nil)
  p 5.0.clamp(nil, 3.0)
  p 2.0.clamp(nil, nil)
  p 0.0.clamp(1.0, nil)
end

part "comparable between short circuits" do
  p "Hello".between?("l", 0)
  p "Hello".between?("l", nil)
  p 1.between?(2, :a)
end

part "comparison operators return real booleans" do
  puts 5 < 3
  puts 5 > 3
  puts 5 == 5
  puts 5 != 3
  puts 5 <= 5
  puts 5 >= 6
  puts(1 <=> 2)
  puts(2 <=> 2)
  puts(3 <=> 2)
end

part "float nan identity" do
  n001 = Float::NAN
  h001 = { n001 => 1 }
  p h001[n001]
  p n001.equal?(n001)
  p [n001].include?(n001)
  p n001.eql?(n001)
  p(n001.hash == n001.hash)
  p(n001 == n001)
end

part "float spaceship" do
  # Float#<=> 3-way compare returns -1 / 0 / 1, mirroring Integer#<=>.
  p(3.0 <=> 5.0)
  p(5.0 <=> 3.0)
  p(3.0 <=> 3.0)
  p(3.5 <=> 3)
  p(3 <=> 3.5)

  # A float comparator block now drives sort / min / max / minmax.
  p [3.5, 1.5, 2.5].sort { |a, b| a <=> b }
  p [3.5, 1.5, 2.5].min { |a, b| a <=> b }
  p [3.5, 1.5, 2.5].max { |a, b| a <=> b }
  p [3.5, 1.5, 2.5].minmax { |a, b| a <=> b }
  p [3.5, 1.5, 2.5].minmax { |a, b| b <=> a }
end

part "nil hashdefault complex followups" do
  # Variable-receiver NilClass conversions captured into locals, variable
  # Hash.new(default) folds, and the Complex query-method family.
  n = nil; v = (n.to_a); p v
  w = (n.to_r); p w
  h = (n.to_h); p h
  z = (n.to_c); p z
  a = Hash.new(7); p(a.default)
  b = Hash.new("d"); p(b["missing"])
  p(Complex(0, 0).zero?)
  p(Complex(2, 3).zero?)
  p(Complex(2, 3).real?)
  p(Complex(2, 3).integer?)
  p(Complex(2, 3).finite?)
  p(Complex(2, 3).infinite?)
  p(Complex(1.0/0.0, 0).infinite?)
  p(Complex(2, 3).eql?(Complex(2, 3)))
  p(Complex(2, 3).eql?(Complex(2, 4)))
  p(Complex(2, 0).rationalize)
end

part "nil spaceship variable" do
  # nil <=> nil is 0 (Integer), including when the nil is held in a variable
  # (a nil-only local widens to a boxed poly value, so this exercises the
  # poly <=> path, not the literal-nil fold).
  a = nil; b = nil
  p(a <=> b)
  p((a <=> b).class)
end

part "range eq across numeric" do
  # Range#== compares its endpoints with ==, and 1 == 1.0, so an Integer Range
  # equals the Float Range with the same endpoints.
  p((1..5) == (1.0..5.0))
  p((1.0..5.0) == (1..5))
  p((1..5) == (1.0..6.0))
  p((1...5) == (1.0..5.0))
  p((1...5) == (1.0...5.0))
  p((1..5) == (1..5))
  p((1..5) != (1.0..5.0))
end

part "spaceship incomparable nil" do
  # <=> between incomparable operands returns nil (it raised NoMethodError);
  # comparable pairs are unchanged, and a poly operand decides at runtime.
  p(1 <=> "a")
  p("a" <=> 1)
  p(1.0 <=> "x")
  p(:s <=> 3)
  p(1 <=> 2)
  p(1 <=> 2.0)
  p("a" <=> "b")
  p([1, 2] <=> [1, 3])
  mixed = [1, "a", 2]
  p(mixed[0] <=> mixed[1])
  p(mixed[0] <=> mixed[2])
end
