# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "lazy each cons stays lazy through map and through a second" do
  # The same laziness, through a longer chain
  # (`each_cons(2).map { }.first(3)` and a re-`lazy`-ed select).
  r = (1..Float::INFINITY).lazy.each_cons(2).map { |a, b| a + b }.first(3)
  p r
  lz = (1..Float::INFINITY).lazy.each_cons(2)
  p lz.first(3)
  p((1..Float::INFINITY).lazy.each_cons(2).lazy.select { |a, b| b - a == 1 }.first(2))
  p((1..8).lazy.select { |n| n.odd? }.each_cons(2).map { |a, b| a * b }.to_a)
end

part "lazy uniq chunk while and with index answer without" do
  p([1, 1, 2, 3, 3].lazy.uniq.to_a)
  p([1, 2, 4, 5, 7].lazy.chunk_while { |a, b| b - a == 1 }.to_a)
  p([10, 20, 30].lazy.with_index.to_a)
  p([1, 1, 2].each.uniq)
  p([1, 2, 3].lazy.map { |x| x * 2 }.to_a)
  p((1..Float::INFINITY).lazy.select { |x| x % 5 == 0 }.first(2))
end

part "ljust rjust and center work on a string read out of a" do
  s = [["a", "b"]][0][0]
  p(s.ljust(3))
  p(s.rjust(3))
  p(s.center(5))
  p(s.ljust(5, "*"))
  p(s.rjust(5, "ab"))
  p(s.center(7, "-"))
  p(s.upcase)
  h = {k: ["x", "y"]}
  t = h[:k][0]
  p(t.ljust(4))
  pair = [["hi", 1]].map { |k, _v| k.ljust(4) }
  p(pair)
end

part "map over pairs builds a rational out of each" do
  fracs = [[6, 8], [10, 15]]
  p fracs.map { |n, d| g = n.gcd(d); Rational(n / g, d / g) }
end

part "map reverse reverses an array element and a string element" do
  p [[1, 2], [3, 4]].map(&:reverse)
  p ["ab", "cd"].map(&:reverse)
  p [[1, 2], "xy"].map(&:reverse)
end

part "map sort sorts each row of a nested array" do
  p [[3, 1, 2], [6, 4, 5]].map(&:sort)
  p({ a: [3, 1], b: [2, 4] }.map { |k, v| v.sort })
  p [[9, 7, 8]].map { |row| row.sort }
end

part "merge with a conflict block folds a list of hashes down to" do
  p [{ a: 1 }, { b: 2 }, { a: 3 }].reduce({}) { |acc, hh| acc.merge(hh) { |_k, o, n| o + n } }
  p [{ a: 1 }, { a: 2 }].reduce({}) { |acc, hh| acc.merge(hh) { |k, o, n| "#{k}:#{o + n}" } }
  p [{ a: 1 }, { b: 2 }, { c: 3 }].reduce({}) { |acc, hh| acc.merge(hh) { |k, o, n| o + n } }
  p [{ a: 1 }].reduce({}) { |acc, hh| acc.merge(hh) { |k, o, n| o + n } }
  p [{ "a" => 1 }, { "b" => 2 }, { "a" => 3 }].reduce({}) { |acc, hh| acc.merge(hh) { |k, o, n| o + n } }
  p({ a: 1 }.merge({ a: 3 }) { |k, o, n| o + n })
  # empty-array reduce({}) returns the seed in the result's variant, not garbage
  p [].reduce({}) { |acc, hh| acc.merge(hh) { |k, o, n| o + n } }
  p [].reduce({}) { |a, b| a }
  p [].reduce([]) { |a, b| a }
  # array / hash valued conflict block (the value expr allocates)
  p [{ a: 1 }, { a: "x" }].reduce({}) { |acc, hh| acc.merge(hh) { |k, o, n| [o, n] } }
  p [{ a: 1 }, { a: 2 }].reduce({}) { |acc, hh| acc.merge(hh) { |k, o, n| { x: o, y: n } } }
end

