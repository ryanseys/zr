# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "positional install still beats a block installed accessor" do
  # ...and the pass's own job is untouched: a block-installed accessor still
  # loses to the `def` written below it, and so does a macro a class method
  # expands. A fix that made `dyn_defs` refuse more than it should would show
  # up here and nowhere else.

  class Blocked
    [:y].each { |a| attr_writer(a) }
    def y=(v)
      @y = [v, v]
    end
    attr_reader :y
  end
  class Macro
    def self.make(n) = attr_writer(n)
    make :z
    def z=(v)
      @z = [v, v]
    end
    attr_reader :z
  end
  b = Blocked.new
  b.y = 1
  p b.y
  m = Macro.new
  m.z = 2
  p m.z
end

part "yield carries keywords" do
  def m1
    yield 1, a: 2, b: 3
  end
  m1 { |x, **kw| p [x, kw] }
  m1 { |x, kw| p [x, kw] }

  def m2(h)
    yield 1, **h
  end
  m2({}) { |*a| p a }
  m2({z: 9}) { |*a| p a }

  def m3(h)
    yield(**h)
  end
  m3({}) { |*a| p a }
  m3({q: 1}) { |*a| p a }

  def m4(arr, h)
    yield(*arr, **h)
  end
  m4([1,2], {}) { |*a| p a }
  m4([1,2], {k: 3}) { |*a| p a }

  def m5
    yield a: 1
  end
  m5 { |kw| p kw }
  m5 { |a:| p a }
end

part "yield takes splat arguments" do
  # `HirNode::Yield` carries the same `Vec<ArrayElem>` a Call's positional
  # args do, so a splat flattens at runtime and the block then binds from
  # the result through its ordinary parameter machinery -- auto-splat,
  # rest, and nil-padding of surplus params all included.

  def m(*a); yield(*a); end
  p(m(1, 2) { |x, y| [x, y] })
  p(m(1) { |x, y| [x, y] })
  p(m() { |x, y| [x, y] })

  def mix(*a); yield(0, *a, 9); end
  p(mix(1, 2) { |*z| z })

  def empty; yield(*[]); end
  p(empty { |*z| z })

  def kwmix(*a); yield(*a, k: 1); end
  p(kwmix(1) { |x, k:| [x, k] })

  class W
    def initialize(n); @n = n; end
    attr_reader :n
  end
  def objs; yield(*[W.new(1), W.new(2)]); end
  p(objs { |a, b| a.n + b.n })
end
