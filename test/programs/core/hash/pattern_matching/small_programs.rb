# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "all any none and one take a pattern argument" do
  # Hash#all?/any?/none?/one? with a pattern argument
  p({ a: 1 }.all?([:a, 1]))
  p({ a: 1, b: 2 }.all?([:a, 1]))
  p({ a: 1, b: 2 }.any?([:b, 2]))
  p({ a: 1, b: 2 }.none?([:c, 3]))
  p({ a: 1, b: 2 }.one?([:a, 1]))
  p({ "a" => 1 }.all?(["a", 1]))
  p({ 1 => 10, 2 => 20 }.all?([1, 10]))
end

part "case in hash pattern binds value and rest" do
  h = { a: 1, b: 2, c: 3 }
  case h
  in { a: Integer => av, **rest }
    puts av
    puts rest.length
  end
end

part "case in hash pattern no more keys rejects extra keys" do
  case { a: 1 }
  in { a: 1, **nil }
    puts "exact match"
  end
  case { a: 1, b: 2 }
  in { a: 1, **nil }
    puts "should not print"
  else
    puts "extra keys rejected"
  end
end
