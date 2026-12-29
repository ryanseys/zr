# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bang op ruby truthy" do
  # !0 / !:foo are false in Ruby (only nil/false are falsy), so 0
  # is truthy.
  puts !!0
  puts !!:foo
  puts !!""
  puts !nil
  puts !false
  puts !true
  puts !"hello"
end

part "bigint literal" do
  # An integer literal wider than int64 is an arbitrary-precision Bignum in every
  # overflow mode (CRuby semantics), not a saturated int. Underscores are allowed.
  puts 100000000000000000000
  puts(-100000000000000000000)
  puts 10_000_000_000_000_000_000_000
  x = 100000000000000000000
  puts x + 1
  puts x * 3
  puts 18446744073709551616        # 2**64
  puts 99999999999999999999999999999999 - 1
end

part "bool logical operators" do
  # TrueClass / FalseClass #& #| #^ return a boolean, not an int.
  p (true & true)
  p (true | false)
  p (true ^ false)
  p (false & true)
  p (true & false)
  p (false | false)
  p (true ^ true)
  p (false ^ false)
end

part "defined of an empty expression answers nil" do
  p defined?(())
  p defined?(begin; end)
  p defined?((nil))
  p defined?((1; ()))
end

part "empty literal receiver" do
  # Methods on a bare empty-array literal receiver: the ntype pin serves
  # product/reduce/inject (a literally-empty reduce IS its init, nil
  # without one), alongside the flatten/first arms.
  p [].product([1, 2])
  p [].reduce { |a, b| a + b }
  p [].reduce(5) { |a, b| a + b }
  p [].inject { |a, b| a + b }
  p [].flatten
  p [].first
end

part "parenthesized multi statement expression answers its last" do
  # `(a; b)` introduces NO scope: `a` below is still readable afterwards,
  # which is why this lowers to a plain `Seq` rather than anything that
  # pushes a scope.

  x = (1; 2; 3)
  p x
  y = (a = 5; a * 2)
  p y
  p a
  p((puts "side"; 42))
  p [(1; 2), 3]
  z = (
    q = 7
    q + 1
  )
  p z
  p((1; (2; 3)))
  w = (if true then "yes" else "no" end; "after")
  p w
  p (5)
end

part "unary operators" do
  x = 5
  puts(-x)
  puts(+x)
  puts(~x)
end
