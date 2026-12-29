# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a bignum negates and rounds at a negative precision float" do
  # Bignum -@ / round / ceil / floor (incl. negative precision); Float <=> NaN
  # is nil; Float arg/angle/phase (Integer 0 or Float PI by sign).
  b = 2 ** 100
  p(-b)
  p(-(-b))
  p b.round
  p b.round(-2)
  p b.floor(-2)
  p b.ceil(-2)
  p((0 - b).round(-2))
  p(Float::NAN <=> 1.0)
  p(1.0 <=> 2.0)
  p(2.0 <=> 2.0)
  p(Float::NAN <=> Float::NAN)
  p((-1.5).angle)
  p(1.5.arg)
  p(1.5.phase)
end

part "a complex raised to a rational power" do
  p(Complex(2, 3) ** Rational(2, 1))
  p(Complex(2, 3) ** Rational(1, 2))
  p(Complex(2, 3) ** Rational(3, 1))
end

part "a float compares against a bignum by value" do
  p(3.0 <=> (10**30))
  p((10**30) <=> 3.0)
  p(3.0 <=> (10**30) * -1)
  p(1e40 <=> (10**30))
  p(3.0 <=> 3)
end

part "a nested write lands on the inner array when both" do
  # A nested write g[r][c] = v where r/c come from destructuring must land on
  # the inner array, for String and Float arrays too.
  grid = [["a", "b"], ["c", "d"]]
  cells = [[0, 1]]
  r, c = cells.first
  grid[r][c] = "X"
  p grid
  fg = [[1.0, 2.0]]
  fr, fc = [[0, 1]].first
  fg[fr][fc] = 9.0
  p fg
end

part "a sum block written with do end runs its leading" do
  # Array#sum with a do...end block containing a leading local assignment: the
  # per-iteration leading statements must not emit a #line directive mid
  # statement-expression (a stray '#').
  r = [1, 2, 3].sum do |t|
    x = t * 2
    x
  end
  p r
  f = [1.0, 2.0].sum do |t|
    y = t + 1.0
    y
  end
  p f
end

part "allbits is true only when every bit in the mask is set" do
  # Basic, subset, zero mask, single bit, large value and a negative
  # receiver -- the same matrix nobits? and anybits? are held to.

  puts 255.allbits?(255)
  puts 255.allbits?(128)
  puts 0.allbits?(0)
  puts 42.allbits?(0)
  puts 5.allbits?(6)
  puts 8.allbits?(3)
  puts 4.allbits?(4)
  puts 4.allbits?(2)
  puts 0xFFFF.allbits?(0xFF00)
  puts((-1).allbits?(255))
  puts 0.allbits?(1)
end

part "anybits is true when at least one bit in the mask is set" do
  puts 255.anybits?(128)
  puts 255.anybits?(1)
  puts 0.anybits?(1)
  puts 16.anybits?(8)
  puts 4.anybits?(2)
  puts 0.anybits?(0)
  puts 42.anybits?(0)
  puts 6.anybits?(4)
  puts 6.anybits?(2)
  puts((-1).anybits?(1))
  puts((-4).anybits?(4))
  puts 0xFF00.anybits?(0x0100)
end

part "between and clamp take a rational bound against an integer" do
  p(2.between?(1, Rational(5, 2)))
  p(5.clamp(1, Rational(9, 2)))
  p(5.clamp(1, Rational(11, 2)))
  p(2.5.clamp(1, Rational(9, 2)))
  p(2.between?(Rational(1, 1), 5))
end

part "between compares a bignum receiver against bignum bounds" do
  p((2 ** 150).between?(1, 2 ** 100))
  p((2 ** 150).between?(2 ** 100, 2 ** 200))
  p((10 ** 40).between?(10 ** 39, 10 ** 41))
end

part "between compares a small integer against bignum bounds" do
  p 50.between?(1, 2 ** 100)
  p 50.between?(2 ** 100, 2 ** 200)
  p (2 ** 100).between?(1, 2 ** 200)
  p 5.between?(1, 10)
end

part "catch" do
  # Test catch/throw

  result = catch(:done) do
    throw :done, 42
    999  # unreachable
  end
  puts result  # 42

  # catch without throw returns block value
  result2 = catch(:nope) do
    100
  end
  puts result2  # 100

  # Nested catch (same type)
  result3 = catch(:outer) do
    catch(:inner) do
      throw :outer, 77
    end
    0
  end
  puts result3  # 77

  puts "done"
end

part "conjugate and conj negate the imaginary part of a complex" do
  # conjugate/conj on a Complex read out of a poly container: dispatch on the
  # runtime tag (negate the imaginary part) instead of returning an opaque value.
  xs = [Complex(1, 2), Complex(3, 4)]
  p xs[1].conjugate.real.round(3)
  p xs[0].conjugate.imaginary
  p xs[1].conj.real
end

part "do while post test loop" do
  # Prism's PM_LOOP_FLAGS_BEGIN_MODIFIER (= 4, bit 2) marks
  # `begin..end while cond` / `begin..end until cond` as post-test
  # loops — body runs at least once, also when the condition is
  # false on entry.

  ran = 0
  begin
    ran += 1
  end while ran > 99      # cond false on entry → post-test runs body once
  puts ran                # 1

  ran2 = 0
  begin
    ran2 += 1
  end until ran2 < 99     # cond true on entry → post-test runs body once
  puts ran2               # 1

  # Sanity: bare pre-test `while` with cond false on entry runs zero
  # times.
  ran3 = 0
  while ran3 > 99 do ran3 += 1 end
  puts ran3               # 0
