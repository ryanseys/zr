# Thread#inspect gives the place of the thread's block, not of the call of
# new, and nothing for a block with no place.
def show(thread) = puts(thread.join.inspect.gsub(/0x\h+/, "0x"))

show(Thread.new(
  1,
  2
) do |a, b|
  a + b
end)
show Thread.new("x", &:to_s)
show Thread.new(1, &method(:Integer))
def meth(x) = x
show Thread.new(1, &method(:meth))
pr = proc { 1 }
show Thread.new(&pr)
class Sub < Thread
  def initialize(&blk)
    super() { blk.call }
  end
end
show Sub.new { 1 }
show Thread.start { 1 }
show(Thread.new { 1 }.tap { |x| x.name = "nm" })
puts Thread.main.inspect.gsub(/0x\h+/, "0x")
begin
  Thread.new(&pr).tap(&:join).send(:initialize) { }
rescue ThreadError => e
  p e.message
end
# zr-test: needs fibers
