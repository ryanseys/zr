# Blocks made in a block that has returned, and called later, share $~
# with the scope further out, as CRuby keeps it in the method's env.
$blocks = []
def describe(&b) = b.call
def before(&b) = $blocks << b
def it(&b) = $blocks << b
describe do
  before { "mis-matched" =~ /s(-)m(.)/ }
  it { p [defined?($~), defined?($1), $2] }
end
o = Object.new
$blocks.each { |b| o.instance_eval(&b) }
$blocks.each(&:call)

# A block of a recursive method reads the match of the run that made it.
def meta1(n)
  "a#{n}" =~ /\d/
  return -> { $& } if n == 0
  inner = meta1(n - 1)
  [inner.is_a?(Proc) ? inner.call : inner, $&]
end
p meta1(2)

def nested(n, &block)
  "level#{n}" =~ /\d/
  block ||= -> { $& }
  n.zero? ? block.call : nested(n - 1, &block)
end
p nested(3)

def set_outer(n, block = nil)
  "s#{n}" =~ /\d/
  block ||= -> { "outer" =~ /o/ }
  n.zero? ? block.call : set_outer(n - 1, block)
  $&
end
p set_outer(2)

def by_eval(n, b = nil)
  "e#{n}" =~ /\d/
  b ||= binding
  n.zero? ? [b.eval("$&"), $&, eval("$&"), b.eval("-> { $& }").call] : by_eval(n - 1, b)
end
p by_eval(2)

def set_by_eval(n, b = nil)
  "e#{n}" =~ /\d/
  b ||= binding
  n.zero? ? b.eval("'xyz' =~ /y/") : set_by_eval(n - 1, b)
  $&
end
p set_by_eval(2)

def deeper(n, block = nil)
  "d#{n}" =~ /\d/
  block ||= [1].each { |x| break -> { [$&, [2].map { $& }] } }
  n.zero? ? block.call : deeper(n - 1, block)
end
p deeper(2)

def bare(n, block = nil) = n.zero? ? ("q" =~ /q/; [block.call, $&]) : bare(n - 1, block || (("w" =~ /w/) && -> { $& }))
p bare(2)

def escaped(n)
  "x#{n}" =~ /\d/
  -> { r = $&; "in" =~ /in?/; r }
end
a = escaped(1)
b = escaped(2)
p a.call, b.call, a.call, b.call

class Twin
  define_method(:run) { |n, blk = nil| "t#{n}" =~ /\d/; blk ||= -> { $& }; n.zero? ? blk.call : run(n - 1, blk) }
end
p Twin.new.run(2)

def each_in(n, &b)
  return b.call(1) if n.zero?
  [1].each { |x| each_in(n - 1) { |y| "z#{n}" =~ /\d/; b.call(y); } }
end
"top" =~ /top/
each_in(3) { p $~ }
p $~
def lazy_enum(n)
  "l#{n}" =~ /\d/
  n.zero? ? [[1, 2].each_with_index.map { |x, i| "#{$&}#{x}" }, (1..2).lazy.map { $& }.to_a] : lazy_enum(n - 1)
end
p lazy_enum(2)
