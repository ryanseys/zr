# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a curried method takes one argument at a time or several" do
  def add(a, b) = a + b
  def add3(a, b, c) = a + b + c
  p(method(:add).curry[1][2])
  p(method(:add3).curry[1][2][3])
  p(method(:add3).curry[10, 20][12])

  def cat(a, b) = "#{a}-#{b}"
  c = method(:cat).curry
  p c["x"]["y"]

  class Calc
    def mul(a, b) = a * b
  end
  p(Calc.new.method(:mul).curry[6][7])
end

part "an attr accessor with no ivar written reads as nil and a" do
  class A
    attr_accessor :b, :i
    def initialize
      @i = 5
    end
    def setb = @b = true
  end
  a = A.new
  p a.b.nil?
  p a.i
  p a.i.nil?
  class C
    attr_accessor :flag
    def initialize
      @flag = false
    end
  end
  p C.new.flag
  p C.new.flag.nil?
end

part "sub and gsub take their pattern and replacement from" do
  class Config
    attr_accessor :name
  end
  config = Config.new
  config.name = "app"
  p "app".sub(config.name, config.name)
  p "banana".gsub(config.name, config.name)
  class C2; attr_accessor :pat, :rep; end
  c = C2.new; c.pat = "o"; c.rep = "0"
  p "foo".sub(c.pat, c.rep)
  p "foo".gsub(c.pat, c.rep)
end

part "sym case" do
  # Each inner top-level def has a per-test prefix, so its name is
  # unique across the tests.


  def t_sc_classify(sym)
    case sym
    when :red then "warm"
    when :orange then "warm"
    when :blue then "cool"
    when :green then "cool"
    else "unknown"
    end
  end

  def t_sym_case
    puts t_sc_classify(:red)
    puts t_sc_classify(:orange)
    puts t_sc_classify(:blue)
    puts t_sc_classify(:purple)
  end
  t_sym_case
end

part "tap on a fresh object writes to that object not to the" do
  class Crash
    attr_accessor :foo
    def initialize = @foo = nil
  end

  Crash.new.tap { _1.foo = true }

  p Crash.new.foo
end

part "through a hash parameter writes only the first time" do
  def store(memo, n)
    memo[n] ||= n * 10
  end
  memo = {}
  store(memo, 1)
  store(memo, 2)
  store(memo, 1)
  p memo.size
  p memo
  # string-key ||= through a param
  def store_s(h, k) = h[k] ||= "v"
  hs = {}
  store_s(hs, "x"); store_s(hs, "x")
  p hs
end
