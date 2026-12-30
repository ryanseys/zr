# frozen_string_literal: false

# Merges, lookups with keys that a call gives, equality and hashes: the
# results, the order in which the keys' own hash and eql? are called, and what
# an error or a change in the middle leaves behind.
def try(label)
  puts "#{label}: #{yield.inspect}"
rescue => e
  puts "#{label}: #{e.class}: #{e.message}"
end

class Key
  attr_reader :n

  def initialize(n, log = nil) = (@n = n; @log = log)
  def hash = (@log << [:hash, @n] if @log; @n.hash)
  def eql?(other) = (@log << [:eql, @n, other.is_a?(Key) ? other.n : other] if @log; other.is_a?(Key) && @n == other.n)
  def ==(other) = (@log << [:eq, @n] if @log; other.is_a?(Key) && @n == other.n)
  def inspect = "K#{@n}"
end

class NoHash
  def hash = raise("no hash")
  def inspect = "NoHash"
end

class NoEql
  def hash = 1.hash
  def eql?(_) = raise("no eql?")
  def ==(_) = raise("no ==")
  def inspect = "NoEql"
end

class Sub < Hash; end

SMALL = { a: 1, "b" => 2, 3 => nil, nil => 4, 2.5 => :x }.freeze
BIG = (1..40).to_h { |i| [i, i * i] }.freeze
IDENTITY = { "a" => 1, "b" => 2 }.compare_by_identity.freeze

# Runs the block with the log of the keys, which starts empty.
def logged(*hashes)
  hashes.each { |h| h.each_key { |k| k.instance_variable_get(:@log)&.clear } }
  yield
end

# --- merge and update
try("merge") { SMALL.merge({ a: 5, z: 6 }) }
try("merge nothing") { r = SMALL.merge; [r, r.equal?(SMALL), r.frozen?] }
try("merge three") { { a: 1 }.merge({ b: 2 }, { a: 3 }, { c: 4 }) }
try("merge block") { { a: 1, b: 2 }.merge({ b: 3, c: 4 }, { b: 5, c: 6 }) { |k, o, n| [k, o, n] } }
try("merge itself") { SMALL.merge(SMALL) == SMALL }
try("update itself") { h = { a: 1, b: 2 }; [h.update(h), h.update(h) { |_, a, b| a + b }] }
try("update frozen") { { a: 1 }.freeze.update({}) }
try("update frozen with nothing") { { a: 1 }.freeze.update }
[5, nil, [[1, 2]], "x"].each { |v| try("update #{v.inspect}") { { a: 1 }.update(v) } }
class Convert
  def initialize(answer) = @answer = answer
  def to_hash = @answer
end
try("update to_hash") { { a: 1 }.update(Convert.new({ from: :to_hash })) }
try("update a wrong to_hash") { { a: 1 }.update(Convert.new(5)) }
try("update in a walk") { h = { a: 1 }; h.each { h.update({ b: 2 }) } }
try("update of a known key in a walk") { h = { a: 1 }; h.each { h.update({ a: 2 }) }; h }
try("update in a walk of the other") { h = { a: 1 }; o = { b: 2 }; o.each { h.update(o) }; h }
try("identity into plain") { o = {}.compare_by_identity; o[+"x"] = 1; o[+"x"] = 2; [{}.update(o), { "x" => 0 }.update(o)] }
try("plain into identity") { o = { "x" => 1 }; h = {}.compare_by_identity; h.update(o); h.update(o); h.update({ +"x" => 2 }); [h.size, h.values] }
try("identity into identity") do
  a = +"x"
  h = {}.compare_by_identity
  h[a] = 1
  o = {}.compare_by_identity
  o[a] = 2
  o[+"x"] = 3
  h.update(o)
  [h.size, h.values, h.keys[0].equal?(a)]
