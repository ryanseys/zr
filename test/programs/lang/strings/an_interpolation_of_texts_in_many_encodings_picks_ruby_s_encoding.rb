# Each row has the results of one first part with each second part: the
# encoding of the String and "7" for ASCII only, "v" for valid or "b" for
# broken. "+" follows if ruby knows already that the text is valid, for
# then `scrub` does not look at its argument. "!" is an error. The bytes
# must be those of the parts.

TEXTS = [
  "", "abc", "h\u00e9", "\xff",
  "".b, "abc".b, "\xe9".b,
  "".force_encoding("US-ASCII"), "abc".force_encoding("US-ASCII"), "\xe9".dup.force_encoding("US-ASCII"),
  "\xe9".dup.force_encoding("ISO-8859-1"), "abc".dup.force_encoding("ISO-8859-1"),
  "\xa4\xa2".dup.force_encoding("EUC-JP"), "\xa4".dup.force_encoding("EUC-JP"),
  "".encode("UTF-16LE"), "ab".encode("UTF-16LE"), "\u3042".encode("UTF-16LE"), "a".dup.force_encoding("UTF-16LE"),
  "ab".encode("UTF-32BE"),
  :sym, :"\u3042", "\xe9".b.to_sym, "ab".encode("UTF-16LE").to_sym, 12, -7, nil, 1.5
].freeze

SHORT = {
  "UTF-8" => "U", "US-ASCII" => "A", "ASCII-8BIT" => "B", "ISO-8859-1" => "L", "EUC-JP" => "E", "UTF-16LE" => "16", "UTF-32BE" => "32"
}.freeze

def known_valid?(text)
  text.scrub(1)
  true
rescue TypeError
  false
end

def code(*parts)
  text = yield
  known = known_valid?(text) ? "+" : ""
  raise "wrong bytes" if text.b != parts.map { |part| part.to_s.b }.join

  "#{SHORT.fetch(text.encoding.name)}#{text.ascii_only? ? "7" : (text.valid_encoding? ? "v" : "b")}#{known}"
rescue EncodingError, ArgumentError => e
  e.is_a?(EncodingError) ? "!" : "!!"
end

def row(name, codes) = puts("#{name}: #{codes.join(" ")}")

TEXTS.each_with_index do |a, i|
  row "#{i} alone", [
    code(a) { "#{a}" }, code("x", a) { "x#{a}" }, code("\u00e9", a) { "\u00e9#{a}" },
    code(a, "y") { "#{a}y" }, code(a, "\u00e9") { "#{a}\u00e9" }, code(a) { :"#{a}".to_s }, code(a, "y") { :"#{a}y".to_s }
  ]
  row "#{i} two", TEXTS.map { |b| code(a, b) { "#{a}#{b}" } }
  row "#{i} mid", TEXTS.map { |b| code(a, "-", b) { "#{a}-#{b}" } }
end

[0, 1, 2, 6, 7, 9, 12, 14, 15, 20].repeated_permutation(3).each_slice(20) do |picks|
  row picks.first.join(" "), picks.map { |i, j, k| code(TEXTS[i], TEXTS[j], TEXTS[k]) { "#{TEXTS[i]}#{TEXTS[j]}#{TEXTS[k]}" } }
end

begin
  "#{"\u00e9"}#{"\xe9".b}"
rescue Encoding::CompatibilityError => e
  puts e.message
end
