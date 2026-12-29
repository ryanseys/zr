# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a default block ending in a write stores and answers the" do
  # Hash.new with a default block whose final expression is a value-producing
  # `h[k] = v` must store and return the assigned value (Ruby: `(h[k]=v)` => v).
  h = Hash.new { |hash, k| hash[k] = 0 }
  h[:a] += 1
  puts h[:a]
  puts h[:missing]

  hs = Hash.new { |hash, k| hash[k] = "missing" }
  puts hs[:x]
  puts hs[:x]

  # The explicit non-final workaround must keep working.
  hw = Hash.new { |hash, k| hash[k] = 0; 0 }
  hw[:a] += 1
  puts hw[:a]
  puts hw[:missing]
end

part "a value default is not stored where a block default may" do
  h = Hash.new(0)
  h[:a] += 1
  h[:a] += 1
  p h[:a]
  p h[:z]
  p h.size
  d = Hash.new { |hh, k| hh[k] = k.to_s }
  p d[:q]
  p d
end

part "default proc answers the proc the way any assignment" do
  # An assignment's value is the right-hand side: `h.default_proc = p` answers
  # the proc, not the hash.
  h = {}
  r = (h.default_proc = ->(hh, k) { k.to_s })
  p r.class
  p h[:missing]
  g = {}
  g.default_proc = ->(hh, k) { 0 }
  p g[:x]
  p g.default_proc.class
end

part "default proc takes a lambda and a miss then calls it" do
  # Hash#default_proc= with a lambda literal
  h = {}
  h.default_proc = ->(hh, k) { k.to_s }
  p h[:x]
  h2 = { a: 1 }
  h2.default_proc = ->(hh, k) { 99 }
  p h2[:zzz]
  p h2[:a]
  h3 = { "a" => 1 }
  h3.default_proc = ->(hh, k) { "miss:" + k }
  p h3["q"]
  p h3["a"]
end

part "fetch yields the key it looked for" do
  # Hash#fetch(key) { |k| ... } yields the looked-up key to the block on a
  # miss; on a hit it returns the stored value and the block is not run.
  # (int-keyed hashes; the param is the int key.)
  h = { 1 => 10, 2 => 20 }
  puts h.fetch(2) { |k| k * 100 }
  puts h.fetch(99) { |k| k * 100 }
  counts = { 5 => 1 }
  puts counts.fetch(7) { |missing| missing + 1 }
  puts "done"
end

part "merge resolves a conflicting key through its block" do
  # Hash#merge with a conflict-resolution block. For colliding keys
  # the block sees (key, this-value, other-value).

  h1 = {a: 1, b: 2}
  h2 = {b: 99, c: 3}
  result = h1.merge(h2) { |k, v1, v2| v1 + v2 }
  puts result[:a]
  puts result[:b]   # 2 + 99 = 101
  puts result[:c]
end

part "none and one take a block over an integer keyed hash" do
  # Hash#none? / #one? with a block on an Integer-keyed hash
  p({ 1 => 10, 2 => 20 }.none? { |k, _v| k > 5 })
  p({ 1 => 10, 2 => 20 }.none? { |_k, v| v > 5 })
  p({ 1 => 10, 2 => 20 }.one? { |_k, v| v > 15 })
  p({ 1 => 10, 2 => 20 }.one? { |_k, v| v > 5 })
  p({ 1 => "a", 2 => "b" }.none? { |_k, v| v == "z" })
  p({ a: 1, b: 2 }.none? { |_k, v| v > 5 })
  p({ a: 1, b: 2 }.one? { |_k, v| v > 1 })
  p({ 1 => 10, 2 => 20 }.none? { |pair| pair[0] > 5 })
end

part "sum with no block needs a seed the pairs can add to" do
  # Hash#sum without a block on a variable receiver: an empty hash returns the
  # init value (0 by default); a non-empty hash raises TypeError (init + [k,v]).
  h = {}
  p h.sum
  p h.sum(5)
  g = { 1 => 2 }
  begin
    g.sum
  rescue => e
    p e.class
  end
end
