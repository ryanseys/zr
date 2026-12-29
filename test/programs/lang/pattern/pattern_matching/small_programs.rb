# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a lambda used as a pattern matches whatever it answers" do
  if [1, 2] in [Integer, Integer]
    puts "matched predicate"
  end
end

part "a middle splat binds what lies between the fixed head and" do
  case [1, 2, 3, 4, 5]
  in [*, Integer => mid1, Integer => mid2, *]
    puts "#{mid1} #{mid2}"
  end
end

part "a nil pattern matches nil alone" do
  case nil
  in nil
    puts "was nil"
  end
end

part "a range pattern inside a hash pattern matches the value" do
  case 5
  in 1..10
    puts "in range"
  end
end

part "a range pattern matches by cover and binds nothing" do
  case 3
  in 1 | 2 | 3
    puts "small"
  else
    puts "big"
  end
end

part "a rightward array pattern binds each element" do
  arr = [1, 2]
  arr => [first, second]
  puts first
  puts second
end

part "an exact length array pattern refuses a longer array" do
  case { a: 1 }
  in { a: 1, **nil }
    puts "exact match"
  end
end

part "case in alternation pattern matches any member" do
  case 3
  in 1 | 2 | 3
    puts "small"
  else
    puts "big"
  end
  case 99
  in 1 | 2 | 3
    puts "small"
  else
    puts "big"
  end
end

part "case in bare bind pattern matches anything" do
  case 42
  in x
    puts "bound: #{x}"
  end
end

part "case in capture of a bare bind can write the same subject" do
  # `in x => y` writes the SAME scrutinee into two different locals, and
  # both locals read back the value.

  case 5
  in x => y
    puts x
    puts y
  end
end

part "case in find pattern locates a matching window" do
  case [1, 2, 3, 4, 5]
  in [*, Integer => a, Integer => b, *]
    puts "#{a} #{b}"
  end
  case [10, 20, 30]
  in [*, 99, *]
    puts "found 99"
  else
    puts "not found"
  end
end

part "case in nil true false literal patterns" do
  case nil
  in nil
    puts "was nil"
  end
  case true
  in true
    puts "was true"
  end
  case false
  in false
    puts "was false"
  end
end

part "case in pin pattern matches only the pinned value" do
  x = 5
  case 10
  in ^x
    puts "same as x"
  else
    puts "different"
  end
end

part "find pattern tries each place afresh" do
  # A find pattern tries its middle at each place in turn, and a nested
  # pattern there asks `deconstruct` of that place's element, not of the
  # first one it met.
  case [[1], [2]]
  in [*, [2], *] then p :ok
  end

  case [[1, 2], [3, 4], [5, 6]]
  in [*pre, [5, y], *post] then p [pre, y, post]
  end

  case [{k: 1}, {k: 2}]
  in [*, {k: 2 => two}, *] then p two
  end

  p(([[0], [9]] in [*, [9], *]))
  p(([[0], [8]] in [*, [9], *]))
end

part "oneline in pattern bind" do
  # A one-line boolean `expr in pattern` binds the pattern's captured locals in
  # the enclosing scope on a successful match (like `value => pattern`, but
  # returning a boolean instead of raising).
  x = [1, 2]
  if x in [a, b]
    puts "matched #{a} #{b}"
  else
    puts "no"
  end
  y = [10, 20, 30]
  if y in [head, *rest]
    puts "head=#{head} rest=#{rest.inspect}"
  end
  h = {name: "ruby", ver: 3}
  if h in {name: String => n, ver: Integer => v}
    puts "#{n} #{v}"
  end
  if 5 in Integer => q
    puts "q=#{q}"
  end
  z = [1, 2]
  puts((z in [Integer, Integer]) ? "ints" : "no")
  puts((z in [String, String]) ? "strs" : "no-match")
end
