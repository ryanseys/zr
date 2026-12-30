# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "bare raise re raises preserving a custom exceptions own" do
  class MyError < StandardError
    def initialize(msg, code)
      super(msg)
      @code = code
    end
    def code
      @code
    end
  end

  class Inner
    def call
      begin
        raise MyError.new("failed with code 42", 42)
      rescue MyError => e
        puts "inner saw code #{e.send(:code)}"
        raise
      end
    end
  end

  begin
    Inner.new.call
  rescue MyError => e
    puts "outer saw code #{e.send(:code)}"
    puts "outer message: #{e.send(:message)}"
  end
end

part "bigint div by zero" do
  # Bigint division / modulo by zero raises ZeroDivisionError.
  #
  # `a = a * 2` inside a `while` loop grows the local: 50 steps make
  # `a` a large value before the / 0 expression runs. The division and
  # the modulo raise ZeroDivisionError, as Integer division does.

  a = 1
  i = 0
  while i < 50
    a = a * 2
    i = i + 1
  end

  # `a` is now 2^50.

  begin
    x = a / 0
    puts "no raise"
  rescue ZeroDivisionError => e
    puts "caught bigint div: #{e}"
  end

  begin
    x = a % 0
    puts "no raise"
  rescue ZeroDivisionError => e
    puts "caught bigint mod: #{e}"
  end

  # Bare rescue also catches.
  begin
    a / 0
  rescue => e
    puts "bare-rescue: #{e}"
  end
end

part "catch throw delivers values and uncaught throw raises" do
  def thrower; throw :done, [1, 2]; end
  p catch(:done) { thrower }
  outer = Object.new; inner = Object.new
  p (catch(outer) { catch(inner) { throw outer, :to_outer }; :nr })
  begin
    throw :nope, 5; puts "WRONG"
  rescue UncaughtThrowError => e
    puts e.message
  end
  catch(:gone) { }
  begin
    throw :gone
  rescue UncaughtThrowError => e
    puts "gone: #{e.message}"
  end

  # The error takes its message as it is, and to_s formats the tag into it.
  def shown
    p yield
  rescue ArgumentError, TypeError => e
    p [e.class, e.message]
  end
  shown { UncaughtThrowError.new("t", 2, "%s and %%").to_s }
  shown { UncaughtThrowError.new("t", 2).to_s }
  shown { UncaughtThrowError.new("t", 2, 3).message }
  shown { UncaughtThrowError.new("t", 2, "a %s %s").message }
  shown { UncaughtThrowError.new("t", 2, "a", "b") }
  shown { UncaughtThrowError.new("t") }
end

part "exception cause chains from active rescue" do
  begin
    begin
      raise "inner"
    rescue
      raise "outer"
    end
  rescue => e
    puts e.message
    puts e.cause.message
    puts e.cause.class
  end
  begin
    raise "solo"
  rescue => e
    p e.cause
  end
  begin
    begin
      Integer("x")
    rescue
      raise ArgumentError, "wrapped"
    end
  rescue => e
    puts e.cause.class
  end
end

part "exception override message unqueried" do
  class Ov7 < StandardError
    def message; "overridden"; end
  end
  begin; raise Ov7; rescue Ov7 => x; end
  p :done
  begin; raise Ov7; rescue => y; p y.message; end
  p(Ov7.new.message)
end

part "join separator slot" do
  # `join`'s separator is a NILABLE String slot: nil is legal and means "" (it
  # is `$,`'s default), false and every other class are a TypeError. This
  # holds for every array kind.
  def try
    yield
  rescue => e
    p [e.class, e.message]
  end

  p [1, 2].join(nil)
  p ["a", "b"].join(nil)
  p [1.5, 2.5].join(nil)
  p [[1], [2]].join(nil)
  p [1, [2, 3]].join(nil)
  p([:a, :b].join(nil))
  sep = nil
  p [1, 2].join(sep)
  p [1, 2].join
  p [1, 2].join("-")
  p ["a", "b"].join("")

  try { [1, 2].join(false) }
  try { [1, 2].join(true) }
  try { [1, 2].join(1) }
  try { ["a"].join(:x) }

  # through a poly receiver, where the array kind is a run-time question
  def pick(f) = f ? [1, 2] : "s"
  p pick(true).join(nil)
  try { pick(true).join(false) }
