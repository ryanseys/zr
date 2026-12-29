# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "capitalize titlecases the digraphs" do
  # `String#capitalize` maps the Unicode digraphs to their TITLECASE forms
  # (U+01F3 dz -> U+01F2 Dz, and the Lj/Nj/Dz families), and #swapcase of a
  # titlecase char lowercases per-half ("Dz" -> "dZ"). zr maps both
  # through the full-uppercase table. #upcase and #downcase already match;
  # only the titlecase third of the case-mapping triple is missing. (Found
  # by the 2026-08-24 probe sweep.)
  p "ǳ".capitalize
  p ["ǉx".capitalize, "ǌx".capitalize, "ǆx".capitalize]
  p "ǲ".swapcase
  p "ǳ".upcase
  p "ǲ".downcase
end

part "casecmp answers 1 0 or 1 and casecmp answers true or" do
  # String#casecmp returns -1 / 0 / 1 for case-insensitive lex compare.
  # String#casecmp? returns true / false.
  puts "ABC".casecmp("abc")
  puts "ABC".casecmp("abd")
  puts "abc".casecmp("ABB")
  puts "ABC".casecmp?("abc")
  puts "ABC".casecmp?("abd")
  puts "".casecmp("")
  puts "a".casecmp("aa")
end

part "gsub with a hash split a capture index casecmp oct and" do
  puts "hello world".gsub(/[aeiou]/, "a" => "1", "e" => "2", "o" => "3")
  p "hello".split("")
  p "hello world"[/(\w+) (\w+)/, 2]
  p "Hello".casecmp?("HELLO")
  p "0x1f".oct
  s = "hello"; s.slice!(1, 2); p s
  p({ b: 2, a: 1 }.sort)
end

part "swapcase of a binary or koi8 r string maps ascii only and" do
  s = "\xE9a\xC9B".b
  p [s.upcase, s.downcase, s.capitalize, s.swapcase, s.swapcase.encoding]
  k = "\xE9a\xC9B".b.force_encoding("KOI8-R")
  p [k.upcase.b, k.downcase.b, k.swapcase.b, k.swapcase.encoding]
  w = "\xE9a\xC9B".b.force_encoding("Windows-1251")
  p [w.upcase.b, w.downcase.b, w.swapcase.b]
  e = "\xA4\xA2a".b.force_encoding("EUC-JP")
  p [e.swapcase.b, e.swapcase.encoding]
  b = "\xE9a".b
  p [b.swapcase!, b.encoding]
end

part "upcase reverse capitalize and include each answer" do
  puts "abc".upcase
  puts "ABC".downcase
  puts "abc".length
  puts "abc".reverse
  puts "a" + "b"
  puts "ab" * 3
  s = "hello"
  puts s.capitalize
  puts s.include?("ell")
  puts s.index("l")
  p "x".succ
end
