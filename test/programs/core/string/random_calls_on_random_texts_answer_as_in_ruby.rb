# Methods of String, Regexp and MatchData on random texts, patterns and
# arguments. It prints a checksum of all answers for each method, which holds
# the values, their encodings, the receiver afterwards, the errors and `$~`.
#
# With the name of a method as its argument, the program prints each call of
# that method, so that two runs can be compared line by line.

RANDOM = Random.new(41)
ROUNDS = 70

class Text < String; end

LONG = "lorem ipsum dolor sit amet, consectetur 0123456789 adipiscing elit\n" * 8
WIDE = "Größe überall, naïve café – 12,5 € ¡olé! 日本語テキスト\n" * 6
TEXTS = ["", "a", "abc", "aaa", "banana", "foo bar  baz", " lead", "trail \t", "a,b,,c,,", "x=1;y=22;z=333", "héllo wörld", "日本語テキスト",
         "a\nb\r\nc\n", "ab\0cd\0", "\\1 \\0", "e\u0301a\u0301", "Straße", "a\xE3\x81", "\xFF\xFEab", "b\x80\x80a", "aé\xC3", "12 abc 34 def 56",
         "key: value, other: thing", "((a)(b))", "aAbBcC", LONG, WIDE, LONG[0, 230], WIDE[3, 180]].map(&:freeze).freeze
ENCODINGS = [Encoding::UTF_8, Encoding::UTF_8, Encoding::BINARY, Encoding::US_ASCII, Encoding::EUC_JP, Encoding::Shift_JIS, Encoding::ISO_8859_1,
             Encoding::UTF_16LE, Encoding::UTF_16BE].freeze
PATTERNS = [/a/, /b+/, /(a)(b)?/, /\w+/, /\s*,\s*/, /(?<k>\w+)\s*[:=]\s*(?<v>\w+)/, //, /$/, /^/, /[aeiou]/i, /(.)(.)?/m, /\d+/, /x*/, /é|ö/, /\p{L}+/,
            /(?<x>a)|(?<x>b)/, /\s+/, /(\d)(\d)(\d)?(\d)?/, /\b/, /(?=b)/, /(?<=a)b/, /\Aa/, /c\z/, /日(本)?/, /[[:space:]]/, /(a|ab)(c|bcd)?(d*)/, /\K/,
            /(l+)o/, /\n/, /(((((((((((((a)))))))))))))/].freeze
PARTS = ["a", "b", "ab", "", " ", ",", "an", "é", "本", "\n", "=", "0", "zz", "\\", "lorem", "\x80", "\xE3", "\r\n", "  "].map(&:freeze).freeze
REPLACEMENTS = ["", "-", "<\\0>", "\\1\\2", "[\\k<k>]", "\\\\", "\\'", "\\`", "é", "\\+", "\\9", "\\&\\&", "XYZ" * 80, "\\", "\xFF".b, "\\0\\"].map(&:freeze).freeze

def one_of(list) = list.sample(random: RANDOM)

def random_text
  text = one_of(TEXTS)
  text += one_of(TEXTS) if RANDOM.rand(4) == 0
  encoding = one_of(ENCODINGS)
  text = case RANDOM.rand(3)
         when 0 then text.dup.force_encoding(encoding)
         when 1 then text.encode(encoding) rescue text.dup
         else text.dup
         end
  text = Text.new(text) if RANDOM.rand(12) == 0
  RANDOM.rand(6) == 0 ? text.freeze : text
end

def random_pattern
  case RANDOM.rand(10)
  when 0..5 then one_of(PATTERNS)
  when 6..8 then one_of(PARTS)
  else one_of(PARTS).dup.force_encoding(one_of(ENCODINGS))
  end
end

# A place in `s`, or one just outside of it.
def place(s) = [0, -1, s.size, -s.size, s.size + 1, RANDOM.rand(s.size + 3) - 1, RANDOM.rand(s.size + 3) - 1].sample(random: RANDOM)

