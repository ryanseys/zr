# Without a frozen_string_literal comment, each run of an Array or Hash
# literal makes new Strings, and a Hash keeps a frozen copy of a String key.
def words = ["one", "two", :three, 4, "", "ünï", "one"]
def table = { "one" => "1", "ünï" => "2", :k => "3", "one" => "last" }
def names = %w[alpha beta gamma delta]
def symbols = %i[alpha beta]
def one = ["only"]

p words, table, names, symbols, one
a, b = words, words
puts a == b, a.equal?(b), a[0].equal?(b[0]), a[0].equal?(a[6]), a[0].frozen?
a[0] << "!"
a[5] << "¡"
p a, words, a.map(&:class)
p words.grep(String).map { |s| [s.encoding.to_s, s.ascii_only?, s.valid_encoding?, s.bytesize] }

h, i = table, table
puts h.keys[0].equal?(i.keys[0]), h.keys[0].frozen?, h["one"].equal?(i["one"]), h["one"].frozen?
h["one"] << "!"
p h, table, table.keys

# A String literal is chilled: its first change warns, once for each String.
$VERBOSE = false
Warning[:deprecated] = true
def Warning.warn(message, category: nil, **) = puts("#{category}: #{message.sub(/\A.*?:(\d+)/, "line \\1")}")
w = words
w[1] << "x"
w[1] << "y"
words[1] << "z"
v = table["ünï"]
v << "w"
p w, v
Warning[:deprecated] = false

# Each holds its own text, also when the collector runs between them.
GC.stress = true
kept = [names, table, words]
GC.stress = false
p kept
20.times { kept << names }
GC.start
p kept.last, kept.flatten.count("gamma")
