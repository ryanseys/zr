# frozen_string_literal: true

# An Array or Hash literal whose values are all literals is a new object on
# each run. In a file with frozen literals its Strings are the same ones each
# time, and the same as any other literal with that text.
def words = ["one", :two, 3, 4.5, nil, true, false, "", "one"]
def table = { "one" => 1, two: "two", 3 => "3", nil => nil, 2.5 => -1, "one" => "last" }
def big = [2**70, "x", 1e300, -0.0, 0.0, 4611686018427387903, -4611686018427387904, 4611686018427387904]
def one = ["only"]
def mixed(x) = ["a", x, "b", { "k" => "v", x: x }, ["n", "m"]]

p words, table, big, one, mixed(9)
a, b = words, words
puts a.equal?(b), a == b, a[0].equal?(b[0]), a[0].equal?(a[8]), a[0].equal?("one"), a[0].frozen?, a.frozen?
a << 1
a[0] = "changed"
p a, words, words.size
h, i = table, table
puts h.equal?(i), h.keys[0].equal?("one"), h[:two].equal?("two"), h[:two].equal?(i[:two])
h["new"] = 1
h.delete(:two)
p h, table
p table.keys, table.values, table.compare_by_identity?, table.default
p one[0].equal?(one[0]), one.equal?(one)
begin
  words[0] << "x"
rescue FrozenError => e
  puts e.message
end

# The same table filled again after a collection.
3.times do
  x = Array.new(2000) { words }
  GC.start
  puts x.uniq.size, x.all? { |w| w[0].equal?("one") }
end

HELD = { "k" => ["v", "w"], "l" => ["v"] }.freeze
p HELD, HELD["k"][0].equal?(HELD["l"][0]), HELD.keys.all?(&:frozen?)

# shareable_constant_value freezes the objects too.
# shareable_constant_value: literal
DEEP = [["a", "b"], { "c" => "d" }]
# shareable_constant_value: none
p DEEP, DEEP.frozen?, DEEP[0].frozen?, DEEP[1].frozen?
