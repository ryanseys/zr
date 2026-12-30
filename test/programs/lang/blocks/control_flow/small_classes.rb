# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a bare return in a proc answers nil" do
  # bare return yields nil
  def bare
    proc { return }.call
    "after"
  end
  p bare.inspect
end

part "a block body local survives beside a non local return from" do
  # Block-body local plus a non-local return from inside the block.
  def block_local_return
    proc { [1, 2, 3].each { |x| y = x * 10; return y if x == 2 }; :fell }.call
  end
  p block_local_return
end

part "a conditional return in a proc returns non locally only" do
  # conditional: returns non-locally only when the guard holds
  def cond(x)
    proc { return "yes" if x > 0 }.call
    "no"
  end
  p cond(5)
  p cond(-1)
end

part "a lambda s return answers the lambda and the method" do
  def lam
    -> { return 30 }.call
    40
  end
  p lam
end

part "a multi value return out of a proc answers an array" do
  # Multi-value return becomes an array.
  def mv
    proc { return 1, 2, 3 }.call
    [9]
  end
  p mv
end

part "a non lambda proc s return returns from the method that" do
  # A non-lambda proc's `return` returns from the method that created the proc
  # (CRuby non-local return); a lambda's `return` is local to the lambda.
  def m
    proc { return 30 }.call
    40
  end
  p m
end

part "a non local return carries a heap value home" do
  # heap (string) return value
  def smethod
    proc { return "early" }.call
    "late"
  end
  p smethod
end

part "a proc built by proc new returns non locally the same way" do
  # Proc.new form
  def pnew
    Proc.new { return 99 }.call
    -1
  end
  p pnew
end

part "a return inside an inlined iteration block returns from" do
  # A `return` inside an inlined iteration block is non-local: it returns from the
  # home method, not just the block, so the trailing statement is skipped.
  def first_even_times_ten
    proc { [1, 2, 3].each { |x| return x * 10 if x == 2 }; :fell }.call
    :after
  end
  p first_even_times_ten
end

part "a returning proc that does not return answers its tail" do
  # Fall-through value: a returning proc that does NOT return still yields its tail
  # expression (the `.call` result is the method's value). Mixed return/tail types
  # unify to a poly home; same-type stays scalar.
  def tail_or_ret(n)
    proc { return 99 if n < 0; "tail" }.call
  end
  p tail_or_ret(5)
  p tail_or_ret(-1)
end

part "an inlined block that fires no return answers its tail" do
  # Inlined block that falls through (no return fires) -- its tail is the value.
  def all_fall_through
    proc { [1, 2, 3].each { |x| x * 10 }; :fell }.call
  end
  p all_fall_through
end

part "anon block forward" do
  # Anonymous `&` block forwarding (Ruby 3.1+).
  #
  # `def outer(&); inner(&); end` declares an unnamed block parameter
  # and forwards it via the matching anonymous `&` in the call. The
  # unnamed parameter works like any other `&block`, and the bare `&`
  # in the call forwards it.

  # 1. Top-level outer/inner with anonymous & forwarding.
  def outer(&)
    inner(&)
  end

  def inner(&block)
    block.call
  end

  outer { puts "1-top-level" }

  # 2. Anonymous & with a body that does work before forwarding.
  def with_prefix(label, &)
    puts label
    inner(&)
  end

  with_prefix("2-prefix") { puts "  body" }

  # 3. Anonymous & on a class instance method, forwarding to another
  #    class instance method via typed-receiver dispatch.
  class Outer
    def kick(&)
      sink(&)
    end

    def sink(&block)
      block.call
    end
  end

  Outer.new.kick { puts "3-class-method" }
end

