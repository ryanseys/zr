# What `yield` gives to a program's own `each` from each method of Enumerable:
# the value of the C function that CRuby runs for the block, or the block's own.

class Each
  include Enumerable
  attr_reader :log

  def initialize(*v) = @v = v

  def each
    @log = []
    @v.each { |x| @log << (yield x) }
    :done
  end
end
def show(name, r, e) = puts("#{name}: #{r.inspect} #{e.log.inspect}")
calls = {
  each_slice: [[2], ->(x) { [:s, x] }], each_cons: [[2], ->(x) { [:c, x] }], each_with_index: [[], ->(x, i) { [x, i] }],
  each_with_object: [[[]], ->(x, m) { m << x; [:o, x] }], each_entry: [[], ->(x) { [:e, x] }], reverse_each: [[], ->(x) { [:r, x] }],
  map: [[], ->(x) { [x] }], flat_map: [[], ->(x) { [x, x] }], select: [[], ->(x) { x > 1 }], filter_map: [[], ->(x) { x > 1 && x }],
  reject: [[], ->(x) { x > 1 }], partition: [[], ->(x) { x > 1 }], group_by: [[], ->(x) { x & 1 }], min_by: [[], ->(x) { -x }],
  max_by: [[], ->(x) { -x }], minmax_by: [[], ->(x) { -x }], sort_by: [[], ->(x) { -x }], find: [[], ->(x) { x > 2 }],
  find_index: [[], ->(x) { x > 2 }], all?: [[], ->(x) { x > 0 }], any?: [[], ->(x) { x > 9 }], none?: [[], ->(x) { x > 9 }],
  one?: [[], ->(x) { x == 2 }], count: [[], ->(x) { x > 1 }], sum: [[], ->(x) { x * 2 }], inject: [[], ->(a, x) { a + x }],
  take_while: [[], ->(x) { x < 3 }], drop_while: [[], ->(x) { x < 3 }], uniq: [[], ->(x) { x & 1 }], to_h: [[], ->(x) { [x, x] }],
  each_with_index_: [[], nil], tally_by: [[], ->(x) { x & 1 }], chunk_while: [[], ->(a, b) { b == a + 1 }], cycle: [[2], ->(x) { [:y, x] }],
  zip: [[[4, 5, 6]], ->(x) { [:z, x] }], min: [[], ->(a, b) { b <=> a }], max: [[], ->(a, b) { b <=> a }], sort: [[], ->(a, b) { b <=> a }],
  minmax: [[], ->(a, b) { b <=> a }], detect: [[], ->(x) { x == 2 }]
}
calls.each do |name, (args, blk)|
  e = Each.new(1, 2, 3)
  next unless e.respond_to?(name)
  show(name, (r = e.public_send(name, *args, &blk); r.is_a?(Each) ? :self : (r.is_a?(Enumerator) ? r.to_a : r)), e)
end
{ to_a: [], first: [], first_2: [], include?: [2], take: [2], drop: [1], tally: [], to_set: [], min: [], max: [], minmax: [], sum: [], inject: [:+], reduce: [:*], sort: [], uniq: [], each_with_index: [], zip: [[1, 2, 3]], count: [], count_2: [2], find_index: [2], entries: [], all?: [Integer], any?: [String], one?: [2], none?: [9], minmax_: [], max_2: [2], min_2: [2], lazy: [], chunk: [], compact: [] }.each do |name, args|
  e = Each.new(1, 2, 3)
  m = name.to_s.sub(/_2?\z/, "").to_sym
  args = [2] if name == :first_2
  next unless e.respond_to?(m)
  r = e.public_send(m, *args)
  r = r.to_a if r.is_a?(Enumerator)
  show(name, r, e)
end
