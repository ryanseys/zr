# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "define singleton method compiles on a local receiver the" do
  # `obj.define_singleton_method(:m) { }` compiled on a CONSTANT receiver and
  # stopped the build on a LOCAL one -- the same object, the same synthesized
  # singleton subclass, and `def obj.m` on that local works. The emitter
  # re-derived "is this a singleton receiver?" from the receiver's type, and a
  # local that also carries a `def obj.m` has widened to poly by then, so the
  # call reached the unsupported-feature diagnostic.
  class K
    def base = "base"
  end

  k = K.new
  k.define_singleton_method(:dsm) { "dsm-local" }
  p k.dsm
  p k.base

  # alongside a def on the same local: both land on one subclass
  d = K.new
  def d.plain = "plain"
  d.define_singleton_method(:also) { "also" }
  p d.plain
  p d.also

  # the constant spelling, unchanged
  CFG = K.new
  CFG.define_singleton_method(:on_const) { "const" }
  p CFG.on_const

  # and the rest of the singleton surface still resolves
  e = K.new
  def e.extra = "extra"
  p e.extra
  class << e
    def blockform = "bf"
  end
  p e.blockform
  module M
    def from_mod = "mod"
  end
  f = K.new
  f.extend(M)
  p f.from_mod
  p f.base
end

part "extend module super" do
  module Deco
    def render(text) = "[#{super}]"
  end
  module Loud
    def render(text) = super.upcase
  end
  class Plain
    def render(text) = text
  end

  o = Plain.new
  o.extend(Deco)
  p o.render("x")

  q = Plain.new
  q.extend(Loud)
  p q.render("ab")

  r = Plain.new
  p r.render("plain")

  module Adder
    def bump(n) = super + n
  end
  class Base
    def bump(n) = n * 10
  end
  b = Base.new
  b.extend(Adder)
  p b.bump(3)

  module NoSuper
    def render(text) = "<#{text}>"
  end
  s = Plain.new
  s.extend(NoSuper)
  p s.render("y")
end

part "extend module with user module via runtime call" do
  module Sayer
    def say; "said"; end
  end
  module Speaker; end
  Speaker.extend(Sayer)
  puts Speaker.say
  puts Speaker.respond_to?(:say)
end
