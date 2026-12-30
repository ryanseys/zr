# Float#round, floor, ceil and truncate and those of Integer, at the edges and
# for random numbers. The runtime rounds a Float with one multiplication, and
# leaves a number that this cannot decide to exact arithmetic.
WAYS = { "round" => [:round], "round up" => [:round, :up], "round even" => [:round, :even], "round down" => [:round, :down],
         "floor" => [:floor], "ceil" => [:ceil], "truncate" => [:truncate] }.freeze

def rounded(x, way, *digits)
  name, half = WAYS.fetch(way)
  half ? x.public_send(name, *digits, half: half) : x.public_send(name, *digits)
rescue StandardError => e
  "#{e.class}: #{e.message}"
end

FLOATS = [0.0, -0.0, 0.5, -0.5, 1.5, 2.5, 0.49999999999999994, 1.005, 2.675, -0.285, 1e-5, (2.0**52) + 0.5, 2.0**53, 2.0**62, 2.0**63, -(2.0**63),
          1e22, 123_456_789.987654321, 5e-324, Float::MAX, -Float::INFINITY, Float::NAN].freeze
INTEGERS = [0, 5, 15, -15, 25, -25, 149, -150, (2**62) - 1, -(2**62), 2**62, (2**64) + 5, -(2**70), (10**25) + (5 * (10**10))].freeze
FLOATS.each { |x| WAYS.each_key { |way| puts "#{x} #{way}: #{[rounded(x, way), *[1, 2, -1, 14, 15, 308, -20].map { |n| rounded(x, way, n) }].join(" ")}" } }
INTEGERS.each { |x| WAYS.each_key { |way| puts "#{x} #{way}: #{[rounded(x, way), *[1, -1, -2, -10, -19, -20, -25].map { |n| rounded(x, way, n) }].join(" ")}" } }

# The digits convert as a C int, and the way of rounding is a name or nil.
[1.5, 15, 2**70].each do |x|
  [2**31, -(2**31), -(2**31) - 1, 2**64, 1.9, -1.9, nil, "1", Object.new].each { |n| puts "#{x} #{n.class} #{%i[round floor ceil truncate].map { |name| x.send(name, n) rescue "#{$!.class}: #{$!.message}" }.join(", ")}" }
  [nil, :up, "even", "DOWN", :wrong, 1, "\xff"].each { |half| puts "#{x} #{half.inspect}: #{(x.round(half: half) rescue "#{$!.class}: #{$!.message}")} #{(x.round(-1, half: half) rescue $!.message)}" }
  puts (x.round(1, 2) rescue $!.message), (x.floor(1, 2) rescue $!.message), (x.round(up: 1) rescue $!.message)
end
p 25.round(-1, half: :even), 2.5.round(half: "even"), -2.5.round(half: nil), 0.5.floor, -0.5.ceil, -0.5.round, 1e20.to_i, 1e20.round, -1e20.floor

# A row stands for 200 random numbers.
RANDOM = Random.new(20)
def real
  case RANDOM.rand(8)
  when 0 then RANDOM.rand(-1000..1000) / 2.0
  when 1 then RANDOM.rand(-100_000..100_000) / 100.0
  when 2 then [RANDOM.rand(2**63)].pack("Q").unpack1("D").then { |d| d.finite? ? d : 1.0 }
  when 3 then RANDOM.rand * (10**RANDOM.rand(-5..17))
  when 4 then -RANDOM.rand * (10**RANDOM.rand(-5..17))
  when 5 then (RANDOM.rand((-(10**6))..(10**6)) + 0.5) / (10**RANDOM.rand(0..6))
  when 6 then RANDOM.rand((-(10**15))..(10**15)).to_f
  else RANDOM.rand((-(10**4))..(10**4)) * 0.005
  end
end
def whole = RANDOM.rand(2) == 0 ? RANDOM.rand((-(2**62))...(2**62)) : RANDOM.rand((-(10**6))..(10**6)) * (10**RANDOM.rand(0..12)) * 5
def bits(x) = x.is_a?(Float) ? [x].pack("G").unpack1("Q>") : x
40.times do |row|
  number = row < 25 ? :real : :whole
  digest = 0
  200.times { digest = ((digest * 31) + bits(rounded(send(number), WAYS.keys[RANDOM.rand(WAYS.size)], RANDOM.rand(-20..20)))) % 1_000_000_007 }
  puts "#{number} #{row}: #{digest}"
end
