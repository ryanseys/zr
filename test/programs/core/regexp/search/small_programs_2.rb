# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "matchdata unknown named group raises index error" do
  # An unknown named-group key raises IndexError;
  # a known name resolves its capture.

  m = "2026-06".match(/(?<y>\d+)-(?<mo>\d+)/)
  p m[:mo]
  begin
    m[:nope]
  rescue IndexError => e
    puts "#{e.class}: #{e.message}"
  end
end

part "matchdata values at and string to r" do
  m = "2024-01-15".match(/(\d+)-(\d+)-(\d+)/)
  p m.values_at(1, 3)
  p m.values_at(0, 2)
  p "123".to_r
  p "3/4".to_r
  p "1.5".to_r
  p "abc".to_r
  p "  -12".to_r
  p "1_000".to_r
end

part "matchdata whole match captures pre and post match" do
  m = "hello world".match(/(\w+) (\w+)/)
  puts m[0]
  puts m[1]
  puts m[2]
  puts m.pre_match
  puts m.post_match
end

part "matches a string which is what a case arm uses" do
  # Regexp#=== matches a string against the pattern (the operator
  # `case x when /re/` uses).
  puts (/foo/ === "foobar")
  puts (/foo/ === "bar")

  case "hello"
  when /h.*o/ then puts "matched"
  else puts "no match"
  end

  case "world"
  when /^h/ then puts "starts with h"
  else puts "other"
  end
end

part "named captures dup names backref plus and nonstring match" do
  # named_captures collects ALL indices for a name reused by several groups
  # (the engine collapses it, so this parses the source); \+ expands to the
  # highest participating group; Regexp#=~ against a non-String raises
  # TypeError (nil still answers nil).

  p /(?<a>x)(?<b>y)/.named_captures
  p /(?<a>x)(?<a>z)/.named_captures
  p /(?<a>x)(?<a>z)/.names
  p "ab".sub(/(a)(b)?/, '\+')
  p "a.".sub(/(a)(b)?/, '\+')
  p "1a 2. 3c".gsub(/(\d)([a-z])?/, '<\+>')
  r = (begin; /p/ =~ 5; rescue TypeError => e; "TE: " + e.message; end); p r
  p(/l/ =~ "hello")
  p(/z/ =~ "hello")
end

part "named captures symbolize" do
  # named_captures(symbolize_names: false) asks for the string keys the
  # no-argument form gives. The argument was ignored -- any argument meant
  # symbolize -- and the keys came back as symbols.
  m = "2024-01".match(/(?<y>\d+)-(?<mo>\d+)/)
  p m.named_captures(symbolize_names: false)
  p m.named_captures(symbolize_names: true)
  p m.named_captures
end

part "names meta" do
  # MatchData#string (the match subject), Regexp#names, and
  # Regexp#named_captures ({name => [group indices]}, duplicate names
  # collecting), on literal and variable receivers.
  m = /(?<y>\d+)-(?<m>\d+)/.match("2026-07")
  p m.string
  p /(?<a>x)(?<b>y)/.names
  p /(?<a>x)(?<b>y)/.named_captures
  p /(?<a>x)(?<a>z)/.named_captures
  p /nogroups/.names
  p /nogroups/.named_captures
  re = /(?<w>\w+)/
  p re.names
end

part "nil match op variable" do
  # NilClass#=~ is always nil and nil !~ re is always true, including when the
  # nil is held in a variable (poly receiver path).
  n = nil
  p(n =~ /x/)
  p(n !~ /x/)
  m = nil
  p(m !~ /abc/)
end

part "not match op" do
  # `str !~ /pattern/` returns true when no match and false when there is
  # a match: `!~` is the negation of `=~`.

  puts "hello" !~ /xyz/
  puts "hello" !~ /llo/
  puts "abc 123" !~ /\d+/
  puts "abc" !~ /\d+/
end

