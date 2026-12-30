# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a user arm that agrees with the builtin keeps the concrete" do
  # A call on a receiver of more than one class can reach a user method AND a
  # builtin one, so the call's result must hold what either one returns:
  # `Chain#join` answering a Chain gives the Chain, `def to_i = "seven"` gives
  # the String, and `def empty? = 0` gives 0 -- 0 is truthy in Ruby.
  #
  # A user method whose return agrees with the builtin keeps the concrete type.
  # This program walks the names one by one.

  class B_join
    def join(*p) = "seven"
  end

  def p_join(v)
    v.join("b")
  end

  # a user arm that AGREES keeps the concrete type: this is what must not widen,
  # or every poly.size boxes a count the whole program reads as a number
  class Counted
    def size = 3
    def length = 4
  end

  def sized(v) = v.size
  def lengthed(v) = v.length
  p sized(Counted.new)
  p sized([1, 2])
  p lengthed(Counted.new)
  p lengthed("abcde")
end

part "poly empty with user method" do
  # Defining an instance `empty?` must not drop the builtin String/Array `empty?`
  # from a call that can reach either. A String (or Array) receiver runs the
  # builtin `empty?`, and a user object runs its own.
  class Flasher
    def empty?
      false
    end
  end

  def pick(c)
    c ? "" : "x"
  end
  def pickarr(c)
    c ? [] : [1]
  end

  puts pick(true).empty?     # true
  puts pick(false).empty?    # false
  puts pickarr(true).empty?  # true
  puts pickarr(false).empty? # false
  puts Flasher.new.empty?    # false  (user method still dispatches)
end

part "poly method mixed return" do
  # Poly dispatch where user classes disagree on the method's return
  # type. `Foo#name` returns int, `Bar#name` returns string. The result
  # of `a.name` is genuinely polymorphic — each call gives the value of
  # the method that ran.

  class Foo
    def name
      42
    end
  end

  class Bar
    def name
      "bar"
    end
  end

  def show(a)
    a.name
  end

  puts show(Foo.new)
  puts show(Bar.new)
end
