# A copy of a long String, the rest of one, a frozen copy and the text of a
# match can share its bytes. A change of one of them is not seen in another.

require "stringio"

TEXT = "#{"lorem ipsum " * 40}é#{" dolor sit" * 40}  \n"
ASCII = "#{"lorem ipsum " * 40}e#{" dolor sit" * 40}  \n"

def digest(s) = [s.bytesize, s.encoding.to_s[0, 6], s.valid_encoding?, s.sum(32)].join(":")

CHANGES = {
  setbyte: ->(s) { s.setbyte(3, 65) }, setbyte_end: ->(s) { s.setbyte(-1, 65) },
  index_set: ->(s) { s[2] = "XY" }, range_set: ->(s) { s[1..-5] = "XY" }, text_set: ->(s) { s["ipsum"] = "I" },
  pattern_set: ->(s) { s[/(d)olor/, 1] = "D" }, append: ->(s) { s << "more" }, append_code: ->(s) { s << 97 },
  append_self: ->(s) { s << s }, append_bytes: ->(s) { s.append_as_bytes("é", 255) }, concat: ->(s) { s.concat("a", s, "b") },
  prepend: ->(s) { s.prepend("ab") }, insert: ->(s) { s.insert(5, "abc") }, insert_end: ->(s) { s.insert(-1, "abc") },
  replace: ->(s) { s.replace("short") }, replace_long: ->(s) { s.replace(ASCII) }, replace_self: ->(s) { s.replace(s) },
  clear: ->(s) { s.clear }, slice_first: ->(s) { s.slice!(0) }, slice_front: ->(s) { s.slice!(0, 300) },
  slice_middle: ->(s) { s.slice!(5..20) }, slice_end: ->(s) { s.slice!(-300..) }, slice_pattern: ->(s) { s.slice!(/ipsum/) },
  sub: ->(s) { s.sub!("ipsum", "I") }, sub_block: ->(s) { s.sub!(/i(p)/) { $1.upcase } }, gsub: ->(s) { s.gsub!("o", "0") },
  gsub_longer: ->(s) { s.gsub!(/o/, "<\\0>") }, tr: ->(s) { s.tr!("a-m", "n-z") }, tr_s: ->(s) { s.tr_s!("a-z", "x") },
  squeeze: ->(s) { s.squeeze! }, delete: ->(s) { s.delete!("aeiou") }, upcase: ->(s) { s.upcase! }, swapcase: ->(s) { s.swapcase! },
  capitalize: ->(s) { s.capitalize! }, downcase: ->(s) { s.upcase!.then { s.downcase! } }, reverse: ->(s) { s.reverse! },
  succ: ->(s) { s.succ! }, strip: ->(s) { s.strip! }, lstrip: ->(s) { s.prepend("  ").lstrip! }, rstrip: ->(s) { s.rstrip! },
  chomp: ->(s) { s.chomp! }, chomp_text: ->(s) { s.chomp!("t  \n") }, chop: ->(s) { s.chop! },
  delete_prefix: ->(s) { s.delete_prefix!("lorem") }, delete_suffix: ->(s) { s.delete_suffix!("sit  \n") },
  bytesplice: ->(s) { s.bytesplice(3, 4, "x" * 9) }, bytesplice_same: ->(s) { s.bytesplice(0, 5, "LOREM") },
  force_encoding: ->(s) { s.force_encoding("BINARY") }, encode: ->(s) { s.encode!("UTF-16LE") }, scrub: ->(s) { s << "\xff"; s.scrub! },
  unicode_normalize: ->(s) { s.unicode_normalize!(:nfd) }, pack_buffer: ->(s) { ["abc"].pack("@400a*", buffer: s) },
  pack_append: ->(s) { ["abc"].pack("a*", buffer: s) }, pack_nothing: ->(s) { [].pack("", buffer: s) },
  pack_shorter: ->(s) { [65].pack("@10C", buffer: s) }, read: ->(s) { StringIO.new("from a stream" * 30).read(200, s) },
  read_long: ->(s) { StringIO.new("from a stream" * 300).read(2000, s) }, read_nothing: ->(s) { StringIO.new("abc").read(0, s) },
  read_all: ->(s) { StringIO.new("abc").read(nil, s) }, stream: ->(s) { StringIO.new(s).then { |io| io.seek(4); io << "WRITTEN" } },
  truncate: ->(s) { StringIO.new(s).truncate(250) }, buffer: ->(s) { IO::Buffer.for(s) { |b| b.set_string("BUF", 2) } },
  initialize_copy: ->(s) { s.send(:initialize_copy, "copy" * 80) }, initialize_new: ->(s) { s.send(:initialize, "new" * 80) },
  freeze: ->(s) { s.freeze }, ivar: ->(s) { s.instance_variable_set(:@a, 1) }, extend: ->(s) { s.extend(Comparable) }
}.freeze

# How `s` comes to share its bytes with others.
SHARERS = {
  "copies" => ->(s) { [s, s.dup, +s.dup.freeze, String.new(s), s.clone] },
  "tails" => ->(s) { [s, s[1..], s.byteslice(7, 9999), s.dup.tap { it.slice!(0, 3) }, s.lines.last, s.delete_prefix("lorem")] },
  "frozen" => ->(s) { [s, s.dup.freeze, s.to_sym.to_s, s[2..].freeze] },
  "matches" => ->(s) { [s, s.match(/dolor/).string, s.match(/m/).post_match, s.partition("ipsum").last, s.split(/ip/, 2).last] },
  "copy of a copy" => ->(s) { t = s[4..]; u = t[4..]; [u, s, t, u.dup, u[3..]] }
}.freeze

CHANGES.each do |name, change|
  results = [TEXT, ASCII].flat_map do |text|
    SHARERS.map do |_, sharer|
      strings = sharer.call(text.dup)
      before = strings.map { digest(it) }
      changed = strings.first
      changed = strings[0] = changed.dup if changed.frozen?
      change.call(changed)
      others = strings.map { digest(it) }.zip(before).drop(1).reject { |a, b| a == b }
      # And the other way round: the changed one stays when each other changes.
      after = digest(changed)
      strings.drop(1).each { |s| s.setbyte(0, 90) unless s.frozen? }
      strings.drop(1).each { |s| s.clear unless s.frozen? }
      [after, *others, *(["changed later"] unless digest(changed) == after)].join(" ")
    end
  rescue => e
    "#{e.class}: #{e.message}"
  end
  puts "#{name}: #{results.uniq.join(" ")}"
end

# A loop that takes a long text apart from its front, and one that builds.
rest = TEXT * 20
words = 0
while (at = rest.index(" "))
  rest = rest[at + 1..]
  words += 1
end
p words, rest

queue = TEXT * 5
taken = +""
taken << queue.slice!(0, 7) until queue.empty?
p taken == TEXT * 5

# A String of a subclass, and the String that its to_s gives.
class Text < String; end
t = Text.new(TEXT)
p t.dup.class, t[3..].class, t.freeze.dup.frozen?, (+t).class, (-t).class
p [TEXT, "\xff", "\xff".b, "ab".encode("UTF-16LE")].map { Text.new(it) }.map { |s| [s.to_s.class, s.to_str.encoding, s.to_s.valid_encoding?, s.to_s == s, s.frozen?] }
