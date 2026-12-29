# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a pattern interpolates into a string as its flags source" do
  # A Regexp interpolates into a string as its to_s ("(?-mix:abc)" form),
  # both as a literal and through a variable.
  r = /abc/x
  p "v: #{r}"
  p "w: #{/abc/}"
  puts "x: #{/a.c/im}"
end

part "a pattern is never equal to a string a number or nil" do
  a001 = /ab/
  p(a001 == "ab")
  p(a001 == 5)
  p(a001.eql?("ab"))
  p(a001.eql?(nil))
  p(a001 != "ab")
  p(a001 == nil)
  p(a001 == /ab/)
end

part "a pattern key is found by its source and flags never by" do
  # A Regexp is keyed by its SOURCE and flags, which is ruby's own
  # `Regexp#eql?`/`#hash` rule: `/a/` written twice is one Hash key, `/a/` and
  # `/a/i` are two. Two equal literals have the same `#hash`.

  h = { /re/ => "y", /re/i => "i", /re/m => "m", /other/ => "o" }
  p h[/re/], h[/re/i], h[/re/m], h[/other/], h[/nope/]
  p h.size
  p(/a/.hash == /a/.hash)
  p(/a/.hash == /a/i.hash)
  p(/a/.eql?(/a/))
  p Regexp.new("a").hash == /a/.hash
  p({ /x/ => 1 } == { /x/ => 1 })
  p [/a/, /a/, /b/].uniq
  p({ /a/ => 1 }.key?(/a/))
end

part "ab and ab i hash apart so they take two slots in a hash" do
  # Regexp#hash covers the flags: /ab/ and /ab/i are not eql?, so they must not
  # collide as Hash keys.
  p(/ab/.hash == /ab/i.hash)
  p(/ab/.hash == /ab/.hash)
  p(/ab/.eql?(/ab/i))
  p(/ab/.eql?(/ab/))
  h = { /ab/ => 1 }
  h[/ab/i] = 2
  p h.size
  p h[/ab/]
  p h[/ab/i]
end

part "an unknown character property raises regexperror on one" do
  # An unknown character property raises RegexpError with ruby's one-line
  # message ("invalid character property name {Nope}: /\p{Nope}/"); zr
  # leaks the regex engine's own multi-line rendering. The unclosed-paren
  # and bad-quantifier messages already match. (Found by the 2026-08-24
  # probe sweep.)
  begin
    Regexp.new("\\p{Nope}")
  rescue RegexpError => e
    puts e.message
  end
end

part "equality covers the flags so ab and ab i are two patterns" do
  # Regexp equality is source AND options: /ab/ and /ab/i are different patterns.
  # Only the source was compared, so every flag variant of a pattern was equal to
  # it. #eql? is value equality too (only #equal? is identity), and it was
  # answering from a pointer comparison.
  p(/ab/ == /ab/i)
  p(/ab/ == /ab/m)
  a = /ab/
  b = /ab/x
  p(a == b)
  p(/ab/.eql?(/ab/i))
  p(/ab/ == /ab/)
  p(/ab/.eql?(/ab/))
  p(/ab/i == /ab/i)
  p(/ab/i.eql?(/ab/i))
  p(/ab/ != /ab/i)
  p(/ab/ != /ab/)
  p(/ab/ == /cd/)
  p(/ab/im == /ab/mi)
end

part "interpolated regexp literal shares the enclosing scope" do
  word = "wor"
  r = /#{word}ld/
  puts r.match?("world")
  puts r.source
end

part "invalid interpolated pattern raises a catchable regexp" do
  # A STATIC (non-interpolated) invalid pattern is a real, uncatchable
  # `SyntaxError` at parse time in real Ruby -- zr defers that
  # check to construction time uniformly (a documented, narrower-timing
  # approximation, see `hir::HirNode::RegexpLit`'s docs), so only the
  # INTERPOLATED case (genuinely runtime-only in real Ruby too) is
  # oracle-verified here as a rescuable exception.

  bad = "("
  begin
    r = /#{bad}/
    puts "no error"
  rescue RegexpError => e
    puts "regexp error"
  end
end

part "matchdata constant" do
  # `MatchData` names a class every match already answers to #class, but the
  # constant itself was not registered and reading it raised NameError.
  p MatchData
  p MatchData.name
  p "ab".match(/a/).class
  p("ab".match(/a/).is_a?(MatchData))
  p MatchData.to_s
end

part "matchdata frozen query" do
  m001 = "hello".match(/l+/)
  p m001.frozen?
  p m001.to_a.frozen?
  p m001.string.frozen?
end

part "matchdata values at range" do
  # MatchData#values_at takes a Range, selecting a run of groups the way
  # Array#values_at does. The Range went into the group-index slot as a struct,
  # so the C did not compile.
  m = "hello".match(/(l)(l)(o)/)
  p m.values_at(1..2)
  p m.values_at(0)
  p m.values_at(1,3)
  p m.values_at(1...3)
  p m.values_at(1..9)
