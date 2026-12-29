# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "enumerator size is lazy and oracle faithful" do
  # `size` never iterates: receiver-derived for the same-size set, computed
  # for times/upto/each_slice, the stored hint for Enumerator.new, nil when
  # unknowable.

  p [1, 2, 3].each.size
  p [1, 2, 3].select.size
  p 5.times.size
  p 2.upto(9).size
  p [1, 2, 3].each_slice(2).size
  p "abc".each_char.size
  p Enumerator.new { |y| y << 1 }.size
  p Enumerator.new(4) { |y| y << 1 }.size
end

part "enumerator wave10" do
  # lazy filter_map / flat_map (finite + infinite sources, array sources)
  p([1, 2, 3, 4].lazy.filter_map { |x| x }.to_a)
  p([1, 2, 3].lazy.flat_map { |x| [x, x] }.to_a)
  p((1..).lazy.flat_map { |x| [x, -x] }.first(5))
  p((1..).lazy.filter_map { |x| x * 2 if x.odd? }.first(4))
  p([1, 2, 3, 4].lazy.filter_map { |x| x if x.even? }.to_a)
  p([[1, 2], [3]].lazy.flat_map { |a| a }.to_a)
  # Enumerator#inspect / class
  e = [1, 2, 3].each
  p(e)
  p e.inspect
  p [4, 5].reverse_each
  p((1..3).each)
  p [1, 2, 3].each_slice(2)
  p((1..3).each.class)
  # stored-enumerator with_index / with_object
  ei = [1, 2, 3].each
  ei.with_index(10) { |x, i| p [x, i] }
  ei2 = [1, 2, 3].each
  ei2.with_index { |x, i| p [x, i] }
  eo = [4, 5].each
  p eo.with_object([]) { |x, acc| acc << x * 2 }
  p eo.with_object({}) { |x, h| h[x] = x * x }
end

part "enumerator with index gc" do
  # A blockless <enum>.with_index materializes [element, index] pairs from the
  # source enumerator's snapshot. The source (a temporary `arr.each` /
  # `str.each_char` enumerator) must stay rooted while the pairs are built --
  # otherwise a collection during the build frees it and reads go out of bounds.
  p [10, 20, 30].each.with_index.to_a
  p [1, 2, 3, 4].each.with_index(1).to_a
  p [5, 6].each.with_index.size
  p "abc".each_char.with_index.to_a
  p (1..4).to_a.each.with_index.map { |x, i| x * 10 + i }
end

part "enumerators chain and are enumerable" do
  # Chaining: with_index/each_with_index wrap (blockless) and drive
  # (block-given), an Enumerator is itself Enumerable (reduce/sort/select
  # arrive via the real ancestor chain), and with_object threads its memo.

  e = ["a", "b", "c"].each_with_index
  p e.class
  p e.to_a
  p [10, 20].map.with_index { |x, i| x * i }
  p [10, 20].each.with_index(5).to_a
  p [4, 2, 6].each.reduce { |a, b| a + b }
  p [4, 2, 6].each.sort
  p [1, 2, 3, 4].each.select { |x| x.even? }
  p [1, 2].each.with_object([]) { |x, memo| memo << x * 2 }
end

