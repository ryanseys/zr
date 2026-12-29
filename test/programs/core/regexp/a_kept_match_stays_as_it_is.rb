# A MatchData that a program holds keeps its text, its pattern and its groups,
# whatever is matched after it, and whatever happens to the String that was
# searched.

def shown(match) = match && [match.to_a, match.offset(0), match.string, match.regexp]

# Each round reads `$~` in another way before the next match.
text = +"key=1, other=22, last=333"
kept = []
text.scan(/(\w+)=(\d+)/) { kept << $~ }
text.scan(/(\w+)=(\d+)/) { kept << Regexp.last_match }
text.scan(/(\w+)=(\d+)/) { kept << proc { $~ }.call }
text.scan(/(\w+)=(\d+)/) { kept << binding.eval("$~") }
text.scan(/(\w+)=(\d+)/) { kept << $~.dup }
text.gsub(/(\w+)=(\d+)/) { kept << $~; $2 }
text.clear
p kept.map { [it.begin(0), it[1], it[2], it.string.size] }.uniq.size, kept.map(&:object_id).uniq.size, shown(kept.last)

# Only the groups of the last match are read here, and a loop goes on.
sum = 0
1000.times { |i| sum += $1.to_i if "n#{i}" =~ /n(\d+)/ }
p sum, $~

# A match in a method, in a block and in a recursive call.
def digits(n)
  "<#{n}>" =~ /\d+/
  inner = n > 0 ? digits(n - 1) : []
  [$&, *inner]
end

def seen_by_a_block
  "outer" =~ /o/
  read = -> { $~ && $~[0] }
  before = read.call
  [1].each { "inner" =~ /n+/ }
  [before, read.call, $~[0]]
end

def with_a_block = yield("x")

def called_block
  "abc" =~ /b/
  with_a_block { |s| s =~ /x/ }
  $~.pre_match
end
p digits(5), seen_by_a_block, called_block

# What a block of an outer activation finds after an inner one matched.
def nested(n, &block)
  "level#{n}" =~ /\d/
  block ||= -> { $& }
  n.zero? ? block.call : nested(n - 1, &block)
end
p nested(3)

# A long text is not copied for its matches, and still nobody sees a change.
long = "abc " * 100
match = long.match(/b(c)/)
long[0, 4] = "XYZ"
long << "!"
p match.pre_match, match.string.size, match.post_match.size, long[0, 6], long.size, match[1]
copy = match.string.dup
copy.setbyte(0, 90)
p match.string[0, 3], copy[0, 3], match.string.frozen?
long =~ /X/
long.replace("short")
p $~.string.size, $`, $'[0, 4], long

# `$~` is a variable of its own in each method, thread and fiber body.
$~ = match
p $~.equal?(match), $1, $&
$~ = nil
p $~, $1, $&, $`, $', $+
begin
  $~ = "no match"
rescue TypeError => e
  puts e.message
end

# Many groups, and groups that took no part.
wide = (1..40).map { "(#{it.to_s(36)})?" }.join
m = Regexp.new(wide).match("1357")
p m.size, m.captures.compact, m.begin(40), m.byteoffset(1), m.values_at(1, 2, 3, -1)
m2 = m.dup
"zz" =~ /z/
p m2 == m, m2.eql?(m), m2.hash == m.hash, m2.to_a == m.to_a, m2.equal?(m)

# The collector sees the text and the pattern of a match that only `$~` has.
def searched = (+"text " << rand.to_s << " end" * 100) =~ Regexp.new("t(ex)t".dup)
100.times { searched }
GC.start
"#{"pad " * 100}needle" =~ Regexp.new("nee(dle)")
GC.start
10.times { "x" * 300 }
p $1, $`.size, $~.regexp, $~.string.size
