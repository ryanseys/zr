# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "integer takes a bit index a range of bits and a start and" do
  p((2 ** 100)[10..20])
  p((2 ** 100)[100])
  p((2 ** 100)[99])
  p((2 ** 100)[10, 5])
  p((2 ** 100)[95..105])
  p((2 ** 100)[100..])
  p((2 ** 70)[68, 4])
end

part "kernel float coerces a string an integer and a float" do
  puts Float("3.14")        # 3.14
  puts Float("0")           # 0.0
  puts Float("-2.5")        # -2.5
  puts Float(1)             # 1.0
  puts Float(42)            # 42.0
  puts Float(2.71)          # 2.71
  puts Float("1e2")         # 100.0
end

part "math fn parity" do
  # End-to-end exercise of every recognized Math fn.
  puts Math.sqrt(16.0).to_i.to_s
  puts Math.cos(0.0).to_i.to_s
  puts Math.sin(0.0).to_i.to_s
  puts Math.tan(0.0).to_i.to_s
  puts Math.acos(1.0).to_i.to_s
  puts Math.asin(0.0).to_i.to_s
  puts Math.atan(0.0).to_i.to_s
  puts Math.sinh(0.0).to_i.to_s
  puts Math.cosh(0.0).to_i.to_s
  puts Math.tanh(0.0).to_i.to_s
  puts Math.asinh(0.0).to_i.to_s
  puts Math.acosh(1.0).to_i.to_s
  puts Math.atanh(0.0).to_i.to_s
  puts Math.log(1.0).to_i.to_s
  puts Math.log2(1.0).to_i.to_s
  puts Math.log10(1.0).to_i.to_s
  puts Math.exp(0.0).to_i.to_s
  puts Math.atan2(0.0, 1.0).to_i.to_s
  puts Math.hypot(3.0, 4.0).to_i.to_s
end

part "math lgamma answers sign 1 at negative zero and 1 at" do
  p Math.lgamma(-0.0)
  p Math.lgamma(0.0)
  p Math.lgamma(-1.0)
  p Math.lgamma(-2.0)
end

part "math lgamma is exactly infinity 1 at every non positive" do
  # poles at non-positive integers are exactly [Infinity, 1]
  p Math.lgamma(-1.0)
  p Math.lgamma(-2.0)
  p Math.lgamma(0.0)
  p Math.lgamma(-3.0)
  p Math.lgamma(-10.0)
  # finite values: the last digits can differ between math libraries, so check
  # only sign + finiteness
  r = Math.lgamma(5.0);  p [r[0].finite?, r[1]]
  r = Math.lgamma(-0.5); p [r[0].finite?, r[1]]
  r = Math.lgamma(0.5);  p [r[0].finite?, r[1]]
end

part "misc2" do
  # Test format/sprintf
  puts format("%d:%02d", 5, 3)
  puts sprintf("hello %s %d", "world", 42)

  # Test inline rescue as expression
  x = raise("oops") rescue 42
  puts x

  # Test symbol key hash (string values -> sp_RbHash)
  h = {running: "green", waiting: "yellow"}
  puts h[:running]
  puts h[:waiting]

  # Test symbol key hash with integer values (-> sp_StrIntHash)
  h2 = {a: 1, b: 2}
  puts h2[:a]
  puts h2[:b]
end

part "multi write as expression" do
  # `(a, b = 10, 11)` used as an expression returns the RHS array.
  p( (a, b = 10, 11)[1] )
  p a
  p b

  arr = (x, y = "hi", "lo")
  p arr[0]
  p arr[1]
  p x
  p y
end

part "nobits is true only when no bit in the mask is set" do
  puts 256.nobits?(1)
  puts 256.nobits?(255)
  puts 8.nobits?(4)
  puts 255.nobits?(1)
  puts 6.nobits?(2)
  puts 0.nobits?(0)
  puts 42.nobits?(0)
  puts 4.nobits?(2)
  puts 4.nobits?(4)
  puts((-1).nobits?(1))
  puts((-4).nobits?(2))
  puts 0xFF00.nobits?(0x00FF)
end

part "numerator and denominator answer for a rational read out" do
  # numerator/denominator on a Rational read out of a poly container: the
  # poly receiver must dispatch on the runtime tag, not return an opaque value.
  arr = [Rational(1, 3), Rational(1, 2)]
  p arr[0].numerator + arr[1].numerator
  p arr[0].denominator
  a = [Rational(3, 4), 7]
  p a[1].numerator
  p a[1].denominator
