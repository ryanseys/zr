# block_given? is answered at its call site: in a method, a block, an eval and
# the top level, and by a program's own block_given? where there is one.

def plain = block_given?
def in_a_block = [1].map { block_given? }.first
def in_a_lambda = -> { block_given? }.call
def in_an_eval = eval("block_given?")
def in_a_binding(where) = where.eval("block_given?")
def its_binding = binding
def through_self = self.send(:block_given?)
def by_kernel = Kernel.block_given?
def by_method = method(:block_given?).call
def with_arguments = block_given?(1)
def loop_of(n) = (0...n).count { |i| block_given? && i.odd? }
def assigned(&block) = (block = nil; [block_given?, block])
def negated = !block_given? ? "none" : "some"
def nested = plain { }
def forwarded(...) = plain(...)

%i[plain in_a_block in_a_lambda in_an_eval through_self by_kernel by_method assigned negated nested forwarded].each { |m| puts "#{m}: #{send(m).inspect} #{(send(m) { }).inspect}" }
p loop_of(9), loop_of(9) { }, in_a_binding(its_binding), in_a_binding(its_binding { }), block_given?, [1].map { block_given? }
begin
  with_arguments
rescue ArgumentError => e
  p e.message
end

class Maker
  define_method(:made) { |&b| [block_given?, b.nil?] }
  define_method(:taken, instance_method(:made))
  def self.each_one = block_given? ? yield : :none
  p block_given?
end
p Maker.new.made, Maker.new.made { }, Maker.each_one, Maker.each_one { 5 }
def around
  Maker.define_method(:inside) { block_given? }
end
around
p Maker.new.inside
around { }
p Maker.new.inside, Maker.new.inside { }

# A private or a program's own block_given?.
class Own
  def block_given? = "own"
  def ask = block_given?
  def ask_block = [1].each { |_| return block_given? }
end
class Missing < BasicObject
  def ask = block_given?
  def method_missing(name, *) = name
end
p Own.new.ask, Own.new.ask_block, Missing.new.ask

calls = 0
trace = TracePoint.new(:c_call) { |t| calls += 1 if t.method_id == :block_given? }
trace.enable { 3.times { plain } }
p calls

module Kernel
  alias old_given block_given?
  def block_given? = "kernel's"
end
p plain, plain { }, in_a_block, Own.new.ask