def random_range(s)
  low = RANDOM.rand(8) == 0 ? nil : place(s)
  high = RANDOM.rand(6) == 0 ? nil : place(s)
  RANDOM.rand(2) == 0 ? (low..high) : (low...high)
end

def shown(value)
  case value
  when String then "#{value.inspect}:#{value.encoding}:#{value.valid_encoding?}:#{value.frozen?}:#{value.class}"
  when MatchData then "#{shown(value.to_a)}#{value.byteoffset(0)}#{value.names}#{shown(value.string)}"
  when Array then "[#{value.map { shown(it) }.join(", ")}]"
  else value.inspect
  end
end

def state = $~ ? "#{shown($~)} #{shown([$1, $2, $&, $+])} #{$`.bytesize} #{$'.bytesize}" : "nil"

# What a block answers for a match. It can match too, and can keep the match.
KEPT = []
def answer(found)
  KEPT << $~ if RANDOM.rand(20) == 0
  case RANDOM.rand(8)
  when 0 then ""
  when 1 then $1.to_s
  when 2 then "inner " + "abab".gsub(/a/) { $~.pre_match + "." }
  when 3 then "x" =~ /y/; "n"
  when 4 then $~ ? $~.pre_match[-3..].to_s : "none"
  else found.to_s
  end
rescue ArgumentError, Encoding::CompatibilityError
  "E"
end

# A walk whose block changes the text at first, and leaves at some point.
def walk(s, name)
  seen = []
  s.send(name) do |part|
    seen << part
    s << "z" if !s.frozen? && seen.size < 3
    break if seen.size > 90
  end
  [seen, s]
end