end

part "range bsearch over floats takes the find minimum form and" do
  p((0.0..10.0).bsearch { |x| x * x - 4 >= 0 ? x * x - 4 : nil })
  p((0.0..10.0).bsearch { |x| 4 - x*x })
  p((0.0..10.0).bsearch { |x| x*x - 4 })
  p((0.0..10.0).bsearch { |x| x >= 3.0 })
  p((0.0..10.0).bsearch { |x| x >= 3.0 ? true : nil })
  p((1.0..9.0).bsearch { |x| nil })
end

part "range predicate block" do
  # (a..b).any?/all?/none?/one? { |i| ... }
  puts (0..5).all? {|i| i >= 0 }      # true
  puts (0..5).all? {|i| i < 3 }       # false
  puts (0..3).all? {|i| (0..3).cover?(i) }  # true

  puts (0..5).any? {|i| i == 3 }      # true
  puts (0..5).any? {|i| i > 100 }     # false

  puts (0..5).none? {|i| i > 100 }    # true
  puts (0..5).none? {|i| i == 3 }     # false

  puts (0..5).one? {|i| i == 3 }      # true
  puts (0..5).one? {|i| i >= 4 }      # false
  puts (0..5).one? {|i| i > 100 }     # false
end

part "range size exclusive" do
  # Range#size with exclusive range
  # (1...5).size should return 4, not 5.

  puts (1..5).size
  puts (1...5).size
end

part "range size string" do
  # A String range has no integer size; CRuby Range#size returns nil.
  # Integer ranges keep returning their element count.
  p (1..10).size
  p (1...10).size
  p ("a".."z").size
  p ("a".."z").size.nil?
  p ("a".."e").size
end

part "rational clamp and between answer in the bound s type" do
  p(Rational(5, 2).clamp(1, 2))
  p(Rational(5, 2).clamp(1.0, 2.0))
  p(Rational(5, 2).clamp(Rational(0, 1), Rational(3, 1)))
  p(Rational(5, 2).between?(1, 3))
  p(Rational(1, 2).clamp(1, 3))
end

part "rational rationalize answers the simplest fraction inside" do
  p Rational(1,3).rationalize(Rational(1,10))
  p Rational(5000,10001).rationalize(Rational(1,100))
  p Rational(22,7).rationalize(0.01)
  p Rational(3,4).rationalize(Rational(1,10))
  p Rational(1,3).rationalize
end

part "rational round takes the rounding rule as half" do
  p Rational(5, 2).round(half: :even)
  p Rational(5, 2).round(half: :up)
  p Rational(5, 2).round(half: :down)
  p Rational(5, 2).round
  p Rational(7, 2).round(half: :even)
  p Rational(-5, 2).round(half: :even)
  p Rational(-5, 2).round(half: :down)
  p Rational(3, 2).round(half: :even)
end

part "reduces a float array to its min max sum first and last" do
  arr = [1.5, 2.5, 0.5, 3.5]
  puts arr.min     # 0.5
  puts arr.max     # 3.5
  puts arr.first   # 1.5
  puts arr.last    # 3.5

  neg = [-1.5, -3.25, 2.75]
  puts neg.min     # -3.25
  puts neg.max     # 2.75

  one = [4.5]
  puts one.min     # 4.5
  puts one.max     # 4.5

  # Sum with non-integer-valued result (avoids the stale-type truncation
  # that would print "4" instead of "4.5").
  sum = [1.5, 2.5, 0.5]
  puts sum.sum     # 4.5
end

part "round with a digit count dispatches on the value s runtime" do
  # `.round(ndigits)` on a poly value (a zip-sum divided by a Float): the
  # digit-taking round must dispatch on the runtime tag, not raise NoMethodError.
  p ([1, 2].zip([3, 4]).sum { |x, y| x * y } / 2.0).round(2)
  a = [3.14159, 2.71828]
  x = a.sum { |v| v * 1 }
  p x.round(2)
  p x.round(-1)
  b = [12345]
  y = b.sum { |v| v }
  p y.round(-2)
end

part "safe nav" do
  # Test safe navigation operator &.

  s = "hello"
  puts s&.length    # 5
  puts s&.upcase    # HELLO

  arr = Array.new
  arr.push(10)
  arr.push(20)
  puts arr&.length  # 2

  # Chain
  puts "world"&.upcase&.length  # 5

  puts "done"
