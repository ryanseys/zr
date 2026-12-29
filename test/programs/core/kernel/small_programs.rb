# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a symbol block of pp is a private call" do
  begin
    [[1] * 3].each(&:pp)
  rescue NoMethodError => e
    p [e.class, e.message]
  end
  p [1].respond_to?(:pp)
end

part "break bubbles through nested begins to the outer loop" do
  # An inner `begin` (loop labels cleared) `?`-propagates the `break` up to
  # the outer `begin`, which -- inline in the loop -- performs the literal
  # translation. The crossing scan descends THROUGH nested begins (H2).

  i = 0
  while i < 4
    begin
      begin
        break if i == 2
        puts "inner #{i}"
      rescue
      end
    rescue
    end
    i += 1
  end
  puts "out"
end

part "catch anonymous tag" do
  r = catch do |t|
    p t.class
    throw t, :done
  end
  p r
end

part "for loops over hashes and parenthesized collections" do
  total = 0
  for k, v in { "a" => 1, "b" => 2, "c" => 3 }
    total += v
    puts "#{k}:#{v}"
  end
  p total
  for pair in { x: 10, y: 20 }
    p pair
  end
  for k, v in {}
    puts "unreachable"
  end
  sum = 0
  for i in (1..3)
    sum += i
  end
  p sum
  for e in ([9, 8])
    p e
  end
  for last in [7, 8, 9]
  end
  p last
end

part "inspect of core methods shows their parameters and builtin" do
  p 1.method(:+), [].method(:push), [].method(:each_slice), method(:puts), Kernel.method(:Integer), 1.method(:times), "".method(:gsub), {}.method(:fetch)
  p Array.instance_method(:first), Comparable.instance_method(:clamp), Kernel.instance_method(:then)
end

part "loop swallows stop iteration and returns its result" do
  # `loop`'s full StopIteration contract (CRuby kernel.rb:151): a manual
  # `raise StopIteration` returns nil (no result set), `break value` still
  # carries its value out, and every OTHER exception propagates.

  p(loop { raise StopIteration })
  p(loop { break 42 })
  begin
    loop { raise ArgumentError, "boom" }
  rescue ArgumentError => e
    puts "arg: #{e.message}"
  end
end

part "nested catch" do
  # A catch whose body's value is another catch: the inner one's setup was
  # appended in the middle of the outer's assignment, so the C did not compile.
  p(catch(:outer) { catch(:inner) { 1 } })
  p(catch(:a) { catch(:b) { throw :b, 5 } })
  p(catch(:a) { catch(:b) { throw :a, 9 } })
  p(catch(:x) { 3 })
end

part "proc compose requires a callable" do
  # `Proc#>>`/`#<<` type-check their operand AT COMPOSE TIME ("callable
  # object is expected"); zr builds the composite and would only fail when
  # called. (Found by the 2026-08-24 probe sweep.)
  begin
    p(->(x) { x } >> 5)
  rescue TypeError => e
    puts e.message
  end
  begin
    p(->(x) { x } << "s")
  rescue TypeError => e
    puts e.message
  end
end

part "proc to proc self" do
  p(->(x) { x }.to_proc.call(3))
  l001 = ->(x) { x }; p l001.to_proc.call(3)
  p l001.to_proc.arity
  p l001.to_proc.lambda?
  pr = proc { |x| x * 2 }
  p pr.to_proc.call(4)
  p [1,2].map(&l001.to_proc)
end

part "procs of different symbols hash apart" do
  # A Proc's hash follows its equality: Procs from different Symbols, or
  # from one block over different scopes, hash apart; a copy hashes alike.
  p 1000.times.map { |i| :"test#{i}".to_proc.hash }.uniq.size >= 500
  p 1000.times.map { proc {}.hash }.uniq.size >= 500
  p 1000.times.map { {}.to_proc.hash }.uniq.size >= 500
  pr = proc { 1 }
  p pr.hash == pr.dup.hash, pr == pr.dup
  p :upcase.to_proc.hash == :upcase.to_proc.hash
end

part "source location of a core method gives the def of the ones" do
  p [].method(:each).source_location
  p method(:Integer).source_location
  p 1.method(:times).source_location
  p Kernel.instance_method(:tap).source_location
  p [].method(:each_slice).source_location
  p Array.instance_method(:first).source_location
  p method(:puts).source_location
  p Comparable.instance_method(:clamp).source_location
end

part "until loop and modifier forms" do
  n = 5
  until n == 0
    n -= 1
  end
  puts n

  count = 0
  count += 1 while count < 3
  puts count

  x = 10
  x -= 1 until x <= 5
  puts x
end

part "while loop with break and next values" do
  i = 0
  sum = 0
  while i < 10
    i += 1
    next if i == 5
    break if i == 8
    sum += i
  end
  puts sum
  puts i
end
