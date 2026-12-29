def bignum = 123_456_789_012_345_678_901_234_567_890
def negative = -18_446_744_073_709_551_616
def double = 1e300
def tiny = 5e-324
def pattern = /a(b)?/ix
def span = 1..100_000_000_000_000_000_000
def open = (..5)
%i[bignum negative double tiny pattern span open].each do |name|
  first, second = Array.new(2) { send(name) }
  p [name, first, first.equal?(second), first.frozen?]
end
3.times.map { [1e300, 2**64, 18_446_744_073_709_551_616, /x/, (2...4)] }.each_cons(2) { |a, b| p a.zip(b).map { |x, y| x.equal?(y) } }
p 1e300.equal?(1e300), /x/.equal?(/x/), (1..2).equal?(1..2)
GC.start
p bignum, double, pattern, span
p (1..3).map { |i| i * 1.0e-200 }, 1e300 * 1e10, -1e300.abs
def nan_free = [1.7976931348623157e308, 2.2250738585072014e-308, -0.0]
p nan_free, nan_free.map(&:frozen?)