end
try("identity into identity keeps the keys") do
  k = +"k"
  o = {}.compare_by_identity
  o[k] = 1
  h = {}.compare_by_identity.update(o)
  b = {}.compare_by_identity.update(o) { 2 }
  [h[k], h.keys[0].equal?(k), b[k], b.keys[0].equal?(k), o.merge(h)[k], o.merge(h) { 3 }[k], k.frozen?]
end
try("merge keeps the default") { h = Hash.new(5); [h.merge({ a: 1 }).default, h.merge({ a: 1 })[:q]] }
try("merge keeps the class") { r = Sub[a: 1].merge({ b: 2 }); [r.class, r] }
try("merge String keys") { o = { +"abc" => 1 }; r = {}.merge(o); [r.keys[0].equal?(o.keys[0]), r.keys[0].frozen?] }
try("merge String keys of an identity Hash") do
  k = +"abc"
  o = {}.compare_by_identity
  o[k] = 1
  r = {}.merge(o)
  [r.keys[0].equal?(k), r.keys[0].frozen?, k.frozen?]
end
try("merge big") { r = BIG.merge((30..60).to_h { |i| [i, -i] }); [r.size, r[29], r[30], r[60], r.keys.last] }
try("merge big Strings") { o = (1..50).to_h { |i| ["k#{i}", i] }; r = { "k3" => :x, "q" => 1 }.merge(o); [r.size, r.keys.first(4), r["k50"], r["k3"]] }
try("merge block deletes from the other") { o = { a: 1, b: 2 }; [{ a: 0, b: 0 }.merge(o) { |k, _, y| o.delete(k); y }, o] }
try("merge block clears the other") { o = { a: 1, b: 2, c: 3 }; [{ a: 0, b: 0, c: 0 }.merge(o) { |_, _, y| o.clear; y }, o] }
try("merge! block breaks") { h = { a: 0, b: 0 }; r = h.merge!({ a: 1, b: 2 }) { break 9 }; h[:new] = 1; [r, h] }
try("merge! block raises") { h = { a: 0, b: 0 }; (h.merge!({ a: 1, b: 2 }) { raise "x" }) rescue h[:new] = 1; h }
try("merge! block adds") { h = { a: 0, b: 0 }; h.merge!({ a: 1, b: 2 }) { h[:new] = 1 } }
%i[merge merge!].each do |m|
  try("#{m} calls") do
    log = []
    h = { Key.new(1, log) => 1 }
    o = { Key.new(1, log) => 2, Key.new(2, log) => 3 }
    logged(h, o) { [h.__send__(m, o), log] }
  end
end
try("merge an odd eql?") { { 1 => 2 }.merge({ NoEql.new => 1 }) }
try("double splats") { h = { a: 1, b: 2 }; [{ z: 0, **h, a: 5 }, { **h, **{ b: 3 } }, { **h }.equal?(h)] }
try("replace") { h = { a: 1 }; r = h.replace(BIG); [r.equal?(h), h.size, h[3]] }
try("replace takes the default") { h = { a: 1 }; h.replace(Hash.new(5)); [h.default, h] }
try("replace takes identity") { h = { a: 1 }; h.replace(IDENTITY); [h.compare_by_identity?, h.size] }
try("replace itself") { h = { a: 1 }; [h.replace(h), h] }
try("replace frozen") { { a: 1 }.freeze.replace({}) }
try("replace with a number") { { a: 1 }.replace(1) }

