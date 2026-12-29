# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a trailing comma in an array pattern is an implicit rest" do
  case [0, 1, 2, 3]
  in [0, 1, ] then puts "matched"
  else puts "no"
  end
  case [5]
  in [0, 1, ] then puts "wrong"
  else puts "too short"
  end
end

part "case in array pattern binds pre and rest" do
  case [1, 2, 3]
  in [Integer => a, *rest]
    puts a
    puts rest.length
  end
end

part "case in array pattern pre and post splat" do
  case [1, 2, 3, 4, 5]
  in [*pre, 3, *post]
    puts pre.length
    puts post.length
  end
end