CALLS = {
  "sub" => ->(s, re) { s.sub(re, one_of(REPLACEMENTS)) }, "sub block" => ->(s, re) { s.sub(re) { answer(it) } },
  "sub!" => ->(s, re) { [s.sub!(re, one_of(REPLACEMENTS)), s] }, "gsub" => ->(s, re) { s.gsub(re, one_of(REPLACEMENTS)) },
  "gsub block" => ->(s, re) { s.gsub(re) { answer(it) } }, "gsub!" => ->(s, re) { [s.gsub!(re, one_of(REPLACEMENTS)), s] },
  "gsub! block" => ->(s, re) { [s.gsub!(re) { answer(it) }, s] }, "gsub Hash" => ->(s, re) { s.gsub(re, "a" => "1", "b" => "2", "é" => "E", "" => "_") },
  "gsub Enumerator" => ->(s, re) { s.gsub(re).with_index { |_, i| i.to_s } }, "scan" => ->(s, re) { s.scan(re) },
  "scan block" => ->(s, re) { [].tap { |seen| s.scan(re) { |found| seen << found << $~.begin(0) } } }, "split" => ->(s, re) { s.split(re) },
  "split limit" => ->(s, re) { s.split(re, RANDOM.rand(6) - 2) }, "split block" => ->(s, re) { [].tap { |seen| s.split(re, RANDOM.rand(5) - 1) { seen << it } } },
  "partition" => ->(s, re) { [s.partition(re), s.rpartition(re)] }, "index" => ->(s, re) { s.index(re, place(s)) }, "rindex" => ->(s, re) { s.rindex(re, place(s)) },
  "byteindex" => ->(s, re) { s.byteindex(re, place(s)) }, "byterindex" => ->(s, re) { s.byterindex(re, place(s)) }, "match" => ->(s, re) { s.match(re, place(s)) },
  "match?" => ->(s, re) { s.match?(re, place(s)) }, "=~" => ->(s, re) { re.is_a?(Regexp) ? s =~ re : re === s }, "start_with?" => ->(s, re) { s.start_with?("zz", re, "a") },
  "end_with?" => ->(s, _) { s.end_with?(one_of(PARTS), one_of(PARTS)) }, "[]" => ->(s, re) { [s[place(s)], s[place(s), RANDOM.rand(5) - 1], s[one_of(PARTS)], s[re]] },
  "[] group" => ->(s, re) { s[re, RANDOM.rand(4) - 1] }, "[] Range" => ->(s, _) { s[random_range(s)] }, "[]= place" => ->(s, _) { s[place(s)] = one_of(REPLACEMENTS); s },
  "[]= count" => ->(s, _) { s[place(s), place(s)] = one_of(PARTS); s }, "[]= Range" => ->(s, _) { s[random_range(s)] = one_of(REPLACEMENTS); s },
  "[]= text" => ->(s, _) { s[one_of(PARTS)] = one_of(REPLACEMENTS); s }, "[]= pattern" => ->(s, re) { s[re] = one_of(PARTS); s },
  "[]= group" => ->(s, re) { s[re, RANDOM.rand(3) - 1] = one_of(PARTS); s }, "slice! pattern" => ->(s, re) { [s.slice!(re), s] },
  "slice! group" => ->(s, re) { [s.slice!(re, RANDOM.rand(3)), s] }, "slice!" => ->(s, _) { [s.slice!(place(s)), s.slice!(one_of(PARTS)), s] },
  "slice! count" => ->(s, _) { [s.slice!(place(s), RANDOM.rand(4)), s] }, "slice! Range" => ->(s, _) { [s.slice!(random_range(s)), s] },
  "byteslice" => ->(s, _) { [s.byteslice(place(s), RANDOM.rand(9) - 1), s.byteslice(random_range(s))] },
  "bytesplice" => ->(s, _) { s.bytesplice(random_range(s), one_of(REPLACEMENTS)); s }, "insert" => ->(s, _) { s.insert(place(s), one_of(REPLACEMENTS)) },
  "prepend" => ->(s, _) { s.prepend(one_of(PARTS), one_of(PARTS)) }, "delete_prefix" => ->(s, _) { [s.delete_prefix(one_of(PARTS)), s.delete_suffix(one_of(PARTS))] },
  "chomp" => ->(s, _) { [s.chomp, s.chomp(one_of(PARTS)), s.chop, s.chomp!, s] }, "strip" => ->(s, _) { [s.strip, s.lstrip, s.rstrip, s.strip!, s] },
  "lines" => ->(s, _) { [s.lines, s.each_line(chomp: true).to_a, s.lines(one_of(PARTS))] }, "chars" => ->(s, _) { [s.chars, s.bytes, s.codepoints] },
  "each_char" => ->(s, _) { walk(s, :each_char) }, "each_byte" => ->(s, _) { walk(s, :each_byte) }, "each_codepoint" => ->(s, _) { walk(s, :each_codepoint) },
  "copies" => ->(s, _) { d = s.dup << "x"; t = s[place(s)..]&.<<("tail"); f = String.new(s).freeze; s << "!"; [s, d, t, f] },
  "tr" => ->(s, _) { [s.tr("a-c", "x"), s.squeeze, s.count("a-m"), s.delete("aeiou")] }, "scrub" => ->(s, _) { [s.scrub("?"), s.reverse, s.succ] }
}.freeze

chosen = ARGV.first
CALLS.each do |name, call|
  sum = 0
  ROUNDS.times do
    text = random_text
    pattern = random_pattern
    line = "#{shown(text)} #{pattern.inspect}"
    line << begin
      " => #{shown(call.call(text, pattern))} ~ #{state}"
    rescue ArgumentError, IndexError, TypeError, RangeError, RuntimeError, RegexpError, Encoding::CompatibilityError => e
      " => #{e.class}: #{e.message.b.inspect}"
    end
    puts line if name == chosen
    sum = (sum * 31 + line.sum(48)) % (1 << 48)
  end
  puts "#{name}: #{sum.to_s(36)}"
end
puts KEPT.map { shown(it) }.join.sum(48).to_s(36)
