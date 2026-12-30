# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a raise inside a method that yields stops before the block" do
  def check(selector, body)
    tag = selector[/\A[a-z]+/]
    raise "no #{selector}" unless tag && body.include?("<#{tag}")
    yield
  end
  check("div", "<div>x</div>") { puts "found div" }
  begin
    check("p", "<div>x</div>") { puts "unreachable" }
  rescue => e
    puts "raised: #{e.message}"
  end
end

part "begin rescue as expression" do
  # begin/rescue used as an expression (puts arg).
  # Three shapes:
  #   - rescue path (raise + rescue + else + ensure)
  #   - else path (no raise, rescue chain skipped)
  #   - multi-class rescue (raise SubClass, match second clause)
  puts (begin; raise "x"; rescue; "caught"; else; "no error"; ensure; "ensured"; end)
  puts (begin; 42; rescue; "caught"; else; "no error"; end)
  puts (begin; raise ArgumentError; rescue TypeError; "type"; rescue ArgumentError; "arg"; end)

  # Bare begin..end as expression (no rescue / ensure).
  puts (begin; 100; end)

  # Single-class raise + rescue.
  puts (begin; raise NotImplementedError; rescue NotImplementedError; "ni"; end)
end

part "hangs 548" do
  # Four shapes that must end, not hang, at runtime.
  # Adam Doppelt's "Puzzles, third edition."
  #
  # 1. `a.concat(a, a)` -- concat appends every arg. When an arg is
  #    the receiver itself, concat uses the arg's length from before
  #    the call, so the loop ends.
  #
  # 2. `/\#{re}/` -- `\#` is a literal `#`, and then `{re}` follows.
  #    CRuby treats `/{re}/` as matching the literal text `{re}`
  #    (`{...}` without a valid quantifier is literal).
  #
  # 3. `while () ; 123 ; end` -- the empty `()` is nil, so it is
  #    false. `while ()` never enters the body, as in CRuby.
  #
  # 4. `i += 1; raise; rescue; retry unless i == 7` -- the local `i`
  #    keeps its value across each raise and retry. So `i == 7`
  #    becomes true and the retry loop ends.

  # Repro 1: self-concat with self twice.
  a = [1, 2]
  a.concat(a, a)
  puts a.length      # 6 -- [1,2] + [1,2] + [1,2]

  # Repro 2: regex with literal `\#{re}` characters.
  re = /foo|bar/
  r2 = /\#{re}/
  puts "ok2"

  # Repro 3: while () never enters.
  while () ; 123 ; end
  puts "ok3"

  # Repro 4: retry-counter keeps its value across retry.
  def foo
    i = 0
    begin ; i += 1 ; raise "bar" ; rescue ; retry unless i == 7 ; end
    raise "baz" unless i == 7
  rescue
    123
  end
  puts foo  # 123  (foo's body would also raise "baz" if i != 7; here i == 7
            #       so no raise, and the function falls through. The
            #       outer rescue is dead code for this path.)
end

part "rescue matches a namespaced exception class by its full" do
  # rescue of a namespaced exception class (rescue M::Err) must match a
  # raised M::Err. Both the raise and the rescue clause use the full
  # path M::Err, not only the leaf name Err.
  module M
    class Err < StandardError; end
  end

  begin
    raise M::Err, "boom"
  rescue M::Err => e
    puts "caught: " + e.message
  end

  # Control: bare base class still matches a namespaced raise.
  begin
    raise M::Err, "again"
  rescue StandardError => e
    puts "base: " + e.message
  end

  # Control: top-level class name still matches.
  class TopErr < StandardError; end
  begin
    raise TopErr, "top"
  rescue TopErr => e
    puts "top: " + e.message
  end

  puts "after"
end