# --- lookups by keys that a call gives
try("values_at") { [SMALL.values_at(:a, "b", 3, nil, 2.5, :none), SMALL.values_at, BIG.values_at(*1..5)] }
try("values_at default") { h = Hash.new { |_, k| [k] }; h[:a] = 1; h.values_at(:q, :a) }
try("values_at own default") { c = Class.new(Hash) { def default(k = nil) = [:d, k] }; c[a: 1].values_at(:a, :b) }
try("fetch_values") { SMALL.fetch_values(:a, "b", 3) }
try("fetch_values missing") { SMALL.fetch_values(:a, :zz) }
try("fetch_values missing String") { SMALL.fetch_values("nope") }
try("fetch_values block") { SMALL.fetch_values(:a, :zz, :yy) { |k| [k] } }
try("fetch_values break") { SMALL.fetch_values(:a, :zz, :yy) { |k| break k } }
try("slice") { [SMALL.slice(:a, nil, :zz, 2.5), SMALL.slice, {}.slice(:a), SMALL.slice(:a, :a, "b"), { a: 1, b: 2, c: 3 }.slice(:c, :a)] }
try("slice identity") { r = IDENTITY.slice(IDENTITY.keys[0], +"a"); [r, r.compare_by_identity?, {}.compare_by_identity.slice(1).compare_by_identity?] }
try("slice of a subclass") { h = Sub[a: 1, b: 2]; h.default = 5; r = h.slice(:a); [r.class, r.default] }
try("slice calls") { log = []; h = { Key.new(1, log) => 1 }; logged(h) { [h.slice(Key.new(1, log)), log] } }
try("slice a String") { k = +"b"; r = SMALL.slice(k); [r, r.keys[0].equal?(k), r.keys[0].frozen?] }
try("except") { [SMALL.except(:a, nil), SMALL.except, {}.except(:a), SMALL.except(:zz) == SMALL] }
try("except identity") { [IDENTITY.except(+"a").size, IDENTITY.except(IDENTITY.keys[0]), IDENTITY.except.compare_by_identity?] }
try("except of a subclass") { h = Sub[a: 1, b: 2]; h.default = 5; r = h.except(:a); [r.class, r.default] }
try("except every key") { r = SMALL.except(*SMALL.keys); r[:n] = 1; r }
try("except calls") { log = []; h = { Key.new(1, log) => 1, Key.new(2, log) => 2 }; logged(h) { [h.except(Key.new(1, log)), log] } }
try("except in a walk") { r = nil; SMALL.each { r = SMALL.except(:a) }; r[:n] = 1; r }
%i[values_at fetch_values slice except].each do |m|
  try("#{m} a key without a hash") { { a: 1 }.__send__(m, NoHash.new) }
  try("#{m} a key without a hash in an empty Hash") { {}.__send__(m, NoHash.new) }
end
try("delete from an empty Hash") { {}.delete(NoHash.new) }
try("delete from an emptied Hash") { h = { a: 1 }; h.delete(:a); h.delete(NoHash.new) }
try("delete calls") { log = []; h = { Key.new(1, log) => 1 }; logged(h) { [h.delete(Key.new(2, log)), h.delete(Key.new(1, log)), h.delete(Key.new(1, log)), log] } }
try("key") { [SMALL.key(1), SMALL.key(:x), SMALL.key(nil), SMALL.key(99), BIG.key(49), {}.key(1)] }
try("key by ==") { [{ a: 1.0 }.key(1), { a: 1 }.key(1.0), { a: Key.new(1) }.key(Key.new(1))] }
try("key with a == that raises") { h = { a: NoEql.new }; h.key(5) rescue h[:b] = 1; h }
try("key with a == that adds") { h = { a: nil }; o = Object.new; o.define_singleton_method(:==) { |_| h[:b] = 1 }; h[:a] = o; h.key(3) }
try("value?") { [SMALL.value?(nil), SMALL.has_value?(4), SMALL.value?(99), { a: 1 }.value?(1.0), {}.value?(nil)] }
try("key?") { [SMALL.key?(nil), SMALL.has_key?(3), SMALL.include?(3.0), SMALL.member?("b"), IDENTITY.key?(+"a"), IDENTITY.key?(IDENTITY.keys[0])] }
try("assoc") { [SMALL.assoc(:a), SMALL.assoc(3), SMALL.assoc(3.0), SMALL.assoc(:q), BIG.assoc(3.0), BIG.assoc(5), {}.assoc(1), IDENTITY.assoc(+"a")] }
try("rassoc") { [SMALL.rassoc(1), SMALL.rassoc(1.0), SMALL.rassoc(:q), BIG.rassoc(49.0), {}.rassoc(1)] }
# A larger Hash looks the key up by its hash, and answers with the key given.
ZEROS = [0, 0.0, *1..10].to_h { |k| [k, k.class] }.freeze
try("assoc of -0.0") { [{ 0.0 => 1 }.assoc(-0.0), ZEROS.assoc(-0.0), ZEROS.assoc(0), ZEROS.assoc(3.0), ZEROS.dup.compare_by_identity.assoc(-0.0)] }
[SMALL, BIG, {}].each { |h| try("assoc calls hash") { h.assoc(NoHash.new) } }
[SMALL, BIG, {}].each { |h| try("assoc calls ==") { h.assoc(NoEql.new) } }
try("assoc calls") { log = []; h = (1..12).to_h { |i| [Key.new(i, log), i] }; log.clear; [h.assoc(Key.new(3, log)), h.assoc(Key.new(99, log)), log.tally] }
try("assoc with a == that deletes") do
  h = (1..12).to_h { |i| [i, i] }
  five = Object.new
  five.define_singleton_method(:hash) { 5.hash }
  five.define_singleton_method(:==) { |k| h.delete(7); k == 5 }
  [h.assoc(five), h.size, h.rassoc(five), (h[99] = 1)]
