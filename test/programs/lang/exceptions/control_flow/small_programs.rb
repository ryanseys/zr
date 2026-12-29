# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "break in begin still leaves a raise free to propagate" do
  # The loop-crossing settle only translates Break/Next/Redo; a re-raised
  # exception still `?`-propagates out to the outer handler (H2).

  begin
    i = 0
    while i < 3
      begin
        raise "boom" if i == 1
      rescue => e
        raise "rethrow #{e.message}"
      end
      i += 1
    end
  rescue => e
    puts "caught: #{e.message}"
  end
end

part "ensure still runs when break crosses out of a begin" do
  # The bubbled `break` is translated only AFTER `ensure` runs, exactly once
  # -- the loop-crossing settle sits below the ensure block (H2).

  i = 0
  while i < 4
    begin
      break if i == 2
      puts "b#{i}"
    ensure
      puts "e#{i}"
    end
    i += 1
  end
end

part "nested retry only restarts the innermost begin" do
  outer_runs = 0
  inner_attempts = 0
  begin
    outer_runs += 1
    begin
      inner_attempts += 1
      raise "x" if inner_attempts < 2
      puts "inner ok after #{inner_attempts}"
    rescue
      retry if inner_attempts < 2
    end
    puts "outer ran #{outer_runs} times"
  end
end

part "next inside begin rescue continues the enclosing native" do
  # `next` from a `rescue` clause -> `continue` the enclosing loop (H2).

  i = 0
  while i < 5
    i += 1
    begin
      raise "x" if i.even?
      puts "odd #{i}"
    rescue
      next
    end
  end
end

part "retry and ensure combined inside an enclosing while loop" do
  # The `begin`'s own `retry` restarts just its OWN body (not the `while`
  # loop), and `ensure` runs once per `while` ITERATION (twice total,
  # once per `i`) -- not once per `retry` attempt within an iteration.

  total_ensure = 0
  i = 0
  while i < 2
    attempts = 0
    begin
      attempts += 1
      raise "x" if attempts < 2
    rescue
      retry if attempts < 2
    ensure
      total_ensure += 1
    end
    i += 1
  end
  puts total_ensure
end

part "times loop containing begin rescue with no crossing" do
  # A native loop CONTAINING a `begin`/`rescue` (as opposed to a `begin`
  # containing a bare `break`/`next` TARGETING an outer loop, the
  # rejected shape) is completely unaffected -- the `.times` loop's own
  # control flow doesn't cross the begin/rescue closure boundary at all
  # here, so it just runs normally, once per iteration.

  3.times do |i|
    begin
      raise "x" if i == 1
      puts "ok #{i}"
    rescue
      puts "rescued #{i}"
    end
  end
end
