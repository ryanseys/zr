# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "nomethoderror carries the arguments the call was made" do
  e = NoMethodError.new("msg", :meth, [1, 2])
  p e.args
  p e.name
  p e.message
  e2 = NoMethodError.new("m2", :other)
  p e2.name
  n = NameError.new("nm", :sym)
  p n.name
end

part "the integer methods answer for a bignum argument" do
  b = 2 ** 70
  p 5.pow(3, b).class
  p 255.digits(b).class
  p 12.gcd(b).class
  p 12.lcm(b).class
  p 5.clamp(0, b)
  p 5.coerce(b).class
  p 255[b]
  p 1.step(b, 10 ** 20).first(2)
  p 1.step(10, 3).to_a
end

part "the integer methods answer for a bignum receiver" do
  b = 2 ** 80
  p b[3]
  p b[79]
  p b.coerce(5).class
  p b.clamp(0, 10)
  p (2 ** 70).clamp(0, 2 ** 90).class
  p (2 ** 80).coerce(5)
  p (-(2 ** 80))[0]
end