end
try("assoc with a == that adds") do
  h = (1..12).to_h { |i| [i, i] }
  o = Object.new
  o.define_singleton_method(:==) { |_| h[:b] = 1 }
  [(h.assoc(o) rescue $!.message), (h.rassoc(o) rescue $!.message), (h[:c] = 1), h.size]
end
try("delete") { h = SMALL.dup; [h.delete(:a), h.delete(:zz), h.delete(:zz) { |k| [k] }, h.delete("b") { 1 }, h] }
try("delete frozen") { SMALL.delete(:b) }
try("fetch") { [SMALL.fetch(:a), SMALL.fetch(:q, 5), SMALL.fetch(:q) { |k| [k] }, SMALL.fetch(3)] }
try("fetch missing") { SMALL.fetch(:q) }
try("shift") { h = { a: 1, b: 2 }; [h.shift, h.shift, h.shift, h] }
try("shift frozen") { SMALL.shift }
try("shift in a walk") { h = { a: 1, b: 2, c: 3 }; r = []; h.each_key { |k| r << k << h.shift }; [r, h] }

# --- equality and hash
try("==") do
  [{ a: 1, b: 2 } == { b: 2, a: 1 }, { a: 1 } == { a: 1.0 }, { a: 1 }.eql?({ a: 1.0 }), { 1 => 1 } == { 1.0 => 1 },
   BIG == BIG.dup, BIG == BIG.merge({ 3 => 0 }), {} == {}, { a: 1 } == 5]
end
try("== identity") do
  a = "x"
  x = {}.compare_by_identity
  x[a] = 1
  y = {}.compare_by_identity
  y[a] = 1
  [x == y, x == { "x" => 1 }, { "x" => 1 } == x, {}.compare_by_identity == {}]
end
try("== of itself in itself") { a = {}; a[:s] = a; b = {}; b[:s] = b; [a == a, a == b, a.eql?(b), a.hash == b.hash] }
class Asked
  def to_hash = {}
  def ==(other) = [:asked, other]
  def eql?(_) = :asked
end
try("== to_hash") { [{ a: 1 } == Asked.new, { a: 1 }.eql?(Asked.new)] }
%i[== eql?].each do |m|
  try("#{m} calls") do
    log = []
    h = { Key.new(1, log) => Key.new(5, log) }
    o = { Key.new(1, log) => Key.new(5, log) }
    logged(h, o) { [h.__send__(m, o), log] }
  end
