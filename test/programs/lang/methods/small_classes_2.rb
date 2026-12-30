# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a parameter written after a rest takes from the end" do
  # Positional parameter shapes: parenthesized destructuring, the auto-splat
  # rule, post-parameter distribution, and the trailing-comma implicit rest.

  def one(x) = yield x

  # --- Post parameters --------------------------------------------------------
  # Post params fill left-to-right from whatever the lead/rest left behind, and
  # nil-pad when there isn't enough to go around.
  one([1, 2]) { |a, *b, c, d| p [a, b, c, d] }
  one([1, 2, 3, 4, 5]) { |a, *b, c| p [a, b, c] }
  one([1, 2]) { |a, b = 5, c = 6, d, e| p [a, b, c, d, e] }
  one([1, 2, 3, 4, 5]) { |a, b = 5, c = 6, d, e| p [a, b, c, d, e] }

  # The same clamping in a multi-assignment.
  w, *x, y, z = [1, 2]
  p [w, x, y, z]
end

part "cvar method first assign" do
  class C
    def self.set; @@x = 5; end
    def self.get; @@x; end
  end
  C.set
  p C.get
end

part "keyword params bind by name regardless of call site order" do
  class Kw
    def greet(x:, y: 10)
      x + y
    end
    def opts(**rest)
      rest.length
    end
  end
  k = Kw.new
  puts k.greet(x: 1)
  puts k.greet(x: 1, y: 2)
  puts k.greet(y: 3, x: 4)
  puts k.opts(a: 1, b: 2, c: 3)
end

part "kwrest copies a key without calling its hash again" do
  # `**rest` takes the keywords the method does not declare from a Hash
  # whose keys already have their codes: ruby copies the entries, so a
  # key's own `hash` runs once, at the call, and never for the rest.
  class Key
    def initialize(limit) = @limit = limit
    def hash
      @limit -= 1
      raise "boom" if @limit < 0
      1
    end
    def eql?(other) = equal?(other)
  end
  def m(**rest) = rest.size
  begin
    p m(Key.new(1) => 1)
  rescue => e
    p [e.class, e.message]
  end
  def n(a: 0, **rest) = [a, rest.size]
  p n(Key.new(1) => 2, a: 1)
end

part "method call splat rest" do
  class Var
    def sum(*a); a.sum; end
  end
  args001 = [1, 2, 3]
  p Var.new.method(:sum).call(*args001)

  m002 = Var.new.method(:sum); p m002.call(*args001)   # Ruby: 6

  p Var.new.method(:sum).call(1, 2, 3)   # => 6
  p Var.new.method(:sum).call(1)         # => 1
  p Var.new.method(:sum).call            # => 0
  p Var.new.sum(*args001)                # => 6
  p Var.new.sum(1, 2, 3)                 # => 6
end

part "method owner receiver" do
  # Method#owner is the defining class (the receiver's class for a builtin
  # method object); #receiver is the bound receiver.
  m = 5.method(:+)
  p m.owner
  p m.receiver
  p "hi".method(:upcase).owner
  p "hi".method(:upcase).receiver
  class U; def f; 1; end; end
  u = U.new
  mu = u.method(:f)
  p mu.owner
  p mu.receiver.class
  class Sub < U; end
  p Sub.new.method(:f).owner
end

part "op method bitwise" do
  # User-defined | & ^ % call the method of the class, not a raw
  # bitwise or modulo operation.
  class Flags
    def initialize(v)
      @v = v
    end
    def |(o)
      @v + 100
    end
    def &(o)
      @v + 200
    end
    def ^(o)
      @v + 300
    end
    def %(o)
      @v + 400
    end
  end
  f = Flags.new(1)
  g = Flags.new(2)
  puts(f | g)
  puts(f & g)
  puts(f ^ g)
  puts(f % g)
  # Builtin Integer operators also work.
  puts(6 | 1)
  puts(6 & 4)
  puts(6 ^ 2)
  puts(7 % 3)
end

part "ruby2 keywords method" do
  def target(*a, **k) = [a, k]
  ruby2_keywords def fwd(*a) = target(*a)
  p fwd(1, k: 2)
end