end

part "method of an unknown name raises name error at" do
  begin
    "str".method(:definitely_not_defined)
  rescue NameError => e
    puts e.message
  end
  class WithPrivate
    private
    def secret = "shh"
  end
  p WithPrivate.new.method(:secret).call
end

part "no matching pattern error message" do
  # `NoMatchingPatternError` names the value and the test that failed:
  #
  #     1: String === 1 does not return true
  #
  # zr raises the same class with the message "no matching pattern", which says
  # only that something did not match.
  #
  # The detail is the whole diagnostic. A `case/in` with several branches, each
  # with nested sub-patterns, gives no other clue about WHICH branch got closest
  # or which sub-test rejected the value -- ruby's message points straight at it,
  # and that is why the message was given this shape (Bug #17925) rather than
  # staying generic.
  #
  # `NoMatchingPatternKeyError` carries the same information structurally, in
  # `#key` and `#matchee`, which zr does answer -- so the data is present and
  # only the `NoMatchingPatternError` message is not built from it.

  begin
    case 1
    in String then :never
    end
  rescue NoMatchingPatternError => e
    puts "#{e.class}: #{e.message}"
  end

  begin
    case { a: 1 }
    in { a: String } then :never
    end
  rescue NoMatchingPatternError => e
    puts "#{e.class}: #{e.message}"
  end

  begin
    case [1, 2]
    in [Integer, String] then :never
    end
  rescue NoMatchingPatternError => e
    puts "#{e.class}: #{e.message}"
  end

  # The key error already carries its detail.
  begin
    { a: 1 } => { b: }
  rescue NoMatchingPatternKeyError => e
    puts "#{e.class}: key=#{e.key.inspect} matchee=#{e.matchee.inspect}"
  end
end

part "nomethod raises on every receiver" do
  # An undefined method raises a rescuable NoMethodError wherever CRuby does,
  # also on an Array/Hash/Symbol literal and on a user-class instance.
  p(begin; [1].nope; rescue NoMethodError => e; e.receiver; end)
  p(begin; :s.nope; rescue NoMethodError => e; e.message; end)
  p(begin; ({ a: 1 }).nope; rescue NoMethodError => e; e.name; end)
  class Plain; end
  p(begin; Plain.new.nope; rescue NoMethodError => e; e.message; end)
  xs = [1, 2]
  p(begin; xs.nope; rescue NoMethodError => e; e.message; end)
  p(begin; (1..3).nope; rescue NoMethodError => e; e.message; end)
  p(begin; nil.nope; rescue NoMethodError => e; e.message; end)
  p(begin; "s".nope; rescue NoMethodError => e; e.message; end)
end

part "poly length size nomethod" do
  # `length` / `size` on a receiver that has neither (nil, a number, a user
  # object) raises NoMethodError, as in CRuby. A nil read out of a hash miss
  # is one such receiver.
  def probe(v)
    begin
      v.length
    rescue NoMethodError => e
      "raise: #{e.message}"
    end
  end
  p probe(nil)
  p probe("abc")
  p probe([1, 2])
  p probe({ a: 1 })
  p probe(5)
  p probe(:sym)
  def psize(v)
    begin
      v.size
    rescue NoMethodError => e
      "raise: #{e.message}"
    end
  end
  p psize(nil)
  p psize(5)
  p psize("abc")
  p psize([1, 2])
end

part "poly sign predicate user zero" do
  # A user class defining zero? claims the name, so every call on a poly receiver
  # goes through the class dispatch. A Float or Integer arriving at that same call
  # site still has to answer its own sign from the runtime tag - the dispatch used
  # to fall through to the empty default and report false for every number.

  class Meter
    def initialize(n) = @n = n
    def zero? = @n == 0
  end

  def zero(v) = v.zero?
  def zero_via(pair) = zero(pair[1])

  puts zero_via([:m, Meter.new(5)])
  puts zero_via([:m, Meter.new(0)])
  puts zero_via([:m, 0.004])
  puts zero_via([:m, 0.0])
  puts zero_via([:m, 3])
  puts zero_via([:m, 0])

  # A tag with no sign raises NoMethodError, the same as CRuby.
  begin
    puts zero_via([:m, "abc"])
  rescue NoMethodError
    puts "NoMethodError"
  end
