require "bigdecimal"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a bigdecimal built from a string prints in engineering" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  p [BigDecimal("1.5"), BigDecimal("1.5").to_s, BigDecimal("1.5").inspect]
  p [BigDecimal("-0.003"), BigDecimal("123456789.123456789"), BigDecimal("1e100")]
  p [BigDecimal("0"), BigDecimal("-0"), BigDecimal("0").to_s]
  p [BigDecimal("Infinity"), BigDecimal("-Infinity"), BigDecimal("NaN")]
  p [BigDecimal(42), BigDecimal(-7), BigDecimal(10**30)]
  p [BigDecimal(3.14), BigDecimal(3.14, 3), BigDecimal(1.5, 2), BigDecimal(1e100)]
  p BigDecimal(Rational(1, 3), 5)
  p [BigDecimal("1_000"), BigDecimal(" 1.5 "), BigDecimal(".5"), BigDecimal("1.5e3")]
  p [BigDecimal("1.5").class, BigDecimal("1.5").frozen?]
end

part "a comparison answers against a bigdecimal an integer and a" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  p [BigDecimal("1.5") <=> 2, BigDecimal("1.5") == 1.5, BigDecimal("2") > 1, BigDecimal("1.5").eql?(1.5)]
  p [1 + BigDecimal("0.5"), 1.5 + BigDecimal("1"), BigDecimal("1") + 0.5, BigDecimal("1") * 2r]
  p BigDecimal("1.5").coerce(1)
  p [BigDecimal("NaN") == BigDecimal("NaN"), BigDecimal("NaN") <=> 1, BigDecimal("Infinity") > 10**100]
  p [BigDecimal("1.5") <=> "x", BigDecimal("1.5") == "x"]
end

part "add and sub take a rational" do
  [1, "0.1", "-1e30", "0.333333333333"].each do |text|
    number = BigDecimal(text)
    [1r / 3, -2r / 7, Rational(10**30, 3), 0r].each do |other|
      p number.add(other, 10), number.sub(other, 10), number.add(other, 25), number.mult(other, 12)
    end
  end
  [" Infinity", "+Infinity ", "Infinity x", "-Infinity", "NaN ", "+NaN"].each do |text|
    p BigDecimal(text)
  rescue ArgumentError => e
    puts e.message
  end
end

part "addition subtraction multiplication and division answer" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  p BigDecimal("2") + BigDecimal("3.5")
  p BigDecimal("2") * BigDecimal("3.5")
  p BigDecimal("1") / BigDecimal("3")
  p BigDecimal("10") / 3
  p BigDecimal("100") / BigDecimal("7")
  p BigDecimal("1") / BigDecimal("3.00000000000000000001")
  p BigDecimal("1.2345") / 3
  p BigDecimal(1) / 0
  p BigDecimal("1e50") + 1
  p [BigDecimal("1.23456").mult(BigDecimal("2.34567"), 4), BigDecimal("1.23456").add(BigDecimal("2.34567"), 4), BigDecimal("1.23456").sub(BigDecimal("2.34567"), 4)]
  p [BigDecimal("10").div(3), BigDecimal("10").div(3, 5), BigDecimal("10").div(3).class]
  d = BigDecimal("10").divmod(3)
  p [d, d[0].class, d[1].class]
  p [BigDecimal("-10").divmod(3), BigDecimal("-10") % 3, BigDecimal("-10").remainder(3)]
  p [BigDecimal("10.5") % 3, BigDecimal("10.5").divmod(3)]
end

part "div divmod and modulo follow bigdecimal dodivmod with nan" do
  # div, divmod and % follow BigDecimal_DoDivmod with NaN, an infinity and
  # zero on either side.
  one, nan, inf = BigDecimal("1"), BigDecimal("NaN"), BigDecimal("Infinity")
  [[:div, 1], [:div, 0], [:%, inf], [:%, -inf], [:%, 0], [:divmod, inf], [:divmod, -inf], [:remainder, inf]].each do |op, arg|
    [one, -one, nan, inf, BigDecimal("0")].each do |x|
      result = begin
        x.send(op, arg)
      rescue => e
        e.class
      end
      p [x, op, arg, result]
    end
  end
