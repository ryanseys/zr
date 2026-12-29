# Each row has the results of one first part with each second part: "7", "v"
# or "b" for a String whose coderange ruby knows (7bit, valid, broken), "?"
# for one that it does not, and "!" for an error. Ruby finds the coderange
# as it appends the parts, and forgets that text is broken with the next
# append.
require "objspace"

TEXTS = [
  "", "abc", "h\u00e9", "\xff",
  "".b, "abc".b, "\xe9".b,
  "".force_encoding("US-ASCII"), "abc".force_encoding("US-ASCII"), "\xe9".dup.force_encoding("US-ASCII"),
  "\xe9".dup.force_encoding("ISO-8859-1"), "abc".dup.force_encoding("ISO-8859-1"),
  "\xa4\xa2".dup.force_encoding("EUC-JP"), "\xa4".dup.force_encoding("EUC-JP"),
  "".encode("UTF-16LE"), "ab".encode("UTF-16LE"), "\u3042".encode("UTF-16LE"), "a".dup.force_encoding("UTF-16LE"),
  :sym, :"\u3042", 12
].freeze

KNOWN = { "7bit" => "7", "valid" => "v", "broken" => "b", "unknown" => "?" }.freeze

def known
  KNOWN.fetch(ObjectSpace.dump(yield)[/"coderange":"(\w+)"/, 1])
rescue EncodingError
  "!"
end

TEXTS.each_with_index do |a, i|
  puts "#{i}: #{known { "#{a}" }}#{known { "x#{a}" }}#{known { "\u00e9#{a}" }}#{known { "#{a}y" }}#{known { "#{a}\u00e9" }}#{known { "\xff#{a}" }} " \
       "#{TEXTS.map { |b| known { "#{a}#{b}" } }.join} #{TEXTS.map { |b| known { "#{a}-#{b}" } }.join}"
end

[0, 1, 2, 3, 6, 9, 12, 15].repeated_permutation(3).each_slice(64) do |picks|
  puts "#{picks.first.join(" ")}: #{picks.map { |i, j, k| known { "#{TEXTS[i]}#{TEXTS[j]}#{TEXTS[k]}" } }.join}"
end
