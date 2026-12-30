# frozen_string_literal: false

# Hash literals with keys that are known when the program is compiled look up
# no key. Each evaluation gives a Hash of its own.
def symbols(a, b) = { id: a, name: b }
def strings(a, b) = { "id" => a, "name" => b }
def mixed(a) = { 1 => a, 2.5 => 2, nil => 3, "s" => a, true => 5, 2**70 => 6, 1.0 => 7, 1..2 => 8 }
def constants = { a: 1, "b" => 2, 3 => [4].first }
def fixed = { a: 1, "b" => 2, 3 => 4.5, "c" => "x" }
def nested(a) = { a: { b: a }, "c" => { "d" => a } }
def dynamic(k, a) = { k => a, :a => 1, "a" => a }
def eleven(a) = { a: a, b: a, c: a, d: a, e: a, f: a, g: a, h: a, i: a, j: 1, k: 2 }
def ten_strings(a) = { "a" => a, "b" => a, "c" => a, "d" => a, "e" => a, "f" => a, "g" => a, "h" => a, "i" => a, "j" => 1 }
def in_order = { a: (print "1 "; 1), "b" => (print "2 "; 2), c: (print "3\n"; 3) }

2.times do
  p symbols(1, 2), strings(1, 2), mixed(0), constants, fixed, nested(1), dynamic(:a, 2), dynamic("a", 2)
  p eleven(1), ten_strings(2), in_order
end

h = fixed
h[:a] = 100
h["c"] << "y"
h[:new] = 1
p h, fixed, fixed.equal?(fixed), fixed["c"].equal?(fixed["c"])
p fixed.keys[1].equal?(fixed.keys[1]), fixed.keys[1].frozen?
h = strings(1, 2)
h.delete("id")
h["z"] = 1
p h, strings(3, 4), strings(3, 4).keys.map(&:frozen?)
h = symbols([1], [2])
h.each_value(&:clear)
p h, symbols(1, 2)

p eleven(1)[:i], eleven(1)[:zz], ten_strings(1)["i"], ten_strings(1)["zz"]
p mixed(3)[1], mixed(3)[1.0], mixed(3)[2**70], mixed(1)[1..2]
p strings(1, 2).compare_by_identity["id"], strings(1, 2).to_a
p symbols(1, 2).hash == { name: 2, id: 1 }.hash, symbols(1, 2) == { name: 2, id: 1 }

# Methods that find a String or Symbol key in what a literal gave.
def name_of(h) = h.map { |_, v| v[:name] }
p name_of({ a: { name: 1 }, b: { x: 0, name: 2 }, c: {} })
p [symbols(1, 2), symbols(3, 4)].map { |x| x.values_at(:name, :id) }
p [{ id: 1, name: "a" }, { id: 2, name: "b" }].group_by { |x| x[:id] }.transform_values { |v| v[0][:name] }
