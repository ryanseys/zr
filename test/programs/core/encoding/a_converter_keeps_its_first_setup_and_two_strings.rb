def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
try { Encoding::Converter.new("UTF-8", "EUC-JP").send(:initialize, "UTF-8", "EUC-JP") }
try { text = +"abc"; Encoding::Converter.new("UTF-8", "EUC-JP").primitive_convert(text, text) }
# insert_output puts its text where the refused character was.
def insert(from, to, source, text)
  converter = Encoding::Converter.new(from, to)
  out = +""
  source = source.dup
  results = []
  loop do
    results << converter.primitive_convert(source, out)
    break if results.last == :finished

    results << converter.insert_output(text)
  end
  [results, out.b]
end
try { insert("UTF-8", "ISO-8859-1", "a\u3042b", "?") }
try { insert("UTF-8", "ISO-2022-JP", "a\u3042\u{1F600}c", "?") }
try { insert("UTF-8", "ISO-2022-JP", "a\u{1F600}c", "\u3044") }
