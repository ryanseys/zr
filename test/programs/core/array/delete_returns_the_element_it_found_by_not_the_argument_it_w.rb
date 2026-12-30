class Always
  def ==(o) = true
  def inspect = "#<Always>"
end

a = [Always.new]
p a.delete(1)
p a
p [1, 2].delete(1)
p [1, 2].delete(9)
p [1, 2].delete(9) { :blk }

# A nil or a false that it finds is the answer, also with a block.
p [nil, 1].delete(nil) { :blk }, [false].delete(false) { :blk }

# An `==` that changes the Array on the way.
class Acts
  def initialize(&act) = @act = act
  def ==(_other) = @act.call
  def inspect = "#<Acts>"
end
a = [Acts.new { a.clear }, 2]
p a.delete(5), a
a = [Acts.new { a.size < 5 ? a << 7 : true }, 1]
p a.delete(5), a
a = [Acts.new { a.freeze }, 1, 2]
p((a.delete(5) rescue $!.class), a)

# It moves each element that stays once.
a = Array.new(200_000) { |i| i % 2 }
p a.delete(1), a.size
