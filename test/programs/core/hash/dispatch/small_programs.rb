# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a float value survives a read by key with its fractional" do
  # Float values stored in a Hash must survive a read by key, with the
  # fractional part (52.9 stays 52.9, not 52).

  # String key, float value
  h = { "k" => 52.9 }
  puts h["k"]

  # Symbol key, float value
  hs = { a: 1.5, b: 2.5 }
  puts hs[:b]

  # Integer key, float value
  hi = { 0 => 1.5, 1 => 2.5 }
  puts hi[1]

  # Built then mutated keeps the fraction
  hb = { "pi" => 3.14 }
  hb["e"] = 2.71
  puts hb["pi"]
  puts hb["e"]

  # Control: an int-valued hash is unaffected
  hint = { "x" => 7 }
  puts hint["x"]
end

part "boxed container read at" do
  # Array#at is Array#[] for one integer, and a container read out of a hash
  # value must reach it. A nested hash with Integer keys reads the same way.
  h = { "a" => [7, 8, 9] }
  p h["a"].at(0)
  p h["a"].at(-1)
  p h["a"][1]
  p [1, 2, 3].at(1)
  xs = [4, 5]
  p xs.at(0)

  q = { "a" => { 1 => "x", 2 => "y" } }
  p q["a"][1]
  p q["a"][9]
  r = { "a" => { 1 => 10 } }
  p r["a"][1]
  s = { "a" => { :k => "v" } }
  p s["a"][:k]
end

part "poly idx int nullable" do
  # A receiver whose type is known only at run time, indexed by an Integer-or-nil
  # value (from an Integer => Integer hash lookup), answers the element.

  h = { 0 => 2, 1 => 3 }   # #[] returns Integer or nil
  k = h[0]                  # 2

  # A mixed literal makes `box` a mixed Array; its element can be of any type.
  box = [[10, 20, 30, 40, 50], "tail"]
  tbl = box[0]              # an Array of Integers at run time

  p tbl[k]                  # [] with an Integer-or-nil index -> want 30
end
