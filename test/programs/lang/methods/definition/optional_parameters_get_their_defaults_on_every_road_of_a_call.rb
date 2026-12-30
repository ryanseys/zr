# A def with at most four plain parameters, the last ones optional, gets its
# arguments in registers, with a mark for each one that the call leaves out
# (lib/zr/runtime/kernel/cache.rb, zr_fill_call). Every road of a call runs the
# same defaults in the same order.
LOG = []
def note(x) = (LOG << x; x)
def one(a = note(:a)) = [a]
def two(a, b = note(:b)) = [a, b]
def three(a, b = note(a), c = note([a, b])) = [a, b, c]
def four(a = note(1), b = note(2), c = note(3), d = note(4)) = [a, b, c, d]
def blk(a, b = note(:b), &c) = [a, b, c&.call(a)]
def yields(a, b = (block_given? ? yield(a) : :none)) = [a, b]
def leaves(a, b = (return [:left, a] if a == 1; note(:b))) = [a, b]
def tail(a, b = 3) = a.zero? ? [a, b] : tail(a - 1)
def log = (seen = LOG.dup; LOG.clear; seen)
def show(name) = puts("#{name}: #{begin yield.inspect rescue "#{$!.class}: #{$!.message} #{$!.backtrace_locations[0].label}" end} #{log}")

2.times do
  show("one") { [one, one(nil), one(false)] }
  show("two") { [two(1), two(1, 2), two(1, nil)] }
  show("three") { [three(1), three(1, 2), three(1, 2, 3)] }
  show("four") { [four, four(5), four(5, 6), four(5, 6, 7), four(5, 6, 7, 8)] }
  show("blocks") { [blk(1), blk(1) { |x| x + 1 }, blk(1, 2) { |x| x + 1 }, yields(1), yields(1) { |x| x * 5 }, yields(1, 2) { raise }] }
  show("leaves") { [leaves(1), leaves(2), leaves(1, 2)] }
  show("tail") { [tail(3), tail(0, 9)] }
  show("send") { [send(:three, 1), public_send(:then) { __send__(:three, 1, 2) }, method(:three).call(1), method(:three).to_proc.(1, 2)] }
  show("each") { [1, 2].map(&method(:two)) }
  show("splat") { [three(*[1]), three(*[1, 2]), three(1, *[2, 3])] }
  show("keywords") { [two(k: 1), two(1, k: 2), one(k: 3), one(**{})] }
  show("too few") { two }
  show("too many") { two(1, 2, 3) }
  show("too many by send") { send(:one, 1, 2) }
  show("too many by a splat") { three(*[1, 2, 3, 4]) }
  show("too few with a block") { blk { 1 } }
end

# An alias, a copy with another visibility, super with and without a list, and
# method_missing.
class Base
  def go(x, y = note([:base, x])) = [x, y]
  def zsuper(x, y = note([:base, x]), z = note(:z)) = [x, y, z]
  protected def guarded(x = note(:guarded)) = x
  def ask(other) = other.guarded
  alias went go
end
class Kid < Base
  def go(x, y = note([:kid, x])) = super
  def zsuper(x, y = note([:kid, x])) = [super, super(x), super(x, y, 7)]
  public :guarded
  def method_missing(name, a = note(:missing), *) = [name, a]
  def respond_to_missing?(*) = true
end
2.times do
  show("super") { [Kid.new.go(1), Kid.new.go(1, 2), Kid.new.zsuper(1), Base.new.went(3)] }
  show("protected") { [Base.new.ask(Base.new), Kid.new.guarded, Kid.new.guarded(4)] }
  show("private") { Base.new.guarded }
  show("missing") { [Kid.new.nope, Kid.new.nope(1), Kid.new.nope(1, 2)] }
end

# A new body, with other counts, answers at a site that knows the old one.
def call_it(*args) = args.empty? ? Changing.new.m(1) : Changing.new.m(1, *args)
class Changing; def m(a, b = note(:first)) = [a, b]; end
show("before") { [call_it, call_it(2)] }
class Changing; def m(a, b = note(:second), c = note(:third)) = [a, b, c]; end
show("after") { [call_it, call_it(2), call_it(2, 3)] }
class Changing; def m(a) = [a]; end
show("fewer") { [call_it, (call_it(2) rescue $!.message)] }

# A default sees the parameters before it, and what a Binding shows.
def sees(a, b = binding.local_variables.first(3), c = binding.local_variable_get(:b)) = [a, b, c]
show("a binding") { [sees(1), sees(1, 2)] }
def raises(a, b = raise("no b")) = [a, b]
show("a default raises") { raises(1) }
p method(:four).arity, method(:three).arity, method(:two).parameters

# A default that collects, and values that only registers held.
def heavy(a, b = (GC.start; Array.new(3) { |i| "#{a}#{i}" }), c = (GC.start; b.map(&:upcase))) = [a, b, c]
show("a collection") { [heavy("x" * 3), heavy("y" * 3, ["z" * 3])] }

# Methods of the core library that are written with optional parameters.
show("core") { [12.to_s, 12.to_s(2), "ab".center(6), "ab".center(6, "*"), [1, 2].first, [3, 4].first(1), { a: 1 }.fetch(:b, 2), { a: 1 }.fetch(:a)] }
show("core, too many") { 12.to_s(2, 3) }
show("core, too few") { "ab".center }
show("core, too many by send") { { a: 1 }.send(:fetch, 1, 2, 3) }
show("core by a Method") { [12.method(:to_s).call, 12.method(:to_s).call(8), 12.method(:to_s).unbind.bind_call(12, 16)] }