end

part "posix bracket validation and regexp error messages" do
  # An unknown POSIX class name is a RegexpError (invalid POSIX bracket type),
  # while valid ones compile; an unterminated char class reports onig's own
  # wording -- "premature end of char-class", not the engine's raw multiline
  # parse error and not a paraphrase of it.

  p "Hi 12".scan(/[[:alpha:]]+/)
  r = (begin; Regexp.new("[[:bogus:]]"); "ok"; rescue RegexpError => e; e.message; end); p r
  r2 = (begin; Regexp.new("[invalid"); "ok"; rescue RegexpError => e; e.message; end); p r2
  p Regexp.new("hello").match?("say hello")
end

part "regex hex shorthand" do
  # Regex hex-digit shorthands \h ([0-9a-fA-F]) and \H (its negation).
  p("deadbeef" =~ /\A\h+\z/)
  p("ab"       =~ /\H/)
  p("xyz"      =~ /\h/)
  p("12ab"     =~ /\H/)
  p("g"        =~ /\h/)
  p("g"        =~ /\H/)
  p("a1F"      =~ /\h+/)
  p("z" =~ /[\h]/)
  p("a" =~ /[\h]/)
  p("a" =~ /[\H]/)
  p("z" =~ /[\H]/)
  p("X9k" =~ /[^\h]/)
end

part "regexp compile and regexp new take a regexp and copy its" do
  p(Regexp.compile(/ab/i).source)
  p(Regexp.compile(/ab/i).options)
  p(Regexp.compile("cd").source)
  p(Regexp.new(/ab/i).source)
  p(Regexp.compile(/ab/i) =~ "AB")
end

part "regexp escape regexp options complex rect and range" do
  p Regexp.escape("a.b*c")
  p Regexp.quote("1+1")
  p(/abc/i.options)
  p(/abc/m.options)
  p(/abc/.options)
  p Complex.rect(3, 4)
  p Complex.rectangular(3)
  p((1..10).bsearch { |x| x >= 4 })
  p((1..100).bsearch { |x| x >= 40 })
  p((1..10).bsearch { |x| x >= 40 })
end

part "regexp escape writes a control character as its letter" do
  # Regexp.escape renders a control character as its LETTER form -- a backslash
  # and an 'n' -- where a backslash followed by the real newline came out.
  p(Regexp.escape("a\nb"))
  p(Regexp.escape("a\tb"))
  p(Regexp.quote("a\rb"))
  p(Regexp.escape("a b"))
  p(Regexp.escape("a.b"))
  p(Regexp.escape("a\fb"))
  p(Regexp.escape("a\vb"))
  p(Regexp.escape("a*b+c"))
  p("x" =~ Regexp.new(Regexp.escape("x")))
end

part "regexp last match 1 and 2 give the groups of the last" do
  "abc123" =~ /([a-z]+)(\d+)/
  p Regexp.last_match(1)
  p Regexp.last_match(2)
end

part "regexp last match takes a variable index and answers nil" do
  # Regexp.last_match(n) returns the n-th capture group of the most
  # recent match (n==0 is the whole match), or nil when the group is
  # out of range / didn't participate. Before, the call resolved to the
  # NoMethodError gate and emitted 0.

  "johndoe@example.com".match(/(\w+)@(\w+)/)
  puts Regexp.last_match(0)   # whole match
  puts Regexp.last_match(1)   # first group
  puts Regexp.last_match(2)   # second group

  # Variable index
  i = 1
  puts Regexp.last_match(i)

  # Out-of-range group -> nil
  p Regexp.last_match(7)

  # A group that didn't participate -> nil
  "abc".match(/(x)|(abc)/)
  p Regexp.last_match(1)
  puts Regexp.last_match(2)
end

part "regexp new and an equal literal are eql and share a hash" do
  a001 = Regexp.new("ab")
  p(a001 == /ab/)
  p(a001.eql?(/ab/))
  p(a001.hash == /ab/.hash)
  h001 = { /ab/ => 1 }
  p h001[a001]
end

part "regexp new raises a catchable regexperror and the program" do
  # A bad `Regexp.new("...")` raises a catchable RegexpError, and the
  # program runs on after the rescue.
  begin
    r = Regexp.new("[invalid")
    puts "no error raised"
  rescue => e
    puts "caught: " + e.class.to_s + ": " + e.message
  end
  puts "after rescue"

  # Valid pattern still compiles.
  r2 = Regexp.new("hello")
  puts "world hello".match?(r2)
end

part "source is the pattern text and answers whether the string" do
  puts(/abc/ =~ "xxabcxx")
  r = /foo/
  puts r.source
  puts(r === "foobar")
  puts(r === "baz")
end