part "not match operator negates from both receivers" do
  puts("hello" !~ /xyz/)
  puts("hello" !~ /l+/)
  puts(/xyz/ !~ "hello")
end

part "regex atomic group" do
  p("aaa".match(/(?>a+)a/))
  p("aaa".match?(/(?>a+)a/))
  p("aaa".match(/a++a/))
  p("aaab".match(/(?>a+)b/)[0])
  p("aaab".match(/a++b/)[0])
  p("aaab" =~ /a*+b/)
  p("abcd".match(/(?>\w+)/)[0])
  p("aaa".match(/a?+a/))
  p("foo bar".match(/(?>\w+)\s(\w+)/)[1])
  p("aaa".scan(/(?>a)/).length)
  p("2026-08-10".match(/(?>\d++)-(\d+)/)[1])
end

part "regex gpos subexp" do
  p("foo".match(/\Gfoo/))
  p("abcabc".match(/(?<x>abc)\g<x>/))
  p("xfoo".match(/\Gfoo/))
  p("abcabc".match(/(?<x>abc)\g<x>/)[1])
  p("aaa".scan(/\Ga/).length)
  p("abcabcabc".match(/(abc)\g<1>\g<1>/)[0])
end

part "regex match nonstring" do
  # `Regexp#=~` (and match?/===) with a non-String operand raises
  # TypeError, as in CRuby.
  x = 5
  begin
    if /p/ =~ x
      puts "matched"
    else
      puts "no match"
    end
    puts "NO RAISE"
  rescue TypeError => e
    puts "TE: " + e.message
  end

  # A real String operand still matches and returns the offset (or nil).
  puts(/l/ =~ "hello")
  p(/zz/ =~ "hello")
end

part "regex negated shorthand toplevel" do
  # Top-level \D \W \S must match the complement set (not double-negate).
  p("5" =~ /\D/); p("x" =~ /\D/)
  p("a" =~ /\W/); p(" " =~ /\W/)
  p("x" =~ /\S/); p(" " =~ /\S/)
  # Non-negated and bracket forms unchanged.
  p("5" =~ /\d/); p("x" =~ /\d/)
  p("a" =~ /\w/); p(" " =~ /\w/)
  p("5" =~ /[\D]/); p("x" =~ /[\D]/)
  p("héllo" =~ /\D/)
end

part "regexp new takes another regexp and copies its source and" do
  p(Regexp.new("a.c") =~ "xabc")
  p Regexp.new("hi", Regexp::IGNORECASE).match?("HI")
  p Regexp.new(/z/i).match?("Z")
  p Regexp.new("a.c").source
end

part "rindex regexp polypoly merge" do
  # String#rindex(Regexp) keys on the rightmost match START (a later-starting
  # shorter match beats an earlier longer one), and a heterogeneous hash
  # absorbs a typed hash through merge!/update.

  p "hello".rindex(/l+/)
  p "aaa".rindex(/a+/)
  p "héllo".rindex(/l+/)
  p "abc".rindex(/x/)
  p "banana".rindex(/an/)

  h = { 1 => "a", :b => 2 }
  h.merge!({ "c" => 3.5 })
  p h
  h.update({ d: 4 }, { 5 => "e" })
  p h
end

part "scan with a block yields matches and returns the receiver" do
  # The block form yields each match (a String, or an Array of groups) and
  # returns the RECEIVER, not the array of matches.

  out = []
  r = "hello world".scan(/\w+/) { |w| out << w.upcase }
  p out
  p r
  pairs = []
  "a1b2".scan(/([a-z])(\d)/) { |l, d| pairs << [l, d] }
  p pairs
end

part "scan with a string pattern matches literally" do
  # A String pattern is a literal (no metacharacters), matches
  # non-overlapping, and an empty pattern matches at every character
  # boundary. The block form yields each match and returns the receiver.

  p "MixedCase".scan("e")
  p "aaaa".scan("aa")
  p "abc".scan("z")
  p "café".scan("")
  matches = []
  returned = "banana".scan("an") { |m| matches << m.upcase }
  p matches
  p returned == "banana"
