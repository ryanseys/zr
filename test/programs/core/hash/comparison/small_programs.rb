# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a hash inside a container compares by value like every" do
  # Boxed hashes compare by value like every other container: the poly-eq
  # object arm had no hash cases, so [h] == [same-content-h] was pointer
  # identity and always false.
  h1 = { "foo" => :bar }
  p [h1] == [{ "foo" => :bar }]
  p [{ a: 1 }] == [{ a: 1 }]
  p [{ "x" => 1 }] == [{ "x" => 2 }]
  p [{ "n" => "m" }] == [{ "n" => "m" }]
  mixed = [{ "foo" => :bar, baz: 42 }]
  p mixed == [{ "foo" => :bar, baz: 42 }]
end

part "class value hash key" do
  # A Class used as a Hash key compares by name, the way `==` on two of them does.
  # Hashing the box itself made every occurrence a distinct key: `h[Integer] = 1;
  # h[Integer] = 2` kept both, and `group_by(&:class)` made one bucket per element.
  h = {}
  h[Integer] = 1
  h[Integer] = 2
  p h.size
  p h
  p({ Integer => 1, String => 2 }.key?(Integer))
  p [1, 2, "a"].group_by { |x| x.class }
  p [1, 2, "a"].map(&:class).tally
  p [1, 2, "a"].map(&:class).uniq
  p({ Integer => "i" }[Integer])
  p({ Integer => "i" }.fetch(String, "none"))
  counts = Hash.new(0)
  [1, "a", 2, :s].each { |v| counts[v.class] += 1 }
  p counts
end

part "float negative zero hash" do
  p((-0.0).eql?(0.0))
  p((-0.0).hash == (0.0).hash)
  v001 = -0.0; w001 = 0.0; c001 = (v001.hash == w001.hash); p c001
  h001 = { 0.0 => "a" }; p h001[-0.0]
  p(-0.0 == 0.0)
end

part "value answers whether any value equals the argument" do
  # Hash#value?(v) and its alias has_value? return true if any value in
  # the hash equals v, else false.

  # Symbol keys, Integer values
  h = { a: 1, b: 2 }
  puts h.value?(2)
  puts h.value?(99)
  puts h.has_value?(1)

  # String keys, String values
  h2 = { "x" => "alpha", "y" => "beta" }
  puts h2.value?("alpha")
  puts h2.value?("zzz")

  # String keys, Integer values
  h3 = { "one" => 1, "two" => 2 }
  puts h3.value?(1)
  puts h3.value?(3)
end
