# A place with a literal key keeps the number of the entry that it found last.
# The entries move here in every way that a Hash has.
def read(h) = h[:c]
def write(h, v) = h[:c] = v
def read_string(h) = h["c"]

h = { a: 1, b: 2, c: 3, d: 4 }
r = [read(h)]
step = ->(&change) { change.call; r << read(h) }
step.() { h.delete(:a) }
step.() { h.delete(:c) }
step.() { h[:c] = 5 }
step.() { 100.times { |i| h[i] = i } }
step.() { 100.times { |i| h.delete(i) } }
step.() { h.shift }
step.() { h.compact! }
step.() { h.rehash }
step.() { h.clear }
step.() { h[:c] = 6 }
step.() { h.replace({ x: 1, c: 7 }) }
step.() { h.transform_keys!({ x: :c, c: :x }) }
step.() { h.transform_values! { |v| v * 10 } }
step.() { h.select! { |k, _| k == :c } }
step.() { h.update({ b: 1, c: 8 }) }
step.() { h.reject! { true } }
step.() { h.default = :none }
step.() { h.default_proc = ->(_, k) { [k] } }
step.() { h.compare_by_identity }
step.() { h[:c] = 9 }
r << read(h.dup) << read(h.to_a.reverse.to_h) << read(h.merge({ c: 8 })) << read({ c: nil })
p r

[{}, { a: 1 }, { c: 1 }, { a: 1, c: 2 }, { c: 1, a: 1 }].each { |x| p write(x, 9), x }

# One place over Hashes of every size, forwards and backwards.
sizes = (0..70).map { |n| (0...n).to_h { |i| [:"k#{i}", i] }.merge(c: n) }
p (sizes + sizes.reverse).map { |x| read(x) } == [*0..70, *70.downto(0)]
strings = (0..70).map { |n| (0...n).to_h { |i| ["k#{i}", i] }.merge("c" => n) }
p (strings + strings.reverse).map { |x| read_string(x) } == [*0..70, *70.downto(0)]
sizes.each { |x| x.delete(:k0) }
p sizes.map { |x| read(x) } == [*0..70]

# Keys that have the same text or the same number, but are other objects.
def read_one(h) = [h[1], h[1.0], h["1"], h[:"1"], h[nil], h[true]]
p read_one({ 1 => :int, 1.0 => :float, "1" => :string, "1": :symbol, nil => :nil, true => :true })
p read_one({ 1 => :int }), read_one({ 1.0 => :float }), read_one({ "1": :symbol }), read_one({ nil => 1 })
