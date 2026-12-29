# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "an exception keyword stays a keyword and never counts as" do
  # `exception: false` is a keyword, not the second component.
  p(Complex("1+2i", exception: false))
  p(Complex("1+2i"))
  p(Complex(1, 2))
  p(Rational("1/2", exception: false))
  p(Rational("1/2"))
  p(Rational(1, 2))
  p(Integer("42", exception: false))
  p(Integer("abc", exception: false))
  p(Float("1.5", exception: false))
end

part "complex and its siblings answer nil under exception false" do
  p(Complex("bad", exception: false))

  p(Rational("x", exception: false))
  # Ruby: nil
  c = Complex("bad", exception: false); p c
  # Ruby: nil

  p(Complex("1+2i", exception: false))    # => (1+2i)
  p(Rational("1/2", exception: false))    # => (1/2)
  p(Integer("abc", exception: false))     # => nil
  p(Integer("ff", 16, exception: false))  # => 255
  p(Float("x", exception: false))         # => nil
end

part "float division by zero returns infinity not an error" do
  # `ZeroDivisionError` is only for Integer division. In Ruby, a
  # Float divided by 0 gives `Infinity`/`-Infinity`/`NaN` (IEEE
  # semantics), and never raises an exception.

  puts(1.0 / 0.0); puts(-1.0 / 0.0)
end

part "int bit beginless raises" do
  begin
    puts 255[..3]
  rescue ArgumentError => e
    puts "AE: #{e.message}"
  end
  a = 255
  begin
    puts a[..3]
  rescue ArgumentError => e
    puts "AE: #{e.message}"
  end
  puts 255[0..3]
  puts 255[4..]
  puts 255[1, 3]
end

part "integer bit reference operator" do
  p 0b1011[0]
  p 0b1011[2]
  p 5[0, 2]
  p 0b1101[1, 3]
  p 255[0..3]
  p 255[4..]
  p (-2)[0]
  p (-2)[1]
  p 10[100]
  p((1 << 100)[100])
  begin
    255[..3]
  rescue ArgumentError => e
    puts e.message
  end
end

part "integer conversion base zero" do
  # `Integer(str, 0)` means "detect the base from the literal prefix" (0x, 0b,
  # 0o/0, else decimal) -- the C strtol convention. A base that the digits do
  # not fit raises ArgumentError.
  puts Integer("0b101", 0)
  puts Integer("0x1A", 0)
  puts Integer("0o17", 0)
  puts Integer("017", 0)
  puts Integer("42", 0)
  begin
    Integer("9", 8)
  rescue ArgumentError => e
    puts "control: #{e.message}"
  end
end

part "integer sqrt is exact including bignums" do
  p Integer.sqrt(0)
  p Integer.sqrt(8)
  p Integer.sqrt(9)
  p Integer.sqrt(10**20)
  p Integer.sqrt(2**100)
  begin
    Integer.sqrt(-4)
  rescue Math::DomainError => e
    puts e.message
  end
end

part "kernel float strict" do
  # Kernel#Float() raises ArgumentError on unparseable input, as in MRI.
  begin
    Float("abc")
  rescue ArgumentError => e
    puts "abc: " + e.message
  end
  begin
    Float("")
  rescue ArgumentError => e
    puts "empty: " + e.message
  end
  puts Float("3.14")
  puts Float("  42.5  ")
  puts Float(7)
  puts Float(2.5)
end

part "kernel integer with base" do
  # Kernel#Integer(s, base) parses non-decimal correctly
  # and raises catchable ArgumentError on invalid input.
  puts Integer("ff", 16)
  puts Integer("1010", 2)
  puts Integer("777", 8)
  puts Integer("z", 36)
  begin
    Integer("zz", 16)
  rescue ArgumentError => e
    puts "caught: " + e.message
  end
  begin
    Integer("xyz", 8)
  rescue ArgumentError => e
    puts "caught: " + e.message
  end
end

part "math domainerror namespaced" do
  # raise/rescue a builtin namespaced exception under its qualified name.
  begin
    raise Math::DomainError, "boom"
  rescue Math::DomainError => e
    puts "#{e.class}: #{e.message}"
  end
  begin
    Math.sqrt(-1)
  rescue Math::DomainError => e
    puts e.class
  end
end

part "size rationalize and the rational and complex constructors" do
  p 42.size
  p (2**64).size
  p (2**64 - 1).size
  p (2**128).size
  p 0.3.rationalize
  p 2.5.rationalize
  p 3.14159.rationalize
  p 1.333.rationalize(0.01)
  p Rational(2.5)
  p Rational(1.5, 0.5)
  begin
    Complex(nil)
  rescue TypeError => e
    puts e.message
  end
  p 2 ** Complex(0, 1)
  p Complex(6, 0).to_r
  p Complex(3, 4).numerator
  p 7.div(Rational(2))
  p 10.div(Rational(3, 2))
end
