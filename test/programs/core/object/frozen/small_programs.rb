# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "clone honors the freeze keyword" do
  a = "hi".freeze
  p a.clone.frozen?
  p a.clone(freeze: false).frozen?
  p a.clone(freeze: true).frozen?
  b = "yo"
  p b.clone.frozen?
  p b.clone(freeze: true).frozen?
end

part "dup and clone on collections follow the frozen rule" do
  # dup: fresh unfrozen payload (mutable even when the source is
  # frozen, and mutating it leaves the source untouched); clone:
  # carries the frozen flag.

  arr = [1].freeze
  d = arr.dup
  d << 2
  puts d.length
  puts arr.length
  puts d.frozen?
  puts arr.clone.frozen?
end

part "freeze is shallow so a frozen containers elements stay" do
  inner = [1, 2]
  b = [inner]
  b.freeze
  inner[0] = 99
  puts inner[0]
  puts b.frozen?
end

part "frozen predicate flips after freeze and freeze returns" do
  a = [1]
  puts a.frozen?
  b = a.freeze
  puts a.frozen?
  puts b.frozen?
end

part "repeated freeze is a silent no op" do
  c = "hi"
  c.freeze
  c.freeze
  puts c.frozen?
end

part "value type frozen" do
  a = Complex(2, 3)
  p a.frozen?
  a.freeze
  p a.frozen?
  r = Rational(1, 2)
  p r.frozen?
  g = (1..3)
  p g.frozen?
  p 5.frozen?
  p :sym.frozen?
  p 1.5.frozen?
  p nil.frozen?
  p true.frozen?
end
