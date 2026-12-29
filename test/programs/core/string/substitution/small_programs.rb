# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a backslash in a tr or count character set escapes the" do
  # A backslash in a tr/count/delete/squeeze character set escapes the next
  # character, so "a\\-b" holds the three members a, - and b rather than the
  # range a..b. The set parser had no escape at all.
  p "a-b".tr("a\\-b", "*")
  p "a-b".count("a\\-b")
  p "a-b".delete("a\\-b")
  p "abc".tr("a-c", "x")
  p "a-b".tr("-", "_")
  p "a\\b".count("\\\\")
  p "abc".count("a-c")
  p "hello".delete("l")
  p "hello".squeeze("l")
  p "hello".tr("el", "ip")
end

part "a blockless gsub is an enumerator and each line takes any" do
  # Blockless String#gsub(/re/) is an Enumerator over the matches, and
  # each_line(sep) / lines(sep) split on an arbitrary separator (kept on
  # each segment) like CRuby.
  p "aaa".gsub(/a/).to_a
  p "a1b2".gsub(/\d/).to_a
  p "1-2-3".each_line("-").to_a
  p "1-2-3".lines("-")
  e = "x,y".each_line(",")
  p e.to_a
end

part "a character repeated in tr s from takes its last" do
  # A char repeated in `from` takes its LAST corresponding `to` char
  # (CRuby's rule), not the FIRST one.

  p "a___b".tr("___", ".+-")
  p "abcaa".tr("aa", "xy")
  p "abcd".tr("abc", "x")
end

part "squeeze shrinks the header so length and bytes report what" do
  # String#squeeze gives a string whose length and bytes show the
  # size after the squeeze, not the size before it.
  s = "aaabbbccc"
  result = s.squeeze
  puts result.length
  puts result.bytes.inspect
  puts result.inspect

  # The result has no trailing bytes past the squeezed text.
  puts "xxxxx".squeeze.length
  puts "xxxxx".squeeze
end

part "str delete count negation" do
  # String#delete and String#count with ^-negated charset
  # ^ at the start inverts the charset meaning.

  # delete: normal charset
  puts "hello".delete("l").inspect
  # delete: negated charset
  puts "hello".delete("^l").inspect

  # count: normal charset
  puts "hello".count("l")
  # count: negated charset
  puts "hello".count("^l")

  # a lone "^" is the literal caret, not negation
  puts "a^b^c".delete("^").inspect
  puts "a^b^c".count("^")
end

part "str squeeze arg" do
  # String#squeeze with charset argument
  # The argument restricts which characters get squeezed.
  # "a" squeezes only 'a', "^a" squeezes everything except 'a'.

  # no-arg squeeze (all consecutive)
  puts "aaabbbccc".squeeze.inspect
  # single char
  puts "aaabbbccc".squeeze("a").inspect
  # multiple chars
  puts "aaabbbccc".squeeze("ab").inspect
  # range
  puts "aaabbbccc".squeeze("a-c").inspect
  # negated set
  puts "aaabbbccc".squeeze("^a").inspect
  # no change case
  puts "abc".squeeze("a").inspect
  # a lone "^" is the literal caret, not a negation
  puts "aaa^^^bbb".squeeze("^").inspect
end

part "str tr negation" do
  # String#tr / tr_s with ^-negation in from-set
  # ^ at the start of from-set inverts which chars get translated.

  # tr with ^-negation
  puts "abc".tr("^a", "x").inspect
  puts "hello".tr("^aeiou", ".").inspect
  # tr without negation (positional mapping)
  puts "hello".tr("el", "ip").inspect
  # tr_s with ^-negation
  puts "hello".tr_s("^aeiou", ".").inspect
end

part "tr answers nil when nothing moved and the receiver when" do
  p (+"Hello").tr!("l", "l")
  p (+"Hello").tr!("z", "y")
  p (+"Hello").tr!("l", "L")
end

part "tr squeeze negation split block and chomp paragraph" do
  # `^`-negated tr/squeeze sets, split's block form (yields fields, returns
  # the receiver), and chomp("") paragraph mode.

  p "abc".tr("^a", "x")
  p "hello".tr("^aeiou", ".")
  p "aaabbbccc".squeeze("^a")
  p "aaa^^^bbb".squeeze("^")
  r = []
  "a,b,c".split(",") { |p| r << p.upcase }
  p r
  acc = 0
  ret = "aa-bbb-c".split("-") { |p| acc += p.length }
  p acc
  p ret.equal?("aa-bbb-c".dup) == false && ret == "aa-bbb-c"
  p "hello\r\n\r\n".chomp("")
  p "hello\r".chomp("")
end
