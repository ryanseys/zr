# A local of a method can be kept as a plain double while the method runs.
# Each program part here needs it as a Float object, or as something else,
# on some way.

HUGE = 1.5e300 # no flonum: such a Float is an object of its own
TINY = 1.0e-300

def same_object(a)
  x = a * 2.0
  y = x
  z = x + 0.0
  [x.equal?(x), x.equal?(y), x.equal?(z), x.object_id == y.object_id, x == z]
end
p same_object(1.5), same_object(HUGE)

def held(a, n)
  x = a * 1.0
  kept = []
  i = 0
  while i < n
    kept << x if i.even?
    x *= 0.5 if i == 3
    i += 1
  end
  kept << x
  [kept, kept.map(&:object_id).uniq.size]
end
p held(HUGE, 8), held(3.0, 8)

# The objects live through a collection, and so does the local.
def collected(a)
  x = a * 3.0
  list = [x, x]
  x += 1.0
  5.times { GC.start }
  Array.new(200) { |i| a * i }
  [list, x, x.equal?(list[0])]
end
p collected(HUGE), collected(TINY)

# A local that has a Float on some ways only.
def sometimes(n)
  x = 1.5 * n if n > 2
  y = n.odd? ? 0.25 * n : nil
  z = (y || 1) + 1
  x = x ? x - 0.5 : :none
  [x, y, z]
end
p((1..5).map { |n| sometimes(n) })

def changes(n)
  x = 0.5
  seen = []
  n.times do |i|
    seen << x
    x = case i % 5
        when 0 then x + 1.0
        when 1 then i
        when 2 then x * 1.5
        when 3 then "s#{i}"
        else i / 2.0
        end
  end
  seen << x
end
p changes(12)

def loops(n)
  x = 1.0
  i = 0
  while i < n
    old = x
    x = i == 5 ? 7 : x * 1.25
    x -= 0.125 while x > 9.0
    x = -x if i == 7
    i += 1
  end
  [x, old]
end
p loops(4), loops(6), loops(12)

# A parameter, one with a default, and a swap.
def params(a, b = a / 4.0, *rest, k: b * 2.0)
  a += 0.5
  b, a = a * 1.5, b
  a, b = b, a + b
  k += rest.sum
  [a, b, k]
end
p params(1), params(1.5, 2), params(HUGE, HUGE, 1, 2.5, k: TINY)

# An exception leaves the last value, for the rescue and for the ensure.
def raises(list)
  sum = 0.0
  last = nil
  tries = 0
  begin
    list.each { |v| sum += (last = v) * 1.0 }
    sum /= 2.0
    Integer("x") if tries.zero?
  rescue ArgumentError, TypeError, NoMethodError => e
    tries += 1
    sum += 100.0
    retry if tries < 2 && e.is_a?(ArgumentError)
  ensure
    sum += 0.25
  end
  [sum, last, tries]
end
p raises([1, 2.5]), raises([1.5, nil, 3]), raises([])

def rescued(x)
  y = x * 2.0
  y = y + x + nil
rescue TypeError => e
  [y, e.message]
end
p rescued(1.25), rescued(HUGE)

# The value of an assignment, and assignments inside operands.
def nested(a)
  y = (x = a * 2.0) + (x += 1.0)
  z = (x = x * 3.0) - x
  w = [x, x = 0.5 * a, x]
  v = (a > 1 and x = x + 1.0)
  [y, z, w, v, x]
end
p nested(1.5), nested(HUGE), nested(1)

# `||=` and `&&=`, and a local that a condition sets.
def conditions(a)
  x ||= a * 0.5
  x &&= x + 1.0
  n = 0
  while (y = x - n * 0.75) > 0.0
    n += 1
  end
  z = nil
  z ||= y
  z &&= -z
  [x, y, z, n]
end
p conditions(3.0), conditions(4)

# Floats that are not numbers, or have a sign that only a division shows.
def special(zero)
  nan = zero / zero
  minus = -zero
  inf = 1.0 / zero
  r = [nan == nan, nan != nan, nan < 1.0, nan >= 1.0, 1.0 / minus, minus == zero, inf - 1.0 == inf, -inf < TINY]
  r << !(nan > zero) << (nan <= zero ? 1 : 2) << (minus.equal?(zero)) << (inf * minus).nan?
  r << (nan.equal?(nan)) << [nan].include?(nan) << (minus + minus).to_s << (minus + zero).to_s
end
p special(0.0)
p [5e-324, 2.2250738585072014e-308, 1.7976931348623157e308].map { |v| [v * 1.0, v / 2.0, v * 2.0, v + v == v * 2.0, -v] }

# An Integer that no double has exactly, and the largest fixnums.
def exact(i, f)
  x = f * 1.0
  [i + x, x - i, i * x, x / i, i < x, i <= x, i == x, i >= x, i > x, x < i, x == i]
end
[[2**53 + 1, 2.0**53], [2**62 - 1, 2.0**62], [-2**62, -(2.0**62)], [2**64, 2.0**64], [2**64 + 1, 2.0**64], [3, 3.0], [0, -0.0]].each { |i, f| p exact(i, f) }
