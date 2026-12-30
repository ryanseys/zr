# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a trailing comma in a parameter list is an implicit rest" do
  # Positional parameter shapes: parenthesized destructuring, the auto-splat
  # rule, post-parameter distribution, and the trailing-comma implicit rest.

  def one(x) = yield x

  # --- Trailing comma ---------------------------------------------------------
  # `|a, |` means "more than one param", which turns on auto-splat, then
  # discards everything past `a`.
  one([1, 2]) { |a,| p a }
end

part "method call splat args" do
  # Method#[] / #call with a trailing splat expands the array into the
  # target's declared params at runtime.
  def add(a, b) = a + b
  args = [4, 5]
  p(method(:add)[*args])
  p(method(:add).call(*args))
  p(method(:add).call(1, *[2]))

  class C
    def mul(a, b) = a * b
  end
  m = C.new.method(:mul)
  p m.call(*[3, 7])
  p m[*[3, 7]]
end

part "module level state accumulates across class method calls" do
  module Counter
    @n = 0
    def self.bump; @n += 1; end
    def self.n; @n; end
  end
  Counter.bump
  Counter.bump
  Counter.bump
  p Counter.n
end

part "optional params use the default only when omitted" do
  class Greeter
    def greet(name, greeting = "Hello")
      "#{greeting}, #{name}!"
    end
  end
  g = Greeter.new
  puts g.greet("Ada")
  puts g.greet("Ada", "Hi")
end

part "zsuper passes each repeated underscore parameter" do
  # A bare `super` passes each `_` parameter as it was given, though the
  # name repeats.
  class A
    def m(a, b) = [a, b]
    def m3(*a) = a
    def o(a, b = 2, *c) = [a, b, c]
  end
  class B < A
    def m(_, _) = super
    def m3(_, _, _) = super
    def o(_, _ = 9, *_) = super
  end
  p B.new.m(1, 2), B.new.m3(1, 2, 3), B.new.o(1), B.new.o(1, 5, 6, 7)
end
