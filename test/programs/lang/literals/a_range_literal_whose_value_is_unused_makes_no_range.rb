# A range literal whose value is not used makes no Range, as ruby's
# compiler drops it: its ends still run, but no check of them raises.
# Used anywhere (an assignment, an argument, a block's value) it does.
def log(x) = (print "<#{x.inspect}>"; x)

a = []
b = Object
a..b
log(1)..log("z")
(:a..1)
(log(2)...log(:q); nil)
puts
p :done

def m(x, y) = (x..y; :m)
p m([], 1)
p [1, 2].map { |v| (v..Object); v }

[-> { r = (a..b) }, -> { p(a..b) }, -> { [1].map { a..b } }, -> { (a..b if true) }].each do |code|
  code.call
rescue ArgumentError => e
  p e.message
end

# A Hash literal whose value is not used makes no Hash: no key answers its
# `hash`, and a `**value` is not converted.
class Key
  def hash = (print "hash "; 1)
  def eql?(_) = (print "eql "; true)
end
k = Key.new
{ k => log(3), k => 2 }
{ **1, k => { k => log(4) } }
({ k => 1 }; puts)
2.times { |i| { k => i } }
puts
p({ k => 5 }.size)
[1].each { { k => 1 }; { **{ a: 1 }, k => 1 } }
puts
