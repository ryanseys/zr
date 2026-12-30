# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a frozen array and a frozen hash refuse every write" do
  a = [1, 2, 3].freeze
  puts a.frozen?
  begin
    a << 4
  rescue FrozenError
    puts "array << raised"
  end
  begin
    a[0] = 9
  rescue FrozenError
    puts "array []= raised"
  end
  begin
    a.push(5)
  rescue FrozenError
    puts "array push raised"
  end
  puts a.inspect

  b = [1, 2, 3]
  puts b.frozen?
  b << 4
  b[0] = 9
  puts b.inspect

  s = ["x", "y"].freeze
  begin
    s << "z"
  rescue FrozenError
    puts "str_array << raised"
  end
  puts s.inspect

  h = {a: 1}.freeze
  puts h.frozen?
  begin
    h[:b] = 2
  rescue FrozenError
    puts "hash []= raised"
  end

  g = {a: 1}
  puts g.frozen?
  g[:b] = 2
  puts g.length
end

part "a frozen string refuses every write and freeze after the" do
  s = "hello".freeze
  puts s.frozen?
  begin
    s << " world"
  rescue FrozenError
    puts "<<: raised"
  end
  begin
    s.insert(0, "X")
  rescue FrozenError
    puts "insert: raised"
  end
  begin
    s.prepend("X")
  rescue FrozenError
    puts "prepend: raised"
  end
  begin
    s.replace("X")
  rescue FrozenError
    puts "replace: raised"
  end
  puts s

  s2 = "hello".dup
  puts s2.frozen?
  s2 << " world"
  puts s2

  s3 = String.new("abc")
  puts s3.frozen?
  s3.freeze
  puts s3.frozen?
  begin
    s3 << "d"
  rescue FrozenError
    puts "post-freeze: raised"
  end
end

part "exception freeze" do
  # freeze on an exception was a no-op and frozen? a hard-coded false, so an
  # exception the program froze itself still read back unfrozen.
  p(RuntimeError.new("f").freeze.frozen?)
  e = RuntimeError.new("f").freeze
  p e.frozen?
  class S1 < StandardError; end
  s = S1.new("x").freeze
  p s.frozen?
  p "a".freeze.frozen?
  p RuntimeError.new("g").frozen?
  begin
    raise "boom"
  rescue => x
    p x.frozen?
  end
end

part "frozen error is caught by a runtime error rescue" do
  g = [1].freeze
  begin
    g[0] = 2
  rescue RuntimeError => e
    puts "runtime-rescued"
  end
end