part "lazy enumerator" do
  # `Enumerable#lazy` returns an Enumerator::Lazy: a chain of transformations
  # that only runs on demand, so it can work over INFINITE sequences.

  # Only three elements are ever computed, even though the source is unbounded.
  p (1..Float::INFINITY).lazy.map { |x| x * 2 }.first(3)          # [2, 4, 6]
  p (1..Float::INFINITY).lazy.select(&:even?).first(3)            # [2, 4, 6]

  # Stages compose left to right and stay lazy until a terminal call.
  p (1..Float::INFINITY).lazy.select(&:even?).map { |x| x * x }.first(3)  # [4, 16, 36]

  # `take_while` bounds an infinite source; `to_a`/`force` then materializes it.
  p (1..Float::INFINITY).lazy.map { |x| x * x }.take_while { |x| x < 30 }.to_a  # [1, 4, 9, 16, 25]

  # take / drop / flat_map / uniq / compact / grep all have lazy forms.
  p (1..Float::INFINITY).lazy.take(5).to_a                        # [1, 2, 3, 4, 5]
  p [1, 2, 3, 4, 5, 6].lazy.drop(2).first(2)                      # [3, 4]
  p (1..Float::INFINITY).lazy.flat_map { |x| [x, -x] }.first(4)   # [1, -1, 2, -2]
  p [1, 1, 2, 3, 3, 1].lazy.uniq.to_a                             # [1, 2, 3]
  p [1, nil, 2, nil, 3].lazy.compact.to_a                         # [1, 2, 3]
  p (1..20).lazy.grep(5..10).to_a                                 # [5, 6, 7, 8, 9, 10]

  # A finite lazy is an ordinary enumerable once forced.
  p [1, 2, 3, 4].lazy.map { |x| x * 10 }.to_a                     # [10, 20, 30, 40]
  p [1, 2, 3].lazy.class.name                                     # "Enumerator::Lazy"
end

part "lazy enumerator over infinite and finite sources" do
  p (1..Float::INFINITY).lazy.select(&:even?).map { |x| x * x }.first(3)
  p [1, 2, 3, 4].lazy.map { |x| x + 1 }.to_a
  p [1, 2, 3].lazy.class.name
end

part "lazy nested chain" do
  p([1, 2].lazy.map { |x| [1, 2].lazy.map { |y| y }.to_a }.to_a)
  p((1..3).lazy.map { |x| (1..x).lazy.map { |y| y * 2 }.to_a }.to_a)
  p((1..3).lazy.map { |x| (1..x).lazy.to_a }.to_a)
  p([1, 2].lazy.map { |x| [3, 4].map { |y| y + x } }.to_a)
  p((1..4).lazy.select { |x| x.even? }.first(2))
end

part "lazy new constructs a lazy" do
  # Enumerator::Lazy.new(source) { |yielder, *values| ... } builds a lazy over
  # the source with an explicit per-element body. zr has no `new` row on Lazy
  # (NoMethodError); the class is only reachable through #lazy. Belongs to the
  # lazy-reparent work tracked in lazy_is_not_an_enumerator.rb.
  gen = Enumerator::Lazy.new([1, 2, 3]) { |y, v| y << v * 100 }
  puts gen.first(2).inspect
  puts gen.class
  inf = Enumerator::Lazy.new(1..Float::INFINITY) { |y, v| y << v if v.odd? }
  puts inf.first(3).inspect
end

part "lazy size" do
  # Enumerator::Lazy#size: source size propagated through the chain
  p((1..10).lazy.size)                              # 10
  p([1, 2, 3].lazy.size)                            # 3
  p([].lazy.size)                                   # 0
  p([1, 2, 3].lazy.map { |x| x * 2 }.size)          # 3 (map preserves)
  p([1, 2, 3].lazy.select { |x| x > 1 }.size)       # nil (filter unknown)
  p([1, 2, 3].lazy.take(2).size)                    # 2
  p([1, 2, 3].lazy.take(5).size)                    # 3 (min)
  p([1, 2, 3, 4, 5].lazy.drop(1).take(2).size)      # 2
  p((1..Float::INFINITY).lazy.size)                 # Infinity
  p((1..Float::INFINITY).lazy.map { |x| x }.size)   # Infinity
  p((1..Float::INFINITY).lazy.take(3).size)         # 3 (take bounds)
  # the fused pipeline forcing terminals still work
  p((1..Float::INFINITY).lazy.map { |x| x * 2 }.first(3))
end

part "max by count tie order" do
  # max_by(n) returns tied elements in encounter order, descending by key. At
  # the cut, it keeps the tied elements that come first.
  a = [["Bob", 92], ["Eve", 92], ["Ann", 88]]
  p a.max_by(2) { |x| x[1] }
  b = [["Bob", 92], ["Eve", 92], ["Ann", 88], ["Zed", 92], ["Kim", 95]]
  p b.max_by(3) { |x| x[1] }
  p b.max_by(0) { |x| x[1] }
  p [3, 1, 2].max_by(2) { |x| x }
  p [1, 2].min_by(1) { |x| x }