end

part "scan without and with capture groups" do
  puts "one two three".scan(/\w+/)
  puts "---"
  puts "a1b2c3".scan(/([a-z])(\d)/)
end

part "source is the pattern as written and options is the flag" do
  # Regexp#source returns the original pattern string;
  # #options returns the CRuby flag bitmask (1=IGNORECASE, 2=EXTENDED,
  # 4=MULTILINE).
  # Another example covers named_captures.
  puts /hello/.source
  puts /hello/i.options
  puts /hello/.options
  puts /world/m.options
  puts /pat/x.options
end

part "str match position" do
  # String#match and String#match? with position argument
  # The position is a codepoint index (not byte offset) that limits
  # where the regex search starts.

  # match? with position
  puts "hello".match?(/h/, 1)
  puts "hello".match?(/e/, 1)
  puts "hello".match?(/o/, -1)
  puts "hello".match?(/h/, 0)
  puts "hello".match?(/z/, 0)

  # match with position
  r = "hello".match(/h/, 1); puts r == nil ? "nil" : r[0]
  r = "hello".match(/e/, 1); puts r == nil ? "nil" : r[0]
  r = "hello".match(/o/, -1); puts r == nil ? "nil" : r[0]
end

part "string index regex" do
  # String#index with a Regexp argument returns the first match position
  # (Integer) or nil on no match, like the string-argument form.
  p("hello".index(/l/))
  p("hello".index(/z/))
  p("hello world".index(/o/))
  p("hello world".index(/\w+/))
  p("hello".index("l"))
  p("abcabc".index(/c/))
end

part "string match operator returns char index or nil" do
  puts("hello world" =~ /world/)
  puts("hello world" =~ /xyz/)
  puts("hello" =~ /l+/)
end

part "string match position argument" do
  # `String#match(pattern, pos)` starts the search at pos; zr ignores the
  # second argument and matches from 0. `#match?` takes the same argument.
  # (Found by the 2026-08-24 probe sweep.)
  p "aXbX".match(/X/, 2).begin(0)
  p "aXbX".match?(/X/, 2)
  p "aXbX".match(/a/, 2)
end

part "string scan literal" do
  # String#scan accepts a String pattern in both its value and block forms.
  p "MixedCase".scan("e")
  p "aaaa".scan("aa")
  p "abc".scan("z")

  pattern = "an"
  p "banana".scan(pattern)

  # An empty pattern matches at every character boundary, including both ends.
  p "abc".scan("")
  p "caf\u00e9".scan("")

  # Exercise the statement-form iterator lowering.
  statement_matches = []
  "cababa".scan("ba") { |match| statement_matches << match }
  p statement_matches

  matches = []
  source = "banana"
  returned = source.scan(pattern) { |match| matches << match.upcase }
  p matches
  p returned == source
end

part "succ kind flip carry and match block" do
  # succ carries across a separator only when the alnum kind is preserved
  # ("1.9"->"2.0") and otherwise inserts ("a-9"->"a-10"); String#match with a
  # block yields the MatchData and answers the block value (nil on a miss).

  p "1.9".succ
  p "a-9".succ
  p "zz9".succ
  p "Az9".succ
  p "foobar".match(/(o+)/) { |m| m[1].upcase }
  p "foobar".match(/xyz/) { |m| m[1] }
  p("count=42".match(/(\d+)/) { |m| m[1].to_i * 2 })
end

part "two alternatives may share a capture name and named" do
  p(/(?<a>x)|(?<a>y)/.names)
  p("y".match(/(?<a>x)|(?<a>y)/).names)
  p(/(?<a>x)|(?<a>y)/.named_captures)
  p("y".match(/(?<a>x)|(?<a>y)/)[:a])
  p(/(?<a>x)(?<b>y)/.names)
end
