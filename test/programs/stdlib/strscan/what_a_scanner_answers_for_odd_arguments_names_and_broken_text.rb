require "strscan"

# An error is shown with the encoding of its message, and a text with its own
# if that is not UTF-8.
def shown(value)
  case value
  when String then value.encoding == Encoding::UTF_8 ? value.inspect : "#{value.inspect} (#{value.encoding})"
  when Array then "[#{value.map { shown(it) }.join(", ")}]"
  when Hash then "{#{value.map { |k, v| "#{shown(k)} => #{shown(v)}" }.join(", ")}}"
  else value.inspect
  end
end

def t(label)
  puts "#{label}: #{shown(yield)}"
rescue Exception => e
  puts "#{label}: !#{e.class}: #{shown(e.message)}"
end

class ToHash
  def initialize(value) = @value = value
  def to_hash = @value
end

class ToStr
  def initialize(value) = @value = value
  def to_str = @value
end

# The keyword can also come in a Hash of the program, which loses it.
options = { fixed_anchor: true }
t("options") { [StringScanner.new("abc", options).fixed_anchor?, options] }
t("frozen options") { StringScanner.new("abc", { fixed_anchor: true }.freeze).fixed_anchor? }
t("to_hash") { StringScanner.new("abc", ToHash.new({ fixed_anchor: true })).fixed_anchor? }
t("no Hash") { StringScanner.new("abc", ToHash.new(1)).fixed_anchor? }
t("true") { StringScanner.new("abc", true).fixed_anchor? }
t("both") { StringScanner.new("abc", true, fixed_anchor: true) }
t("unknown keyword") { StringScanner.new("abc", foo: 2) }
t("no text") { StringScanner.new }
t("wrong text") { StringScanner.new(1) }
t("three") { StringScanner.new("a", 1, 2) }

fresh = StringScanner.allocate
t("allocated") { [fresh.inspect, fresh.fixed_anchor?, fresh.dup.inspect] }
%i[string pos matched eos? rest getch].each { |name| t("allocated #{name}") { fresh.public_send(name) } }
t("allocated scan") { fresh.scan(/a/) }
t("allocated string=") { [fresh.string = "xyz", fresh.scan(/x/)] }
t("what a setter gives") { [fresh.send(:string=, "ab"), StringScanner.allocate.send(:string=, "c"), fresh.send(:initialize, "de").equal?(fresh)] }

s = StringScanner.new("ab\ncd")
t("inspect") { [s.inspect, s.scan(/ab/), s.inspect, s.scan(/\n/) && s.bol?] }
t("shrunk") { [s.pos = 5, s.bol?, s.string.replace("a"), s.bol?, s.rest, s.pos, s.charpos, s.peek(-1), s.scan(/a/), s.scan("a"), s.getch, s.eos?, s.inspect] }

