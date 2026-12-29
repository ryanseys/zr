# frozen_string_literal: true

# `<<`, `push`, `pop`, `shift` and `empty?` on an Array run at the call
# site. Every case that they leave to the runtime must give the same.

def append(list, value) = list << value
def pushed(list, value) = list.push(value)
def popped(list) = list.pop
def shifted(list) = list.shift
def none?(list) = list.empty?

def report(label)
  puts "#{label}: #{yield.inspect}"
rescue StandardError => e
  puts "#{label}: #{e.class}: #{e.message}"
end

# Growth from the cell to a buffer, and through each size of a buffer.
list = []
200.times { |i| append(list, i).equal?(list) or puts "another Array" }
200.times { |i| pushed(list, i.to_s).equal?(list) or puts "another Array" }
puts list.size, list.first(3).inspect, list.last(3).inspect

# A shift leaves a gap at the front, which later appends keep.
queue = [1, 2, 3]
total = 0
1_000.times do |i|
  queue << i
  total += shifted(queue)
end
p queue, total
taken = []
taken << popped(queue) until none?(queue)
p taken, popped(queue), shifted(queue), queue

# An Array in itself, and one that is its own argument.
loop_list = []
append(loop_list, loop_list)
p loop_list, loop_list.size

# A frozen Array refuses, and stays as it was.
frozen = [1, 2].freeze
report("append") { append(frozen, 3) }
report("push") { pushed(frozen, 3) }
report("pop") { popped(frozen) }
report("shift") { shifted(frozen) }
report("empty") { none?(frozen) }
report("empty pop") { popped([].freeze) }
report("empty shift") { shifted([].freeze) }

# Other receivers at the same sites.
class Stack
  def initialize = @items = []
  def <<(value) = tap { @items.unshift(value) }
  def push(value) = tap { @items.unshift([value]) }
  def pop = @items.shift
  def shift = @items.pop
  def empty? = @items.none?
end

stack = Stack.new
append(stack, 1)
pushed(stack, 2)
p none?(stack), popped(stack), shifted(stack), none?(stack)

class Doubling < Array
  def <<(value) = super(value).push(value)
end

twice = Doubling.new
append(twice, :a)
pushed(twice, :b)
p twice, popped(twice), shifted(twice), none?(twice), twice.class

single = [1]
def single.pop = :mine
p popped(single), shifted(single), none?(single), popped(single)

report("text") { append(+"a", "b") }
report("number") { append(1, 4) }
report("nil") { append(nil, 1) }
report("hash") { none?({}) }
report("string") { none?("") }
report("symbol") { none?(:"") }
report("nil pop") { popped(nil) }

# An old Array keeps the young objects that it gets.
old = []
3.times { GC.start }
20_000.times do |i|
  append(old, "item #{i}")
  shifted(old) if old.size > 50
  Array.new(3) { +"garbage" } if (i % 7).zero?
end
p old.size, old.first, old.last, old.all?(String)

# A method that a program changes answers from then on.
class Array
  alias plain_append <<
  alias plain_pop pop

  def <<(value) = plain_append([value])
  def push(*values) = plain_append(values.size)
  def pop = [:popped, plain_pop]
  def shift = :shifted
  def empty? = :perhaps
end

changed = [0]
append(changed, 1)
pushed(changed, 2)
p popped(changed), shifted(changed), none?(changed), changed
