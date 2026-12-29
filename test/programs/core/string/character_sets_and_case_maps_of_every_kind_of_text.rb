# tr, tr_s, delete, squeeze, count and the case methods over ASCII text, over
# text that is not, and the forms that change the receiver.

def try
  yield
rescue StandardError => e
  "#{e.class}: #{e.message}"
end

text = "hello, World! aabbcc --- 0123 \\ ^x"
sets = ["l", "a-e", "^a-z", "^", "-", "a-", "-a", "a\\-c", "\\^x", "\\\\", "a-cx-z0-3", "", "lo", "^lo", "a-a", "é", "a-é", "\\a"]
sets.each { |set| puts "#{set.inspect}: #{text.count(set)} #{text.delete(set).inspect} #{text.squeeze(set).inspect} #{text.tr(set, "*").inspect} #{text.tr_s(set, "xy").inspect}" }
p try { text.count("z-a") }, try { text.tr("z-a", "b") }, try { text.delete("\\") }, try { text.count }, try { text.delete }, text.squeeze, text.squeeze("a-z", "^b")
p text.count("a-z", "^l"), text.delete("a-z", "^l", "^o"), text.tr("a-y", "b-z"), text.tr("a-e", "12"), text.tr("^a-z", "12"), text.tr("a-z", ""), text.tr("a-c", "x-z").tr_s("x-z", "a"), "aabb".tr_s("ab", "xx"), "aabb".tr_s("ab", "")
p text.tr("lo", "éß"), "héllo".tr("é", "e"), "héllo".tr("l", "L"), "héllo".count("l"), "héllo".delete("^é"), "ééa".squeeze, "a\0b".tr("\0", "-"), try { "\xFFa".count("a") }, try { "\xFFa".b.count("a") }, "\xFFab".b.tr("a", "\xFE".b), try { "é".tr("é".encode("UTF-16LE"), "a") }

# The coderange and the encoding of a result.
p "abc".tr("a", "é").valid_encoding?, "abc".encode("US-ASCII").tr("a", "é").encoding, "abc".encode("US-ASCII").delete("a").encoding, "abc".b.tr("a", "b").encoding, "é".tr("é", "a").ascii_only?, "abc".encode("UTF-16LE").count("b".encode("UTF-16LE"))

# In place: nil if nothing changed, FrozenError also then.
class Name < String; end
%i[tr! tr_s!].each { |m| p [m, (+"abca").send(m, "a", "b"), (+"abc").send(m, "x", "y"), (+"abc").send(m, "", "y"), try { "abc".dup.freeze.send(m, "x", "y") }, Name.new("ab").send(m, "a", "c").class] }
%i[delete! squeeze!].each { |m| p [m, (+"aabbca").send(m, "a"), (+"abc").send(m, "x"), try { "abc".dup.freeze.send(m, "x") }, Name.new("aab").send(m, "a").class] }
%i[upcase! downcase! capitalize! swapcase!].each { |m| p [m, (+"abC").send(m), (+"1").send(m), (+"").send(m), try { "1".dup.freeze.send(m) }, Name.new("aB").send(m).class] }
p Name.new("ab").tr("a", "b").class, Name.new("ab").upcase.class, Name.new("ab").delete("a").class

# Case, for each length around the size of a word, and beside the letters.
edges = "@AZ[`az{\x7f 09"
(0..20).each { |n| s = (edges * 2)[0, n]; print s.upcase, s.downcase, s.swapcase, s.capitalize, "|" }
puts
p "straße éÀ ǆ ŉ".upcase, "ÀÉ İ Σ ΑΣ".downcase, "ǆabC éÀ".capitalize, "aÉß".swapcase, "éa".upcase(:ascii), "I".downcase(:turkic), "ß".downcase(:fold), "aÉ\xFF".b.upcase
p "aé".encode("ISO-8859-1").upcase.bytes, "aé".encode("US-ASCII", undef: :replace).upcase.encoding, "ab".encode("UTF-16LE").upcase.bytes, try { "a\xFF".upcase }, try { "\xFFa".capitalize }, try { "a".upcase(:bad) }
p :"éa".upcase, :Ab.swapcase, :aB.capitalize, "ÉA".casecmp("éa"), "ÉA".casecmp?("éa")
