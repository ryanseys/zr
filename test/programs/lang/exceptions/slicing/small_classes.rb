# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a non matching rescue is skipped and the ensure still" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # A non-matching rescue is skipped; the ensure still runs.
  def ret_nonmatching_rescue
    begin
      proc { return 7 }.call
    rescue TypeError
      puts "should-not-run"
    ensure
      puts "ensure-nonmatch"
    end
  end
  p ret_nonmatching_rescue
end

part "a proc return runs an intervening ensure and then the home" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # proc `return` runs an intervening ensure, then the home method returns.
  def ret_through_ensure
    begin
      proc { return 30 }.call
    ensure
      puts "ensure-ret"
    end
    40
  end
  p ret_through_ensure
end

part "a proc return that passes no ensure goes straight home" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # A proc return that passes through no ensure goes straight home.
  def ret_no_ensure
    proc { return 5 }.call
    6
  end
  p ret_no_ensure
end

part "a proc return through a rescue modifier still returns" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # proc return passing through a rescue modifier still returns home.
  def ret_through_rescue_modifier
    x = (proc { return 9 }.call rescue 0)
    x + 100
  end
  p ret_through_rescue_modifier
end

part "a raise out of an ensure carrying begin runs the ensure" do
  def b
    begin
      raise "boom"
    rescue => e
      return "r:#{e.message}"
    ensure
      puts "ensure b"
    end
  end
  p b
end

part "an ensure inside a loop body runs on every pass" do
  def c
    [10, 20].each do |x|
      begin
        return x if x == 20
        puts "seen #{x}"
      ensure
        puts "ensure c #{x}"
      end
    end
    :none
  end
  p c
end

part "an ensure that the jump does not cross does not run" do
  def e
    begin
      return 1
    ensure
      return 2
    end
  end
  p e
end

part "an ordinary exception still runs its ensure" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # A normal exception still runs its ensure.
  def raise_through_ensure
    begin
      raise "boom"
    ensure
      puts "exc-ensure"
    end
  end
  begin
    raise_through_ensure
  rescue => e
    puts "caught: #{e.message}"
  end
end

part "an uncaught throw runs the ensures it passes on its way" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # An uncaught throw runs intervening ensures on its way out (it is an exception).
  def uncaught_runs_ensure
    begin
      throw :gone
    ensure
      puts "uncaught-ensure"
    end
  end
  begin
    uncaught_runs_ensure
  rescue UncaughtThrowError
    puts "rescued-uncaught"
  end
end

part "nested ensures run inner first as the jump leaves" do
  def d
    begin
      begin
        return 5
      ensure
        puts "inner d"
      end
    ensure
      puts "outer d"
    end
  end
  p d
end

part "no method error messages name the real class" do
  class Widget
  end

  w = [Widget.new].first
  begin
    w.nope
  rescue NoMethodError => e
    puts e.message
  end

  module Helper
  end

  begin
    Helper.new
  rescue NoMethodError => e
    puts e.message
  end
end

part "raise reraise in def" do
  # Phase 1A: bare `raise` (re-raise) inside a def's rescue clause.
  # The begin body ends in a 2-arg `raise StandardError, "inner"`, which
  # raises that class with that message.

  def helper
    begin
      raise StandardError, "inner"
    rescue => e
      raise
    end
  end

  begin
    helper
  rescue => e
    puts "outer: #{e.class}: #{e.message}"
  end

  # Variant: 2-arg raise as the only statement (no rescue, propagates).
  def thrower
    raise ArgumentError, "from thrower"
  end

  begin
    thrower
  rescue ArgumentError => e
    puts "caught: #{e.message}"
  end

  # Variant: 1-arg raise (string only) in def + outer rescue.
  def thrower2
    raise "plain message"
  end

  begin
    thrower2
  rescue => e
    puts "got: #{e.class}: #{e.message}"
  end
end

part "re raise preserves the exact same object not a copy" do
  # Proves re-raise doesn't construct a fresh exception -- mutating an
  # ivar (via an `attr_accessor`-generated setter) INSIDE the inner
  # `rescue`, then bare `raise`-ing, must be visible to the OUTER
  # `rescue` reading the same ivar back. Constructed and raised in ONE
  # expression (`raise Tagged.new(...)`), not first assigned to a named
  # local -- a named local assigned an `Object`-typed value inside a
  # `begin`'s body (or any branching construct) hits a real, pre-existing
  # codegen gap when that local's type has to widen
  # to `Poly` across branches (confirmed to affect plain `if`/`else` too,
  # unrelated to exception handling itself).

  class Tagged < StandardError
    def initialize(msg, tag)
      super(msg)
      @tag = tag
    end
    attr_accessor :tag
  end
  begin
    begin
      raise Tagged.new("x", "initial")
    rescue Tagged => e
      e.send(:tag=, "mutated")
      raise
    end
  rescue Tagged => e
    puts "tag: #{e.send(:tag)}"
  end
end

part "two nested ensures run inner first as a proc return" do
  # A non-local unwind -- a non-lambda proc's `return` and a `throw` -- runs the
  # `ensure` blocks it passes over before delivering, like an exception. An
  # uncaught `throw` raises a (catchable) UncaughtThrowError.

  # Two nested ensures run inner-first as the proc return unwinds.
  def ret_through_two_ensures
    begin
      begin
        proc { return 1 }.call
      ensure
        puts "inner"
      end
    ensure
      puts "outer"
    end
    99
  end
  p ret_through_two_ensures
end
