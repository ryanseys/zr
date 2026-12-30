# A loop that starts on a machine word and has a bound past the words goes on
# there, and its size counts as ruby counts it for each kind of bound.
LAST = 4_611_686_018_427_387_903

def few(enumerator, count = 6) = enumerator.first(count)

[LAST + 2, (LAST + 2).to_f, Float::INFINITY, 1e30, 2**70].each do |stop|
  seen = []
  result = (LAST - 1).upto(stop) do |i|
    seen << i
    break :stopped if seen.size > 5
  end
  p stop, seen, result, (LAST - 1).upto(stop).size
end
[-LAST - 4, (-LAST - 4).to_f, -Float::INFINITY, -1e30, -(2**70)].each do |stop|
  seen = []
  result = (-LAST).downto(stop) do |i|
    seen << i
    break :stopped if seen.size > 5
  end
  p stop, seen, result, (-LAST).downto(stop).size
end
p few(LAST.upto(LAST + 1)), few((LAST + 1).upto(LAST + 3)), few((-LAST - 2).downto(-LAST - 4))
p 1.upto(-1e30).to_a, 1.downto(1e30).to_a, 1.upto(-(2**70)).to_a, 1.downto(2**70).to_a
p LAST.upto(-(2**70)) { raise }, (-LAST - 1).downto(2**70) { raise }

[4.5, 0.5, 5.0, -1.0, 1e18, 1e19, 1e300, 2**70, -(2**70), -Float::INFINITY].each { |stop| p 1.upto(stop).size, 1.downto(-stop).size }
p 3.upto(2.9999999999999996).size, 3.upto(2.9999999999999996).to_a, 5.downto(1.5).to_a, 1.upto(3.7).to_a

# Nothing compares with NaN, so the loop has no end, and its size is an error
# only when the program asks for it.
[1, 2**62, -(2**62) - 1].each do |from|
  %i[upto downto].each do |name|
    p few(from.public_send(name, Float::NAN))
    p from.public_send(name, Float::NAN).size
  rescue FloatDomainError => e
    p e
  end
end

# The sizes of walks that start past the fixnums, or have a Float at one end.
from = 2**70
[Float::INFINITY, -Float::INFINITY, 1.5, 1e30, 1e21, 2**70, 2**70 + 3, 2**70 - 3, 3, 2**64.0].each do |stop|
  p [stop, from.upto(stop).size, from.downto(stop).size, few(from.upto(stop)), few(from.downto(stop))]
end
p (-(2**62)).upto((2**62) - 1).size, ((2**62) - 1).downto(-(2**62)).size
p (2**70).times.size, (-(2**70)).times.size, (-(2**70)).times { raise }, (2**70).times { |i| break i if i == 3 }
begin
  (2**70).upto("x") { raise }
rescue ArgumentError => e
  p e
end
begin
  (2**70).downto(nil).size
rescue => e
  p e.class
end
