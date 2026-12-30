# frozen_string_literal: false

# A place in the program whose key is a literal Symbol or String keeps the
# number of the entry that it found last. Each place here sees every kind of
# receiver: Hashes with and without the key, with defaults, of subclasses, and
# objects that are no Hash.
def read_symbol(h) = h[:name]
def read_string(h) = h["name"]
def write_symbol(h, v) = (h[:name] = v)
def write_string(h, v) = (h["name"] = v)
def add_symbol(h) = (h[:n] += 1)
def add_string(h) = (h["n"] += 1)
def or_symbol(h) = (h[:n] ||= 5)
def or_string(h) = (h["n"] ||= 5)
def and_string(h) = (h["n"] &&= 6)

def try(label)
  puts "#{label}: #{yield.inspect}"
rescue => e
  puts "#{label}: #{e.class}: #{e.message}"
end

class Plain < Hash; end

class OwnIndex < Hash
  def [](k) = "own [#{k.inspect}] #{k.frozen?}"

  def []=(k, v)
    puts "own [#{k.inspect}]=#{v}"
    super
  end
end

class OwnDefault < Hash
  def default(k = :none) = "default #{k.inspect} #{k.class} #{k.frozen?}"
end

class Anything
  def [](*a) = "any #{a.inspect} #{a.map(&:frozen?)}"

  def []=(*a)
    puts "any= #{a.inspect}"
    99
  end
end

Row = Struct.new(:name, :n)

receivers = {
  empty: {},
  one: { name: 1, "name" => 2 },
  moved: { a: 1, "b" => 2, name: 3, "name" => 4 },
  big: (1..40).to_h { |i| [:"k#{i}", i] }.merge(name: :big, "name" => "bigs", n: 1, "n" => 2),
  default: Hash.new(7),
  proc: Hash.new { |h, k| "proc #{k.inspect} #{k.frozen?}" },
  store: Hash.new { |h, k| h[k] = [k] },
  identity: {}.compare_by_identity,
  subclass: Plain.new,
  own_index: OwnIndex.new,
  own_default: OwnDefault.new,
  anything: Anything.new,
  struct: Row.new(1, 2),
  frozen: { name: 1, "name" => 2, n: 1, "n" => 1 }.freeze,
  frozen_empty: {}.freeze,
  array: [1, 2],
  string: +"my name is n",
  nil: nil,
  integer: 5,
  symbol: :name,
  singleton_index: {}.tap { |h| def h.[](k) = "singleton #{k.inspect}" },
  singleton_default: {}.tap { |h| def h.default(k = nil) = "singleton default #{k.inspect}" }
}

2.times do |round|
  receivers.each do |name, h|
    try("#{round} #{name} [:name]") { read_symbol(h) }
    try("#{round} #{name} [\"name\"]") { read_string(h) }
  end
end
receivers.each do |name, h|
  try("#{name} [:name]=") { write_symbol(h, 10) }
  try("#{name} [\"name\"]=") { write_string(h, 11) }
  try("#{name} [:n] +=") { add_symbol(h) }
  try("#{name} [\"n\"] +=") { add_string(h) }
  try("#{name} [:n] ||=") { or_symbol(h) }
  try("#{name} [\"n\"] ||=") { or_string(h) }
  try("#{name} [\"n\"] &&=") { and_string(h) }
  try("#{name} after") { h.inspect.gsub(/0x\h+/, "XX") }
end

# In a Hash that compares by identity every String literal is a key of its own.
def store_x(h) = h["x"] = 1
def or_x(h) = h["x"] ||= 1
def or_symbol_x(h) = h[:x] ||= 1
def read_x(h) = h["x"]
h = {}.compare_by_identity
3.times { store_x(h) }
p h.size, read_x(h), h.keys.map(&:frozen?)
h = {}.compare_by_identity
3.times { or_x(h) }
p h.size
3.times { or_symbol_x(h) }
p h.size, h[:x]

# A default proc gets the String of the place, and may keep or change it.
def read_q(h) = h["q"]
seen = []
h = Hash.new { |hash, k| seen << k; hash[k] = seen.size }
2.times { read_q(h) }
p read_q(h), seen.map { |s| [s, s.frozen?] }, h.keys[0].equal?(seen[0]), h.keys[0].frozen?
seen.clear
h = Hash.new { |_, k| seen << k; k << "!"; nil }
2.times { read_q(h) }
p seen, h
def or_w(h, v) = h["w"] ||= v
or_w(h, 1)
p seen, h

# The key that is stored is the frozen String of the place.
def store_lit(h) = h["lit"] = 1
h = {}
store_lit(h)
p h.keys[0].frozen?, h.keys[0].encoding, h.keys[0].equal?("lit".freeze), h.keys[0].equal?(-"lit")

# A new key while a block walks the Hash.
def store_a(h, v) = h[:a] = v
def add_a(h) = h[:a] += 5
h = { a: 1, b: 2 }
try("a new Symbol in a walk") { h.each { write_symbol(h, 1) } }
try("a new String in a walk") { h.each { write_string(h, 1) } }
try("a known key in a walk") { h.each { store_a(h, 5) }; h }
try("an operator in a walk") { h.each { add_a(h) }; h }

# Keys of other encodings.
def read_binary(h) = h["\xff\xfe"]
def read_kana(h) = h["\u3042"]
def read_empty(h) = h[""]
def read_ascii(h) = h["a"]
h = { "\xff\xfe" => 1, "\u3042" => 2, "" => 3, "\u3042".encode("EUC-JP") => 4 }
p read_binary(h), read_kana(h), read_empty(h), h["\xff\xfe".b], h["\xa4\xa2".dup.force_encoding("EUC-JP")]
p read_ascii({ "a".encode("UTF-16LE") => 1 }), read_ascii({ "a".b => 1 }), read_ascii({ "a".encode("US-ASCII") => 2 })
p({ "a" => 1 }["a".encode("UTF-16LE")])

# The value of an assignment is what stands on its right side.
def assigned(h) = [(h[:a] = 1), (h["b"] = 2), h.[]=(:c, 3), h.[]=("d", 4)]
p assigned({}), assigned(Anything.new)
def chain(h) = h[:a][:b][:c]
p chain({ a: { b: { c: 1 } } })
try("nil in a chain") { chain({ a: {} }) }
def safe(h) = h&.[](:a)
p safe(nil), safe({ a: 1 })
def many(h)
  h[:a] = 1
  h[:b] = [2]
  h["c"] = "x"
  h[:a] += h[:b][0]
  h["c"] += "y"
  h["c"] << "z"
  h
end
p many({}), many({ "c" => 1, a: 5 })

# Frozen Hashes, and nil where a number was expected.
try("a frozen Hash with a default") { read_string(Hash.new("d").freeze) }
try("an operator on a frozen Hash") { add_symbol({ n: 1 }.freeze) }
try("nil + 1 by Symbol") { add_symbol({}) }
try("nil + 1 by String") { add_string({}) }
def lists = (@lists ||= {})[:k] ||= []
lists << 1
lists << 2
p @lists
def keywords(**o) = o[:a]
p keywords(a: 1), keywords(b: 1)
