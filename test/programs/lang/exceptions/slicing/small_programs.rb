# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a throw runs an intervening ensure before it reaches its" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # `throw` runs an intervening ensure before reaching its catch.
  r = catch(:t) do
    begin
      throw :t, 11
    ensure
      puts "throw-ensure"
    end
  end
  p r
end

part "a throw that passes no ensure is delivered directly" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # A throw NOT passing any ensure delivers directly.
  p(catch(:q) { throw :q, 33 })
end

part "a throw to an outer tag passes an inner catch of another" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # A throw to an outer tag passes an inner catch of a different tag and runs the
  # ensure between throw and the matching catch.
  r2 = catch(:outer) do
    catch(:inner) do
      begin
        throw :outer, 22
      ensure
        puts "between-ensure"
      end
    end
    :inner_normal
  end
  p r2
end

part "an uncaught throw raises uncaughtthrowerror which a bare" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # An uncaught throw raises UncaughtThrowError -- catchable by its class and by a
  # bare rescue (it is a StandardError), with a CRuby-shaped message.
  begin
    throw :nope
  rescue UncaughtThrowError => e
    puts e.message
  end

  begin
    throw :nope, 1
  rescue => e
    puts "bare: #{e.message}"
  end
end

part "builtin arg mismatches raise cruby error shapes" do
  # The table rows validate argument TYPES with CRuby's exact TypeError/
  # ArgumentError messages. All are real, rescuable exceptions.

  a = ["a"].first
  begin
    a + 1
  rescue TypeError => e
    puts "TypeError: #{e.message}"
  end
  arr = [[1]].first
  begin
    arr[:x]
  rescue TypeError => e
    puts "TypeError: #{e.message}"
  end
  one = [1].first
  begin
    one < "a"
  rescue ArgumentError => e
    puts "ArgumentError: #{e.message}"
  end
end

part "three rescue clauses skips non matching ones in order" do
  begin
    raise RangeError, "oops"
  rescue ArgumentError
    puts "arg"
  rescue TypeError
    puts "type"
  rescue RangeError => e
    puts "range: #{e.send(:message)}"
  end
end
