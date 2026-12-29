# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bool is a true false" do
  p(true.is_a?(Object))
  p(true.is_a?(TrueClass))
  p(true.is_a?(FalseClass))
  p(false.is_a?(FalseClass))
  p(false.is_a?(TrueClass))
  p(true.kind_of?(Object))
  b = 1 == 1
  p(b.is_a?(TrueClass))
end

part "collection display" do
  # Array and Hash rendering: `to_s`/`print`/interpolation all use the bracketed
  # inspect form; only `puts` flattens an array onto separate lines.

  arr = [1, [2, "x"]]
  p arr.to_s                    # "[1, [2, \"x\"]]"
  puts arr.to_s                 # [1, [2, "x"]]
  print arr                     # [1, [2, "x"]]
  puts
  puts "interp: #{arr}"         # interp: [1, [2, "x"]]

  # `puts` (and only `puts`) flattens an array, one element per line.
  puts [1, 2, 3]                # 1 / 2 / 3

  # Hash to_s / interpolation inspect keys and values (a String value keeps its
  # quotes).
  h = { a: "x", 3 => [1] }
  p h.to_s                      # "{a: \"x\", 3 => [1]}"
  puts "h: #{h}"                # h: {a: "x", 3 => [1]}
  puts h                        # {a: "x", 3 => [1]}

  # A Range's to_s uses the plain (to_s) form of its bounds.
  p (1..3).to_s                 # "1..3"
end

part "enum with object" do
  # Enumerator#with_object with no block -> an Enumerator
  e = [1, 2, 3].each.with_object([])
  p(e.class)
  p(e.to_a)                                   # [[elem, memo], ...]
  r = [1, 2, 3].each.with_object([]) { |x, m| m << x * 2 }
  p(r)                                        # block form still returns the memo
end

part "is a builtin classes" do
  t = Time.now
  p t.is_a?(Time)
  p t.is_a?(Comparable)
  p t.is_a?(Object)
  p t.is_a?(String)
  p t.instance_of?(Time)
  p t.kind_of?(Time)
  p 5.is_a?(Numeric)
  p Rational(1, 2).is_a?(Numeric)
  p Rational(1, 2).is_a?(Comparable)
  p Complex(1, 2).is_a?(Numeric)
  p (/a/).is_a?(Regexp)
  p "s".is_a?(Comparable)
end

part "is a for nil true and false against their own singleton" do
  puts nil.is_a?(NilClass)
  puts true.is_a?(TrueClass)
  puts false.is_a?(FalseClass)
  puts true.is_a?(Object)
end

part "p of immediates" do
  p nil
  p true
  p false
  p 0
  p -1
  p 1.5
  p "s"
  p 1, 2
  puts nil
  puts true
  puts
  puts "a", "b"
end

part "tap param unread slot" do
  r = {1 => []}.each_with_index.map do |(k, v), _i|
    v.tap { |_| }
  end
  p r

  pairs = {"a" => 1, "b" => 2}.each_with_index.map do |(k, v), i|
    k.tap { |unused| }
    [k, v, i]
  end
  p pairs

  n = {1 => 2}.each_with_index.map do |(k, v), _i|
    v.then { |ignored| k }
  end
  p n

  acc = [].tap { |a| a << 1 }
  p acc
end

part "tap then expr" do
  # Object#tap and Object#then/#yield_self in expression position. tap runs the
  # block for a side effect and yields the (unchanged) receiver; then yields the
  # block's value. Both work across receiver types, not just a bare statement.
  p(5.tap { |x| puts x })             # int receiver, returns 5
  p("hi".tap { |s| puts s.upcase })   # string receiver, returns "hi"
  p([1, 2, 3].tap { |a| a.push(4) })  # array literal, mutated then returned

  p(5.then { |x| x * 2 })             # then yields the block value
  p("hi".then { |s| s.upcase })
  p([1, 2, 3].then { |a| a.sum })

  # chained into another call
  doubled = [1, 2, 3].map { |x| x * 2 }.tap { |a| a.push(99) }
  p doubled

  # tap as a statement still works (mutates in place)
  nums = [3, 1, 2]
  nums.tap { |a| a.sort! }
  p nums
end
