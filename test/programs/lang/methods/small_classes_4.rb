# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "method object accessor" do
  # method(:accessor) for auto-generated attr / struct accessors (no real def):
  # reader, writer, name, arity, and to_proc with a correct-arity block.
  class C
    attr_accessor :x, :name
    def initialize; @x = 7; @name = "hi"; end
  end
  o = C.new
  p o.method(:x).call
  p o.method(:name).call
  m = o.method(:x=)
  m.call(9)
  p o.x
  p o.method(:x).name
  p o.method(:x).arity
  p o.method(:x=).arity
  [1, 2, 3].each(&o.method(:x=))
  p o.x

  S = Struct.new(:ok?, :count)
  s = S.new(true, 0)
  p s.method(:ok?).call
  s.method(:"ok?=").call(false)
  p s.ok?
  p s.method(:ok?).arity
  p s.method(:"ok?=").arity

  # a real def is also resolved
  class D
    def double(n); n * 2; end
  end
  p D.new.method(:double).call(21)
end

part "params" do
  def i(x, y = 2, *r, z, k: 0, **kw, &b); [x, y, r, z, k, kw, b]; end
  p i(1, 9), i(1, 2, 3, 4, 5, k: 6, m: 7)
  begin; i; rescue ArgumentError => e; p e.message; end
  def j(x, y = 1); [x, y]; end
  p j(1), j(1, 2)
  begin; j(1,2,3); rescue ArgumentError => e; p e.message; end
  def k(h); h; end
  p k(a: 1), k({a: 1})
  def l(a, k: 1); [a, k]; end
  p l({z: 1}), l(1, k: 2)
  begin; l(1, 2); rescue ArgumentError => e; p e.message; end
  def m(**kw); kw; end
  p m, m(a: 1), m(**{b: 2}, c: 3)
  p [1, *[2, 3], *nil, 4]
  def n(*a); a; end
  p n(*[1, 2], 3), n(*nil), n
  def f(a:); a; end
  begin; f(b: 1); rescue ArgumentError => e; p e.message; end
  begin; f; rescue ArgumentError => e; p e.message; end
  def g(a:, b:); end
  begin; g; rescue ArgumentError => e; p e.message; end
  def h(a: 1); a; end
  begin; h(x: 1, y: 2); rescue ArgumentError => e; p e.message; end
  p h, h(a: 5)
  def yielder; yield 1, 2, 3; end
  yielder { |a, *r| p [a, r] }
  yielder { |a, b = 9, c, d| p [a, b, c, d] }
  [[1, 2]].each { |a, b| p [a, b] }
  [[1, 2]].each { |a| p a }
  [[1, 2]].each { |*a| p a }
  [[1, 2]].each { |a, | p a }
  def with_block(&b) = b
  p with_block.nil?, with_block { 1 }.class
  def pass(&b) = [1, 2].map(&b)
  p pass { |x| x * 3 }, [1, 2].map(&:to_s), %w[a b].map(&:upcase)
  def spl(*args) = yield(*args)
  p spl(1, 2) { |a, b| a + b }
  def r2 = return 1, 2
  p r2
  p [1, 2].each { |x| break x, x if x == 2 }
  def opt_ref(a, b = a * 2, c = b + 1) = [a, b, c]
  p opt_ref(1), opt_ref(1, 5), opt_ref(1, 5, 9)
  x = { **{ a: 1 }, b: 2, **{ c: 3 } }
  p x
  begin; [1].map(&5); rescue TypeError => e; p e.message; end
  p [3, 1, 2].select(&:odd?)
end

part "super in a def inside a define method body is the def s" do
  # A def written in a define_method body shares the body's cref, but it
  # is a method of its own: its super, zsuper and defined?(super) go on
  # from the def, not from the define_method method.
  class Base
    def greet(name) = "base #{name}"
    def to_s = "a base"
  end

  class Child < Base
    define_method(:greet) { |name| "child " + super(name) }

    define_method(:singleton) do
      s = +"text"
      def s.inspect = "<" + super + ">"
      def s.upcase(*) = super().reverse
      def s.size = [1].map { super() + 100 }.first
      def s.probe = [defined?(super), defined?(inspect)]
      [s.inspect, s.upcase, s.size, s.probe]
    end

    define_method(:instance_def) do
      def to_s = "child of " + super
      to_s
    end

    def outer
      self.class.send(:define_method, :inner) do
        o = Object.new
        def o.to_s = "object: " + super.split(":").first
        [o.to_s, greet("x")]
      end
      inner
    end
  end

  c = Child.new
  p c.greet("bo")
  p c.singleton
  p c.instance_def
  p c.outer

  class Child
    define_method(:after) do
      a = +"z"
      def a.frozen? = !super
      a.frozen?
    end
  end
  p c.after
end
