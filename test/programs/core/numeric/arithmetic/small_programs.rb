# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "arith adds integer literals" do
  puts 1 + 1
end

part "bigint literal pow" do
  # A literal integer power whose result exceeds int64 is a Bignum in every
  # overflow mode (CRuby). A power that fits stays a plain Integer.
  puts 10 ** 30
  puts 2 ** 70
  puts 2 ** 64
  puts 3 ** 40
  puts 2 ** 10
  puts 7 ** 2
  y = 10 ** 25
  puts y + 1
  puts y * 2
end

part "bigint poly arith" do
  # Arithmetic on a Bignum read back from a mixed array uses Bignum arithmetic.
  b = 1
  i = 0
  while i < 70
    b = b * 2
    i = i + 1
  end
  arr = [b, "x"]      # heterogeneous -> arr[0] is a Bignum
  x = arr[0]
  puts(x + 1)
  puts(x - 1)
  puts(x * 2)
  puts(x + x)
end

part "bignum modulo bit pow" do
  # Bignum modulo / % / remainder / divmod / #[] / modular pow.
  b = 2 ** 100
  p b.modulo(7)
  p((-b).modulo(7))
  p b.remainder(7)
  p((-b).remainder(7))
  p b.divmod(7)
  p b[100]
  p b[0]
  p b.pow(2, 7)
  p b % 7
end

part "bignum rational arith" do
  # big Rational arithmetic and comparison. One operand is already a big Rational,
  # and the other numeric operand becomes a Rational with Bignum parts.
  r = (10**30).to_r
  p(r + (1r/3))
  p(r - r)
  p(r * 2)
  p(r / 2)
  p(r + 1)
  p((10**30).quo(3) + (10**30).quo(6))
  p((10**30).quo(3) * 3)
  p(r <=> (10**30).to_r)
  p(r <=> (10**31).to_r)
  p(r > (10**29).to_r)
  p(r < (10**31).to_r)
  p((2**70).quo(2**69) == 2)
  p(r == (10**30).to_r)
  p(r.to_f)
  p([(10**30).to_r, (1r/2), (10**20).to_r].sort)
end

part "float div int literal" do
  # Float arithmetic with an INTEGER operand is a float operation. So `1.0 / 0`
  # answers Infinity, the same as `1.0 / 0.0` or a variable divisor.
  p(1.0 / 0)
  p(-1.0 / 0)
  p(0.0 / 0)
  x = 1.0
  p(x / 0)
  p(1.0 / 2)
  p(3 / 2.0)
  p(1.0 + 2)
  p(2 * 1.5)
  p(7.5 - 2)
  p(2.0 ** 3)
  begin
    p(1 / 0)
  rescue ZeroDivisionError => e
    p e.message
  end
  begin
    p(1.0 % 0)
  rescue ZeroDivisionError => e
    p e.message
  end
  p(1.0 / 0 > 10 ** 100)
end

part "float literals and arithmetic" do
  puts 1.5 + 2.5
  puts 3.0 - 1
  puts 2.0 * 3
  puts 7.0 / 2
  puts 7.5 % 2
  puts 2.0 ** 3
  puts 1.0 == 1
  puts 1.5 < 2.5
  puts(1.5 <=> 2.5)
  puts(-1.5)
  puts 1.0
  puts 100.0
  puts 3.14
end

part "float quo step by" do
  # Float#quo is float division (Integer#quo stays Rational), and
  # Numeric#step keyword forms (to:/by:, in either order, and the
  # limit-plus-by mix) lower to the positional form.
  p 10.0.quo(3)
  p 2.5.quo(0.5)
  1.0.step(2.0, by: 0.5) { |f| p f }
  1.0.step(by: 0.25, to: 1.5) { |f| p f }
  5.step(1, by: -2) { |i| p i }
end

part "float rational arith" do
  # Float <op> Rational (either side) coerces to Float like CRuby;
  # comparisons are bool; ** goes through pow.
  p(0.5 + Rational(1, 2))
  p(0.5 - Rational(1, 2))
  p(0.5 * Rational(1, 2))
  p(0.5 / Rational(1, 2))
  p(Rational(3, 2) + 0.25)
  p(Rational(1, 2) == 0.5)
  p(0.75 > Rational(1, 2))
  p(2.0 ** Rational(1, 2))