part "split named backref rindex and match position" do
  # Empty-pattern split drops the leading zero-width field; \k<name> expands
  # in a replacement (unknown name -> IndexError); rindex/rpartition find the
  # rightmost anchored match start; match? honors a start position.

  p "abc".split(//)
  p "abc".split(//, -1)
  puts "foobar".gsub(/(?<x>o+)/, "[\\k<x>]")
  r = (begin; "x".gsub(/(?<a>x)/, "\\k<y>"); rescue => e; e.class; end)
  p r
  p "hello123world".rindex(/\d+/)
  p "hello123world".rpartition(/\d+/)
  p(/hello/.match?("hello world", 6))
  p(/world/.match?("hello world", 6))
end

part "split with no match returns the whole string unsplit" do
  # Other examples cover the empty-haystack case, where split returns an
  # empty array. `puts []` prints nothing, so this example does not use it.

  puts "abc".split(/x/)
end

part "stage 1 utf 8 source byte length" do
  # Regex coverage — five stages plus literal-form tests. Each section
  # gives its locals names of its own (`re_s1a`, ...).


  # A regex source containing multi-byte UTF-8 chars must reach the
  # runtime with the correct byte length. This section just verifies
  # the binary runs past regex init.
  re_s1a = /[₀₁₂₃₄₅₆₇₈₉]+/
  re_s1b = /\A→\z/
  re_s1c = /[αβγ]/
  puts "ok"
end

part "stage 2 utf 8 character class" do
  # Regex coverage — five stages plus literal-form tests. Each section
  # gives its locals names of its own (`re_s1a`, ...).


  puts(("₁" =~ /[₀-₉]/) ? "ok1" : "fail1")
  puts(("α" =~ /[α-ω]/) ? "ok2" : "fail2")
  puts(("abc₁def" =~ /[₀₁₂₃₄₅₆₇₈₉]+/) ? "ok3" : "fail3")
  puts(("a"  =~ /[^₀-₉]/) ? "ok4" : "fail4")
  puts(("₁" =~ /[^₀-₉]/) ? "fail5" : "ok5")
  puts(("z"  =~ /[a-z₀-₉]/) ? "ok6" : "fail6")
  puts(("₅" =~ /[a-z₀-₉]/) ? "ok7" : "fail7")
  puts(("₁" =~ /[α-ω]/) ? "fail8" : "ok8")
  puts(("a"  =~ /[α-ω]/) ? "fail9" : "ok9")
  m_s2 = "abc₁₂₃def" =~ /[₀-₉]+/
  puts(m_s2 ? "ok10" : "fail10")
  m_s2_index = "abc" =~ /b/
  puts m_s2_index + 10
  if ("abc" =~ /z/) && true
    puts "fail11"
  else
    puts "ok11"
  end
end

part "stage 5 utf 8 quantifier" do
  # Regex coverage — five stages plus literal-form tests. Each section
  # gives its locals names of its own (`re_s1a`, ...).


  puts "abc₁₂def".gsub(/[₀-₉]+/, "N")
  puts "abc₁₂₃def".gsub(/[₀-₉]+/, "N")
  puts "₁abc₂₃def₄₅₆".scan(/[₀-₉]+/).length
  puts "₀₁".match?(/[₀-₉]{2}/) ? "ok2" : "fail2"
  puts "₀".match?(/[₀-₉]{2}/) ? "fail3" : "ok3"
  puts "a₁b₂c".scan(/[a-z₀-₉]+/).length
  puts "₁₂₃".scan(/[₀-₉]/).length
  puts "αβ".match?(/[α-ω]+/) ? "ok7" : "fail7"
end

part "string partition regex and puts" do
  # String#partition with a regex splits at the first match, and
  # `puts <tuple>` with a partition result prints each element.
  puts "hello world".partition(" ")
  puts "hello world".partition(/o/).inspect
  puts "hello,world".partition(",").inspect
  puts "no-sep".partition(",").inspect
end

part "string rpartition regex" do
  # String#rpartition with a regex: the regex form must locate the *last*
  # match by start position: \d+ in "hello123world" matches at 5/6/7, so
  # the rightmost is the single "3" (not "123").
  puts "hello123world".rpartition(/\d+/).inspect
  puts "foo1bar2baz".rpartition(/\d/).inspect
  puts "no digits here".rpartition(/\d+/).inspect
  puts "a.b.c".rpartition(".").inspect
  puts "abc".rpartition("x").inspect
end

part "to s keeps the options a group gives" do
  ["a", "(?i)a", "(?i:a)", "(?mix:a)", "(?-i:a)", "(?i-m:a|b)", "(?i:a)b", "(?i:a", "(?:a)", "(?m-ix:(b))", "a/b", "\n", "(?<n>a)"].each do |source|
    regexp = Regexp.new(source, Regexp::EXTENDED)
    p regexp.to_s, regexp.inspect, Regexp.new(regexp.to_s) == regexp
    p Regexp.new(source).to_s
  rescue RegexpError => e
    puts e.message
  end
  p Regexp.union(/a/i, "b.", /c/mx)
end