s = StringScanner.new("test string")
[2.7, -3, 11, 12, -12, 2**64, "a", nil].each { |pos| t("pos = #{pos.inspect}") { [s.pos = pos, s.pos, s.rest] } }
s.reset
[-1, 0, 3, 99, 2**64, "a"].each { |count| t("peek #{count.inspect}") { s.peek(count) } }
t("unscan") { s.unscan }
t("terminate") { [s.terminate.pos, s.scan(/a/), s.scan(//), s.scan_byte, s.peek_byte, s.get_byte, s.getch, s.rest, s.rest_size, s.rest?, s.check(/$/)] }
t("concat") { [s << "tail", s.string, s.scan("tail")] }
t("concat wrong") { s << 1 }
t("concat frozen") { StringScanner.new("a".freeze) << "b" }

s = StringScanner.new("test string")
t("scan names") { [s.scan(/(?<w>\w)(?<w>x)?(\w+)/), s.named_captures, s.named_captures.keys.first.frozen?, s.captures, s.size, s.matched_size, s.post_match] }
[0, 1, 1.9, 2, 3, -1, -4, 99, 2**70, "w", :w, ToStr.new("w"), "zz", :zz, :zé, "é".encode("ISO-8859-1"), "w".encode("UTF-16LE"), "\xFF", nil].each do |index|
  t("[#{index.is_a?(ToStr) ? "to_str" : index.inspect}]") { s[index] }
end
t("values_at") { s.values_at(0, 1, -1, 5) }
t("values_at name") { s.values_at("w") }
t("no match") { [s.scan(/zzz(?<q>.)/), s.named_captures, s[0], s["nope"], s.matched, s.values_at(1), s.captures, s.size, s.pre_match] }

# A step by one character is a match of its own, without groups.
s = StringScanner.new("a1é\u3042b")
t("getch") { [s.getch, s[0], s[1], s.captures, s.size, s.named_captures] }
t("getch name") { s["a"] }
t("integer_at") { [s.getch, s.integer_at(0)] }
t("get_byte") { [s.getch, s.get_byte, s.getch, s.scan(/./)] }
t("binary String") { s.scan("\x81".b) }
t("scan String") { [s.scan("b"), s.scan_until(""), s.scan(""), s.eos?] }
[1, nil, Object].each { |pattern| t("scan #{pattern.inspect}") { s.scan(pattern) } }
t("exist?") { [s.reset, s.exist?("b"), s.exist?(/b/), s.search_full("b", nil, true), s.search_full("b", 1, nil), s.pos].drop(1) }

s = StringScanner.new("12-34ff")
s.scan(/(?<n>\d+)-(\w+)(x)?/)
t("integer_at groups") { [s.integer_at(1), s.integer_at("n")] }
s = StringScanner.new("12-34ff")
s.scan(/(\d+)-(\w+)(x)?/)
t("integer_at base") { [s.integer_at(1), s.integer_at(2, 16), s.integer_at(3), s.integer_at(-1)] }
t("integer_at far") { s.integer_at(4) }
t("integer_at wrong base") { s.integer_at(1, 99) }
t("integer_at no base") { s.integer_at(1, "a") }
t("integer_at name") { s.integer_at("zz") }
t("integer_at none") { s.integer_at }

%w[+ - +12a -0x1fg 0X1f 0x 0xg 1_000 12345678901234567890123].each do |text|
  [10, 16].each { |base| t("scan_integer #{text} #{base}") { scan = StringScanner.new(text); [scan.scan_integer(base: base), scan.pos, scan.matched] } }
end
t("scan_integer base 8") { StringScanner.new("12").scan_integer(base: 8) }
t("scan_integer UTF-16") { StringScanner.new("1".encode("UTF-16LE")).scan_integer }

t("half a character") { scan = StringScanner.new("\xE3\x81"); [scan.getch, scan.pos, scan.getch] }
t("EUC-JP") { scan = StringScanner.new("a\u3042b".encode("EUC-JP")); [scan.pos = 2, scan.scan(/./), scan.scan("b"), scan.getch, scan.scan_until("b"), scan.pos] }
t("other String") { StringScanner.new("a\u3042b".encode("EUC-JP")).scan("é") }
t("other Regexp") { StringScanner.new("a\u3042b".encode("EUC-JP")).scan(/é/) }

t("anchors") do
  [false, true].map do |fixed|
    scan = StringScanner.new("foo bar", fixed_anchor: fixed)
    scan.pos = 4
    [scan.check(/^b/), scan.check(/\Ab/), scan.scan(/b/), scan.pre_match, scan.post_match, scan.scan_until("r"), scan.pre_match, scan.matched]
  end
end
t("\\K") { scan = StringScanner.new("xabc"); [scan.scan_until(/a\Kb/), scan[0], scan.matched, scan.pos, scan.pre_match, scan.post_match] }
t("copy") { scan = StringScanner.new("abcd"); scan.scan(/(a)(b)/); copy = scan.dup; scan.scan(/(c)/); [copy[1], copy[2], copy.pos, scan[1], scan.pos] }
t("copy of no scanner") { StringScanner.new("a").send(:initialize_copy, 1) }
t("dump") { Marshal.dump(StringScanner.new("abc")) }

frozen = StringScanner.new("abc").freeze
t("frozen") { [frozen.getch, frozen.scan("b"), frozen.unscan, frozen.reset, frozen.terminate, frozen.inspect, frozen.frozen?] }
t("frozen string=") { frozen.string = "x" }

t("methods") { StringScanner.instance_methods(false).sort }
t("private methods") { StringScanner.private_instance_methods(false).sort }
t("parameters") { StringScanner.instance_methods(false).sort.map { StringScanner.instance_method(it).parameters } }