part "ptr array pop" do
  # `Array#pop` on a nested array (an Array of Integer Arrays) removes
  # the last element, and a later push adds to the array.

  a = [[1, 2]]
  puts "before pop: #{a.inspect}"
  a.pop
  puts "after  pop: #{a.inspect}"
  a.push([3, 4])
  puts "after push: #{a.inspect}"

  # Seed-and-pop idiom: array typed as Array<String> via the seed,
  # then drained and used as an accumulator.
  b = ["seed"]
  b.pop
  b.push("real")
  b.push("data")
  puts b.inspect

  # Multiple pops drain the array.
  c = [[10], [20], [30]]
  c.pop
  c.pop
  puts c.length
end

part "puts mixed ternary" do
  # `puts cond ? :sym : int` prints the value of the arm that runs:
  # the Symbol's name, or the Integer. Each arm keeps its own type.

  a = 2
  puts a%2>0 ? :odd : a    # else: prints "2"

  b = 3
  puts b%2>0 ? :odd : b    # then: prints "odd"

  # Float vs string
  c = 1.5
  puts c > 0 ? "positive" : c  # then: "positive"
  puts c > 5 ? "big" : c       # else: 1.5
end

part "random urandom draws from a stream that advances between" do
  # Random.urandom draws from a persistent advancing stream (re-seeding per call
  # gave the same byte within a second, so a zero byte never appeared).
  p (0...50).map { Random.urandom(1).bytes[0] }.uniq.size > 1
  p Random.urandom(4).bytesize
end

part "reduce folds booleans with and" do
  bits = [true, false, true]
  p bits.reduce(:&)
  p bits.reduce(:|)
  p bits.reduce(:^)
  p [1,3,5,7].reduce(:&)
  p [1,2,4].reduce(:|)
end

part "reduce keeps a complex accumulator while folding an array" do
  # reduce with a Complex initial accumulator, folding over a poly array: the
  # block's `acc + z` (z a Complex read out of the poly array, hence poly) keeps
  # the accumulator typed Complex by coercing the poly operand.
  zs = [Complex(1, 2), Complex(3, -4)]
  total = zs.reduce(Complex(0, 0)) { |acc, z| acc + z }
  p total
  ws = [Complex(2, 0), Complex(0, 3), Complex(1, 1)]
  prod = ws.reduce(Complex(1, 0)) { |acc, z| acc * z }
  p prod
end

part "reduce takes gcd and lcm as the folding operator" do
  p [12, 18, 24].reduce(:gcd)
  p [2, 3, 4].reduce(:lcm)
  p [1, 2, 3].reduce(:+)
  p [1, 2, 3].reduce(10, :+)
end

part "reduce takes its operator as a symbol read from a" do
  # Array#reduce with a non-constant Symbol operator (a |sym| block param):
  # fold through a runtime operator dispatch, yielding a boxed poly.
  p [:+, :-, :*].map { |sym| [10, 3].reduce(sym) }
  p [:+, :*].map { |s| [2, 3, 4].reduce(10, s) }
  ops = [:&, :|]
  p ops.map { |o| [6, 3].reduce(o) }
  p [:+, :-].map { |s| [1.0, 2.0].reduce(s) }
  # literal and static-local forms are unchanged
  p [2, 3, 4].reduce(:+)
  p [2, 3, 4].reduce(10, :*)
end

part "reduce with a zero seed keeps the element s type rational" do
  p([Rational(1, 2), Rational(1, 4)].reduce(0, :+))
  p([2, -3].inject(0) { |a, c| a + Rational(1, 2) })
  p([1, 2, 3].reduce(0, :+))
  p([1.0, 2.0].reduce(0, :+))
  p([Rational(1, 2), Rational(1, 4)].reduce(Rational(0, 1), :+))
  p([1, 2, 3].inject(0) { |a, x| a + x })
end

part "reduce with an integer seed over floats answers a float" do
  p [1.0, 2.0].reduce(0, :+)
  p [1.0, 2.0, 3.0].reduce(1, :*)
  p [1, 2].reduce(0, :+)
  p [1.5, 2.5].reduce(0, :+)
  p (1..3).reduce(0, :+)
  p [1.0, 2.0].reduce(:+)
end