end

part "float round half" do
  # Float#round(half:) picks the tie-break mode: :even (banker's), :down
  # (toward zero), :up (the default away-from-zero).
  p 2.5.round(half: :even)
  p 3.5.round(half: :even)
  p 2.5.round(half: :up)
  p 2.5.round(half: :down)
  p(-2.5.round(half: :even))
  p(-2.5.round(half: :down))
  p 2.345.round(2, half: :even)
  p 2.5.round(0, half: :even)
  p 2.5.round
end

part "float round nonliteral" do
  # A non-literal ndigits is used, not ignored: 1.234.round(n) with n = 2 is
  # 1.23. Positive ndigits gives a Float, as in CRuby. For ndigits <= 0 the
  # example calls to_i, so it checks only the value.
  n2 = 2
  p 1.234.round(n2)        # 1.23 (Float, matches CRuby)
  p 3.14159.round(n2)      # 3.14
  p 2.71828.ceil(n2)       # 2.72
  p 2.71828.floor(n2)      # 2.71
  p 9.876.truncate(n2)     # 9.87

  nm1 = -1
  p 1234.5.round(nm1).to_i # 1230
  p 1250.0.floor(nm1).to_i # 1250
  p 1241.0.ceil(nm1).to_i  # 1250

  n0 = 0
  p 1.9.round(n0).to_i     # 2
  p 7.8.truncate(n0).to_i  # 7
end

part "float round past the exact powers of ten" do
  # Past DBL_DIG places the power of ten a scaled round would use is not
  # exact, so ruby rounds the exact value the double holds. `ceil(n)`
  # takes no correction step, unlike `floor(n)`.
  p 66471.846.ceil(3)
  p [1.0.round(15), 1.0.round(16), 0.1.round(15), 0.1.round(16), 0.1.round(17)]
  p [1.23456789012345678.round(16), 1.23456789012345678.floor(16), 1.23456789012345678.ceil(16)]
  p [5e-16.round(15), 5e-16.round(15, half: :even), 5e-16.round(15, half: :down)]
  p [1.0e20.round(5), 1.0e-300.round(5), 0.0.round(5), (-0.0).round(5)]
  p [(-1.5).round(15), (-0.1).ceil(16), (-0.1).floor(16)]
  p [1.5.round(1000), 1.5.floor(1000), 1.5.ceil(1000), 1.5.truncate(1000)]
  p [0.30000000000000004.round(16), 0.30000000000000004.round(17)]
end

part "float round value based type" do
  # CRuby's Float rounding return type is value-based on ndigits:
  # Integer when ndigits <= 0 (or absent), Float when > 0. So round(0) and
  # round(-1) give an Integer.
  p 1.9.round
  p 1.9.round.class
  p 1.9.round(0)
  p 1.9.round(0).class
  p 1234.5.round(-1)
  p 1234.5.round(-1).class
  p 1.234.round(2)
  p 1.234.round(2).class
  p 1.5.ceil(0)
  p 1.5.ceil(0).class
  p 1.23.floor(1)
  p 1.23.floor(1).class
  p 19.9.truncate(-1)
  p 19.9.truncate(-1).class
end

part "float round zero" do
  # Float#round/ceil/floor/truncate return type matches CRuby's
  # value-based rule for a literal ndigits: no-arg and ndigits <= 0 return
  # Integer, ndigits > 0 returns Float. (A non-literal ndigits stays
  # Float.) See docs/float-rounding.md.
  puts 3.5.round(0).inspect
  puts 3.5.round.inspect
  puts 3.5.round(1).inspect
  puts 3.5.round(2).inspect

  puts 3.7.ceil(0).inspect
  puts 3.7.ceil.inspect
  puts 3.7.ceil(1).inspect

  puts 3.7.floor(0).inspect
  puts 3.7.floor.inspect

  puts 3.7.truncate(0).inspect
  puts 3.7.truncate.inspect
end

part "int arithmetic" do
  x = 5
  y = 3
  puts x + y
  puts x - y
  puts x * y
  puts x / y
  puts x % y
  puts(x ** y)
