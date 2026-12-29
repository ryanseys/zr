require "objspace"
def flags(o) = ObjectSpace.dump(o)[/"flags":\{[^}]*\}/]
GC.disable
o = Object.new
s = +"str"
a = [1, 2]
5.times do |i|
  puts "#{i}: #{flags(o)} #{flags(s)} #{flags(a)}"
  GC.start
end
y = Object.new
o.instance_variable_set(:@y, y)
4.times do |i|
  puts "y#{i}: #{flags(y)}"
  GC.start(full_mark: false)
end
puts "y: #{flags(y)}"

# find drops its block when it returns: a later collection reads nothing of it.
def at(depth, &) = depth.zero? ? yield : at(depth - 1, &)
pairs = { 1 => 2, 3 => 4, 5 => 6 }
found = Array.new(12) { |i| at(i) { pairs.find { |_, v| GC.start(full_mark: false); v == 6 } } }
12.times { |i| at(i) { GC.start(full_mark: false) } }
p found.uniq

# instance_eval runs a copy of its block, which the program cannot keep past the block's own frame.
def evaluated(x) = Object.new.instance_eval { ObjectSpace.each_object(Proc).to_a << x }
kept = Array.new(6) { |i| at(i) { evaluated("x#{i}") } }
6.times { |i| at(i) { GC.start } }
p kept.map(&:last)