end

part "interpret loosely reads the leading number and ignores the" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  p BigDecimal.interpret_loosely("1.5whatever")
  p BigDecimal.interpret_loosely("junk")
end

part "round takes a half mode a digit count and a negative" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  p [BigDecimal("2.5").round, BigDecimal("2.5").round(half: :even), BigDecimal("2.345").round(2, :down)]
  p [BigDecimal("1.23456789").round(3), BigDecimal("123.45").round(-1)]
  p [BigDecimal("3.7").floor, BigDecimal("3.2").ceil, BigDecimal("-3.7").truncate]
  p [BigDecimal("2.5").ceil(1).class, BigDecimal("2.5").ceil.class, BigDecimal("123.45").round(-1).class]
  p [BigDecimal("3.75").fix, BigDecimal("3.75").frac, BigDecimal("-1.5").abs]
end

part "the version and the double precision limits carry the" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  # The SHAPE, not the number: zr vendors bigdecimal's latest upstream release
  # (vendor/ext/bigdecimal) and the oracle reads the copy ruby ships.
  p BigDecimal::VERSION.match?(/\A\d+\.\d+\.\d+\z/)
  p [BigDecimal::BASE, BigDecimal.double_fig]
  p [BigDecimal::ROUND_MODE, BigDecimal.mode(BigDecimal::ROUND_MODE), BigDecimal.mode(BigDecimal::EXCEPTION_ALL), BigDecimal.limit]
end

part "to i to f and to r convert and an infinity refuses to i" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  p [BigDecimal("1.5").to_i, BigDecimal("1.5").to_f, BigDecimal("1.5").to_r]
  begin
    BigDecimal("Infinity").to_i
  rescue FloatDomainError => e
    p [e.class, e.message]
  end
  p [BigDecimal("1.5").zero?, BigDecimal("0").zero?, BigDecimal("1.5").nonzero?, BigDecimal("0").nonzero?]
  p [BigDecimal("1.5").finite?, BigDecimal("NaN").nan?, BigDecimal("-Infinity").infinite?]
  p [BigDecimal("-1.5").sign, BigDecimal("0").sign, BigDecimal("NaN").sign, BigDecimal("Infinity").sign]
  p [BigDecimal("123.45").exponent, BigDecimal("123.45").precision, BigDecimal("123.45").n_significant_digits]
  p [BigDecimal("1e20").precision, BigDecimal("1e-20").precision, BigDecimal("100").precision]
  p BigDecimal("123.45").split
  p BigDecimal("123.45").precision_scale
end

part "to s reads a sign flag before f and round with a mode" do
  x = BigDecimal("12345.678")
  p x.to_s("+F"), x.to_s(" F"), x.to_s("+3F"), x.to_s("E"), x.to_s(3)
  p x.to_s.encoding, x.inspect.encoding
  p BigDecimal("2.5").round(0, :half_even), BigDecimal("2.5").round, BigDecimal("2.5").round(half: :even)
end

part "to s takes f e a digit grouping and a leading sign" do
  # bigdecimal -- the native core: construction, engineering-notation to_s,
  # exact arithmetic, division to the documented precision rule, rounding
  # modes, mode/limit state, conversions, and the error shapes.

  s = BigDecimal("1234.5678")
  p [s.to_s("F"), s.to_s("E"), s.to_s(3), s.to_s("+"), s.to_s("3F")]
  p BigDecimal("0.000012345").to_s("F")
  p BigDecimal("1e30").to_s("F")
  p BigDecimal("-1234.5678").to_s
  p BigDecimal("-1234.5678").to_s("F")
end