part "reject select filter and each index work on an array that" do
  # reject / select / filter / each_index on an Array that is a block param of an
  # outer map (a poly value only known to be an array at runtime).
  p([[1, 2, 0], [3, 0, 4]].map { |row| row.reject(&:zero?) })
  p([[1, 2, 0]].map { |r| r.select { |x| x > 1 } })
  p([[1, 2, 0]].map { |r| r.filter { |x| x > 0 } })
  p([[[1, 2], [3, 0]]].map { |r| r.reject { |a, b| b == 0 } })
  p([[10, 20, 30]].map { |row| s = 0; row.each_index { |i| s += i }; s })
  # an unused each_index param must not bind an undeclared local
  p([[10, 20, 30]].map { |row| c = 0; row.each_index { |i| c += 1 }; c })
end

part "rounding a small negative float answers positive zero" do
  p((-0.0001).round(2))
  p((-0.0).round(3))
  p((0.0).round(3))
  p((1.567).round(2))
  p((-1.567).round(2))
  x = -0.0001
  p(x.round(2))
  a = [-0.0001, 2.5]
  p(a.map { |v| v }.first.round(2))
end

part "slice when and chunk while cut a range where the block" do
  p((1..10).slice_when { |i, j| j.even? }.to_a)
  p((1..8).chunk_while { |i, j| j == i + 1 }.map { |r| r.sum })
  p((1..8).chunk_while { |i, j| j == i + 1 }.to_a)
  p((1..4).each.with_index(5).to_a)
  p((1..4).each.with_index.to_a)
  p((1..4).map.with_index { |v, i| v * i })
end

part "sum and map over a range subscript a nested array twice by" do
  # Iterating a Range twice with a nested-index block (a poly-valued grid read):
  # the sum-with-block and map-with-block forms both give the diagonal.
  grid = [[1, 2, 3], [4, 5, 6], [7, 8, 9]]
  diag_sum = (0...grid.length).sum { |i| grid[i][i] }
  diag = (0...grid.length).map { |i| grid[i][i] }
  p diag_sum
  p diag
end

part "sym array" do
  # Symbol array
  a = [:red, :green, :blue]
  puts a.length
  a.each { |s| puts s }

  # [] access
  puts a[0]
  puts a[2]

  # Also sym_int_hash each
  h = {x: 10, y: 20}
  h.each do |k, v|
    puts k.to_s + "=" + v.to_s
  end
end

part "sym array empty push" do
  # An empty `[]` followed by `push(:sym)`: element access gives the
  # Symbols, and `puts` prints their names.

  syms = []
  syms.push(:tag)
  syms.push(:more)
  puts syms[0]      # tag
  puts syms[1]      # more
  puts syms.length  # 2

  # `<<` form should behave the same.
  syms2 = []
  syms2 << :alpha
  syms2 << :beta
  puts syms2[0]     # alpha
  puts syms2[1]     # beta
end

part "sym poly" do
  # A mixed-type array; `puts` on a Symbol element prints its name.
  arr = [1, "two", :three, 4.0, true]
  arr.each { |v| puts v }
end

part "to s on a nested array is its inspect" do
  [[:x, :y]].each { |e| p e.to_s }
  x = [[:x, :y]]
  p x[0].to_s
  p [[:a], [:b, :c]].map(&:to_s)
  p [[1, 2], [:s]].map(&:to_s)
  p [[:x, :y]].to_s
end

part "transpose after map reverse turns rows into reversed" do
  p [[1, 2, 3], [4, 5, 6]].map(&:reverse).transpose
  p [[1, 2], [3, 4]].transpose
  p [["a", "b"], ["c", "d"]].transpose
  p [[1, 2, 3], [4, 5, 6], [7, 8, 9]].map(&:reverse).transpose
end

part "zip map and inject fold a float array down to a float" do
  a = [3.0, 4.0]
  p a.zip(a).map { |x, y| x * y }.inject(0, :+)
  p [9.0, 16.0].inject(0, :+)
  p a.zip(a).map { |x, y| x * y }.inject(0.0, :+)
  p [1, 2, 3].inject(0, :+)
  p [1.5, 2.5].inject(0, :+)
end
