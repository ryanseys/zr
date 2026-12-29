# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a lambda whose body ends after a loop answers its tail" do
  g = ->() { loop { break }; 42 }
  p g.call
  h = ->() { r = []; loop { break }; [r, 1] }
  p h.call
  k = ->() { v = 0; loop { v += 1; break if v > 2 }; v }
  p k.call
  pr = proc { loop { break }; :done }
  p pr.call
end

part "a safe comparison as a condition tests its receiver for" do
  # A safe call of a comparison as a condition tests its receiver for nil
  # first: nil&.== nil is nil, so the loop ends and the branch is not taken.
  # FileUtils.ln_sr's fu_common_components walks two paths this way.
  x = [1, 2]
  y = [1, 2]
  i = 0
  i += 1 while x[i]&.== y[i]
  p i
  j = 0
  j += 1 while x[j]&.<(3)
  p j
  a = nil
  p(if a&.== nil then :taken else :not end)
  p(if a&.< 1 then :taken else :not end)
  p(a&.==(nil) ? :taken : :not)
  p((:yes unless a&.> 0))
  p(1&.==(1) ? :taken : :not)
  p(1&.<(0) ? :taken : :not)
  k = 3
  k -= 1 until (k.zero? ? nil : k)&.<= 1
  p k
  p(x.count { |v| v&.>= 2 })
  p(a&.!= 1 || :right)
  p(a&.== nil && :right)
end

part "and short circuit nil" do
  # A short-circuiting `&&` over a scalar left operand yields that operand's nil,
  # so nil? answers true and compact drops it. `||` keeps a truthy left as itself.
  s = "a"
  i = s.rindex("/")
  v = i && s.upcase
  p v
  p v.nil?
  p [v, "z"].compact
  p [v, "z"].filter_map { |x| x }
  j = s.rindex("a")
  w = j && s.upcase
  p w
  p w.nil?
  f = [].first
  u = f && 1.5
  p u.nil?
  q = i && [1, 2]
  p q.nil?
  r = i || 7
  p r
end

part "boolean short circuit" do
  # Ruby's `&&`/`||` return the actual operand, not a coerced bool --
  # `false && x` is `false`, but `5 && x` is `x`, not `true`.

  x = 5
  y = 3
  puts((x > y) && :yes)
  puts((x < y) && :yes)
  puts((x < y) || :fallback)
  puts((x > y) || :fallback)
  puts(!(x > y))
  puts(!(x < y))
end

part "break takes a value out of a while loop" do
  list, kept = ["--", "x"], []
  while (i = list.shift)
    case i
    when "--" then break kept.concat(list)
    end
  end
  p kept
  n = 0
  while true
    break (n += 5)
  end
  p n
end

part "case fallthrough returns nil" do
  # case without `else` returns nil on fallthrough.
  puts (case 99; when 1; "one"; end).inspect
  puts (case 1; when 1; "one"; end).inspect
  puts (case "x"; when "a"; 42; end).inspect
  puts (case "a"; when "a"; 42; end).inspect

  # With else clause - unchanged behavior.
  puts (case 99; when 1; "one"; else; "other"; end)
end

part "catch throw through loop" do
  # throw from inside `loop` passes through loop's StopIteration handler (a
  # non-local unwind in transit, like every begin/rescue passes it through);
  # a break-less loop as the catch body tail types as nil and rides the slot.
  i = 0
  catch(:done) do
    loop do
      i += 1
      throw :done if i > 4
    end
  end
  p i
  r = catch(:x) do
    loop do
      throw :x, 42
    end
  end
  p r
end

part "each return value" do
  # Block-form each (and each_value/each_key/each_pair/each_with_index/
  # reverse_each) returns its receiver, so the value composes and chains.
  r = [1, 2, 3].each { |x| x }
  p r
  b = [1, 2, 3].each { |x| x }.map { |x| x * 2 }
  p b
  h = { a: 1 }.each_value { |v| v }
  p h.size
  k = { a: 1, b: 2 }.each_key { |x| x }
  p k.keys
  w = [1, 2].each_with_index { |x, i| x }
  p w
  v = [3, 4].reverse_each { |x| x }
  p v
  sum = 0
  res = (1..3).each { |i| sum += i }
  p sum
end

part "filter map keeps what the block answers and drops what is" do
  h = {a: 1, b: 2}
  p h.filter_map { |k, v| [k, v] if v > 1 }
  p h.filter_map { |k, v| v * 10 if v > 1 }
  p [1, 2, 3].filter_map { |x| [x] if x.odd? }
  p({x: 5}.filter_map { |k, v| nil })
end

part "ignore case flag" do
  puts "HELLO".match?(/hello/i)
  puts "HELLO".match?(/hello/)
end

part "loop answers with the value its break was given" do
  r = loop { break 42 }
  puts r.inspect
  puts r.class

  r2 = loop {
    x = 0
    loop { x += 1; break if x > 3 }
    break x
  }
  puts r2.inspect

  i = 0
  loop { i += 1; break if i >= 5 }
  puts i
end

part "ternary" do
  n = 7
  puts(n > 5 ? :big : :small)
end

part "trueclass and falseclass are the classes a boolean matches" do
  b = true
  p(TrueClass === b)
  p(case b when TrueClass then :yes else :no end)
  f = false
  p(FalseClass === f)
  p(TrueClass === f)
  p(Integer === 5)
  p(Integer === b)
end

part "void value and case" do
  # A value-form && / || whose unified type is nil/void, and a case whose
  # scrutinee is an empty container literal, must not declare a `void` C temp
  # (an empty `()` operand or `[]` scrutinee has no scalar storage type).
  p((() && true))
  p((true && ()))
  p((() and true))
  p((true or ()))
  r = case []
      when [] then "empty"
      else "other"
      end
  p r
  h = case {}
      when {} then "eh"
      else "oh"
      end
  p h
end
