# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a write past the end fills the gap with nil not the" do
  # `a[n] = v` past the end fills the gap with nil, not the element type's zero
  # value.
  a = ["x"]
  a[3] = "y"
  p a
  b = [1]
  b[3] = 5
  p b
  f = [1.0]
  f[2] = 2.0
  p f
  p a[1]
  p b[1]
  p f[1]
  p a.compact
  p b.compact
end

part "array new n stores one shared container in every slot" do
  # Array.new(n, <empty container literal>) fills every slot with ONE
  # shared container object (CRuby aliasing: mutating a[0] shows in a[1]).
  p Array.new(2, [])
  p Array.new(2, {})
  a = Array.new(2, [])
  a[0] << 1
  p a
  p Array.new(3, 7)
  p Array.new(2, "s")
end

part "array new with no argument is an empty unfrozen array that" do
  p Array.new.frozen?
  p Array.new.class
  p Array.new.size
  p Array.new.empty?
  p Array.new(0).size
  a = Array.new
  p a.size
  a = Array.new
  a << 1
  p a
  p a.shift(1)
  b = Array.new
  p b.pop(1)
end

part "array try convert and hash try convert answer nil for what" do
  p Array.try_convert([1, 2])
  p Array.try_convert("no")
  p Hash.try_convert({ a: 1 })
  p Hash.try_convert(5)
end

part "bsearch find any mixed" do
  p((1..100).bsearch { |x| x*x >= 50 ? x*x - 50 : nil })
  p((0..100).bsearch { |x| 100 - x*x })
  p((1..10).bsearch { |x| x >= 4 })
  p((1..100).bsearch { |x| x < 8 ? 1 : (x == 8 ? 0 : -1) })
  p [1, 3, 7, 9, 12].bsearch { |x| x < 9 ? nil : (x == 9 ? 0 : -1) }
  p [1, 3, 7, 9, 12].bsearch { |x| x - 7 }
  p((1..10).bsearch { |x| x - 8 })
end

part "by a negative count raises argumenterror" do
  # Array#* with a negative count raises ArgumentError (was: silently []).
  w = %w[a] * 0
  p w
  begin
    %w[a] * -3
  rescue ArgumentError => e
    puts "AE2: #{e.message}"
  end
end

part "empty array literal receiver" do
  # An empty `[]` literal used directly as a receiver has no element type, and
  # the forms below had no arm that would claim it, so the call was refused
  # outright. They join the receivers that settle on an empty poly array.
  p([].each_with_index.to_a)
  p([].frozen?)
  p([].partition { |pa| pa })
  p([].take_while { |tw| tw })
  p([].drop_while { |dw| dw })

  # the forms that already worked keep working
  p([].min)
  p([].sum)
  p([].size)
  p([] + [1, 2])
  p([].map { |ma| ma })
  p([].each_slice(2).to_a)
  p([].join("-"))

  # and a non-empty literal receiver is unchanged
  p([1, 2].each_with_index.to_a)
  p([1, 2].frozen?)
  p([1, 2].partition { |pb| pb > 1 })
end

part "enum terminal chunk zip lazy" do
  # Enumerator terminals over slice/chunk enumerators, string byte enumerator,
  # boolean chunk keys, zip with a Range argument, and lazy take(n).to_a.
  p "hi".each_byte.to_a
  p [1, 2, 3, 4].each_slice(2).count
  p [1, 2, 3, 4].each_slice(2).to_h
  p [1, 2, 3].each_cons(2).count
  p [1, 1, 2, 3].chunk { |x| x }.map { |k, v| k }
  p [1, 2, 3, 4].chunk { |x| x.even? }.to_a
  p [1, 2, 3].zip(4..6)
  p [1, 2].zip([3, 4], 5..6)
  p (1..Float::INFINITY).lazy.map { |x| x * x }.take(3).to_a
  p [1, 2, 3, 4].take(2).to_a
end

part "fill with a value the element kind cannot hold widens the" do
  # Array#fill whose value another element kind cannot hold must widen the array,
  # not store the value's raw bits (an int array filled with :a held garbage).
  a = [1, 2, 3]
  a.fill(:a)
  p a
  b = [1, 2, 3, 4]
  b.fill(:z, 2)
  p b
  c = [1, "x", 2]
  c.fill("y")
  p c
  d = [1, 2, 3]
  d.fill(9)
  p d
  e = [1.0, 2.0]
  e.fill(0.5)
  p e
end