end
try("hash") do
  [{ a: 1, b: 2 }.hash == { b: 2, a: 1 }.hash, { a: 1 }.hash == { a: 1.0 }.hash, {}.hash == {}.hash, BIG.hash == BIG.dup.hash,
   { a: 1 }.hash == { 1 => :a }.hash, { a: [1, "x"] }.hash == { a: [1, "x"] }.hash, Hash.new(5).hash == {}.hash, {}.compare_by_identity.hash == {}.hash]
end
try("hash calls") { log = []; h = { Key.new(1, log) => Key.new(5, log) }; logged(h) { h.hash; log } }
try("hash of a value without one") { { a: NoHash.new }.hash }
try("Hashes as keys") { h = { { a: 1 } => 2, { b: [1] } => 3 }; [h[{ a: 1 }], h[{ b: [1] }], h[{ a: 1.0 }]] }
try("hash of mixed parts") { { "a" => :b, 1 => nil, 2.5 => true, (1 << 70) => [1] }.hash == { (1 << 70) => [1], 2.5 => true, 1 => nil, "a" => :b }.hash }
try("<=") do
  [{ a: 1 } <= { a: 1, b: 2 }, { a: 1 } < { a: 1 }, { a: 1, b: 2 } >= { b: 2 }, { a: 1 } > { a: 1 }, { a: 2 } <= { a: 1, b: 2 }, {} <= {}, SMALL <= SMALL]
end
try("<= a number") { { a: 1 } <= 5 }
try("inspect of itself in itself") { a = { b: 1 }; a[:a] = a; [a, a.to_s] }

# --- the rest of Enumerable on a Hash
try("map") { [SMALL.map { |k, v| [v, k] }, SMALL.map { |k| k }, SMALL.map(&:first), SMALL.flat_map { |k, v| [k, v] }.size] }
try("min_by and so on") do
  [BIG.min_by { |_, v| -v }, BIG.max_by { |_, v| v % 7 }, BIG.sum { |_, v| v }, BIG.count { |_, v| v > 100 }, BIG.count,
   BIG.find { |_, v| v == 49 }, BIG.find_index([7, 49]), BIG.sort_by { |k, _| -k }.first(2)]
end
try("each_with_index") { r = []; SMALL.each_with_index { |(k, v), i| r << [i, k, v] }; r }
try("each_with_object") { SMALL.each_with_object([]) { |(_, v), a| a << v } }
try("inject") { [BIG.inject { |a, b| a + b }.size, BIG.inject(0) { |a, (_, v)| a + v }, BIG.reduce(0) { |a, kv| a + kv[0] }] }
try("group_by") { BIG.group_by { |_, v| v % 3 }.transform_values(&:size) }
try("partition") { SMALL.partition { |_, v| v }.map(&:size) }
try("slices") { [SMALL.each_slice(2).to_a, SMALL.each_cons(4).first, SMALL.zip([1, 2])[1], SMALL.first, SMALL.first(2), SMALL.take(1), SMALL.drop(4)] }
try("filter_map") { SMALL.filter_map { |k, v| k if v } }
try("all none one") { [SMALL.all? { |_, v| v }, SMALL.none? { |_, v| v == 1 }, SMALL.one? { |_, v| v == 1 }, SMALL.all?(Array)] }
try("min and sort") { h = { b: 1, a: 2 }; [h.min, h.sort, h.sort { |a, b| b <=> a }, h.max(1)] }
try("uniq and tally") { [{ a: 1, b: 1 }.uniq { |_, v| v }, { a: 1 }.tally, { a: 1 }.to_set.size] }
try("to_proc") { [[:a, :q].map(&{ a: 1 }), { a: 1 }.to_proc.lambda?, { a: 1 }.to_proc.arity] }
try("pattern") { { a: 1, b: { c: [1, 2] } } => { a: Integer => x, b: { c: [_, y] } }; [x, y] }
