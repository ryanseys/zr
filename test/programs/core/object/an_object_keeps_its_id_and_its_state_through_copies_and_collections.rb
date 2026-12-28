# The object id, a singleton class, the frozen state and the instance
# variables of an object, together and in each order.
class Thing
  attr_accessor :a, :b, :c

  def initialize(a) = @a = a
end

things = Array.new(200) { |i| Thing.new(i) }
ids = things.map(&:object_id)
things.each_with_index do |t, i|
  t.b = [i] if i.even?
  t.c = "c#{i}" if (i % 3).zero?
end
GC.start
p ids == things.map(&:object_id)
p ids.uniq.size
p things.each_with_index.all? { |t, i| t.a == i && t.b == (i.even? ? [i] : nil) && t.c == ((i % 3).zero? ? "c#{i}" : nil) }
p things[0].instance_variables, things[1].instance_variables, things[3].instance_variables

copies = things.map(&:dup)
p copies.map(&:object_id).intersect?(ids)
p copies.each_with_index.all? { |t, i| t.a == i && t.b.equal?(things[i].b) && t.instance_variables == things[i].instance_variables }

t = Thing.new(1)
t.object_id
def t.own = [:own, @a, @late]
t.instance_variable_set(:@late, 2)
frozen = t.clone(freeze: true)
p t.own, frozen.own, frozen.frozen?, t.frozen?
p t.clone.own
begin
  t.dup.own
rescue NoMethodError
  puts "a dup has no singleton method"
end
begin
  frozen.a = 3
rescue FrozenError => e
  puts e.message.sub(/0x\h+/, "0x")
end
p frozen.object_id == frozen.object_id, frozen.object_id == t.object_id
p frozen.instance_variables

h = {}.compare_by_identity
things.each { |x| h[x] = x.a }
GC.start
p things.all? { |x| h[x] == x.a }
p things.map(&:hash) == things.map(&:hash)
p Thing.new(1) == Thing.new(1), Thing.new(1).eql?(Thing.new(1))

data = Marshal.load(Marshal.dump(things.first(7)))
p data.map { |x| [x.a, x.b, x.c, x.instance_variables] }
