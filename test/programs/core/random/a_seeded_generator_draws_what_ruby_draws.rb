# Every way of drawing a number, a byte or an element with a given seed, and
# what a generator is as an object: ruby and zr draw the same.
def t
  p yield
rescue SystemCallError => e
  p e.class # each C library words the message its own way
rescue StandardError => e
  puts "#{e.class}: #{e.message.sub(/0x\h+/, "XX")}"
end
[0, 1, 5, -5, 2**31, 2**32 - 1, 2**32, 2**32 + 5, (7 << 32) + 5, 2**62, 2**63, 2**64 - 1, 2**64, 2**64 + 5, 3 << 90, -(3 << 90), 2**20000 + 7, 1.9, 3r, Complex(4, 0)].each do |seed|
  r = Random.new(seed)
  p [r.seed, r.rand(1000), r.rand, r.rand(1..6), r.rand(1...6), r.rand(2.5), r.rand(1.0..2.0), r.rand(1.0...2.0), r.bytes(7), r.rand(2**40), r.rand(2**70), r.rand(2**32), r.rand(2**32 - 1), r.rand(2**33 + 1)]
  700.times { r.rand(3) }
  p r.rand(1 << 61)
end
r = Random.new(42)
p 1300.times.map { r.rand(100) }.sum, r.rand(-5..5), r.rand(-5...5), r.rand(2**62..2**62 + 10), r.rand(-(2**62)..2**62 - 1), r.rand(-(2**70)..2**70)
t { r.rand(0) }
t { r.rand(-1) }
t { r.rand(nil) }
t { r.rand(1..) }
t { r.rand(..1) }
t { r.rand(5..1) }
t { r.rand(1...1) }
t { r.rand("1") }
t { r.rand(1, 2) }
t { r.rand(-1.5) }
t { r.rand(0.0) }
t { r.rand(Float::NAN) }
t { r.rand(Float::INFINITY) }
t { r.rand(:a..:b) }
t { r.rand(1r..2r) }
t { r.rand(1..2.5) }
t { r.rand(3.7) }
t { r.rand(5r) }
t { Random.rand(1, 2, 3) }
t { Random.rand(0) }
t { Random.rand(nil) }
t { Random.rand("x") }
t { rand("x") }
t { rand(1, 2) }
srand(7)
t { [rand, rand(0), rand(nil), rand(10), rand(-10), rand(1.9), rand(3.9), rand(1..6), rand(1...2), rand(5..1), rand(2**70), rand(1.0..1.5)] }
t { [Random.rand, Random.rand(3), Random.rand(1..3), Random.rand(2.0), Random.random_number, Random.random_number(10), Random.random_number(0), Random.random_number(-3), Random.random_number(1..4), Random.random_number(nil), Random.bytes(3), Random.seed] }
t { r.random_number("x") }
t { r.random_number(1, 2) }
t { [r.random_number, r.random_number(10), r.random_number(0), r.random_number(1.5)] }
t { rand(1..) }
t { rand(..5) }
t { srand(99); srand }
t { Random.srand(99); Random.srand }
a = Random.new(3); 10.times { a.rand }
b = a.dup
p a == b, a.rand == b.rand, a == b, a.equal?(b), a != Random.new(3), Random.new(3) == Random.new(3), Random.new(3) == Random.new(4), Random.new(3) == 3
c = Class.new(Random).new(3)
p c == Random.new(3), Random.new(3) == c, c.rand(100), c == c.clone
b.rand
p a == b
d = Marshal.load(Marshal.dump(a))
p d == a, d.rand(1000) == a.rand(1000), d.seed
p a.send(:marshal_dump).then { |x| [x[0].bit_length, x[0] % 1000003, x[1], x[2]] }
t { x = Random.allocate; x.send(:marshal_load, [5, 624, 9]); [x.seed, x.rand(100), x.rand(100), x.send(:left)] }
t { x = Random.allocate; x.send(:marshal_load, [-5, 1]); [x.seed, x.rand(100), x.rand(100), x.send(:left)] }
t { x = Random.allocate; x.send(:marshal_load, [2**30000 + 12345, 3, 7.5]); [x.seed, x.rand(100), x.rand(100), x.send(:left)] }
t { x = Random.allocate; x.send(:marshal_load, [5, 0, 9]) }
t { x = Random.allocate; x.send(:marshal_load, [5, 625, 9]) }
t { x = Random.allocate; x.send(:marshal_load, []) }
t { x = Random.allocate; x.send(:marshal_load, 5) }
t { x = Random.new(1).freeze; [x.rand(100), x.frozen?] }
t { Random.new(1).freeze.send(:initialize, 5) }
t { Random.new(1).freeze.send(:marshal_load, [1, 1, 1]) }
t { x = Random.allocate; [x.rand.class, x.seed.class, x.bytes(2).size] }
t { Random.new(nil) }
t { Random.new("5") }
t { Random.new(1, 2) }
t { Random.new(1).instance_variables }
t { Random.new(1).inspect.sub(/0x\h+/, "XX") }
t { [0, 1, 3, 4, 5, 8].map { |n| Random.new(1).bytes(n) } }
t { Random.new(1).bytes(-1) }
t { Random.new(1).bytes(2.9) }
t { Random.new(1).bytes("2") }
t { Random.new(1).bytes(2).encoding }
t { [Random.urandom(0), Random.urandom(5).size, Random.urandom(1000).size, Random.urandom(1000).bytes.uniq.size > 200, Random.urandom(3).encoding] }
t { Random.urandom(-1) }
t { Random.new_seed.class }
g = Random.new(11)
t { [[], [1], [1, 2], [*1..5], [*1..20], [*1..300]].map { |x| x.shuffle(random: g) } }
t { x = [*1..700]; x.shuffle!(random: g).equal?(x) && x }
t { [1, 2].freeze.shuffle!(random: g) }
t { [1].freeze.shuffle!(random: g) }
t { [[], [1], [1, 2], [*1..5]].map { |x| x.sample(random: g) } }
t { (0..12).map { |n| [*1..12].sample(n, random: g) } }
t { [*1..1000].sample(11, random: g) }
t { [*1..3000].sample(15, random: g) }
t { [*1..3000].sample(40, random: g) }
t { [*1..30000].sample(100, random: g) }
t { [*1..100].sample(99, random: g) }
t { [*1..100].sample(200, random: g).size }
t { [1, 2].sample(-1, random: g) }
t { Class.new(Array).new([1, 2, 3]).sample(3, random: g).class }
t { Class.new(Array).new([*1..30]).sample(25, random: g).class }
t { Class.new(Array).new([1, 2, 3]).shuffle(random: g).class }
o = Object.new
def o.rand(n) = n / 2
t { [[*1..9].shuffle(random: o), [*1..9].sample(random: o), [*1..9].sample(3, random: o), [*1..40].sample(30, random: o)] }
def o.rand(n) = n
t { [*1..9].shuffle(random: o) }
def o.rand(n) = -1
t { [*1..9].shuffle(random: o) }
def o.rand(n) = "x"
t { [*1..9].shuffle(random: o) }
def o.rand(n) = 1.5
t { [*1..9].shuffle(random: o) }
f = Object.new.extend(Random::Formatter)
def f.bytes(n) = "\x12\x34\x56\x78\x9a\xbc\xde\xf0\x11\x22\x33\x44\x55\x66\x77\x88"[0, n].b
t { [f.random_number, f.random_number(10), f.random_number(1..6), f.random_number(2.5), f.random_number(2**70 - 3), f.rand, f.random_number(1.0..2.0), f.random_number(2**35)] }
def f.bytes(n) = "\xff".b * n
t { [f.random_number, f.random_number(1.0..2.0), f.random_number(1.0...2.0), f.random_number(256)] }
def f.bytes(n) = "a"
t { f.random_number }
t { f.random_number(5) }
def f.bytes(n) = "a" * 30
t { f.random_number }
def f.bytes(n) = nil
t { f.random_number }
srand(5)
t { [[1, 2, 3].shuffle, [1, 2, 3].sample, [*1..10].sample(4), rand(1..100)] }
