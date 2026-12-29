# The match that each method of String and Regexp leaves in `$~`, the text and
# the pattern that it holds, and what a block or a Hash finds there.

def shown(match) = match && [match.to_a, match.offset(0), match.pre_match, match.post_match]

# Each call starts from the same match, so a method that leaves `$~` alone
# shows it.
[
  ["=~", -> { "abc" =~ /b/ }, -> { "abc" =~ /q/ }],
  ["===", -> { /(?<x>b)/ === "abc" }, -> { /b/ === :abc }, -> { /b/ === 1 }, -> { /q/ === "abc" }],
  ["match", -> { "abc".match(/c/, 1) }, -> { "abc".match("b") }, -> { "abc".match(/a/, 1) }, -> { "e".match(//, 10) }],
  ["match?", -> { "abc".match?(/c/) }, -> { "abc".match?(/q/) }, -> { "é".match?(//, 10) }],
  ["[]", -> { "abc"[/b(c)/] }, -> { "abc"[/b(c)/, 1] }, -> { "abc"["b"] }, -> { "abc"[/q/] }],
  ["[]=", -> { (+"abc")[/b/] = "x" }, -> { (+"abc")["b"] = "x" }],
  ["slice!", -> { (+"abc").slice!(/b/) }, -> { (+"abc").slice!("b") }, -> { (+"abc").slice!(/q/) }],
  ["sub", -> { "abcb".sub(/b/, "x") }, -> { "abcb".sub("b", "x") }, -> { "abc".sub(/q/, "x") }, -> { "abc".sub("q", "x") }],
  ["gsub", -> { "abcb".gsub(/b/, "x") }, -> { "abcb".gsub("b", "x") }, -> { "abc".gsub(/q/, "x") }, -> { "abcb".gsub(/b/) }],
  ["scan", -> { "abcb".scan(/b/) }, -> { "abcb".scan("b") }, -> { "abc".scan(/q/) }],
  ["split", -> { "a,b,c".split(/,/) }, -> { "a,b,c".split(/,/, 2) }, -> { "abc".split(/,/) }, -> { "abc".split(//) },
   -> { "a b".split(/ /) }, -> { "a,b".split(",") }, -> { "a b".split }, -> { "".split(/,/) }],
  ["partition", -> { "abcb".partition(/b/) }, -> { "abcb".partition("b") }, -> { "abc".partition(/q/) }],
  ["rpartition", -> { "abcb".rpartition(/b/) }, -> { "abcb".rpartition("b") }, -> { "abc".rpartition(/q/) }],
  ["index", -> { "abcb".index(/b/, 2) }, -> { "abcb".index("b") }, -> { "abc".index(/q/) }, -> { "abc".index(//, 10) }],
  ["rindex", -> { "abcb".rindex(/b/) }, -> { "abcb".rindex("b") }, -> { "abc".rindex(/q/) }, -> { "abcb".rindex(/b/, -2) }],
  ["byteindex", -> { "éab".byteindex(/a/) }, -> { "éab".byterindex(/a/) }],
  ["start_with?", -> { "abc".start_with?(/ab/) }, -> { "abc".start_with?("ab") }, -> { "abc".start_with?(/b/) }],
  ["others", -> { "abc".tr("a", "b") }, -> { "abc".include?("b") }, -> { "abc".end_with?("c") }, -> { "a\nb".lines }, -> { "abc".count("b") }]
].each do |name, *calls|
  puts name
  calls.each do |call|
    "zz" =~ /z/
    r = call.call
    puts "  #{r.inspect} #{shown($~).inspect}"
  end
end

puts "blocks"
pattern = +"b"
"abcb".gsub(pattern) { |m| p [m.equal?(pattern), shown($~), $~.string.frozen?] }
"abcb".sub(pattern) { |m| p [m.equal?(pattern), shown($~)] }
"abcb".scan(pattern) { |m| p [m.equal?(pattern), shown($~)] }
"abcb".gsub(/(b)(c)?/) { p [$~.to_a, $1, $2, $`, $', $+, $&] }
p shown($~)
"abcb".gsub(/b/, Hash.new { |_, k| "<#{k}#{$~.begin(0)}>" }).then { p it, shown($~) }

# Each step of a walk has a match of its own, but `split` gives one.
[["gsub", -> (&b) { "a,b,c,d".gsub(/,/, &b) }], ["scan", -> (&b) { "a,b,c,d".scan(/,/, &b) }],
 ["split", -> (&b) { "a,b,c,d".split(/,/, &b) }], ["split 3", -> (&b) { "a,b,c,d".split(/,/, 3, &b) }]].each do |name, walk|
  matches = []
  walk.call { matches << $~ }
  p [name, matches.map { it&.offset(0) }, matches.map(&:object_id).uniq.size, $~&.offset(0)]
end

puts "\\K behind and ahead"
%w[(?<=a\Kb)c (?<=\Kb)c (?=b\Kc)b a(?=b\Kc)].each do |source|
  re = Regexp.new(source)
  %i[gsub sub].each { |m| p [source, m, "abcabc".send(m, re, "-"), "abcabc".send(m, re) { $~.offset(0).inspect }] }
  p [source, "abcabc".scan(re), "abcabc".split(re), "abcabc".partition(re), "abcabc"[re], shown("abcabc".match(re))]
end

puts "the text of a match"
class Text < String; end
[Text.new("a-b" * 100), Text.new("a-b"), Text.new("a-b").freeze, "a-b".freeze, "a-b" * 100].each do |s|
  s =~ /-/
  first = $~.string
  s.sub("-", "+")
  second = $~.string
  s.scan("-")
  p [first, second, $~.string].map { [it.class, it.equal?(s), it.frozen?] }
end

puts "a String as the pattern"
"a-b".sub("-") { p $~, $~.regexp, $~.regexp.encoding, $~.names, $~.named_captures, $~ }
a = "a-b".match("b").regexp
p a.equal?("cb".match("b").regexp), a.frozen?, a.encoding
