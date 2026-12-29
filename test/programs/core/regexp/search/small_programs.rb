# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a backreference under i matches the other case of what the" do
  # Under /i, the backreference comparison ignores case, like the rest of the
  # pattern. Folding stops at ASCII, as it does everywhere else here.
  p("aA" =~ /(a)\1/i ? true : false)
  p("aA" =~ /(a)\1/ ? true : false)
  p("abAB" =~ /(ab)\1/i ? true : false)
  p("aa" =~ /(a)\1/ ? true : false)
  p("aA" =~ /(a)\k<1>/i ? true : false)
  p("aA".match(/(?<g>a)\k<g>/i)[0])
  p("aA".match(/(?'g'a)\k'g'/i)[0])
  p "xAxa".scan(/(a)\1/i).size
  p("ÄÄ" =~ /(Ä)\1/i ? true : false)
end

part "a lookbehind counts characters not bytes" do
  # A lookbehind is measured and rewound in CHARACTERS, not bytes, as in CRuby.
  # So a class or a `.` inside one matches a character of any width, and `.`
  # is allowed there.
  p("あb" =~ /(?<=[あい])b/ ? true : false)
  p("ab" =~ /(?<=[ab])b/ ? true : false)
  p("ab" =~ /(?<=[^x])b/ ? true : false)
  p("あb" =~ /(?<=[^x])b/ ? true : false)
  p("ab" =~ /(?<=.)b/ ? true : false)
  p("あb" =~ /(?<=.)b/ ? true : false)
  p("あいb" =~ /(?<=あい)b/ ? true : false)
  p("あb" =~ /(?<!あ)b/ ? true : false)
  p("いb" =~ /(?<!あ)b/ ? true : false)
  p "aあb".sub(/(?<=あ)b/, "-")
  p "aあbあb".gsub(/(?<=あ)b/, "-")
  p("あいうb".match(/(?<=..)うb/) ? true : false)
  p "xyz".match(/(?<=xy)z/)[0]
  p("b" =~ /(?<=a)b/ ? true : false)
end

part "a repetition whose body may match empty ends on an empty" do
  # A repetition whose body can match empty runs one final iteration that
  # consumes nothing, and that iteration is the one that ends the loop: the group
  # inside it holds the empty string at the position the loop stopped at, not
  # the text of the last iteration that consumed something.
  p "a".match(/(a?)*/)[1]
  p "a".match(/(a?)*/).begin(1)
  p "aab".match(/(a*)*b/)[1]
  p "a".match(/(a?)+/)[1]
  p "b".match(/(a?)*/)[1]
  p "b".match(/(a*)*b/)[1]
  p "a".match(/(|a)*/)[0]
  p "ab".split(/(a?)*/, -1)
  p "ab".scan(/(a?)*/)

  # a body that always consumes keeps its single-pass walk
  p "aaa".match(/(a)*/)[1]
  p "aaa".match(/(a)+/)[0]
  p "abc".scan(/x?/).size
  p "xayb".scan(/(a|b)/).flatten
  p "aaa".gsub(/a*/, "-")
end

part "a replacement string reads a group by number or by name" do
  p "ab".sub(/(?<x>b)/, "[\\1]")
  p "abab".gsub(/(?<x>b)/, "[\\1]")
  p "ab".sub(/(?<a>a)(?<b>b)/, "[\\1\\2]")

  p "ab".sub(/(?<x>b)/, "[\\k<x>]")
  p "abab".gsub(/(?<x>b)/, "[\\k<x>]")

  p "ab".sub(/(?<x>b)/, "[\\0]")
  p "ab".sub(/(?<x>b)/, "[\\&]")
  p "ab".sub(/(?<x>b)/, "[\\+]")

  p "ab".sub(/(a)(b)/, "[\\2\\1]")
  p "abab".gsub(/(b)/, "[\\1]")

  m = /(?<x>b)/.match("ab")
  p m[1]
  p m["x"]
end

part "anchor takes a quantifier" do
  p(/(?:(?!a))*b?/.match("b").to_a)
  p(/a(?:(?<=a))*b?/.match("ab").to_a)
end

part "case when regex" do
  # `case <string> when /regex/` matches the string against the regex.
  case "hello"
  when /^h/
    puts "starts with h"
  when /world/
    puts "contains world"
  end

  case "world!"
  when /^h/
    puts "starts with h"
  when /world/
    puts "contains world"
  end

  case "abc"
  when /xy/
    puts "match"
  else
    puts "no match"
  end
end

part "class of a failed match is nilclass not matchdata" do
  # str.match(re) types as MatchData but returns nil on no match, so .class
  # must be read at runtime rather than constant-folded to MatchData.

  p "hi".match(/h/).class
  p "hi".match(/z/).class
  m = "hi".match(/z/)
  p m.class
end

