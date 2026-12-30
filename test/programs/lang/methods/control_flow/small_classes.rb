# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "ackermann" do
  def ack(m, n)
    if m == 0
      n + 1
    elsif n == 0
      ack(m - 1, 1)
    else
      ack(m - 1, ack(m, n - 1))
    end
  end
  puts ack(2, 3)
  puts ack(3, 3)
end

part "fib" do
  def fib(n)
    if n < 2
      n
    else
      fib(n - 1) + fib(n - 2)
    end
  end
  puts fib(20)
end

part "module singleton new user method" do
  # `module M; def self.new(x); ...; end; end` defines a user-level
  # class method, NOT a constructor (modules can't be instantiated).
  # `M.new(args)` returns what the method returns, as a sibling method
  # on the same module (`def self.edit`) does.

  module Views
    module Articles
      def self.new(x)
        "rendered_#{x}"
      end

      def self.edit(x)
        "edited_#{x}"
      end
    end
  end

  puts Views::Articles.new("a")
  puts Views::Articles.edit("b")
end

part "nonlocal return from proc unwinds the home method" do
  # A non-lambda Proc's `return` returns from its creating method (live
  # home), including through builtin iterators and `yield`; a lambda's is
  # local.

  def simple; proc { return 30 }.call; 40; end
  p simple
  def cond(x); proc { return "yes" if x > 0 }.call; "no"; end
  p cond(5); p cond(-1)
  def multi; proc { return 1, 2, 3 }.call; [9]; end
  p multi
  def thru_each; proc { [1,2,3].each { |x| return x*10 if x==2 }; :none }.call; end
  p thru_each
  def thru_ewi; proc { [10,20,30].each_with_index { |v,i| return i if v==20 }; -1 }.call; end
  p thru_ewi
  def gives; yield; end
  def via_yield; gives { return 55 }; 66; end
  p via_yield
  def inner; proc { return "IR" }.call; "IN"; end
  def outer; x = inner; proc { return "O:#{x}" }.call; "ON"; end
  p outer
  def cd(n, acc); proc { return acc if n==0 }.call; cd(n-1, acc+n); end
  p cd(5, 0)
  def with_lambda; -> { return 30 }.call; 40; end
  p with_lambda
  def dbl(x); proc { return x*2 }.call; -1; end
  s = 0; 300.times { |i| s += dbl(i) }; p s
end

part "splat return" do
  # `return *x` returns the splat-to-array of x: a scalar wraps in a one-element
  # array, an array stays itself, nil becomes [].
  def f(x); return *x; end
  p f(1)              # [1]
  p f([1, 2, 3])      # [1, 2, 3]
  p f(nil)            # []
  p f("hi")           # ["hi"]
  p f([])             # []

  # The returned array is a real Array usable downstream.
  p f(5).map { |n| n * 2 }        # [10]
  p f([1, 2]).sum                 # 3

  # A conditional splat return alongside an ordinary return keeps both typed as
  # an array (the method return unifies to a poly array).
  def g(x)
    return *x if x
    [0]
  end
  p g(3)              # [3]
  p g(nil)            # [0]

  # A conditional splat return whose other branch is a non-array (scalar) forces
  # the method return type to poly (not a poly array), so the splat value is
  # boxed rather than array-typed. It must still splat-to-array correctly.
  def hp(cond, x)
    return *x if cond
    1
  end
  p hp(true, [1, 2])  # [1, 2]
  p hp(false, nil)    # 1
  p hp(true, 5)       # [5]
  p hp(true, nil)     # []
end

part "tak" do
  def tak(x, y, z)
    if y < x
      tak(tak(x - 1, y, z), tak(y - 1, z, x), tak(z - 1, x, y))
    else
      z
    end
  end
  puts tak(18, 12, 6)
end
