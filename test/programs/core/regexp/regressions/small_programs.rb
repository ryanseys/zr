# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a matchdata is truthy and its captures read by index" do
  ["12-a", "xx", "999-z"].each do |s|
    m = s.match(/^(\d+)-/)
    if m && m[1].to_i < 999
      puts "yes #{m[1]}"
    else
      puts "no"
    end
  end
end

part "an inline flag group compiles and matches rather than spin" do
  # `(?xim:...)` inline-flag groups compile and match. The `?` after
  # `(` starts a flag list (x / i / m), and `:` starts the
  # non-capturing body. A pattern such as `p(/(?x:foo)/.to_s)` must
  # not loop without end.

  # `(?x:...)` with no whitespace in body. /foo/ matches "foo".
  puts (/(?x:foo)/ =~ "foobar").to_s     # 0
  puts (/(?x:foo)/ =~ "barbaz").nil?     # true

  # `(?:...)` non-capturing still works.
  puts (/(?:hello) (?:world)/ =~ "hello world").to_s  # 0

  # `(?i:...)` with a body that matches as written.
  puts (/(?i:abc)/ =~ "abc").to_s       # 0

  # `(?m:...)` similar.
  puts (/(?m:foo)/ =~ "foo").to_s       # 0
end

part "and index answer a character offset not a byte offset" do
  p("あいうえお" =~ /う/)
  p "あいうえお".index(/う/)
  p "abcdef".index(/d/)
  p("hello" =~ /l/)
  p("あいうえお" =~ /x/)
  s = "日本語テスト"
  p(s =~ /テ/)
  p "café x".index(/x/)
end

part "b inside a character class means backspace and outside one" do
  # `\b` inside a `[...]` character class means U+0008 (backspace),
  # not the letter `b`. Outside `[...]`, `\b` is a word-boundary
  # anchor. So `gsub(/[\b]/, ...)` does not remove the letter b.

  puts "Ruby".gsub(/[\b]/, "X")
  puts "a\bc".gsub(/[\b]/, "X")
  puts "no backspace here".gsub(/[\b]/, "X")
  puts "back\bspace".gsub(/[\b]/, "X")

  # `\b` outside a character class stays a word boundary.
  puts "hello world".gsub(/\bworld\b/, "earth")
  puts "hello worldwide".gsub(/\bworld\b/, "earth")

  # Combined char class with `\b` plus other escapes.
  puts "a\tb\nc\bd".gsub(/[\t\n\b]/, "_")
end

part "matchdata deconstruct keys answers only the named captures" do
  m = "abc".match(/(?<x>b)(?<y>c)/)
  p m.deconstruct_keys([:x])
  p m.deconstruct_keys([:y, :x])
  p m.deconstruct_keys([:x, :nope])
  p m.deconstruct_keys([])
  p m.deconstruct_keys(nil)
  p m.deconstruct_keys([:x, :y, :z])
  case "2024-01".match(/(?<year>\d+)-(?<mon>\d+)/)
  in { year:, mon: }
    puts "#{year}/#{mon}"
  end
end

part "regexp new takes the option bits and reports them back" do
  puts Regexp.new("a", Regexp::EXTENDED).options
  puts Regexp.new("a", Regexp::MULTILINE).options
  puts Regexp.new("a", Regexp::IGNORECASE).options
  puts Regexp.new("a", Regexp::IGNORECASE | Regexp::EXTENDED).options
  puts Regexp.new("a", 0).options
  puts Regexp.new("a").options
  puts(Regexp.new("A", Regexp::IGNORECASE) =~ "xxaXX" ? "i-matches" : "no")
  puts(Regexp.new("a b", Regexp::EXTENDED) =~ "xab" ? "x-matches" : "no")
  puts(Regexp.new("a.b", Regexp::MULTILINE) =~ "a\nb" ? "m-matches" : "no")
end

part "two matchdata hash alike when they matched the same text" do
  m1 = "abc".match(/b/)
  m2 = "xbz".match(/b/)
  m3 = "abc".match(/b/)
  p(m1.hash == m2.hash)
  p(m1.hash == m3.hash)
  p(m1.hash.is_a?(Integer))
end
