# The `&value` of a call that has keywords: its conversion to a Proc runs
# code of its own, which can make calls with keywords too.
class Tagged
  def initialize(value) = @value = value

  def to_proc
    value = @value
    helper(value, tag: value)
    proc { |*args, **keys| [value, args, keys] }
  end

  def helper(*, **) = nil
end

def all(*args, **keys, &block) = [args, keys, block&.call(0, z: 1)]
def one(k:, &block) = [k, block.call]
def own(k: 1, &block) = [k, block.class]
def nothing(**nil) = 2
def keyword(k: 5) = k

tagged = Tagged.new(:t)
keys = { x: 1 }
list = [1, 2]

p all(k: 1, &tagged)
p all(1, 2, k: 1, j: 2, &tagged)
p all(**keys, &tagged)
p all(1, y: 2, **keys, &tagged)
p all(*list, &tagged)
p all(*list, k: 1, &tagged)
p all(*list, **keys, &tagged)
p all(*list, "s" => 1, &tagged)
p one(k: 5, &tagged)
p own(k: 2, &method(:nothing))
p self&.own(k: 3, &tagged)
p send(:all, 1, k: 4, &tagged)
p method(:all).call(1, k: 4, &tagged)
p tagged.then { |given| all(k: 9, &given) }
p all(k: 1, &Tagged.new(:made))

# A method that takes no keywords, one that forwards, and a block.
def positional(*args, &block) = [args, block.class]
def forward(...) = all(...)
def give = yield(1, k: 2)
p positional(1, k: 1, &tagged)
p forward(1, k: 2, &tagged)
p give(&tagged)

# `new`, `super` and a method made with define_method.
class Made
  attr_reader :got

  def initialize(*args, **keys, &block) = @got = [args, keys, block.call]
end
p Made.new(1, k: 1, &tagged).got
p Made.new(k: 1, &method(:keyword)).got
p Made.new(**keys, &tagged).got

class Above
  def sup(*args, **keys, &block) = [args, keys, block&.call]
end

class Below < Above
  def sup(*args, **keys)
    tagged = Tagged.new(:s)
    [super(1, k: 2, &tagged), super(*args, **keys, &tagged), super(1, **keys, &tagged), super(&tagged)]
  end

  define_method(:defined) { |*args, k: 0, &block| [args, k, block.call] }
end
p Below.new.sup(7, w: 8)
p Below.new.defined(1, k: 2, &tagged)

old = Class.new do
  ruby2_keywords def take(*args, &block) = hand(*args, &block)
  def hand(*args, **keys, &block) = [args, keys, block.call]
end.new
p old.take(1, k: 3, &tagged)

# Core methods with keywords.
"ab\ncd\n".each_line(chomp: true, &method(:p))
p "ab\ncd\n".each_line(chomp: true, &tagged)
p Struct.new(:a, keyword_init: true, &tagged).new(a: 1)
p [1].each_with_object({ k: 1 }, &method(:all))
p [3, 4].each_with_index.map(&tagged)

# A conversion that is refused, or that raises.
class Refused; def to_proc = 5; end
class Raises; def to_proc = raise("no"); end
[5, Refused.new, Raises.new].each do |block|
  all(k: 1, &block)
rescue => e
  p [e.class, e.message]
end
p all(k: 1)

# A refined method, and a refined to_proc.
module Refined
  refine Integer do
    def to_proc = proc { |x = 0| [self, x] }
  end

  refine Tagged do
    def refined(k: 0, &block) = [:refined, k, block.call]
  end
end
using Refined
p tagged.refined(k: 4, &tagged)
p tagged.refined(&tagged)
p tagged.refined(k: 4, &7)
p all(k: 1, &7)
