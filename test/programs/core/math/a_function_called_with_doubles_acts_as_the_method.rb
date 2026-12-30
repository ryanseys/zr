# A site `Math.f(x)`, and `x ** y` with a Float, calls the function with
# doubles and makes no object. It gives what the method gives, and refuses
# what the method refuses, up to a method that the program defines.
NAN = Float::NAN
INF = Float::INFINITY
NUMBERS = [
  0.0, -0.0, 0.5, -0.5, 1.0, -1.0, 1.0.next_float, 1.0.prev_float, -1.0.next_float, -1.0.prev_float, 1.5, 3.7, -3.7, 23.0, 23.5, 171.5,
  1e-310, 1e300, -1e300, INF, -INF, NAN, 0, 1, -1, 7, 2**70, -(2**70), 2**2000, 3/7r, nil, "1", Object, Complex(1, 2)
].freeze

def shown
  r = yield
  r.is_a?(Float) ? [r].pack("G").unpack1("H*") : r.inspect
rescue StandardError => e
  "#{e.class}: #{e.message}"
end

ONE = {
  sqrt: ->(x) { [shown { Math.sqrt(x) }, shown { 0.0 + Math.sqrt(x) }] },
  cbrt: ->(x) { [shown { Math.cbrt(x) }, shown { 0.0 + Math.cbrt(x) }] },
  sin: ->(x) { [shown { Math.sin(x) }, shown { 0.0 + Math.sin(x) }] },
  cos: ->(x) { [shown { Math.cos(x) }, shown { 0.0 + Math.cos(x) }] },
  tan: ->(x) { [shown { Math.tan(x) }, shown { 0.0 + Math.tan(x) }] },
  asin: ->(x) { [shown { Math.asin(x) }, shown { 0.0 + Math.asin(x) }] },
  acos: ->(x) { [shown { Math.acos(x) }, shown { 0.0 + Math.acos(x) }] },
  atan: ->(x) { [shown { Math.atan(x) }, shown { 0.0 + Math.atan(x) }] },
  sinh: ->(x) { [shown { Math.sinh(x) }, shown { 0.0 + Math.sinh(x) }] },
  cosh: ->(x) { [shown { Math.cosh(x) }, shown { 0.0 + Math.cosh(x) }] },
  tanh: ->(x) { [shown { Math.tanh(x) }, shown { 0.0 + Math.tanh(x) }] },
  asinh: ->(x) { [shown { Math.asinh(x) }, shown { 0.0 + Math.asinh(x) }] },
  acosh: ->(x) { [shown { Math.acosh(x) }, shown { 0.0 + Math.acosh(x) }] },
  atanh: ->(x) { [shown { Math.atanh(x) }, shown { 0.0 + Math.atanh(x) }] },
  exp: ->(x) { [shown { Math.exp(x) }, shown { 0.0 + Math.exp(x) }] },
  expm1: ->(x) { [shown { Math.expm1(x) }, shown { 0.0 + Math.expm1(x) }] },
  log: ->(x) { [shown { Math.log(x) }, shown { 0.0 + Math.log(x) }] },
  log2: ->(x) { [shown { Math.log2(x) }, shown { 0.0 + Math.log2(x) }] },
  log10: ->(x) { [shown { Math.log10(x) }, shown { 0.0 + Math.log10(x) }] },
  log1p: ->(x) { [shown { Math.log1p(x) }, shown { 0.0 + Math.log1p(x) }] },
  erf: ->(x) { [shown { Math.erf(x) }, shown { 0.0 + Math.erf(x) }] },
  erfc: ->(x) { [shown { Math.erfc(x) }, shown { 0.0 + Math.erfc(x) }] },
  gamma: ->(x) { [shown { Math.gamma(x) }, shown { 0.0 + Math.gamma(x) }] },
}.freeze
TWO = {
  atan2: ->(x, y) { [shown { Math.atan2(x, y) }, shown { 0.0 + Math.atan2(x, y) }] },
  hypot: ->(x, y) { [shown { Math.hypot(x, y) }, shown { 0.0 + Math.hypot(x, y) }] },
  "**": ->(x, y) { [shown { x**y }, shown { 0.0 + x**y }] }
}.freeze

ONE.each do |name, site|
  NUMBERS.each do |x|
    want = shown { Math.public_send(name, x) }
    added = shown { 0.0 + Math.public_send(name, x) }
    puts "#{name}(#{x.inspect[0, 30]}): #{site[x]}, not #{want}" if site[x] != [want, added]
  end
  puts "#{name}: #{["-2", nil, -2, -INF].map { |x| shown { Math.public_send(name, x) }[/\A[A-Z].*/] }.inspect}"
end

TWO.each do |name, site|
  NUMBERS.product(NUMBERS) do |x, y|
    # A power of a wide Integer is wide too, and ruby warns of some.
    next if name == :** && (!x.is_a?(Float) || y.is_a?(Complex))

    send = -> { name == :** ? x.public_send(:**, y) : Math.public_send(name, x, y) }
    want = [shown(&send), shown { 0.0 + send.call }]
    puts "#{name}(#{x.inspect[0, 30]}, #{y.inspect[0, 30]}): #{site[x, y]}, not #{want}" if site[x, y] != want
  end
end

def power(x, y) = x**y
p power(2.0, 3), power(2, 3), power(-8.0, 2.0), power(-INF, -0.5), power(4r, 0.5), power(-1.0, INF)

# The arguments run in order, once, before a check of any.
def said(x) = x.tap { print x.inspect, " " }
p Math.hypot(said(3), said(4.0)), Math.atan2(said(0.0), said(1)), said(2.0)**said(3)
puts shown { Math.log(said(-1)) }, shown { Math.atan2(said(nil), said("1")) }

# What the program defines, each found at the same sites.
class Integer
  alias old_to_f to_f
  def to_f = 4.0
end
puts ONE[:sqrt][9].inspect
Integer.alias_method(:to_f, :old_to_f)
def Math.tanh(x) = "tanh of #{x}"
puts ONE[:tanh][1.0].inspect, ONE[:sqrt][9.0].inspect
class Float
  def **(other) = "#{self} to the #{other}"
end
p power(2.0, 3), power(2, 3)
