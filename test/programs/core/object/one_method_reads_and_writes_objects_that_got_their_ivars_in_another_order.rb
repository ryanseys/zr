# One place in the code sees objects of many kinds: other classes, other
# orders, more or fewer names, and objects that are not plain ones.
module Counting
  def bump = @count = (@count || 0) + 1

  def count = @count

  def count? = defined?(@count) ? true : false

  def twice
    @count = @count.to_i + 1
    @other = @count
    @count += @other
    [@count, @other]
  end
end

class Plain
  include Counting
end

class First
  include Counting

  def initialize = @count = 10
end

class Last
  include Counting

  def initialize
    @a = 1
    @b = 2
    @count = 20
  end
end

class Words < Array
  include Counting
end

class Name < String
  include Counting
end

class Table < Hash
  include Counting
end

class Failure < StandardError
  include Counting

  def initialize(...)
    super
    @reason = :why
  end
end

module Config
  extend self
  include Counting
end

class Setup
  extend Counting
end

Pair = Struct.new(:left, :right) do
  include Counting
end

plain = Object.new.extend(Counting)
all = [Plain.new, First.new, Last.new, Words.new([1, 2]), Name.new("n"), Table.new, Failure.new("m"), Config, Setup, Pair.new(1, 2), plain, proc {}.extend(Counting)]
3.times do
  p all.map(&:count?)
  p all.map(&:bump)
end
p all.map(&:twice)
p all.map(&:count)
p all.map(&:instance_variables)
all.each { |o| o.remove_instance_variable(:@count) }
p all.map(&:count)
p all.map(&:count?)
p all.reverse.map(&:bump)
p all.map(&:instance_variables)
p all[3], all[4], all[5], all[6], all[9]

# A frozen object raises at the write, also where another object did not.
all.each(&:freeze)
all.each do |o|
  o.bump
rescue => e
  puts "#{e.class} #{e.message[/\A[^:]+/]}"
end
p all.map(&:count)
