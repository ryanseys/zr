# Which of its two kinds of table ruby 4.1 gives a Hash depends on how the
# Hash is made. A maker that knows the number of pairs takes a slot of 2, 3,
# 4, 6 or 8 pairs, or an st_table; one that does not starts with two. The
# kind shows in ObjectSpace.dump, and in what `assoc` does.
require "objspace"

def ar?(h) = ObjectSpace.dump(h).include?('"ar_table":true')

# "a5" is an array table with room for five pairs, "st" is none.
def room(h)
  return "st" unless ar?(h)

  n = h.size
  i = 0
  while ar?(h)
    h["room #{i += 1}"] = i
    raise "no end" if i > 20
  end
  "a#{h.size - 1}"
end

# A small Hash that is an st_table: it had many pairs once.
def shrunk(n)
  h = {}
  12.times { |i| h[i] = i }
  12.times { |i| h.delete(i) if i >= n }
  h
end

def small(n)
  h = {}
  n.times { |i| h[i] = i }
  h
end

def roomy(n)
  h = Hash.new(capacity: 8)
  n.times { |i| h[i] = i }
  h
end

def rest(**rest) = rest
def rest_after(a: 1, **rest) = rest
def anything(...) = rest(...)

LITERALS = [
  -> { {} },
  -> { { a: 1 } },
  -> { { a: 1, b: 2 } },
  -> { { a: 1, b: 2, c: 3 } },
  -> { { a: 1, b: 2, c: 3, d: 4 } },
  -> { { a: 1, b: 2, c: 3, d: 4, e: 5 } },
  -> { { a: 1, b: 2, c: 3, d: 4, e: 5, f: 6 } },
  -> { { a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7 } },
  -> { { a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8 } },
  -> { { a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8, i: 9 } },
]
X = 7
SENT = [
  -> { {} },
  -> { { a: X.to_i } },
  -> { { a: X.to_i, b: 2 } },
  -> { { a: X.to_i, b: 2, c: 3 } },
  -> { { a: X.to_i, b: 2, c: 3, d: 4 } },
  -> { { a: X.to_i, b: 2, c: 3, d: 4, e: 5 } },
  -> { { a: X.to_i, b: 2, c: 3, d: 4, e: 5, f: 6 } },
  -> { { a: X.to_i, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7 } },
  -> { { a: X.to_i, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8 } },
  -> { { a: X.to_i, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8, i: 9 } },
]
KEYS = [
  -> { {} },
  -> { { X.to_i => 1 } },
  -> { { X.to_i => 1, 2 => 2 } },
  -> { { X.to_i => 1, 2 => 2, 3 => 3 } },
  -> { { X.to_i => 1, 2 => 2, 3 => 3, 4 => 4 } },
  -> { { X.to_i => 1, 2 => 2, 3 => 3, 4 => 4, 5 => 5 } },
  -> { { X.to_i => 1, 2 => 2, 3 => 3, 4 => 4, 5 => 5, 6 => 6 } },
  -> { { X.to_i => 1, 2 => 2, 3 => 3, 4 => 4, 5 => 5, 6 => 6, 8 => 7 } },
  -> { { X.to_i => 1, 2 => 2, 3 => 3, 4 => 4, 5 => 5, 6 => 6, 8 => 7, 9 => 8 } },
  -> { { X.to_i => 1, 2 => 2, 3 => 3, 4 => 4, 5 => 5, 6 => 6, 8 => 7, 9 => 8, 10 => 9 } },
]
WORDS = [
  -> { rest },
  -> { rest(a: 1) },
  -> { rest(a: 1, b: 2) },
  -> { rest(a: 1, b: 2, c: 3) },
  -> { rest(a: 1, b: 2, c: 3, d: 4) },
  -> { rest(a: 1, b: 2, c: 3, d: 4, e: 5) },
  -> { rest(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6) },
  -> { rest(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7) },
  -> { rest(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8) },
  -> { rest(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8, i: 9) },
]
AFTER = [
  -> { rest_after },
  -> { rest_after(a: 1) },
  -> { rest_after(a: 1, b: 2) },
  -> { rest_after(a: 1, b: 2, c: 3) },
  -> { rest_after(a: 1, b: 2, c: 3, d: 4) },
  -> { rest_after(a: 1, b: 2, c: 3, d: 4, e: 5) },
  -> { rest_after(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6) },
  -> { rest_after(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7) },
  -> { rest_after(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8) },
  -> { rest_after(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8, i: 9) },
]
THROUGH = [
  -> { anything },
  -> { anything(a: 1) },
  -> { anything(a: 1, b: 2) },
  -> { anything(a: 1, b: 2, c: 3) },
  -> { anything(a: 1, b: 2, c: 3, d: 4) },
  -> { anything(a: 1, b: 2, c: 3, d: 4, e: 5) },
  -> { anything(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6) },
  -> { anything(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7) },
  -> { anything(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8) },
  -> { anything(a: 1, b: 2, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8, i: 9) },
]

{ literal: LITERALS, sent: SENT, keys: KEYS, words: WORDS, after: AFTER, through: THROUGH }.each do |name, makers|
  puts "#{name}: #{makers.map { |maker| room(maker.call) }.join(" ")}"
end

