# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bignum rational basic" do
  # to_r / rationalize / quo on a Bignum build a big Rational (the numerator
  # is more than 64 bits). This checks construction, inspect/to_s/puts, to_f,
  # class, and ==, and also a Rational with small parts.
  p((10**30).to_r)
  p((10**30).rationalize)
  p((10**30).quo(3))
  p((10**30).quo(2**64))
  p((-(10**30)).to_r)
  p((10**30).to_r.to_f)
  p((10**30).to_r.class)
  p((10**30).to_r == (10**30).to_r)
  p((10**30).to_r == (10**31).to_r)
  puts((10**30).quo(7))
  a = [(10**30).quo(7), (10**40).to_r]
  p a
  # a Rational with small parts
  p((1r/3))
  p(3.to_r)
  p((1r/2) + (1r/3))
  p(2.quo(3))
  p(0.5.to_r)
end

part "bignum recv int ord float toi" do
  # Bignum-receiver conveniences (digits/to_s(base)/even?/odd?/abs),
  # Integer#ord/#integer?, and Float#to_i beyond int64, which gives a Bignum
  # and does not raise RangeError.
  x = 2 ** 100
  p(x.digits)
  p(x.to_s(16))
  p(x.even?)
  p(x.odd?)
  p(x.abs)
  y = x * -1
  p(y.abs)
  p(x.to_s(2).length)
  p(5.integer?)
  p(65.ord)
  n = 7
  p n.ord
  p n.integer?
  begin
    (1.5e20).to_i
  rescue RangeError => e
    puts "RangeError"
  end
  p 3.9.to_i
  p(-2.9.to_i)
end

part "complex component class abs and division" do
  # Complex#abs keeps the Integer class when a component is zero and both are
  # integers (Complex(0,2).abs == 2), else Float. Dividing by a real scalar
  # is componentwise: a Float 0.0 divisor yields Infinity, an Integer 0
  # raises. Non-finite imaginary parts render with `*i`.

  p Complex(0, 2).abs
  p Complex(-3, 0).abs
  p Complex(3, 4).abs
  p Complex(2, 0.0).abs
  p Complex(0, 2).polar[0]
  p(Complex(20, 40) / 0.0)
  p(Complex(21, 41) / 2.0)
  p(Complex(20, 40) / 4)
  r = (begin; Complex(20, 40) / 0; rescue ZeroDivisionError => e; e.message; end); p r
  p((Complex(3, 0) / 0.0).to_s)
end

part "conv float truncation" do
  # Floats truncate at NUM2LONG index sites (CRuby's rule).
  p "ab" * 2.9
  p [1, 2] * 2.9
  p [10, 20, 30][1.7]
  p [10, 20, 30].first(2.9)
  p [1, 2, 3].take(2.9)
  p [1, 2, 3].drop(1.5)
  p [1, 2, 3, 4].values_at(1.9)
  p [1, 2, 3].pop(2.9)
  p "abcde"[1.5, 2.9]
  p "10".to_i(2.9)
  p "a".center(10.5)
  p [1, 2, 3].fill(0, 1.5)
  s = +"abc"
  s[1.7] = "X"
  p s
  a = [1, 2, 3, 4]
  a[1.5..2] = 9
  p a
end

part "float scientific notation" do
  # Float#to_s switches to scientific notation when the shortest-decimal point
  # position leaves -3..15 -- i.e. |x| >= 1e15 or |x| < 1e-4 -- matching CRuby.
  puts 999999999999999.0       # 999999999999999.0  (decpt 15, fixed)
  puts 1000000000000000.0      # 1.0e+15            (decpt 16, scientific)
  puts 1234567890123456.0      # 1.234567890123456e+15
  puts 6402373705728000.0      # 6.402373705728e+15  (18!)
  puts 1e16                    # 1.0e+16
  puts 0.0001                  # 0.0001             (decpt -3, fixed)
  puts 0.00009                 # 9.0e-05            (decpt -4, scientific)
  puts 2.220446049250313e-16   # Float::EPSILON
end

part "float to s fixed 1e15" do
  # Float#to_s uses plain decimal (not scientific) for a fractional value whose
  # integer part is 16 digits (1e15..1e16), matching CRuby.
  puts 4503599627370495.5
  puts 1000000000000000.5
  puts 1234567890123456.7
  puts 123456789012345.6
  # integer-valued 16-digit doubles still print scientific
  puts 9007199254740992.0
  puts 1e15
  puts 1e16
end

part "float to s scientific notation threshold" do
  # Fixed for decpt in -3..=15, else scientific -- matches CRuby's Float#to_s.

  puts 999999999999999.0
  puts 1000000000000000.0
  puts 6402373705728000.0
  puts 0.0001
  puts 0.00009
end

part "int opt p inspect" do
  # `p` and inspect on a nullable int (int?) print "nil" for the
  # missing/zero-sentinel case, not blank or the raw sentinel.
  p 0.nonzero?
  p 42.nonzero?
  p [].first
  x = 0.nonzero?
  p x
  puts 0.nonzero?.inspect
end

part "p bignum" do
  # `p` of a bignum-producing expression must print the integer, just as
  # `puts`/`print` do (Integer#inspect == #to_s).
  p(10**30)
  p(2**100)
  p(10 ** 20 + 1)
  p(2**64)
  p(3**50)
end

part "rational complex literals" do
  # Imaginary, Rational literals + Integer#quo. Integer#quo returns a
  # Rational. This checks the literal forms and .inspect/.to_s.

  # Imaginary literals
  puts 1i.inspect
  puts 2i.inspect
  puts 3.0i.inspect

  # Imaginary parts via .real / .imag
  puts 5i.real
  puts 5i.imaginary

  # Rational literals (reduced by prism)
  puts 3r.inspect
  puts 4r.inspect

  # Integer#quo
  puts 7.quo(2).inspect
  puts 10.quo(4).inspect
  puts 100.quo(5).inspect

  # numerator / denominator
  puts 7.quo(2).numerator
  puts 7.quo(2).denominator
end

part "rect polar rationalize and the collection leaf rows each" do
  p 5.rect
  p 5.polar
  p((-5).polar)
  p 2.5.polar
  p 5.rationalize
  p Rational(3, 2).polar
  p(nil =~ /x/)
  p [1, 2, 3, 4].rfind { |x| x.even? }
  p [10, 20, 30].fetch_values(0, 2)
  p([10, 20, 30].fetch_values(0, 5) { |i| i * 100 })
  p({ a: 1, b: 2 }.to_proc.call(:b))
  p({ a: 1, b: 2 }.transform_keys!(&:to_s))
  p((1..5).overlap?(5..8))
  p((1...5).overlap?(5..8))
  p((1..5).overlap?(6..8))
end