end

part "int round large precision" do
  # Integer#round/ceil/floor/truncate(ndigits) must use exact integer
  # arithmetic: a double-based implementation loses precision above 2^53
  # and casting pow(10,-nd) is undefined once 10^(-nd) > INT64_MAX.
  p 1000000000000000005.round(-1)   # 1000000000000000010 (>2^53: float would drop the 5)
  p 9007199254740993.round(-3)      # 9007199254741000
  p 9007199254740993.floor(-3)      # 9007199254740000
  p 9007199254740993.ceil(-3)       # 9007199254741000
  p 9007199254740993.truncate(-3)   # 9007199254740000
  p(-1000000000000000005.round(-1)) # -1000000000000000010
  p 123.round(-20)                  # 0  (10^20 unrepresentable -> 0, no UB)
  p 123.ceil(-20)                   # 0
end

part "integer pow negative exponent" do
  # Integer ** with a literal negative exponent yields a Rational (CRuby
  # semantics), typed statically. A statically int-typed runtime exponent keeps
  # the Integer result and raises on a negative value (see limitations.md).
  # Integer#pow(negative, mod) raises RangeError with CRuby's message.
  puts 2 ** 10
  puts 0 ** 0
  puts 3 ** 4
  puts(2.0 ** -1)
  p(2 ** -1)        # (1/2)
  p(2 ** -2)        # (1/4)
  p((-2) ** -2)     # (1/4)
  p((-2) ** -3)     # (-1/8)
  begin
    p(0 ** -1)
  rescue ZeroDivisionError => e
    puts "#{e.class}: #{e.message}"
  end
  begin
    2.pow(-1, 5)
  rescue RangeError => e
    puts "#{e.class}: #{e.message}"
  end
end

part "non finite float literals compile" do
  # `1e400` overflows to Infinity at parse time. Infinity has no finite
  # float LITERAL to emit, so codegen must emit the constant another way
  # instead -- the value is perfectly ordinary Ruby.

  big = 1e400
  p big
  p(-1e400)
  p big.infinite?
  p (big - big).nan?
  p [1e400, -1e400].max
end

part "promote shl pow bigint" do
  # A runtime << past the word and a runtime ** whose result overflows give a
  # Bignum (CRuby semantics); in-range results stay exact Integers, also above
  # 2^53. Bignum receivers shift and power as Bignums.
  a = 1
  p(a << 70)
  b = 2; e = 100
  p(b ** e)
  x = 3; p(x ** 5)
  y = 1; p(y << 10)
  z = 3; p(z ** 39)
  big = 10 ** 30
  p(big << 4)
  p(big ** 2)
  f = 1; (1..25).each { |k| f = f * k }; p(f)
end

part "rational round family takes precision" do
  # floor/ceil/truncate WITH a precision keep the fraction: 157/50 is
  # 3.14, so floor(1)=3.1=(31/10), ceil(1)=3.2=(16/5), truncate(1)=(31/10)
  # (checked against ruby).

  r = Rational(157, 50)
  p r.round(2)
  p r.round(-1)
  p r.round
  p r.floor(1)
  p r.ceil(1)
  p r.truncate(1)
  p Rational(-7, 2).round
end

part "rational round precision" do
  # Rational#round/floor/ceil/truncate take an optional precision: a positive
  # ndigits answers a Rational, zero or negative an Integer.
  r = Rational(157, 50)   # 3.14
  p r.round
  p r.round(2)
  p r.round(1)
  p r.round(-1)
  p r.floor(1)
  p r.ceil(1)
  p r.truncate(1)
  p Rational(-7, 2).round      # ties away from zero
  p Rational(-7, 2).truncate   # toward zero
  p Rational(25, 10).round(-1)
end

part "to r and to c read as parse rat and read comp do and upto" do
  p "1/2.5".to_r, "1_000.5_5".to_r, "1__2".to_r, ".5".to_r
  p "1+2j".to_c, "1+2I".to_c, "Infinity".to_c
  p Rational(".5")
  begin
    Rational("1.e3")
  rescue ArgumentError => e
    p e.message
  end
  p "aa".upto("b").to_a, ("a9".."b").to_a
end
