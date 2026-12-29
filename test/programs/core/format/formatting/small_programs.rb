# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a and a render a float in hexadecimal" do
  # %a/%A hex-float directives render through C's own %a (C99, portable),
  # via String#%, format, and sprintf.
  p("%a" % 1.0)
  p(format("%a", 0.5))
  p(sprintf("%A", 2.0))
  p("%a" % 255.5)
end

part "a star width or precision takes the next argument and a" do
  # format/sprintf: dynamic width/precision (%*d, %.*f) consume the next
  # positional argument; %<name>conv and %{name} reference a hash argument by
  # key (missing keys raise KeyError).
  puts format("%*d", 5, 3)
  puts format("%-*d|", 5, 3)
  puts format("%*d", -5, 3) + "|"
  puts format("%.*f", 2, 3.14159)
  puts format("%08.*f", 3, 3.14159)
  puts format("%<val>d", val: 42)
  puts format("%<val>05d", val: 42)
  puts format("%{val}", val: 42)
  puts format("%{a}-%{b}", a: "x", b: 9)
  puts sprintf("%<f>.2f", f: 1.2345)
  begin
    format("%<nope>d", val: 1)
  rescue KeyError => e
    puts "KeyError"
  end
end

part "kernel array format negx wave10" do
  # Kernel#Array enumerates Ranges and Hashes; format %x/%X/%o of a negative
  # renders Ruby's infinite-two's-complement ..-notation (sign flags switch
  # to signed magnitude). Complex(String) and the Rational division family.
  p(Complex("2+3i"))
  p(Rational(7,2) % Rational(1,3))
  p(Rational(7,2).divmod(Rational(1,3)))
  p(Rational(7,2).div(Rational(1,3)))
  p(Rational(7,2).fdiv(Rational(1,3)))
  p(Rational(7,2).quo(Rational(1,3)))
  p(Rational(7,2).remainder(Rational(1,3)))
  p(Array(1..3))
  p(Array({a: 1}))
  p(Array(nil))
  p(format("%x", -1))
  p(format("%o", -8))
  p(format("%x", 255))
  p(format("%+x", -1))
  p(format("%X", -1))
  p(format("%x", -256))
  p(format("%o", 64))
end

part "nf rounds the way ruby rounds and a precision past the" do
  puts format("%.2f", 2.675)
  puts format("%.1f", 0.15)
  vals = [2.675, 1.005, 8.835, 0.145, 1.115, 2.345, 3.045, 1.255, 0.615, 4.985]
  puts vals.map { |v| format("%.2f", v) }.join(" ")
  puts [0.15, 0.25, 0.35, 0.45, 0.55, 0.65, 0.75, 0.85].map { |v| format("%.1f", v) }.join(" ")
  puts [-2.675, -2.345, -0.15].map { |v| format("%.2f", v) }.join(" ")

  # a precision past the shortest digits keeps the exact expansion
  puts format("%.20f", 0.1)
  puts format("%.17f", 2.675)

  # the field machinery is unchanged
  puts format("%08.2f", -2.675)
  puts format("%+.2f", 2.675)
  puts format("%10.2f|", 2.675)
  puts format("%-10.2f|", 2.675)
  puts format("%.0f %.0f %.0f", 2.5, 3.5, 0.5)
  puts format("%f", 1.0 / 3)
  puts format("%.2f", 0.005)
  puts format("%.2e %.3g", 2.675, 2.675)

  printf("%.2f %.2f\n", 2.675, 2.345)
  puts "%.2f" % 2.675
end

part "printf percent b" do
  # printf with a %b/%B binary conversion routes through the Ruby formatter
  # (the String#% / format engine): C printf has no portable %b -- glibc
  # 2.35+ renders it natively (which masked this on Linux), macOS prints a
  # literal b. Mixed directives and width/flag forms included.
  printf("%b\n", 10)
  printf("%08b|\n", 5)
  printf("%#b %B\n", 5, 5)
  printf("x=%d b=%b s=%s\n", 7, 7, "ok")
  p format("%b", 255)
  p sprintf("%09b", 6)
end

part "prints nonfinite floats with ruby casing" do
  # %f/%e/%g print Inf/-Inf/NaN (Ruby's casing), not C's lowercase inf.

  puts format("%.3f", Float::INFINITY)
  puts format("%f", -Float::INFINITY)
  puts format("%.2f", Float::NAN)
  puts format("%e", Float::INFINITY)
end

part "sprintf long interp" do
  # A string interpolation ("...#{x}...") keeps its full length, also when
  # the result is larger than 4096 bytes.
  #
  # A view renderer can join `io << a; io << b; io << c` into a single
  # `io << "...#{}..."`, and the result can be a large HTML page.

  big = "A" * 5000
  out = "[#{big}]"
  # Full length must survive, and both ends must be intact (a mid-string
  # clamp would keep the head but drop the closing bracket).
  puts out.length
  puts out[0, 1]
  puts out[out.length - 1, 1]
end

part "string format polyarr" do
  # String#% with a mixed-type Array argument.
  puts "%s is %d" % ["age", 25]
  puts "%s: %.2f" % ["pi", 3.14159]
  puts "[%5d] %-10s" % [42, "hi"]
  puts "%x" % [255]
  puts "%-3s %s" % ["a", "b"]
end

part "string format scalar operands" do
  # String#% with a bare nil / true / Rational operand: scalars box into
  # the one-element format path, and the float directives coerce a boxed
  # Rational (%.2f % (1r/3) => "0.33").
  p("x=%s" % nil)
  p("%.2f" % (1r/3))
  p("%s!" % true)
  p("%d" % 5)
end
