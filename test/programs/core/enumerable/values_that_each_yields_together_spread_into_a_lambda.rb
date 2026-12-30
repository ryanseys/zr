# enum_yield: values that `each` yields together go to a lambda of two
# parameters spread (rb_yield_force_blockarg); one yielded Array does not.
o = Object.new
def o.each
  yield 1
  yield 2
  yield 3
end
o.extend(Enumerable)
pairs = o.each_with_index
two = ->(x, i) { x + i > 2 }
p pairs.select(&two), pairs.reject(&two), pairs.partition(&two), pairs.sort_by(&->(x, i) { -x })
p pairs.group_by(&->(x, i) { i.odd? }), pairs.min_by(&->(x, i) { -i }), pairs.max_by(&->(x, i) { -i })
p pairs.minmax_by(&->(x, i) { i }), pairs.drop_while(&->(x, i) { i < 1 }), pairs.grep(Array, &->(x, i) { x * i })
seen = []
pairs.each_entry(&->(x, i) { seen << [i, x] })
pairs.cycle(1, &->(x, i) { seen << x })
p seen
got = []
pairs.zip([:a, :b, :c], &->((x, i), y) { got << [x, y, i] })
p got
p(([[1, 2]].sort_by(&->(a, b) { a }) rescue $!))
p [[1, :a], [2, :b]].partition { |_, t| t == :a }, [[1, 2]].each_entry.to_a
# The lambda runs as a plain block: surplus values drop, missing ones are nil.
p pairs.select(&->(x, i, more) { more.nil? }), pairs.find(&-> { true }), pairs.group_by(&->(size: 1) { size })
p [[1, 2]].to_h(&->(a, b) { [b, a] }), ([[1, 2, 3]].to_h(&->(a, b) { [a, b] })), [[1, 2]].zip([3], &->(a, b) { p [a, b] })
def leaves(pairs) = (pairs.reject(&->(x, i) { return x }); :unreached)
p leaves(pairs), (pairs.find(&->(x, i) { break x }) rescue $!)
# A row of one value is that value for the block of zip.
o.zip { |x| p x }
[[1, 2]].zip { |a, b| p [a, b] }
def o.each(foo:) = yield(foo)
p o.to_a(foo: 1)
p(([1].tally(BasicObject.new) rescue $!.class), ([1].tally(nil) rescue $!.class))
regexp = Regexp.new("x")
def regexp.===(other) = true
p [1, 2].grep(regexp)
# zr-test: exit 1