end

part "fetch nil default distinguishes zero" do
  # hash.fetch(k, nil).nil? distinguishes missing-key from a 0 value.
  h0 = {k: 0}
  v0 = h0.fetch(:k, nil)
  puts v0.nil? ? "missing" : "found-0"

  hm = {}
  vm = hm.fetch(:k, nil)
  puts vm.nil? ? "missing" : "found-m"

  h1 = {k: 42}
  v1 = h1.fetch(:k, nil)
  puts v1.nil? ? "missing" : "found-#{v1}"

  hs = {"a" => 0}
  vs = hs.fetch("a", nil)
  puts vs.nil? ? "missing-str" : "found-str-#{vs}"

  hsm = {}
  vsm = hsm.fetch("a", nil)
  puts vsm.nil? ? "missing-str-key" : "found-str-bad"
end

part "float array sort" do
  a = [3.5, 1.25, 2.0, 0.75, 4.125]
  b = a.sort
  puts b.length

  i = 0
  while i < b.length
    puts b[i]
    i = i + 1
  end

  # Source unchanged.
  puts a[0]
  puts a[1]
end

part "float infinite nil" do
  # Float#infinite?: nil for a finite value, -1 / +1 for -Inf / +Inf.
  p 0.0.infinite?
  p 3.14.infinite?
  p (1.0 / 0.0).infinite?
  p (-1.0 / 0.0).infinite?
  puts((1.0 / 0.0).infinite? ? "inf" : "finite")
  puts(2.5.infinite? ? "inf" : "finite")
end

part "float next prev" do
  # Float#next_float / prev_float — adjacent IEEE 754 representable
  # values via libm's nextafter.
  puts 1.0.next_float
  puts 1.0.prev_float
  puts 0.0.next_float
  puts 0.0.prev_float
end

part "float rationalize answers the simplest fraction inside the" do
  p 0.333333.rationalize(Rational(1, 1000))
  p 0.5.rationalize(Rational(1, 100))
  p 0.333333.rationalize(0.001)
  p 0.333333.rationalize
end

part "float step with a nan bound yields nothing and an infinite" do
  Float::NAN.step(2.0, 0.5) { |x| p x }; puts "a"
  1.0.step(Float::NAN, 0.5) { |x| p x }; puts "b"
  n = 0
  Float::INFINITY.step(2.0, 0.5) { |x| n += 1; break if n > 3 }
  p n
  1.0.step(3.0, 0.5) { |x| p x }
end

part "float zero p" do
  # Float#zero?: true only for 0.0 / -0.0.
  p 0.0.zero?
  p(-0.0.zero?)
  p 3.5.zero?
  p (1.0 - 1.0).zero?
  puts(0.0.zero? ? "z" : "nz")
end

part "int step expr block" do
  # Integer#step with a block in expression position — CRuby returns
  # the receiver, not 0.
  result = 1.step(5) { |x| x }
  puts result.inspect
  puts result.class
end

part "integer bit index" do
  # `Integer#[N]` returns bit N (0-indexed from the LSB) of the
  # integer, the same as `(n >> N) & 1`.

  # Static index
  n = 0b10110100
  puts n[0]    # 0
  puts n[1]    # 0
  puts n[2]    # 1
  puts n[3]    # 0
  puts n[4]    # 1
  puts n[5]    # 1
  puts n[6]    # 0
  puts n[7]    # 1

  # Dynamic index
  i = 0
  while i < 4
    puts n[i]
    i += 1
  end
  # 0 0 1 0
end

part "integer ceildiv" do
  # basic
  puts 7.ceildiv(2)
  puts 10.ceildiv(5)
  puts 11.ceildiv(5)

  # exact division
  puts 6.ceildiv(3)

  # zero dividend
  puts 0.ceildiv(3)

  # one
  puts 1.ceildiv(1)

  # negative
  puts((-7).ceildiv(2))
  puts 7.ceildiv(-2)
  puts((-7).ceildiv(-2))

  # large
  puts 1000001.ceildiv(1000)
end

part "integer divmod" do
  p 100.divmod(7)
  # Float#divmod returns [Integer, Float] — exercises the
  # tuple:int,float inspect arm.
  p 5.5.divmod(2)
end

part "integer literal large" do
  mod = 4_294_967_296
  puts mod
  puts 16_777_621 % mod

  hash = 2_166_136_261
  data = "spinel"
  i = 0
  while i < data.length
    hash = (hash * 16_777_619 + data.getbyte(i)) % mod
    i += 1
  end

  puts hash
end

part "integer pred" do
  # basic
  puts 5.pred
  puts 1.pred
  puts 0.pred

  # negative
  puts((-1).pred)
  puts((-100).pred)

  # large
  puts 1000000.pred
end

part "integer sqrt" do
  p Integer.sqrt(0)
  p Integer.sqrt(1)
  p Integer.sqrt(16)
  p Integer.sqrt(99)
  p Integer.sqrt(100)
  p Integer.sqrt(101)
  p Integer.sqrt(1_000_000)

  # Large-integer precision — beyond the 53-bit double mantissa.
  # A double-based sqrt would round and produce off-by-one results
  # for values above ~2^53; the Newton-method helper stays exact.
  p Integer.sqrt(2**53)
  p Integer.sqrt(2**53 + 1)
  p Integer.sqrt(2**60)
  p Integer.sqrt(2**62 - 1)
end
