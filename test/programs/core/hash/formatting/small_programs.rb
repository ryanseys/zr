# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a block that changes the key type changes the hash s own" do
  # Hash#transform_keys with a sym → string block: result is a
  # str_*_hash (key-type swap). Same-type blocks preserve the variant.
  h = {a: 1, b: 2}
  r1 = h.transform_keys { |k| k.to_s }
  puts r1.inspect
  puts r1["a"]
  puts r1["b"]

  # Same-type block: sym → sym keeps sym_int_hash
  r2 = {a: 1, b: 2}.transform_keys { |k| k }
  puts r2.inspect
  puts r2[:a]
end

part "a hash new called on directly answers every method with no" do
  # A Hash.new called on directly has no key usage to decide its variant, but
  # every method on it still works.
  begin
    p Hash.new(0).fetch(:z)
  rescue KeyError => e
    p e.class
  end
  p Hash.new(0)[:z]
  p Hash.new(0).size
  p Hash.new(0).empty?
  p Hash.new { |h, k| k.to_s }[:abc]
  h = Hash.new(0)
  h[:a] += 1
  p h[:a]
  p h[:b]
  # values_at answers the default for a missing key
  p Hash.new(0).values_at(:x, :y)
  p({ a: 1 }.values_at(:a, :b))
end

part "a mixed value hash inspects with the key spelling ruby" do
  h_sym_poly = { a: "x", b: 1, c: :sym }
  p h_sym_poly
  puts h_sym_poly.inspect

  h_str_poly = { "a" => "x", "b" => 1, "c" => :sym }
  p h_str_poly
  puts h_str_poly.inspect

  h_sym_poly2 = { a: nil, b: 1 }
  p h_sym_poly2

  h_str_poly2 = { "k" => nil, "n" => 1 }
  p h_str_poly2
end

part "an empty hash new default answers size and inspect before" do
  # An empty Hash.new(default) is a real hash: size/inspect/p work before any
  # key is inserted, and the
  # default is served for missing keys.
  h = Hash.new(0)
  puts h.size
  puts h.inspect
  puts h[:missing]
  h[:a] += 1
  puts h.inspect
  p Hash.new(0)
  g = Hash.new("d")
  puts g["nope"]
  puts g.size
  e = Hash.new
  puts e.size
end

part "int int hash missing key nil" do
  h = {1 => 10, 2 => 20}
  p h[99]
  p h[99].nil?
  p h[99].inspect
  p(h[99] || 42)
  v = h[99]
  p v.nil?
  p(v || 7)
  p h[1]
  p(h[1] + 1)
end

part "sym int hash missing key nil" do
  h = {a: 1, b: 2}
  p h[:miss]
  p h[:miss].nil?
  p h[:miss].inspect
  p(h[:miss] || 42)
  v = h[:miss]
  p v.nil?
  p(v || 7)
  p h[:a]
  p(h[:a] + 1)
  # Hash.new(N) keeps its explicit default; {} default is nil.
  c = Hash.new(0)
  p c[:z]
  p({}.default)
  p c.default
end

part "transform keys takes a mapping hash and a block covers the" do
  p({ a: 1, b: 2 }.transform_keys(a: :x))
  p({ a: 1, b: 2 }.transform_keys(a: :x) { |k| k.to_s })
  h = { a: 1, b: 2 }
  h.transform_keys!(b: :y)
  p h
end