names = %i[a b c d e f g h i j]
STRUCTS = (1..9).map { |n| Struct.new(*names.first(n)) }
DATA_CLASSES = (0..9).map { |n| Data.define(*names.first(n)) }
puts "Struct#to_h: #{STRUCTS.map { |k| room(k.new.to_h) }.join(" ")}"
puts "Struct#to_h with a block: #{STRUCTS.map { |k| room(k.new.to_h { |a, b| [a, b] }) }.join(" ")}"
puts "Data#to_h: #{DATA_CLASSES.map { |k| room(k.new(**names.first(k.members.size).to_h { |n| [n, 1] }).to_h) }.join(" ")}"
puts "capacity: #{(0..10).map { |n| room(Hash.new(capacity: n)) }.join(" ")}"
puts "Array#to_h: #{(0..9).map { |n| room(Array.new(n) { |i| [i, i] }.to_h) }.join(" ")}"
puts "Array#to_h with a block: #{(0..9).map { |n| room(Array.new(n) { |i| i }.to_h { |i| [i, i] }) }.join(" ")}"
puts "Range#to_h with a block: #{(0..9).map { |n| room((0...n).to_h { |i| [i, i] }) }.join(" ")}"
puts "Hash[pairs]: #{(0..9).map { |n| room(Hash[Array.new(n) { |i| [i, i] }]) }.join(" ")}"
puts "Hash[*list]: #{(0..9).map { |n| room(Hash[*Array.new(n * 2) { |i| i }]) }.join(" ")}"
puts "group_by: #{(0..9).map { |n| room((0...n).group_by { |i| i }) }.join(" ")}"
puts "tally: #{(0..9).map { |n| room((0...n).to_a.tally) }.join(" ")}"
puts "Marshal: #{(0..9).map { |n| room(Marshal.load(Marshal.dump(small(n)))) }.join(" ")}"

COPIES = {
  dup: ->(h) { h.dup },
  clone: ->(h) { h.clone },
  "Hash[h]": ->(h) { Hash[h] },
  "Hash.new.replace": ->(h) { {}.replace(h) },
  "replace a big one": ->(h) { shrunk(1).replace(h) },
  merge: ->(h) { h.merge },
  "merge an empty one": ->(h) { h.merge({}) },
  "merge the same": ->(h) { h.merge(h) },
  "merge with a block": ->(h) { h.merge(h) { |_, a, _| a } },
  "empty.merge": ->(h) { {}.merge(h) },
  "empty.update": ->(h) { {}.update(h) },
  "to_h with a block": ->(h) { h.to_h { |a, b| [a, b] } },
  select: ->(h) { h.select { true } },
  "select none": ->(h) { h.select { false } },
  reject: ->(h) { h.reject { false } },
  filter_map: ->(h) { h.filter_map { |a, b| [a, b] }.to_h },
  compact: ->(h) { h.compact },
  invert: ->(h) { h.invert },
  transform_values: ->(h) { h.transform_values { |v| v } },
  transform_keys: ->(h) { h.transform_keys { |k| k } },
  "transform_keys with a Hash": ->(h) { h.transform_keys({ 1 => 2 }) },
  "transform_keys!": ->(h) { h.dup.transform_keys! { |k| k } },
  "slice all": ->(h) { h.slice(*h.keys) },
  "slice one": ->(h) { h.slice(0) },
  "slice two and three more": ->(h) { h.slice(0, 1, 20, 21, 22) },
  except: ->(h) { h.except },
  "except one": ->(h) { h.except(0) },
  rehash: ->(h) { h.dup.rehash },
  "rehash itself": ->(h) { h.rehash },
  clear: ->(h) { h.clear },
  "compare_by_identity": ->(h) { h.dup.compare_by_identity },
  "a splat": ->(h) { { **h } },
  "a splat before a pair": ->(h) { { **h, z: 1 } },
  "two splats": ->(h) { { **h, **h } },
  "keywords": ->(h) { rest(**h.transform_keys { |k| :"k#{k}" }) },
  "keywords through": ->(h) { anything(**h.transform_keys { |k| :"k#{k}" }) },
  sort_by: ->(h) { h.sort_by { |k, _| k }.to_h },
  partition: ->(h) { h.partition { true }.first.to_h },
  each_with_object: ->(h) { h.each_with_object({}) { |(k, v), o| o[k] = v } },
  "Marshal": ->(h) { Marshal.load(Marshal.dump(h)) },
  "delete all": ->(h) { h.keys.each { |k| h.delete(k) }; h },
  "delete_if": ->(h) { h.delete_if { |k, _| k > 0 } },
  "itself": ->(h) { h },
}
COPIES.each do |name, copy|
  puts "#{name}: small #{(0..9).map { |n| room(copy.call(small(n))) }.join(" ")}"
  puts "#{name}: roomy #{(0..9).map { |n| room(copy.call(roomy(n))) }.join(" ")}"
  puts "#{name}: shrunk #{(0..9).map { |n| room(copy.call(shrunk(n))) }.join(" ")}"
end
m = /(?<a>.)(?<b>.)(?<c>.)(?<d>.)(?<e>.)/.match("abcdef")
puts "named_captures: #{room(m.named_captures)}"
puts "deconstruct_keys: #{room(m.deconstruct_keys(nil))} #{room(m.deconstruct_keys([:a, :b, :c]))}"
puts "Struct#deconstruct_keys: #{room(STRUCTS[4].new.deconstruct_keys(nil))} #{room(STRUCTS[4].new.deconstruct_keys([:a, :b, :c]))}"
puts "Data#deconstruct_keys: #{room(DATA_CLASSES[5].new(1, 2, 3, 4, 5).deconstruct_keys(nil))} #{room(DATA_CLASSES[5].new(1, 2, 3, 4, 5).deconstruct_keys([:a, :b, :c]))}"