end

part "protected method called from outside any related class" do
  # Same rule as the private case above -- a runtime NoMethodError.

  class Money
    def initialize(amount)
      @amount = amount
    end

    protected

    def amount
      @amount
    end
  end

  a = Money.new(10)
  begin
    a.amount
  rescue NoMethodError => e
    puts e.message
  end
end

part "raise computed class" do
  # `raise <computed>, message` -- a runtime-computed exception class/instance
  # (not a literal constant) coerces like Kernel#raise (`klass.exception(msg)`).
  def boom(klass) = raise klass, "boom from #{klass}"

  [ArgumentError, TypeError, RuntimeError].each do |k|
    begin
      boom(k)
    rescue => e
      puts "#{e.class}: #{e.message}"
    end
  end
end

part "raise forwards its arguments" do
  # `raise(...)` -- argument forwarding into raise. The static raise desugar
  # has no shape for `...`, so it must route through the general call
  # lowering, which expands the forwarding into `*rest, **kw, &blk` and
  # reaches the runtime `Kernel#raise` row (sus forwards a matcher's whole
  # failure this way).
  def reraise(...)
    raise(...)
  end

  begin
    reraise(ArgumentError, "forwarded")
  rescue ArgumentError => e
    puts e.message
  end

  begin
    reraise("plain message")
  rescue RuntimeError => e
    puts e.message
  end

  # The splat spelling stays on the same path.
  def splat_raise(*exc)
    raise(*exc)
  end

  begin
    splat_raise(TypeError, "splatted")
  rescue TypeError => e
    puts e.message
  end
end

part "raise uses exception hook" do
  class CustomE < StandardError
    def self.exception(msg = nil) = new("custom: #{msg}")
  end

  begin
    raise CustomE, "x"
  rescue => e
    p e.message
  end
end

part "rescue namespaced exception" do
  # A user exception raised under its qualified Ruby name ("App::Error") must be
  # matched by every arm shape: a namespaced arm (`rescue App::Error`, whose AST
  # name is the leaf), a leaf-referenced arm inside the module, a parent-class
  # arm catching a namespaced subclass (the hierarchy callback registers
  # qualified parents), and a builtin StandardError arm. Covers both a
  # raise of the class and a raise of a constructed object.
  module App
    class Error < StandardError
    end

    class SubError < Error
    end

    def self.leafy
      raise Error, "leaf ref"
    rescue Error => e
      puts "leaf caught: #{e.message}"
    end
  end

  begin
    raise App::SubError, "sub raise"
  rescue App::Error => e
    puts "parent arm caught: #{e.message}"
  end

  App.leafy

  begin
    raise App::Error.new("explicit new")
  rescue StandardError => e
    puts "std caught: #{e.message}"
  end
end

part "top level def recursion and mutual calls" do
  def fib(n)
    n < 2 ? n : fib(n - 1) + fib(n - 2)
  end
  def announce(n)
    puts "fib(#{n}) = #{fib(n)}"
  end
  announce(10)
end

part "transform keys combined cmp wave10" do
  # transform_keys with a mapping AND a fallback block, and Comparable
  # operators over a nil-capable user <=> (incomparable raises).
  h = { a: 1, b: 2, c: 3 }
  p h.transform_keys({ a: :x })
  p h.transform_keys({ a: :x }) { |k| k.to_s }
  g = { a: 1 }
  p g.transform_keys { |k| k.to_s }
  class V124
    include Comparable
    attr_reader :n
    def initialize(n); @n = n; end
    def <=>(o)
      return nil unless o.is_a?(V124)
      n <=> o.n
    end
  end
  a = V124.new(1); b = V124.new(2)
  p(a < b)
  p(a > b)
  p(a.between?(a, b))
  r = (begin; a < 5; rescue ArgumentError; "AE"; end); p r
  p(a.clamp(a, b).n)
end
