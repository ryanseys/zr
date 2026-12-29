# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "bitwise operators on integers" do
  a = 12
  b = 10
  puts a & b
  puts a | b
  puts a ^ b
  puts a << 2
  puts a >> 2
  puts ~a
end

part "complex polar constructor" do
  p Complex.polar(2, 0)
end

part "complex rational class" do
  # .class on Complex/Rational values (variables and literal calls).
  a = Complex(2, 3)
  p a.class
  r = Rational(1, 2)
  p r.class
  p Complex(1,1).class
end

part "float adjacent representable values" do
  p 1.0.next_float > 1.0
  p 1.0.prev_float < 1.0
  p 1.0.next_float.prev_float == 1.0
  p 3.14.next_float.class
end

part "float numerator denominator on non finite" do
  # Infinity/NaN have no rational form, so `numerator` returns the float
  # itself and `denominator` returns 1 -- CRuby never raises here.

  p Float::INFINITY.numerator
  p Float::INFINITY.denominator
  p Float::NAN.numerator
  p((-Float::INFINITY).numerator)
  p 0.5.numerator, 0.5.denominator
end

part "int bits bignum mask" do
  # Integer#allbits?/#anybits?/#nobits? with a Bignum mask: an int receiver
  # cannot cover a mask that exceeds int64 (allbits? is false); anybits?/nobits?
  # test the mask's low 64 bits.
  a = 14; b = 2 ** 100
  p(a.allbits?(b))
  p(a.anybits?(b))
  p(a.nobits?(b))
  p(a.allbits?(6))
  p(a.anybits?(1))
  p(a.nobits?(1))
  p(255.anybits?(2 ** 64))
  p(255.anybits?(2 ** 64 + 1))
end

part "int sentinel class nilclass" do
  # .class on an int/float slot holding the nil sentinel (a nil-returning
  # <=>, Complex#infinite? on a finite value) reports NilClass, matching
  # how p prints it -- not the slot's static Integer/Float.
  z = Complex(2, 3).infinite?
  p z
  p z.class
end

part "integer bit predicates float argument" do
  p 42.allbits?(1.5)
  p 42.anybits?(1.5)
  p 42.nobits?(1.5)
end

part "integer numeric projection" do
  p 3.9.to_int
  p((-3.9).to_int)
  p 5.abs2
  p 5.i
  p 5.real
  p 5.imaginary
  p 5.imag
  p 5.rect
  p 5.rectangular
  p 5.polar
  p((-5).polar)
  p 5.arg
  p((-5).arg)
  p 5.angle
  p 5.phase
  p 5.conj
  p 5.conjugate
  p 5.finite?
  p 5.infinite?
  p 5.real?
  p 7.quo(2.0)
  p 10.quo(4.0)
end

part "kernel complex" do
  # Kernel#Complex(re, im) builds a Complex value (imaginary part defaults
  # to 0).
  p Complex(2, 3)
  p Complex(1)
  p Complex(2.5, -1.5)
  p Complex(0, 1)
  p(Complex(1, 2) + Complex(3, 4))
  p(Complex(2, 3) * Complex(1, 1))
end

part "negative zero phase" do
  p (-0.0).angle
  p (-0.0).arg
  p (-0.0).phase
  p (-0.0).polar
  p (0.0).phase
end

part "nil rationalize variable" do
  # NilClass#rationalize (and #to_r) return (0/1), including when the nil is
  # held in a variable (a nil-only local widens to a boxed poly value).
  r = nil
  p(r.rationalize)
  p(r.to_r)
  p(nil.rationalize)
end

part "nil to r rational" do
  # NilClass#to_r returns Rational(0, 1), not float zero.
  p nil.to_r                       # (0/1)
  p nil.to_r == Rational(0, 1)     # true
  p nil.to_r + Rational(1, 2)      # (1/2)
end

part "polyarray insert delete at" do
  # Array#insert / #delete_at on a poly array (heterogeneous elements): insert
  # shifts boxed slots and boxes the inserted value; delete_at returns the
  # removed element.
  arr = [1, "two"]
  arr.insert(1, :mid)
  p arr.size
  p arr[1]
  removed = arr.delete_at(0)
  p removed
  p arr.size
  arr.insert(-1, 9.5)
  p arr[arr.size - 1]
  # an index read from a mixed Array is still an Integer index
  idxs = [0, "x"]
  arr.insert(idxs[0], :head)
  p arr[0]
end

part "round digits beyond long raise rangeerror" do
  [2**64, -(2**64), 2**31].each do |d|
    begin
      p 1.5.round(d)
    rescue RangeError => e
      puts "#{e.class}: #{e.message}"
    end
    begin
      p 15.round(d)
    rescue RangeError => e
      puts "#{e.class}: #{e.message}"
    end
    begin
      p 1.5.round(d, half: :even)
    rescue RangeError => e
      puts "#{e.class}: #{e.message}"
    end
  end
end

part "sort by rational key" do
  # sort_by / min_by / max_by order by a Rational or a Bignum key, as Array#sort
  # and #max order Rationals.
  p [3, 1, 2].sort_by { |n| Rational(n, 2) }
  p [3, 1, 2].min_by { |n| Rational(n, 2) }
  p [3, 1, 2].max_by { |n| Rational(n, 2) }

  # a descending key, so the answer is not the identity either way
  p [3, 1, 2].sort_by { |n| Rational(10 - n, 3) }
  p [3, 1, 2].min_by { |n| Rational(10 - n, 3) }

  # a Bignum key
  p [3, 1, 2].sort_by { |n| 10**20 * n }
  p [3, 1, 2].max_by { |n| 10**20 * n }

  # the count forms and a hash receiver take the same route
  p [3, 1, 2].min_by(2) { |n| Rational(n, 2) }
  p({ "a" => 3, "b" => 1 }.sort_by { |k, v| Rational(v, 2) })
  p [1.5, 0.5].sort_by { |f| f.to_r }

  # the count form orders its keys the same way, so a String or Symbol key works
  # there too
  p %w[pear fig apple].min_by(2) { |w| w }
  p [:c, :a, :b].max_by(2) { |s| s }
  p [[2, 9], [1, 0]].min_by(1) { |a| a }
end

part "step mixes a positional limit and step with the by and to" do
  # Numeric#step accepts positional (limit, step) and/or keyword (by:, to:) forms.
  1.step(by: 2, to: 9) { |i| print i, " " }
  puts

  1.step(9, 2) { |i| print i, " " }
  puts

  1.step(to: 5) { |i| print i, " " }
  puts

  10.step(by: -3, to: 1) { |i| print i, " " }
  puts

  # Float step moves the whole iteration into the Float domain.
  1.step(2.0, 0.5) { |i| print i, " " }
  puts

  # Positional limit with a keyword step.
  0.step(10, by: 5) { |i| print i, " " }
  puts
end

part "step takes by and to as keywords and the same bounds" do
  1.step(by: 2, to: 10) { |i| print i, " " }
  puts
  1.step(10, 2) { |i| print i, " " }
  puts
  1.step(to: 5) { |i| print i, " " }
  puts
  10.step(by: -3, to: 1) { |i| print i, " " }
  puts
end
