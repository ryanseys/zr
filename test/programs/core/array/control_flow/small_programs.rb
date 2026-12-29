# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "float to s uses fixed for fractional 16 digit values" do
  # A 16-digit-integer-part float WITH a fraction prints fixed,
  # while an integer-valued 16-digit double stays scientific.

  puts 4503599627370495.5
  puts 1234567890123456.7
  puts(-4503599627370495.5)
  puts 9007199254740992.0
  puts 1e15
  puts 1e16
end

part "for loop over range and array" do
  # Arithmetic on the Range case works through the emitter's numeric
  # lowering and its runtime-checked fallback; an
  # `Array`'s elements aren't tracked per-element (`Poly`), so the
  # array case just displays each value.

  sum = 0
  for i in 1..5
    sum += i
  end
  puts sum
  puts i

  arr = [10, 20, 30]
  for el in arr
    puts el
  end
end

part "for loop reads the live array" do
  a = [1, 2, 3]
  seen = []
  for x in a
    seen << x
    a << x + 10 if x < 3      # append during iteration
  end
  p seen
  b = [1, 2, 3, 4]
  seen2 = []
  for y in b
    seen2 << y
    b.pop if y == 1           # shrink during iteration
  end
  p seen2
  c = [1, 2, 3]
  seen3 = []
  for z in c
    seen3 << z
    c[1] = 99 if z == 1       # rewrite upcoming slot
  end
  p seen3
end