end

part "shift takes the front of a float array until it is empty" do
  arr = [1.5, 2.5, 3.5, 4.5]
  puts arr.shift  # 1.5
  puts arr.length # 3
  puts arr[0]     # 2.5
  while arr.length > 0
    puts arr.shift
  end
  puts arr.length # 0
end

part "slices a float array by a range and by start and length" do
  a = [1.5, 2.5, 3.5, 4.5, 5.5]
  b = a[1..3]
  puts b.length    # 3
  puts b[0]        # 2.5
  puts b[1]        # 3.5
  puts b[2]        # 4.5
  c = a[1, 2]
  puts c.length    # 2
  puts c[0]        # 2.5
  puts c[1]        # 3.5
  d = a[-2, 2]
  puts d.length    # 2
  puts d[0]        # 4.5
  puts d[1]        # 5.5
  e = a[2, 100]
  puts e.length    # 3 (clamped)
  puts e[0]        # 3.5
  puts e[2]        # 5.5
  puts a[0]        # 1.5
  puts a[-1]       # 5.5
  puts a[1..3].sum # 10.5
end

part "step size compares a string step" do
  # Numeric#step without a block: an Enumerator whose size compares the
  # step with zero, which a String cannot do.
  [[1, 5, "1"], [1.1, 5.1, "foo"]].each do |from, to, by|
    e = from.step(to, by)
    p e.class
    begin
      e.size
    rescue ArgumentError => error
      p error.message
    end
  end
end

part "sum over a row answers in the row s own type" do
  mat = [[Rational(1, 2), Rational(1, 3)]]
  p mat[0].sum
  fmat = [[1.5, 2.5]]
  p fmat[0].sum
  imat = [[1, 2, 3]]
  p imat[0].sum
end

part "the bit slice gcd divmod clamp and round half edges raise" do
  # Integer bit-slice n[range], gcd/lcm TypeError on Float, divmod/modulo
  # with Float divisors, clamp with Float-bounded ranges (both receivers),
  # round(half:), and FloatDomainError on Infinity/NaN roundings.
  p(5[1..3])
  p(0b1101[0..2])
  r = (begin; 5.gcd(2.0); rescue TypeError; "TypeError"; end); p r
  r2 = (begin; 10.divmod(2.5); rescue; "raised"; end); p r2
  p(10.divmod(3))
  p(7.clamp(1.0..3.5))
  p(2.5.clamp(1..3))
  p(10.round(half: :even))
  p(11.round(half: :up))
  inf = Float::INFINITY
  r3 = (begin; inf.floor; rescue FloatDomainError; "FDE"; end); p r3
  r4 = (begin; (1.0/0.0).round; rescue FloatDomainError; "FDE2"; end); p r4
  p(7.0.divmod(inf))
  p(0.5.clamp(1..3))
  p(7.0.divmod(-inf))
  p(25.round(-1, half: :down))
  p(15.round(-1, half: :even))
  p(25.round(-1, half: :even))
  p(25.round(-1, half: :up))
  r5 = (begin; inf.round(-1); rescue FloatDomainError => e; e.message; end); p r5
  p(inf.floor(1))
end

part "the integer enumerators chain through with index and with" do
  p 4.times.with_index(1).to_a
  p 3.upto(5).with_index(1).to_a
  p 5.downto(3).with_index(1).to_a
  p 4.times.with_index.to_a

  acc = []
  3.times.with_index(10) { |x, i| acc << [x, i] }
  p acc

  p 3.times.each_with_index.to_a
  p 2.upto(4).with_object([]) { |x, memo| memo << x * 2 }
end

part "the operator assignments keep a rational local a rational" do
  # Rational operator-assignment (`r += x`, `-=`, `*=`, `/=`) on a Rational local.
  t = Rational(0, 1)
  t += Rational(1, 2)
  p t
  t -= Rational(1, 4)
  p t
  t *= 3
  p t
  t /= Rational(3, 2)
  p t
end

part "with index and each with index answer the receiver when" do
  p(4.times.with_index(1) { |x, i| x })
  acc = []
  p(3.upto(5).with_index(10) { |x, i| acc << [x, i] })
  p acc
  p(5.downto(3).each_with_index { |x, i| acc << [x, i] })
  p acc
end