part "block local shadow" do
  # A block-local declaration (`|x; sum|`) introduces a fresh variable scoped to
  # the block: it shadows any enclosing local of the same name, is reset to nil on
  # each block invocation, and must never leak its writes back out.

  # shadows an enclosing local -- the outer value survives untouched
  sum = 99
  [1].each { |x; sum| sum = x }
  p sum                                  # 99

  # reset to nil each invocation (so `sum || 0` starts from 0 every element)
  total = 42
  [1, 2, 3].each { |x; total| total = (total || 0) + x }
  p total                                # 42

  # two block-locals, both shadowing
  a = 1
  b = 2
  [0].each { |z; a, b| a = 7; b = 8 }
  p [a, b]                               # [1, 2]

  # a nested block-local shadows while the outer block variable stays intact
  r = 0
  [5].each do |i|
    [9].each { |j; r| r = j }
    r = i
  end
  p r                                    # 5

  # a block-local coexisting with a param of a different name
  n = 100
  [10, 20].each { |v; n| n = v }
  p n                                    # 100
end

part "block optional unused" do
  class Greeter
    def greet(text = nil, &block)
      puts text || "anonymous"
      yield if block
    end

    def call_internal
      greet("internal")
    end
  end

  Greeter.new.greet("hi")
  Greeter.new.call_internal

  def forwarder(&block)
    Greeter.new.greet("forwarded", &block)
  end
  forwarder { puts "  block received" }
end

part "block param call block given" do
  # A method that captures its block as `&blk` AND calls `block_given?`
  # calls the block through `blk.call`. `block_given?` does not change
  # how the literal block reaches `blk`.

  # 1. Top-level &blk + block_given? + blk.call.
  def build(&blk)
    blk.call(42) if block_given?
  end
  build { |x| puts x }              #=> 42

  # 2. Expression context: the call result is consumed.
  def build_v(&blk)
    r = blk.call(21) if block_given?
    r
  end
  puts build_v { |x| x * 2 }        #=> 42

  # 3. Instance method.
  class Foo
    def run(&blk)
      blk.call(7) if block_given?
    end
  end
  Foo.new.run { |x| puts x }        #=> 7

  # 4. Singleton (class) method.
  class Bar
    def self.make(&blk)
      blk.call(9) if block_given?
    end
  end
  Bar.make { |x| puts x }           #=> 9

  # 5. A method mixing &blk and an actual yield still works.
  def mix(&blk)
    yield 5 if block_given?
  end
  mix { |x| puts x }                #=> 5

  puts "done"
end

part "each with index inside a returning proc returns non" do
  # each_with_index inside a returning proc.
  def index_of_twenty
    proc { [10, 20, 30].each_with_index { |v, i| return i if v == 20 }; -1 }.call
  end
  p index_of_twenty
end

part "many sequential calls each pop their own frame returning" do
  # Many sequential calls: each non-local return (and each fall-through) pops its
  # frame, so the bounded frame stack never overflows.
  def doubled(x)
    proc { return x * 2 }.call
    -1
  end
  def maybe(x)
    proc { return 100 if x.even? }.call
    1
  end
  td = 0; ts = 0
  500.times { |i| td += doubled(i); ts += maybe(i) }
  p td
  p ts
end

part "map inside a proc collects with no return to fire" do
  # map (a collecting block) inside a proc, no return.
  def doubled_array
    proc { [1, 2, 3].map { |x| x * 2 } }.call
  end
  p doubled_array
end

part "nested inlined blocks carry a non local return out through" do
  # Nested inlined blocks (block within block) with a non-local return.
  def nested_blocks_return
    proc { [1, 2].each { |a| [3, 4].each { |b| return a * b if a == 2 && b == 4 } }; 0 }.call
  end
  p nested_blocks_return
end

part "redo inside a yielded block reruns without advancing" do
  class Collector
    def each_num(a, b)
      yield a
      yield b
    end
  end
  attempts = 0
  Collector.new.each_num(1, 2) do |n|
    attempts += 1
    if n == 1 && attempts < 2
      redo
    end
    puts "n=#{n} attempts=#{attempts}"
  end
end

part "sibling inlined blocks that reuse a parameter name share" do
  # Sibling inlined blocks reusing a param name share one declaration.
  def sibling_param_reuse
    proc { [1, 2].each { |x| return x if x == 2 }; [3, 4].each { |x| return x }; 0 }.call
  end
  p sibling_param_reuse
end

part "the same fall through answers an integer tail" do
  def tail_int(n)
    proc { return 5 if n < 0; 10 }.call
  end
  p tail_int(1)
  p tail_int(-1)
end
