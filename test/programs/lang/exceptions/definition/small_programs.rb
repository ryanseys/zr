# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a body that raises nothing takes the else arm and then the" do
  begin
    puts "body"
  rescue => e
    puts "rescued"
  else
    puts "else ran"
  ensure
    puts "ensure2 ran"
  end
end

part "a raise takes the rescue arm and then the ensure" do
  begin
    puts "try"
    raise ArgumentError, "bad"
  rescue ArgumentError => e
    puts "caught: #{e.send(:message)}"
  ensure
    puts "ensure ran"
  end
end

part "bare rescue does not catch a script error level exception" do
  # A bare `rescue` matches `StandardError` and below ONLY -- it must NOT
  # catch a raised `ScriptError` (a sibling branch of the hierarchy, both
  # direct children of `Exception`). This is the real semantic bare
  # `rescue`'s default narrows to `StandardError`, not `Exception`.

  begin
    begin
      raise ScriptError, "script problem"
    rescue => e
      puts "should not print: #{e.send(:message)}"
    end
  rescue ScriptError => e
    puts "outer caught ScriptError: #{e.send(:message)}"
  end
end

part "begin ensure with no rescue clause still runs ensure and" do
  begin
    begin
      raise "boom"
    ensure
      puts "ensure ran"
    end
  rescue => e
    puts "caught outside: #{e.send(:message)}"
  end
end

part "one arm naming several classes catches any of them" do
  begin
    raise TypeError, "wrong type"
  rescue ArgumentError, TypeError => e
    puts "caught one of: #{e.send(:message)}"
  end
end

part "raise inside ensure replaces the original exception" do
  begin
    begin
      raise "original"
    ensure
      raise "from ensure"
    end
  rescue => e
    puts "caught: #{e.send(:message)}"
  end
end

part "rescue exception class explicitly catches a script error" do
  begin
    raise ScriptError, "script problem"
  rescue Exception => e
    puts "caught via Exception: #{e.send(:message)}"
  end
end

part "unmatched rescue class propagates to an outer rescue" do
  begin
    begin
      raise TypeError, "inner"
    rescue ArgumentError
      puts "wrong handler"
    end
  rescue TypeError => e
    puts "outer caught: #{e.send(:message)}"
  end
end
