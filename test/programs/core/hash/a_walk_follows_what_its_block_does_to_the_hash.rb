# frozen_string_literal: false

# Every method that walks a Hash with a block: how it gives the pair to blocks
# and lambdas, and what happens when the block changes, freezes or leaves the
# Hash.
def try(label)
  puts "#{label}: #{yield.inspect}"
rescue => e
  puts "#{label}: #{e.class}: #{e.message}"
end

class Sub < Hash; end

SMALL = { a: 1, "b" => 2, 3 => nil, nil => 4, 2.5 => :x }
BIG = (1..40).to_h { |i| [i, i * i] }
HASHES = {
  small: SMALL, big: BIG, empty: {}, identity: { "a" => 1, "b" => 2 }.compare_by_identity, subclass: Sub[a: 1, b: 2],
  default: Hash.new(7).merge!(a: 1), default_proc: Hash.new { |h, k| h[k] = k.to_s }.merge!(a: 1)
}

# --- any?
HASHES.each do |name, h|
  try("any? #{name}") do
    [h.any?, h.any? { |_, v| v == 2 }, h.any? { |pair| pair.is_a?(Array) && pair[1] == 1 }, h.any? { |k, | k == 3 },
     h.any?([:a, 1]), h.any?(Array)]
  end
end
try("any? with two arguments") { SMALL.any?(1, 2) }
try("any? lambda of one") { SMALL.any?(&->(pair) { pair == [:a, 1] }) }
try("any? lambda of two") { SMALL.any?(&->(_, v) { v == 2 }) }
try("any? lambda of three") { SMALL.any?(&->(_, v, _) { v == 2 }) }
try("any? symbol") { { a: 1 }.any?(&:first) }
try("any? break") { SMALL.any? { |k, v| break [k, v] if v == 2 } }
try("any? numbered") { [SMALL.any? { _2 == 2 }, SMALL.any? { _1 == [:a, 1] }, SMALL.any? { it == [:a, 1] }] }
try("any? adds a key") { h = { a: 1 }; h.any? { h[:new] = 1; false } }
try("any? raises") { h = { a: 1 }; (h.any? { raise "x" }) rescue h[:b] = 1; h }
try("any? deletes") { h = { a: 1, b: 2, c: 3 }; [h.any? { |k, _| h.delete(k); false }, h] }

# --- each and its kind
HASHES.each do |name, h|
  out = []
  try("each #{name}") do
    [h.each { |k, v| out << k << v }.equal?(h), h.each_pair { |pair| out << pair }.equal?(h), h.each_key { |k| out << k }.equal?(h),
     h.each_value { |v| out << v }.equal?(h), out.size, out.first(8)]
  end
end
try("each lambda of one") { r = []; SMALL.each(&->(pair) { r << pair }); r }
try("each lambda of two") { r = []; SMALL.each(&->(k, _) { r << k }); r }
try("each default") { r = []; SMALL.each { |k, v = 5| r << [k, v] }; r }
try("each splat") { r = []; SMALL.each { |*a| r << a }; r }
try("each one and splat") { r = []; SMALL.each { |a, *b| r << [a, b] }; r }
try("each splat and one") { r = []; SMALL.each { |*a, b| r << [a, b] }; r }
try("each keyword") { r = []; SMALL.each { |a, k: 1| r << [a, k] }; r }
try("each nested") { r = []; { a: [1, 2] }.each { |k, (a, b)| r << [k, a, b] }; r }
try("each_key of Arrays") { r = []; { [1, 2] => 3 }.each_key { |a, b| r << [a, b] }; r }
try("each_value of Arrays") { r = []; { 1 => [3, 4] }.each_value { |a, b| r << [a, b] }; r }
try("break") { [SMALL.each { |k, v| break k if v == 2 }, SMALL.each_key { |k| break k if k == 3 }, SMALL.each_value { |v| break v if v == 4 }] }
%i[each each_pair each_key each_value].each do |m|
  try("#{m} adds") { h = { a: 1 }; h.__send__(m) { h[:b] = 1 } }
end
try("each changes a value") { h = { a: 1, b: 2 }; h.each { |k, v| h[k] = v + 1 }; h }
try("each deletes the pair itself") { h = BIG.dup; h.each_key { |k| h.delete(k) if k.even? }; [h.size, h.keys.first(3)] }
try("each clears") { h = BIG.dup; n = 0; h.each { n += 1; h.clear }; [n, h] }
try("each deletes a later pair") { h = { a: 1, b: 2, c: 3 }; r = []; h.each_key { |k| r << k; h.delete(:b) }; [r, h] }
try("each replaces") { h = { a: 1 }; h.each { h.replace({ b: 1 }) } }
try("each rehashes") { h = { a: 1 }; h.each { h.rehash } }
try("each compares by identity") { h = { a: 1 }; h.each { h.compare_by_identity } }
try("each freezes") { h = { a: 1, b: 2 }; r = []; h.each_key { |k| h.freeze; r << k }; [r, h.frozen?] }
try("each of a frozen Hash adds") { h = { a: 1 }.freeze; h.each { h[:b] = 1 } }
try("each asks a default proc that adds") { h = Hash.new { |hh, k| hh[k] = 1 }; h[:a]; h.each { h[:q] } }
try("a walk in a walk") { h = { a: 1, b: 2 }; r = []; h.each { |k, _| h.each { |k2, _| r << [k, k2] } }; h[:c] = 3; [r, h] }
try("throw out of a walk") { h = { a: 1, b: 2 }; catch(:x) { h.each { throw :x } }; h[:c] = 3; h }
try("sizes") { [SMALL.each.size, SMALL.each_key.size, SMALL.each_value.size, SMALL.each_pair.to_a] }

