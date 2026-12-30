P = Data.define(:x)
begin
  P.new(y: 1)
rescue ArgumentError => e
  p e.message
end
begin
  P.new
rescue ArgumentError => e
  p e.message
end

# `Data#initialize` takes the members as one Hash too, as `super(hash)` in
# a program's own `initialize` gives them.
Pair = Data.define(:x, :y)
Empty = Data.define
Placed = Data.define(:x, :y) { def initialize(x, y = 5) = super({ x: x, y: y }) }
Merged = Data.define(:x, :y) { def initialize(**given) = super({ x: 0, y: 1 }.merge(given)) }
Listed = Data.define(:x, :y) { def initialize(*list) = super(*list) }
def try(klass, ...) = p(klass.allocate.tap { |data| data.send(:initialize, ...) }) rescue p($!)
[{ x: 1, y: 2 }, { "x" => 1, "y" => 2 }, Class.new(Hash).new.update(x: 1, y: 2), { x: 1 }, { x: 1, y: 2, z: 3 }, {}, 5, nil].each { |given| try(Pair, given) }
try(Pair)
try(Pair, { x: 1, y: 2 }, 3)
try(Pair, 1, x: 1, y: 2)
try(Placed, 1)
try(Merged, x: 7)
try(Listed, x: 1, y: 2)
try(Empty)
try(Empty, {})
try(Empty, { x: 1 })
p((Pair.new(1, 2).send(:initialize, { x: 3, y: 4 }) rescue $!))
