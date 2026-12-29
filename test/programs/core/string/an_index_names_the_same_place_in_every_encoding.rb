# The part of a String that an index names, for `[]`, `[]=`, `slice!` and
# `byteslice`: a character's place, a place and a count, a Range or an object
# that acts as one, in texts of several encodings, whole and broken.

def attempt
  yield
rescue => e
  "#{e.class}: #{e.message} (#{e.message.encoding})"
end

TEXTS = {
  "ASCII" => "abcd", "UTF-8" => "aé\u3042b", "broken UTF-8" => "a\xffé\xe3", "binary" => "ab\xff\x00".b,
  "UTF-16LE" => "abé".encode("UTF-16LE"), "cut UTF-16LE" => "abcde".dup.force_encoding("UTF-16LE"),
  "UTF-32BE" => "aé".encode("UTF-32BE"), "cut UTF-32LE" => "abcde".dup.force_encoding("UTF-32LE"),
  "EUC-JP" => "aé\u3042".encode("EUC-JP"), "empty" => ""
}.freeze

TEXTS.each do |name, text|
  puts name
  (-text.length - 1..text.length + 1).each do |i|
    read = [text[i], *(0..2).map { |n| text[i, n] }, text[i..], text[i..2], text[i...-1], text[..i], text[...i]]
    cut = [[i], [i, 2], [i..], [0..i]].map { |index| copy = text.dup; [copy.slice!(*index), copy] }
    bytes = [text.byteslice(i), text.byteslice(i, 2), text.byteslice(i..), text.byteslice(i...-1)]
    set = [[i], [i, 2], [i..], [i...-1]].map do |index|
      copy = text.dup
      attempt { copy[*index] = "xy".encode(text.encoding); copy }
    end
    p i, read, cut, bytes, set
  end
end

puts "a part of the text"
text = "abc aéc"
p text["é"], text["z"], attempt { text["\xc3".b] }, text[""], attempt { text["é".encode("UTF-16LE")] }
p attempt { (+"aébc").tap { |s| s["b"] = "xyz" } }, attempt { (+"abc")["z"] = "x" }, attempt { (+"abc")["é".encode("UTF-16LE")] = "x" }
p (+"aéb").then { |s| [s.slice!("é"), s, s.slice!("q")] }

puts "large and odd indexes"
[2**62, 2**64, -2**62, 1..2**62, 1..2**70, -(2**62)..2, 1..-(2**62), 1...-(2**63), 2**63 - 1..2**63 - 1, nil, nil..nil, 1..nil, nil..1,
 1.9, 1.5..2.5, "1".."2", Object, :a].each do |index|
  p index, %w[aébc abcd].map { |s|
    [attempt { s[index] }, attempt { s.byteslice(index) }, attempt { s.dup.slice!(index) }, attempt { s.dup.tap { |t| t[index] = "Q" } },
     attempt { s[1, index] }, attempt { s[index, 1] }]
  }
end

puts "a copy has class String"
class Text < String; end
t = Text.new("abc")
p [t[1], t[1..], t["b"], t[/b/], t.byteslice(1), t.dup.slice!(1), "abc"[Text.new("b")]].map(&:class)

puts "a to_int that changes the text"
class Changing
  def initialize(text, &change) = (@text, @change = text, change)
  def to_int = (@change.call(@text); -1)
  def coerce(_) = [0, 0]
end
{ append: ->(s) { s << "ZZZ" }, clear: ->(s) { s.clear }, freeze: ->(s) { s.freeze } }.each do |name, change|
  [0, 3].each do |from|
    p [name, from] + %i[[] slice! byteslice].map { |m| s = +"abcdef"; [attempt { s.send(m, Range.new(from, Changing.new(s, &change))) }, s] }
    s = +"abcdef"
    p attempt { s[Range.new(from, Changing.new(s, &change))] = "q" }, s
  end
end

puts "both ends convert, the first one first"
class Loud
  def initialize(n, name) = (@n, @name = n, name)
  def to_int = (print @name, " "; @n)
  def <=>(_) = 0
  def inspect = "<#{@name}>"
end
[[10, 2], [-10, 2], [1, 2]].each do |low, high|
  range = Range.new(Loud.new(low, "low"), Loud.new(high, "high"))
  s = +"abcdef"
  p [attempt { s[range] }, attempt { s.byteslice(range) }, attempt { s.dup.slice!(range) }, attempt { s[range] = "x" }, s, [1, 2, 3][range]]
end

puts "arguments"
p attempt { "abc".slice }, attempt { "abc".slice(1, 2, 3) }, attempt { "abc".byteslice }, attempt { "abc".slice!(0..1, 1) }, attempt { "abc"[0..1, 1] = "x" }
p attempt { "abc"[1, nil] }, attempt { "abc"[nil, 1] }, attempt { "abc".freeze.slice!(1) }, attempt { "abc".freeze[nil] = "x" }, attempt { "abc".freeze[9] = "x" }