# --- select, reject and their kind
%i[select filter reject].each do |m|
  HASHES.each do |name, h|
    try("#{m} #{name}") { r = h.__send__(m) { |_, v| v == 2 || v == 4 }; [r, r.class, r.compare_by_identity?, r.default, r.default_proc.nil?] }
  end
  try("#{m} one") { SMALL.__send__(m) { |k| k == :a } }
  try("#{m} splat") { SMALL.__send__(m) { |_, *v| v == [1] } }
  try("#{m} lambda of one") { SMALL.__send__(m, &->(k) { k }) }
  try("#{m} lambda of two") { SMALL.__send__(m, &->(_, v) { v }) }
  try("#{m} break") { SMALL.__send__(m) { break 5 } }
  try("#{m} frozen") { SMALL.dup.freeze.__send__(m) { true }.frozen? }
  try("#{m} no block") { SMALL.__send__(m).size }
end
%i[select! filter! reject! keep_if delete_if].each do |m|
  drops = %i[reject! delete_if].include?(m)
  HASHES.each do |name, h|
    try("#{m} #{name}") { h = h.dup; r = h.__send__(m) { |_, v| v == 2 || v == 4 }; [r, h, r.equal?(h), h.compare_by_identity?] }
    try("#{m} #{name} none") { h = h.dup; r = h.__send__(m) { !drops }; [r.nil?, h.size] }
    try("#{m} #{name} all") { h = h.dup; r = h.__send__(m) { drops }; h[:x] = 1; [r.nil?, h] }
  end
  try("#{m} frozen") { SMALL.dup.freeze.__send__(m) { true } }
  try("#{m} frozen and empty") { {}.freeze.__send__(m) { true } }
  try("#{m} freezes") { h = SMALL.dup; h.__send__(m) { h.freeze; drops } }
  try("#{m} adds") { h = { a: 1 }; h.__send__(m) { h[:z] = 1 } }
  try("#{m} clears") { h = { a: 1, b: 2 }; [h.__send__(m) { h.clear; drops }, h] }
  try("#{m} deletes the pair itself") { h = { a: 1, b: 2 }; [h.__send__(m) { |k, _| h.delete(k); drops }, h] }
  try("#{m} breaks") { h = { a: 1, b: 2, c: 3 }; [h.__send__(m) { |k, _| break k if k == :b; drops }, h] }
  try("#{m} raises") { h = { a: 1, b: 2, c: 3 }; (h.__send__(m) { |k, _| raise "x" if k == :b; drops }) rescue h[:new] = 1; h }
  try("#{m} no block") { SMALL.dup.__send__(m).size }
end

# --- transform_values, transform_keys
HASHES.each do |name, h|
  about = ->(r) { [r.size, r.first(3), r.class, r.compare_by_identity?, r.default, r.default_proc.nil?] }
  try("transform_values #{name}") { about.(h.transform_values { |v| [v] }) }
  try("transform_values! #{name}") { c = h.dup; [c.transform_values!(&:to_s).equal?(c), about.(c)] }
  try("transform_keys #{name}") { about.(h.transform_keys(&:to_s)) }
  try("transform_keys mapping #{name}") { about.(h.transform_keys({ a: :z, "b" => 1 })) }
  try("transform_keys mapping and block #{name}") { about.(h.transform_keys({ a: :z, "b" => 1 }) { |k| [k] }) }
  try("transform_keys! #{name}") { c = h.dup; [c.transform_keys! { |k| k.is_a?(Integer) ? k + 1 : k.to_s }.equal?(c), about.(c)] }
