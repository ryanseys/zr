# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bignum downto upto to a" do
  # Bignum#downto / #upto materialized with .to_a
  big = 2 ** 100
  p big.downto(big - 3).to_a
  p big.upto(big + 2).to_a
  p big.downto(big - 2).size
  p big.downto(big + 5).to_a           # descending past the limit -> empty
  p (2 ** 64).upto(2 ** 64 + 1).to_a
end

part "bignum query to i" do
  big = 2 ** 100
  p big.zero?
  p big.positive?
  p big.negative?
  p big.integer?
  p big.class
  p big.succ
  p big.pred
  p((10 ** 30).to_i)
  p((2 ** 100).to_i.class)
  n = 0 - (2 ** 80)
  p n.negative?
  p n.zero?
  p n.positive?
end

part "coerce ceildiv i finite and div each answer on integer and" do
  p 7.coerce(2)
  p 7.coerce(2.0)
  p 7.ceildiv(2)
  p((-7).ceildiv(2))
  p 5.i
  p 10.finite?
  p 10.infinite?
  p 2.0.coerce(3)
  p 7.0.div(2)
  p 5.0.i
  p 1.0.next_float > 1.0
end

part "float step to a" do
  # Float#step without a block materialises into an array.
  puts 1.0.step(3.0, 0.5).to_a.inspect
  puts 1.0.step(2.0).to_a.inspect

  # Integer#step with int args returns an IntArray.
  puts 1.step(5).to_a.inspect
  puts 1.step(10, 2).to_a.inspect

  # Integer#step with a float step promotes to FloatArray.
  puts 1.step(5, 0.5).to_a.inspect

  # Empty: limit below start with positive step.
  puts 5.0.step(1.0, 1.0).to_a.inspect
  puts 5.step(1).to_a.inspect

  # Block form is unchanged.
  1.0.step(2.0, 0.5) { |x| puts x }
end

part "int to enum times" do
  # Integer#to_enum(:times) / #enum_for(:times) (and String#to_enum(:each_byte))
  # retarget to the blockless builtin form, so .to_a / .map materialize.
  p 3.to_enum(:times).to_a
  p 3.enum_for(:times).to_a
  p 4.to_enum(:times).map { |i| i * 2 }
  p "abc".to_enum(:each_byte).to_a
end

part "integer shift float and coerce" do
  # Integer#<< / #>> accept a Float count (truncated via to_int); the bitwise
  # &/|/^ and the arithmetic ops with a non-coercible argument raise TypeError.
  p(5 << 2.0)
  p(5 << 2.9)
  p(100 >> 1.9)
  p(10 << 3)
  begin; 5 & 2.0; rescue => e; p e.class; end
  begin; 5 % "x"; rescue => e; p [e.class, e.message]; end
  begin; 5 + "x"; rescue => e; p e.class; end
  begin; 5 * :sym; rescue => e; p e.class; end
  begin; 5 % [1]; rescue => e; p e.class; end
  p(5 % 3)
  p(7 + 2.0)
end

part "rational to i from sum" do
  # to_i on a Rational that arrives boxed (from sum / inject) truncates toward
  # zero like the statically typed one.
  r = [Rational(7, 2)].sum
  p r
  p r.to_i
  p r.truncate
  p r.floor
  p r.to_f
  q = [Rational(1, 2), Rational(1, 4)].inject(:+)
  p q
  p q.to_i
  p Rational(-7, 2).to_i
  n = [Rational(-7, 2)].sum
  p n.to_i
end
