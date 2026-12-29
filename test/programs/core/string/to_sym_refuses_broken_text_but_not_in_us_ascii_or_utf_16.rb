# Ruby looks for broken text when it makes a Symbol, but not in US-ASCII,
# UTF-16 and UTF-32.

[
  ["\xe9", "US-ASCII"], ["\xe9", "UTF-8"], ["\xe9", "BINARY"], ["\xe9", "ISO-8859-1"], ["\xa4", "EUC-JP"], ["\x81", "Shift_JIS"],
  ["a", "UTF-16LE"], ["", "UTF-16BE"], ["a\0", "UTF-16LE"], ["abc", "UTF-32LE"], ["abc", "EUC-JP"], ["", "Shift_JIS"]
].each do |bytes, encoding|
  text = bytes.dup.force_encoding(encoding)
  symbol = text.to_sym
  p [encoding, symbol, symbol.encoding, symbol.to_s.valid_encoding?, symbol == text.dup.to_sym, symbol.length, symbol.name.encoding]
rescue EncodingError => e
  puts "#{encoding}: #{e.class}: #{e.message}"
end

broken = "\xe9".dup.force_encoding("US-ASCII").to_sym
p broken == "\xe9".b.to_sym, broken.to_s == "\xe9".b.to_sym.to_s, { broken => 1 }
p "#{broken}".encoding, "#{broken}y".encoding, "#{broken}y".valid_encoding?
p "#{"\xc3".dup.force_encoding("US-ASCII").to_sym}#{"\xa9".dup.force_encoding("US-ASCII").to_sym}y".valid_encoding?
begin
  Object.new.instance_variable_get("@\xff")
rescue EncodingError, NameError => e
  puts "#{e.class}: #{e.message}"
end