end

part "reduce nil seed" do
  # reduce(nil) -- folding with no natural identity
  p [1, 2, 3].reduce(nil) { |acc, t| acc.nil? ? t : t + acc }
  p [1, 2, 3].reduce(nil) { |acc, t| acc.nil? ? t : acc + t }
  p ["a", "b"].reduce(nil) { |acc, t| acc.nil? ? t : acc + t }
  p [1, 2, 3].reduce(nil) { |acc, t| next t if acc.nil?; acc + t }
  p [1, 2, 3].inject(nil)  { |acc, t| acc.nil? ? t : acc + t }
  p [].reduce(nil) { |acc, t| acc.nil? ? t : acc + t }
  p [1, 2, 3].reduce(0) { |acc, t| acc + t }

  acc = nil
  [1, 2, 3].each { |t| acc = acc.nil? ? t : acc + t }
  p acc

  x = [nil, Rational(2)].last
  p Rational(1) / x
  y = [nil, 4].last
  p 8 / y
end

part "reduce with a proc block publishes its own arguments on" do
  # reduce/inject with a &proc block argument forwards through a literal
  # two-param block, and every iteration passes its own arguments to the proc.
  pr = ->(a, x) { a + x }
  p([1, 2, 3, 4].reduce(&pr))
  p([1, 2, 3, 4].reduce(0, &pr))
  p([1, 2, 3, 4].inject(10, &->(a, x) { a + x }))
  mul = ->(a, x) { a * x }
  p([1, 2, 3, 4].inject(&mul))
  # the manual form the desugar lowers to (was returning 0 before the
  # fold-prelude fix)
  add = ->(a, b) { a + b }
  p [1, 2, 3].reduce { |a, b| add.call(a, b) }
  p [1, 2, 3].inject(10) { |a, b| add.call(a, b) }
  # string accumulator
  cat = ->(a, s) { a + s }
  p(["x", "y", "z"].reduce(&cat))
end

part "sort by comparison failure names the operands" do
  # A failed comparison inside `sort_by`/`min_by`/`max_by` names the operand
  # classes ("comparison of Float with NaN failed"); zr says "comparison
  # failed" without them. Plain `sort` already names them. (Found by the
  # 2026-08-24 probe sweep.)
  begin
    [1.0, Float::NAN].sort_by { |x| x }
  rescue ArgumentError => e
    puts e.message
  end
  begin
    [1, "a"].min_by { |x| x }
  rescue ArgumentError => e
    puts e.message
  end
end

part "sort by with index offset" do
  a = ["bb", "a", "cccc"]
  p a.sort_by.with_index(1) { |s, i| i }
  p a.sort_by.with_index(1) { |s, i| -i }
  p a.sort_by.with_index { |s, i| -i }
  p a.sort_by.with_index(10) { |s, i| s.length * i }
  p [3, 1, 2].sort_by.with_index(2) { |x, i| x }
  e = [3, 1, 2].sort_by
  p e.class
  p [3, 1, 2].sort_by.class
end

part "sort min max block comparator" do
  # Array#sort / min / max with a 2-param comparator block.
  # Block returns -1/0/1; sort uses it for ordering, min/max pick
  # the element that the comparator places at the extremum.

  # Sort with reverse comparator
  puts [3,1,4,1,5].sort { |a,b| b <=> a }.inspect
  puts ["c","a","b"].sort { |a,b| b <=> a }.inspect

  # Sort with custom comparator
  puts ["banana","cat","ape"].sort { |a,b| a.length <=> b.length }.inspect

  # min/max with reverse comparator inverts the result
  puts [3,1,4,1,5].min { |a,b| b <=> a }
  puts [3,1,4,1,5].max { |a,b| b <=> a }

  # min/max with length comparator
  puts ["banana","cat","ape"].min { |a,b| a.length <=> b.length }
  puts ["banana","cat","ape"].max { |a,b| a.length <=> b.length }
end
