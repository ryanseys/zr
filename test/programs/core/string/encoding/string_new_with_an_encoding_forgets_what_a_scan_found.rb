require "objspace"
def known(string) = ObjectSpace.dump(string)[/"coderange":"(\w+)"/, 1] || "unknown"
def try = yield
["abc", "\u00e9", "", "\xff"].each do |s|
  [nil, "UTF-8", "BINARY", "US-ASCII", Encoding::UTF_8, "Shift_JIS", "UTF-16LE"].each do |e|
    a = String.new(s, encoding: e)
    puts "#{s.inspect} #{e.inspect} #{a.encoding} #{known(a)}"
  rescue => x
    puts "#{s.inspect} #{e.inspect} #{x.class}: #{x.message}"
  end
  [String.new(s), String.new(s, capacity: 10), String.new(s, capacity: 1000)].each { |a| puts "#{a.encoding} #{known(a)}" }
end
["UTF-8", "BINARY", "US-ASCII"].each { |e| a = String.new(encoding: e); puts "#{e.inspect} #{a.encoding} #{known(a)}"; a = String.new(encoding: e, capacity: 100); puts "#{e.inspect} #{a.encoding} #{known(a)}" }
p known(String.new)
p known(String.new(capacity: 10))
class S < String; end
["abc", "\u00e9", ""].each { |s| ["UTF-8", "BINARY"].each { |e| a = S.new(s, encoding: e); puts "#{s.inspect} #{e.inspect} #{a.encoding} #{known(a)}" } }
s = +"abc"
s.valid_encoding?
s.send(:initialize, "d\u00e9f", encoding: "UTF-8")
p s, known(s)
s.send(:initialize, encoding: "UTF-8")
p s, known(s)
s.send(:initialize, encoding: "BINARY")
p s, known(s), s.encoding
# With a capacity: the source's own encoding keeps what is known, another one does not.
["abc", "\u00e9", "\xff"].each do |t|
  t.valid_encoding?
  ["UTF-8", "BINARY", "US-ASCII"].each { |e| [5, 500].each { |c| a = String.new(t, encoding: e, capacity: c); puts "#{t.inspect} #{e} #{c} #{known(a)}" } }
end