end
try("transform_values! frozen") { { a: 1 }.freeze.transform_values! { 1 } }
try("transform_values! frozen and empty") { {}.freeze.transform_values! { 1 } }
try("transform_values! freezes") { h = { a: 1, b: 2 }; h.transform_values! { h.freeze; 5 } }
try("transform_values! adds") { h = { a: 1 }; h.transform_values! { h[:b] = 1 } }
try("transform_values! deletes") { h = { a: 1, b: 2, c: 3 }; h.transform_values! { |v| h.delete(:b); v * 2 }; h }
try("transform_values! deletes the pair itself") { h = { a: 1, b: 2 }; h.transform_values! { |v| h.delete(:a); v * 2 }; h }
try("transform_values! clears") { h = { a: 1, b: 2 }; h.transform_values! { |v| h.clear; v * 2 }; h }
try("transform_values break") { { a: 1 }.transform_values { break 3 } }
try("transform_values of Arrays") { { a: [1, 2] }.transform_values { |a, b| [b, a] } }
try("transform_values lambda of two") { { a: [1, 2] }.transform_values(&->(a, b) { [b, a] }) }
try("transform_values method") { { a: "x" }.transform_values(&:upcase) }
try("transform_values no block") { [SMALL.transform_values.size, { a: 1 }.transform_values.with_index { |v, i| [v, i] }] }
try("transform_keys to one key") { { a: 1, b: 2, c: 3 }.transform_keys { :x } }
try("transform_keys! to the next key") { { a: 1, b: 2, c: 3 }.transform_keys! { |k| k == :a ? :b : k } }
try("transform_keys! shifts") { { 1 => :a, 2 => :b, 3 => :c }.transform_keys!(&:succ) }
try("transform_keys to a String") { k = +"abc"; r = { a: 1 }.transform_keys { k }; [r, r.keys[0].frozen?, r.keys[0].equal?(k)] }
try("transform_keys with a number") { { a: 1 }.transform_keys(5) }
try("transform_keys with two") { { a: 1 }.transform_keys({}, {}) }

# --- to_h, to_a, invert, flatten, compact
HASHES.each do |name, h|
  try("to_h #{name}") { r = h.to_h; [r.equal?(h), r.class, r.size, r.default] }
  try("to_h block #{name}") { r = h.to_h { |k, v| [v, k] }; [r.size, r.first, r.class, r.compare_by_identity?] }
  try("to_a #{name}") { h.to_a.first(3) }
  try("invert #{name}") { r = h.invert; [r.size, r.first, r.class, r.compare_by_identity?] }
  try("flatten #{name}") { [h.flatten.first(4), h.flatten(0).first(1), h.flatten(-1).size, h.flatten(2).size] }
  try("compact #{name}") { r = h.compact; [r, r.class, r.equal?(h), r.default, r.compare_by_identity?].last(4) }
  try("compact! #{name}") { c = h.dup; [c.compact!.nil?, c.size] }
end

class Pair
  def initialize(answer) = @answer = answer
  def to_ary = @answer
end

try("to_h a pair by to_ary") { { a: 1 }.to_h { Pair.new([:from, :to_ary]) } }
try("to_h a wrong to_ary") { { a: 1 }.to_h { Pair.new(5) } }
[nil, true, 5, :sym, 2.5, [], [1], [1, 2, 3]].each { |v| try("to_h #{v.inspect}") { { a: 1 }.to_h { v } } }
try("to_h one parameter") { { a: 1 }.to_h { |k| [k, k] } }
try("to_h lambda of one") { { a: 1 }.to_h(&->(k) { [k, k] }) }
try("to_h lambda of two") { { a: 1 }.to_h(&->(k, v) { [k, v + 1] }) }
try("to_h a String key") { k = +"abc"; r = { a: 1 }.to_h { [k, 1] }; [r, r.keys[0].frozen?, r.keys[0].equal?(k), k.frozen?] }
try("to_h adds") { h = { a: 1 }; h.to_h { h[:b] = 1; [1, 2] } }
try("to_h break") { { a: 1 }.to_h { break 5 } }
try("flatten nested") { h = { a: [1, [2, [3]]] }; [h.flatten, h.flatten(1), h.flatten(2), h.flatten(3), h.flatten(-1), h.flatten(0)] }
["x", nil, 2**40, [1]].each { |level| try("flatten #{level.inspect}") { { a: 1 }.flatten(level) } }
try("flatten 2.9") { { a: [1] }.flatten(2.9) }
try("flatten two levels") { { a: 1 }.flatten(1, 2) }
try("compact! frozen") { { a: nil }.freeze.compact! }
try("compact! frozen without nil") { { a: 1 }.freeze.compact! }
try("invert Strings") { r = { a: +"x" }.invert; [r, r.keys[0].frozen?] }

# --- a key whose own methods change the Hash
# A walk keeps the pair that it is at: the change drops the value, and new
# Arrays take its memory.
class Key
  def initialize(&change) = @change = change
  def hash = 1
  def eql?(_other) = answer(true)
  def inspect = answer("Key")

  def answer(value)
    @change.call
    GC.start
    @news = Array.new(20_000) { |i| [i, i] }
    value
  end
end

def held(hash, name, key)
  hash[key] = [name.to_s, "value"]
  hash[:other] = [name.to_s, "other"]
  hash
end

{ clears: :clear, deletes: :shift, replaces: [:replace, { 1 => 2 }] }.each do |name, change|
  try("inspect #{name}") { h = {}; held(h, name, Key.new { h.send(*change) }); h.inspect }
  %i[== eql? <= >=].each do |by|
    try("#{by} #{name}") { h = {}; held(h, name, Key.new { h.send(*change) }); h.send(by, held({}, name, Key.new {})) }
  end
end
