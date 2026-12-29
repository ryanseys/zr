# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "array pattern match basic" do
  # `case arr in [a, b, c]` binds each local variable to the element at
  # the matching index, with the element type of the scrutinee.

  case [1, 2, 3]
  in [a, b, c]
    puts "matched: #{a}, #{b}, #{c}"
  end

  # String array
  case ["x", "y", "z"]
  in [p, q, r]
    puts "matched: #{p}, #{q}, #{r}"
  end

  # Non-match arm: fall through to else
  case [1, 2]
  in [a, b, c]
    puts "wrong"
  in [a, b]
    puts "two: #{a}, #{b}"
  end
end

part "matchdata deconstruct" do
  # MatchData introspection: begin/end and bytebegin/byteend group positions,
  # match/match_length, inspect, and the pattern-matching deconstruct hooks
  # (deconstruct for arrays, deconstruct_keys for named captures).
  m = "hello world".match(/(\w+)(\s+)(\w+)/)
  puts m.begin(1)
  puts m.end(3)
  puts m.offset(1).inspect

  md = "a1b2".match(/(\d)(\w)/)
  puts md.bytebegin(1)
  puts md.byteend(2)

  full = "abc".match(/(a)(b)(c)/)
  puts full.inspect
  p full.deconstruct
  puts full.match(2)
  puts full.match_length(2)

  named = "2024-01".match(/(?<year>\d+)-(?<mon>\d+)/)
  p named.deconstruct_keys(nil)
  p named.deconstruct_keys([:year])
  p named.deconstruct_keys([:year, :mon, :extra])
  p named.named_captures(symbolize_names: true)
end

part "pattern match splat rest" do
  # Array pattern with a `*rest` splat target. The rest local exists in
  # the surrounding scope.
  case [1, 2, 3]
  in [first, *rest]
    puts "first=" + first.to_s
    puts "rest=" + rest.inspect
  end

  # `Array(...)` with capture constant + rest
  case [10, 20, 30]
  in Array(head, *tail)
    puts "head=" + head.to_s
    puts "tail=" + tail.inspect
  end
end

part "pattern pin regexp" do
  # A pinned Regexp in a pattern matches via === (Regexp#===), not equality.
  r = /a/
  case 'abc'
  in ^r then puts "re ok"
  else puts "no"
  end
  x = 5
  case 5
  in ^x then puts "eq ok"
  end
  case 'zzz'
  in ^r then puts "wrong"
  else puts "no2"
  end
end

part "string patterns to split and gsub now work" do
  # split and gsub take a String pattern as well as a Regexp, and match
  # the String as literal text. Oracle-verified.

  puts "a,b".split(",").inspect
  puts "a,b".gsub(",", ";")
end
