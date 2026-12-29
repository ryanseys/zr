# Ruby scans a name when it makes the Symbol. So `scrub` knows that the name
# is valid and does not look at its argument, but for a broken name it does.
names = [
  "abc", "h\u00e9", "\xe9".b,
  "\xe9".dup.force_encoding("ISO-8859-1"), "\xa4\xa2".dup.force_encoding("EUC-JP"),
  "ab".encode("UTF-16LE"), "ab".encode("UTF-32BE"),
  "a".dup.force_encoding("UTF-16LE"), "\xe9".dup.force_encoding("US-ASCII")
]
names.map(&:to_sym).each do |symbol|
  row = [symbol.to_s, symbol.name, symbol.id2name].map do |text|
    text.scrub(1)
    "known"
  rescue TypeError
    "scanned"
  end
  puts "#{symbol.encoding} #{symbol.length}: #{row.join(" ")}"
end
