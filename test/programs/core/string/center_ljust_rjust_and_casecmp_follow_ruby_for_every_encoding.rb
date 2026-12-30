# String#center, ljust, rjust, casecmp and casecmp? of random texts, in
# encodings with characters of one byte and of several, whole and broken.
RANDOM = Random.new(8)
LETTERS = {
  Encoding::UTF_8 => ["a", "B", "k", "K", " ", "@", "[", "`", "{", "é", "É", "ß", "日", "𝄞", "\u212a", "\xe3", "\x81"],
  Encoding::BINARY => ["a", "B", "z", "Z", "[", "{", "\xff", "\xe9", "\xc9"],
  Encoding::US_ASCII => ["a", "B", "z", "Z", "@", "`", "\xff"],
  Encoding::ISO_8859_1 => ["a", "B", "z", "Z", "\xe9", "\xc9", "\xdf"],
  Encoding::EUC_JP => ["a", "B", "z", "Z", "\xa4\xa2", "\xa3\xc1", "\xa3\xe1", "\xa4"],
  Encoding::UTF_16LE => ["a\0", "B\0", "\xe9\0", "\xc9\0", "\x34\xd8\x1e\xdd", "\x34"]
}.freeze
def text(encoding, most) = Array.new(RANDOM.rand(most)) { LETTERS.fetch(encoding).sample(random: RANDOM).b }.join.b.force_encoding(encoding)
def cased(s) = s.encoding.ascii_compatible? ? s.b.gsub(/[a-zA-Z]/n) { |c| RANDOM.rand(2) == 0 ? c.swapcase : c }.force_encoding(s.encoding) : s.dup
def answer(s, name, *args)
  value = s.send(name, *args)
  value.is_a?(String) ? "#{value.encoding} #{value.dump}" : value.inspect
rescue StandardError => e
  "#{e.class}: #{e.message.dump}"
end
def show(s, name, *args) = puts("#{s.encoding} #{s.dump}.#{name}(#{args.map { |a| a.is_a?(String) ? "#{a.encoding} #{a.dump}" : a.inspect }.join(", ")}) #{answer(s, name, *args)}")
LETTERS.each_key do |encoding|
  30.times do |i|
    s = text(encoding, i < 25 ? 7 : 40)
    other = RANDOM.rand(5) == 0 ? LETTERS.keys.sample(random: RANDOM) : encoding
    %i[center ljust rjust].each { |name| show(s, name, *[RANDOM.rand(14), RANDOM.rand(2) == 0 ? text(other, 4) : nil].compact) } if i % 3 == 0
    t = [cased(s), text(other, 7), cased(s).b.concat("a").force_encoding(s.encoding), cased(s)[0, 3]].sample(random: RANDOM)
    show(s, :casecmp, t)
    show(s, :casecmp?, t)
  end
end

# What the arguments convert to, and what does not.
class Wide; def to_int = 5; end
class Star; def to_str = "*"; end
%i[center ljust rjust].each do |name|
  [[Wide.new, Star.new], [4.9], ["4"], [nil], [4, ""], [4, nil], [4, 1], [], [1, 2, 3], [-(2**70)], [2**70]].each { |args| puts "#{name} #{args.size} #{answer("ab", name, *args)}" }
end
[Star.new, 1, nil, :ab, "AB", ""].each { |other| puts "#{answer("ab", :casecmp, other)} #{answer("ab", :casecmp?, other)}" }
class Sub < String; end
p Sub.new("a").center(3).class, "a".freeze.center(1).frozen?, "a".center(1).equal?("a"), "ab".casecmp?(Sub.new("AB"))