part "float round digits cruby" do
  # Rounding at a positive digit count by scaling with a power of ten reads the
  # scaled product's own representation error as part of the value: 64.781995 *
  # 1e5 is 6478199.4999999991, so the digit that should round up rounds down and
  # the answer comes out a decimal short. Each form compensates the way CRuby
  # compensates, and the compensations differ per form on purpose.
  vals = [44.781995, -44.781995, 64.781995, -64.781995, 2.675, -2.675, 1.005,
          0.5, 1.5, 2.5, -1.5, 65.1848, 32.669, -85320.29, 66471.846,
          123456789.987654321, 0.1, 1e-8, -1e-8]
  vals.each do |v|
    p [v.round(5), v.round(2), v.floor(3), v.ceil(3), v.truncate(3),
       v.round(3, half: :even), v.round(3, half: :down), v.round(3, half: :up)]
  end

  # digit counts at and below zero answer an Integer, unchanged by any of this
  p [1234.5678.round(0), 1234.5678.round(-2), (-1234.5678).round(-2),
     1234.5678.floor(-2), 1234.5678.ceil(-2), 1234.5678.truncate(-2)]

  # a digit count only known at run time takes the same route
  n = 5
  p [64.781995.round(n), 64.781995.floor(n), 64.781995.ceil(n), 64.781995.truncate(n)]

  # past the value's reach the value is answered unchanged
  p [1.0e20.round(5), 1.0e-300.round(5), 0.0.round(5), (-0.0).round(5)]
end

part "float round ndigits return type" do
  # Float#ceil/floor/round/truncate return type is value-based on a
  # literal ndigits, matching CRuby: Integer when ndigits <= 0 (or
  # absent), Float when > 0. (A non-literal ndigits stays Float.) Values
  # stay numerically correct. See docs/float-rounding.md.

  # no-arg -> Integer
  puts 1.9.ceil.class
  puts 1.9.floor.class
  puts 1.5.round.class
  puts 1.9.truncate.class

  # any ndigits arg -> Float
  puts 1.9.ceil(0).class
  puts 1.9.ceil(-1).class
  puts 1.111.ceil(1).class
  puts 1.9.round(0).class
  puts 1.9.round(-1).class
  puts 1.234.round(2).class
  puts 1.9.truncate(-1).class

  # numerically-correct values
  puts 1.9.ceil
  puts 1.234.round(2)
  puts 1.999.floor(1)
end

part "hash dig applies the hashs own default" do
  p Hash.new(0).dig(:x)
  p Hash.new { |h, k| "blk#{k}" }.dig(:x)

  h = Hash.new { |hh, k| hh[k] = Hash.new(9) }
  p h.dig(:a, :b)

  p Hash.new({ z: 3 }).dig(:x, :z)
  p({ a: { b: 1 } }.dig(:a, :b))
  p({ a: 1 }.dig(:b))
  p [1, 2].dig(5)
end

part "indexing reads from either end answers nil past the end" do
  a = [1, 2, 3]
  puts(a[0])
  puts(a[2])
  puts(a[-1])
  puts(a[10])
  a[1] = 99
  puts(a[1])
  puts(a.length)
  puts(a.size)

  rest = [3, 4]
  b = [1, 2, *rest, 5]
  puts(b.length)
  puts(b[2])
  puts(b[4])
end

part "integer digits accepts a bignum base" do
  # A bignum base is valid (the value simply fits in one digit when it is
  # smaller than the base); only radix < 2 is an ArgumentError.

  b = 2 ** 70
  p 255.digits(b)
  p 255.digits(b).class
end

part "join flattens a nested array under the same separator" do
  # Array#join flattens nested arrays recursively with the same separator.
  p [1, [2, 3], 4].join("-")
  p [[1, 2], [3, 4]].join(",")
  p [1, [2, [3, 4]]].join
  p [[1], "a", [2, [3]]].join("|")
  p [1, 2, 3].join("-")
end

part "join reaches three levels down and delete s not found" do
  # join flattens nested arrays under the same separator; delete's not-found
  # block supplies the answer.

  p [1, [2, [3, 4]], 5].join("-")
  p [[1], "a", [2, [3]]].join("|")
  p ["a", "b"].delete("z") { "missing" }
  p ["a", "b"].delete("a") { "missing" }
  p [1, 2].delete(9)
end

part "keyword hash in an array literal is an element" do
  # Keywords at the end of an array literal make one Hash element. When
  # they are only `**` splats and come out empty, no element is added.
  p [1, a: 2]
  p [a: 1, b: 2]
  h = {}
  p [**h], [1, **h]
  g = {x: 1}
  p [**g], [1, **g, **h]
  p [1, **h, c: 3]
end

