# What the call gave is in place before any default runs, the errors come
# first, and a pattern takes its argument apart after the defaults. So a
# default and a to_ary cannot change what a method or a block was called with.
def show(name) = puts("#{name}: #{yield.inspect}")
def error = yield && "no error" rescue "#{$!.class}: #{$!.message}"

# The columns of a call's keywords belong to that call, though a default calls
# the method again with other keywords.
def again(a: ($again ? 0 : ($again = true; again(b: 7, c: 8, a: 1); 3)), b: 2, c: 4) = [a, b, c]
def deeper(a, b = (a > 0 ? deeper(a - 1, k: a, j: 7) : 0), j: 1, k: b) = [a, b, j, k]
def first_calls(x = ($called ? 0 : ($called = true; first_calls(1, q: 1, r: 2, s: 3); 3)), s: 4, r: 5, q: 6) = [x, q, r, s]
show("a default calls the method") { [again(c: 5), $again = false, again(b: 5)] }
show("defaults in a recursion") { [deeper(3, j: 5), deeper(3, k: 5)] }
show("an optional parameter's default does") { [first_calls(s: 40), $called = false, first_calls(q: 60)] }

# A Hash that a default changes is not the one that the method reads.
given = { k: [1, 2, 3].join, z: 2 }
define_method(:hashed) { |x = (given[:z] = 9; given.delete(:k); given[:w] = 7; GC.start; 5), k: 1, **rest| [x, k, rest] }
show("a default changes the call's Hash") { [hashed(**given), given] }

# So is the Array that a block spreads.
class Changer
  def initialize(*to) = @to = to

  def to_ary
    $list[1] = :changed
    $list.push(*Array.new(500, "q" * 30))
    @to
  end
end
$list = [Changer.new(1, 2), "text" * 10, Changer.new(3, 4)]
show("a to_ary changes the Array") { proc { |(a, b), c, (d, e)| [a, b, c, d, e] }.call($list) }
$list = ["x" * 50, "y" * 50]
show("a default changes the Array") { proc { |a, b = ($list.clear; 1000.times { $list << "q" }; GC.start; 2), z| [a, b, z] }.call($list) }
$list = ["x" * 50, "y" * 50]
show("a keyword's default empties it") { proc { |a, b, k: ($list.replace([]); GC.start; 3)| [a, b, k] }.call($list) }

# Defaults in order, then the patterns.
class Loud
  def initialize(n) = @n = n
  def to_ary = (print "to_ary#{@n} "; [@n, @n])
end
def order(a = (print "a "; 1), b = (print "b "; 2), *r, c, k: (print "k "; 3), l: (print "l "; 4)) = [a, b, r, c, k, l]
def patterns((a, b), o = (print "o "; [a, b]), *r, (c, d), k: (print "k "; c)) = [a, b, o, r, c, d, k]
show("order") { [order(9), order(9, 8, l: 7)] }
show("patterns") { patterns(Loud.new(1), Loud.new(2)) }
show("patterns of a block") { proc { |(a, b), o = (print "o "; a), *r, (c, d), k: (print "k "; c)| [a, b, o, r, c, d, k] }.call(Loud.new(1), Loud.new(2)) }
show("nested patterns") { [[1, [2, [3, 4]]], [5, [6, 7]]].each_with_index.map { |(a, (b, (c, d))), i| [a, b, c, d, i] } }

# A binding in a default sees every argument, and the block.
show("later parameters") { ->(a = binding.local_variable_get(:c), *r, c, k: binding.local_variable_get(:o), **o) { [a, r, c, k, o] }.call(5, z: 1) }
def literal(a = %i[k r s].map { |name| binding.local_variable_get(name) }, k: 5, r: /x/, s: "text") = [a, k, r, s]
def block(a = binding.local_variable_get(:b).call, &b) = [a, b.call]
show("a literal but a String") { literal }
show("the block") { block { 42 } }

# The errors come before any default.
def loud = (puts "a default ran"; 1)
def required(a = loud, b:) = [a, b]
def no_block(a = loud, &nil) = a
def no_block_required(a = loud, k:, &nil) = [a, k]
def no_keywords(a, b = loud, **nil) = [a, b]
show("missing") { error { required } }
show("missing before unknown") { error { required(c: 1) } }
show("unknown") { error { required(b: 1, c: 1) } }
show("count before keywords") { error { required(1, 2, c: 1) } }
show("no block") { error { no_block {} } }
show("missing before no block") { error { no_block_required {} } }
show("no keywords before the count") { error { no_keywords(k: 1) } }
show("no keywords") { error { no_keywords(1, k: 1) } }
show("a lambda") { error { lambda { |a = loud, b:| [a, b] }.call(c: 2) } }

# The first `_` is the one that the body reads.
show("repeated names") do
  [proc { |(_, a), _| [_, a] }.call([1, 2], 3), proc { |_, (_, a)| [_, a] }.call(1, [2, 3]), proc { |_ = 5, _| _ }.call(1),
   proc { |_ = 5, _| _ }.call(1, 2), proc { |_, _ = 5| _ }.call(1), proc { |*_, _| _ }.call(1, 2, 3), proc { |_, _: 3| _ }.call(1, _: 4),
   proc { |_ = 1, _: 3, **_| _ }.call, proc { |_, _a, *_a, &_| [_, _a] }.call(1, 2, 3), proc { |_, (_, a), _ = 5| [_, a] }.call(1, [2, 3])]
end
