# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a sub or gsub result reports the bytes written not the" do
  # Regex String#sub / #gsub build into an over-allocated buffer; the
  # result's stored byte length must reflect the bytes actually written,
  # not the buffer's slack. Without the fix, #length returned the padded
  # capacity and inspect/p showed trailing NUL bytes. Exercise the paths
  # that read the metadata length (p / #length), which strlen-based
  # operations like puts would otherwise hide.
  p "hello".gsub(/l/, "L")
  p "hello".gsub(/l/, "L").length
  p "hello world".gsub(/o/, "0")
  p "hello world".gsub(/o/, "0").length
  p "hello".sub(/l/, "L")
  p "hello".sub(/l/, "L").length
  p "aaa".gsub(/a/, "bb")
  p "aaa".gsub(/a/, "bb").length
  # Backreference expansion still lands at the right length.
  p "FontName Times".gsub(/(\w+) (\w+)/, '\2 \1')
  p "abcabc".gsub(/b/, "").length
end

part "a sub or gsub result that outgrows the initial buffer" do
  # When a regex sub / gsub / scrub result grows past the initial buffer
  # capacity, the buffer must be grown on a real malloc base. Each input below
  # produces output larger than its starting capacity.

  # gsub: 50 'a' -> 50 * "zzzz" = 200 bytes (cap starts ~180).
  g = ("a" * 50).gsub(/a/, "zzzz")
  p g.length
  p g[0, 8]

  # sub with a backreference that repeats the whole match: 100 -> 200.
  s = ("x" * 100).sub(/x+/, '\0\0')
  p s.length

  # gsub(regex, hash) with replacement longer than the match.
  h = { "a" => "zzzzz" }
  gh = ("a" * 40).gsub(/a/, h)
  p gh.length

  # scrub: 100 invalid bytes, each replaced by a 5-char string -> 500.
  sc = ("\xFF" * 100).scrub("XXXXX")
  p sc.length
  p sc == "X" * 500
end

part "gsub and sub block forms" do
  # The block body is a literal replacement (not `m.upcase`) since a
  # block parameter's static type is always `Poly` (this codebase's own
  # established rule -- params are never inferred from call sites), and
  # `String#upcase` itself isn't implemented as a builtin method yet, a
  # separate, pre-existing, unrelated gap this test isn't about.

  puts "hello".gsub(/l/) { |m| "L" }
  puts "hello".sub(/l/) { "L" }
end

part "gsub and sub with a string replacement including numbered" do
  puts "hello world".gsub(/o/, "0")
  puts "hello world".sub(/o/, "0")
  puts "John Smith".gsub(/(\w+) (\w+)/, '\2 \1')
end

part "gsub sub block" do
  # Block-form String#gsub / #sub: the block receives each match and
  # returns its replacement. The result has no trailing NUL bytes: its
  # length is the content length.
  p "abc".gsub(/[ac]/) { |m| m.upcase }
  p "hello world".gsub(/o/) { |m| "0" }
  p "aaa".gsub(/a/) { |m| m + m }
  p "abc".sub(/b/) { |m| m.upcase }
  p "x y z".gsub(/\s/) { |m| "_" }
  p "no match here".gsub(/z+/) { |m| "!" }

  # Replacement much larger than input forces the buffer to grow
  # (realloc must operate on a plain malloc'd buffer, not a string alloc).
  p ("a" * 100).gsub(/a/) { |m| "XYZ" }
end

part "regex local gsub split" do
  # A regex held in a local (notably an interpolated /.../ built at runtime)
  # must dispatch gsub/sub/split to the compiled-pattern overloads, not the
  # string-pattern ones.
  re = /#{"(.)" * 3}/
  p "ABCabc".gsub(re, '\1')
  p "ABCabc".sub(re, '<\1>')
  comma = /#{","}/
  p "a,b,c".split(comma)
  p "a,b,c,d".split(comma, 2)
  ws = /\s+/
  p "x  y   z".split(ws)
  vowel = /[aeiou]/
  p "hello world".gsub(vowel, "*")
end

part "regex sub backref" do
  # sub / gsub expand `\1`..`\9` and `\&` backreferences
  # in the replacement string.
  puts "hello world".sub(/(\w+)/, '\1_up')
  puts "hello world".gsub(/(\w+)/, '\1!')
  puts "abc".sub(/b/, '[\&]')
  # Swap two captured groups via \2\1.
  puts "foo:bar".sub(/(\w+):(\w+)/, '\2:\1')
  # `\\` is a literal backslash, not a backref.
  puts "x".sub(/x/, '\\')
  # Numeric backref beyond captured groups stays empty.
  puts "ab".sub(/(a)(b)/, '\1-\2-\3')
end

part "ruby s e lowers to x1b and source still shows the e that" do
  # Ruby's `\e` (ESC) is not an escape every regex engine knows; it must be
  # translated to `\x1b`, and `#source` still shows the original `\e`.

  re = /\e\[[0-9;]*m/
  puts "\e[31mRED\e[0m".gsub(re, "")
  puts re.source
end

part "string gsub block" do
  # gsub / sub with a block -- block receives the
  # matched substring and its return value is the replacement.
  puts "hello".gsub(/./) { |c| c.upcase }
  puts "hello world".gsub(/\w+/) { |w| w.length.to_s }
  puts "abc".sub(/b/) { |c| c.upcase }
  # Block return is concatenated verbatim — backref expansion
  # does not run on block returns (Ruby semantics).
  puts "ab".gsub(/(a)(b)/) { |m| "[" + m + "]" }
end

part "string sub hash replacement" do
  # sub / gsub with a hash replacement argument.
  # The hash's matched-substring value is the replacement; missing
  # keys substitute with the empty string (CRuby semantics).
  puts "hello".sub(/l/, "l" => "X")
  puts "foo bar baz".sub(/\w+/, "foo" => "XXX")
  puts "hello".sub("l", "l" => "X")
  # gsub form.
  puts "hello".gsub(/l/, "l" => "X")
end

part "sub hash default" do
  # A Hash replacement in #sub/#gsub answers its default for a key it does not
  # have, not always the empty string.
  h = Hash.new("?")
  h["e"] = "3"
  p "hello".sub(/l/, h)
  p "hello".sub(/e/, h)
  p "hello".gsub(/l/, h)
  g = { "e" => "3" }
  p "hello".sub(/l/, g)
  p "hello".sub(/e/, g)
end

part "sub prematch backref" do
  # The replacement backreferences for the text around the match: \` is what
  # came before it and \' what comes after. Neither was expanded, so both were
  # copied through as the literal two characters.
  p "hello".sub(/l/, '\`')
  p "hello".sub(/l/, "\\'")
  p "hello".gsub(/l/, '\`')
  p "hello".sub(/l/, '[\`|\0|\']')
  p "hello".sub(/l/, '\0')
  p "hello".sub(/(l)(o)/, '\2\1')
end