part "last rindex sample fill and the set op siblings take their" do
  # The builtins accept the optional-`n` and variadic forms that Ruby
  # accepts: `last(n)`, `sample(n)`,
  # the block form of `rindex`, the fill span forms, and the variadic
  # set-op siblings `union`/`intersection`/`difference` (distinct from the
  # binary `|`/`&`/`-`). All oracle-verified against ruby.

  p [1, 2, 3].last(2)
  p [1, 2, 3].last(0)
  p [1, 2, 3].last(5)
  p [1, 2, 3, 2].rindex { |x| x < 3 }
  p [1, 2, 3, 2].rindex(2)
  p [1, 2, 3].union
  p [1, 2, 3].union([2, 3], [4])
  p [1, 2, 3, 4].intersection([2, 3, 4], [3, 4, 5])
  p [1, 2, 3].difference([2], [4])
  p [1, 1, 2].difference([2])
  a = [0, 0, 0]; a.fill(9); p a
  a = [0, 0, 0]; a.fill(9, 1, 1); p a
  a = [1, 2, 3]; a.fill(9, 1, 5); p a
  a = [1, 2, 3]; a.fill { |i| i }; p a
  a = [1, 2, 3, 4, 5]; a.fill(-2) { |i| i * 10 }; p a
  p [1, 2, 3].sample(2).length
  p [1, 2, 3].sample(5).sort
end

part "reject keeps the element it yielded and select reads it" do
  # Array#reject keeps the element that it gave the block. Array#select
  # and filter read the element at that index again after the block, so a
  # block that changes the Array changes what select keeps.
  a = [1, 2, 3, 4]
  p a.reject { |x| a.shift if x == 1; x.even? }, a
  a = [1, 2, 3, 4]
  p a.select { |x| a.shift if x == 1; x.odd? }, a
  a = [1, 2, 3, 4]
  p a.filter { |x| a[0] = 9 if x == 1; true }
  a = [1, 2, 3, 4]
  p a.reject { |x| a[0] = 9 if x == 1; false }
  a = [1, 2, 3]
  p a.select { |x| a.pop(2) if x == 1; true }
  a = [1, 2, 3]
  p a.reject { |x| a.pop(2) if x == 1; false }
  a = [1, 2]
  p a.reject { |x| a << 5 if x == 1; x.even? }
end

part "repeated permutation and combination of a long pick need no" do
  # A long pick walks with a loop: the first one comes at once, with no
  # SystemStackError. A short pick keeps ruby's order.
  p Array.new(100_000, nil).repeated_permutation(500_000) { break :ok }
  p Array.new(100_000, nil).repeated_combination(500_000) { break :ok }
  p [1, 2, 3].repeated_permutation(2).to_a
  p [1, 2, 3].repeated_combination(2).to_a
  p [1, 2].repeated_combination(3).to_a
  p [:a].repeated_permutation(1).to_a
end

part "sum adds exact values first and a float start at the end" do
  # Array#sum adds Integers and Rationals exactly, a Float start too, which
  # joins the exact sum at the end, as Ruby 4.1's rb_ary_sum does. The first
  # Float turns to the compensated walk; anything else adds with +.
  big = -(2**62 + 7)
  cases = [[[263, big], 0.0], [[263, big], 0], [[263.0, big], 0], [[263, big, 0.5], 0.0], [[263, big, 1r], 0.0], [[263, 2**70], 0.5],
           [[], 0.0], [[1r, 2], 0.0], [[0.1, 0.2, 0.3], 0], [[0.1, 0.2, 0.3], 0.0], [[1, 2], 1r], [[1, 0.5], 1r], [[1, "a"], 0] , [["a", "b"], ""],
           [[1, Float::NAN], 0.0], [[Float::INFINITY, -Float::INFINITY], 0], [[1, 2, 3], Complex(1, 1)], [[0.1, Complex(1, 2)], 0.0], [[1, Complex(0, 1), 0.5], 0.0]]
  cases.each do |items, init|
    p [items, init, items.sum(init)]
  rescue => e
    p [items, init, e.class]
  end
  p [1, 2, 3].sum(0.0) { |x| x * 1.5 }, [1, 2].sum { |x| x.to_r / 3 }
end

part "zip copies an array operand before the block runs" do
  # Array#zip takes the first items of each operand before the first row:
  # a copy of an Array, so a block that changes an operand or the receiver
  # changes only the receiver's later elements.
  a = [1, 2, 3]
  b = [4, 5, 6]
  c = [7, 8, 9]
  a.zip(b, c) do |row|
    p row
    a[2] = 30
    b[1] = 50
    c.clear
  end
  p b, c

  d = [1, 2]
  e = [3, 4, 5]
  p d.zip(e) { e << 6 }, e
  f = [1, 2, 3]
  p f.zip([], [9]) { |row| f.pop if row[0] == 1; p row }
  p [1, 2].zip([3, 4]) { break :early }
end