part "compilation named captures and unicode classes work in the" do
  # The regexp engine is linked: compilation, named captures and unicode
  # classes all work in the binary.
  m = "2026-09-02".match(/(?<y>\d{4})-(?<m>\d{2})-(?<d>\d{2})/)
  puts m[:y], m[:m], m[:d]
  p "café niño".scan(/\p{L}+/)
  p "a1b22c333".gsub(/\d+/) { |d| "<#{d.length}>" }
end

part "every literal pattern in a program compiles at startup" do
  # Every literal pattern is compiled at startup into its own slot. A refusal
  # there reports and stops, the way CRuby refuses to run a file whose literal does not
  # parse. This holds the compiling half -- the refusing half ends the process,
  # so it cannot be a program that also prints.
  p("aa" =~ /(?'x'a)\k'x'/)
  p("ab" =~ /(?:)*/)
  p("ab" =~ /(?#c)a/)
  p(/a/.source)
end

part "is a against regexp and matchdata" do
  r = /abc/
  puts r.is_a?(Regexp)
  puts r.is_a?(Object)
  m = "abc".match(/a/)
  puts m.is_a?(MatchData)
end

part "k name matches what the group of that name took" do
  # Imported mruby-regexp engine fix.
  #
  # 581092a75 (\k<name> named backreferences): named groups (?<n>...) existed but
  # \k<name> / \k'name' to reference them did not, so /(?<n>\w+)\k<n>/ never
  # matched. Numeric \k<1> (absolute) and relative \k<-1> forms also resolve to
  # the existing RE_BACKREF opcode.
  p(/(?<n>\w+)\k<n>/.match?("abcabc"))           # true
  p(/(?<n>\w+)\k<n>/.match?("abcdef"))           # false
  p(/(?<n>\w+)\k<n>/.match("abcabc")[0])         # "abcabc"
  p(/(?<n>\w+)\k<n>/.match("abcabc")[1])         # "abc"
  p(/(?<a>.)(?<b>.)\k<a>\k<b>/.match?("xyxy"))   # true
  p(/(?<a>.)(?<b>.)\k<a>\k<b>/.match?("xyyx"))   # false
  p(/(\w)\k<1>/.match?("zz"))                    # true (numeric)
  p(/(\w)\k<1>/.match?("xy"))                    # false
  p(/(.)\k<-1>/.match?("aa"))                    # true (relative)
  p(/(?<n>\w+)\k'n'/.match?("abcabc"))           # true (quote form)
end

part "keep escape moves the match but not the search" do
  r = Regexp.new('a\Kb')

  p r =~ "ab"
  p r.match("ab").begin(0)
  p r.match("ab")[0]
  p "ab".index(r)
  p "ab" =~ r
  p "ab".sub(r, "Z")

  long = Regexp.new('xa\Kb')
  p long =~ "xab"
  p long.match("xab").begin(0)

  p "ab".scan(r)
  p "ab".split(Regexp.new('a\K'))
end

part "last match named group" do
  "2024-01" =~ /(?<y>\d+)-(?<mo>\d+)/
  p Regexp.last_match("mo")
  p Regexp.last_match(:mo)
  p Regexp.last_match("y")
  p Regexp.last_match(1)
  p Regexp.last_match(2)
  p Regexp.last_match(0)
  p Regexp.last_match[0]
  n = "mo"
  p Regexp.last_match(n)
end

part "match answers a matchdata that reads its groups by index" do
  # String#match and Regexp#match return a MatchData.
  md1 = "hello world".match(/\w+/)
  puts md1[0]

  md2 = /(\w+) (\w+)/.match("hello world")
  puts md2[0]
  puts md2[1]
  puts md2[2]

  md3 = "a".match(/(a)(b)?/)
  puts md3[2].nil? ? "nil capture" : "bad capture"
  puts "abc".match(/z/).nil? ? "nil match" : "bad match"

  md4 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa".match(/(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)(a)/)
  puts md4.length
  puts md4[31]
end

part "match operator non regexp" do
  begin
    "Hello" =~ 0
  rescue NoMethodError => e
    p e.class
  end
  p("Hello" =~ nil)
  begin
    :abc =~ [1]
  rescue NoMethodError => e
    p e.class
  end
  p(:abc =~ nil)
end

part "match p works from both the string and the regexp" do
  puts "hello".match?(/l+/)
  puts "hello".match?(/xyz/)
  puts(/l+/.match?("hello"))
end

part "match predicate bindings escape to the enclosing scope" do
  arr = [1, "hi"]
  arr in [Integer => a, String => b]
  puts a
  puts b
end

part "match predicate one liner is a boolean that never raises" do
  if [1, 2] in [Integer, Integer]
    puts "matched"
  end
  if [1, "x"] in [Integer, Integer]
    puts "should not print"
  else
    puts "did not match"
  end
end

part "match takes a start offset and a negative one counts from" do
  # Regexp#match?(str, pos) starts matching at byte offset `pos`.
  puts /world/.match?("hello world", 6)
  puts /hello/.match?("hello world", 6)
  puts /hello/.match?("hello world")
  puts /world/.match?("hello world", -5)
end

part "matchdata hash is value based" do
  # MatchData#hash/#eql? are value-based (subject + pattern + regions), so
  # two matches produced by separate calls hash equal and work as the same
  # Hash key -- while a different subject keys apart.

  m1 = "abc".match(/b/)
  m2 = "xbz".match(/b/)
  m3 = "abc".match(/b/)
  p(m1.hash == m2.hash)
  p(m1.hash == m3.hash)
  p(m1.hash.is_a?(Integer))
  h = {}
  h[m1] = 99
  p h[m3]
  p h[m2]
  p m1.eql?(m3)
end

part "matchdata index bounds" do
  # A negative MatchData index reaches the capture groups only, so the one that
  # would land on the whole match is nil. A beginless or endless bound carries
  # the range sentinel, which the negative-index fixup turned into a wild offset.
  m = "hello".match(/(l)(o)/)
  p m[-1]
  p m[-2]
  p m[-3]
  p m[0]
  p m[1]
  p m[..1]
  p m[1..]
  p m[0,2]
  p m[0..]
  n = "abc".match(/(a)(b)(c)/)
  p n[-3]
  p n[-4]
end

part "matchdata index eq" do
  # MatchData#[] with a negative group index or a (start, length) pair, and
  # MatchData#== / #eql?.
  md = "abc".match(/(a)(b)(c)/)
  p md[-1]
  p md[-2]
  p md[1, 2]
  p md[0, 2]
  p md[2, 5]
  p md.eql?(md)
  p(md == "abc".match(/(a)(b)(c)/))
  p(md == "abd".match(/(a)(b)(d)/))
  p(md == nil)
  md2 = "hello".match(/(?<x>l+)/)
  p md2[-1]
end

part "matchdata match by name" do
  "2024-01-15" =~ /(?<y>\d+)-(?<mo>\d+)-(?<d>\d+)/
  p Regexp.last_match(:y)
  p Regexp.last_match(:mo)
  v001 = Regexp.last_match(:d); p v001
  m001 = "2024-01".match(/(?<y>\d+)-(?<mo>\d+)/)
  p m001.match(:y)
  p m001.match(:mo)
  p m001.match_length(:y)
  p m001.match_length(:mo)
  p m001[:y]
  p m001[:mo]
end

part "matchdata named group access by symbol string and named" do
  m = "John Smith".match(/(?<first>\w+) (?<last>\w+)/)
  puts m[:first]
  puts m["last"]
  h = m.named_captures
  puts h["first"]
  puts h["last"]
end

part "matchdata offset names regexp and regexp class methods" do
  m = "abc123".match(/([a-z]+)(\d+)/)
  p m.offset(2)
  p m.byteoffset(2)
  p "x1".match(/(?<a>[a-z])(?<b>\d)/).names
  p Regexp.union("a", "b").source
  p Regexp.union.source
  p Regexp.linear_time?(/(a+)+/)
  p Regexp.linear_time?(/(a)\1/)
  p Regexp.try_convert("x")
end

part "matchdata offsets match and deconstruction" do
  # MatchData begin/end, bytebegin/byteend, match, inspect, deconstruct, and
  # deconstruct_keys with CRuby's key rules.

  m = "hello world".match(/(\w+)(\s+)(\w+)/)
  p [m.begin(1), m.end(1), m.begin(3)]
  md = "a1b2".match(/(\d)(\w)/); p [md.bytebegin(1), md.byteend(1)]
  m2 = "abc".match(/(a)(b)(c)/)
  p m2.inspect
  p m2.deconstruct
  p m2.match(2)
  n = "abc".match(/(?<x>b)(?<y>c)/)
  p [n.deconstruct_keys([:x]), n.deconstruct_keys([:y, :x]), n.deconstruct_keys(nil), n.deconstruct_keys([:x, :y, :z])]
  p n.named_captures(symbolize_names: true)
end

part "matchdata regexp extended" do
  m = "abc123".match(/([a-z]+)(\d+)/)
  p m.offset(0); p m.offset(1); p m.offset(2)
  p m.byteoffset(0); p m.byteoffset(2)
  p m.names
  p m.regexp
  n = "abc123".match(/(?<letters>[a-z]+)(?<digits>\d+)/)
  p n.offset(:letters); p n.names
  p Regexp.union("a+b", /c.d/, "e")
  p Regexp.union("a+b", /c.d/, "e").source
  p Regexp.union(["x", "y"]).source
  p Regexp.union.source
  p Regexp.linear_time?(/a*/)
  p Regexp.linear_time?(/(a+)+/)
  p Regexp.try_convert(/x/); p Regexp.try_convert("x"); p Regexp.try_convert(42)
end

part "matchdata to a and captures" do
  m = "hello world".match(/(\w+) (\w+)/)
  puts m.to_a
  puts "---"
  puts m.captures
end
