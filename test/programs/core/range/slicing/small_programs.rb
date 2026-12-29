# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a case arm matches through cover not through equality" do
  # `Range#===` IS `#cover?` -- what makes `case x when 1..50` actually
  # match. Endpoint semantics oracle-verified incl. exclusive ends, floats,
  # and incomparable-subject false.

  case 42
  when 1..50 then puts "hit"
  else puts "miss"
  end

  x = [5.5].first
  puts (1..5) === x
  puts (1..6) === x
  puts (1...5) === 5
  puts (1..5).cover?(3)
  puts (1..5).include?("x")
  case "c"
  when "a".."f" then puts "letter"
  end
end

part "a fused range loop nests inside another" do
  # Range#each over a literal numeric range should fuse to a tight C
  # for-loop with bounds inlined. Output is identical to the unfused
  # path; this test pins behavioural parity. The perf win shows up in
  # the generated C — no sp_Range struct copy on the loop's hot path.

  # --- Nesting ---

  # Nested ranges
  total = 0
  (1..3).each { |i| (1..3).each { |j| total = total + i * j } }
  puts total

  # Triple-nested with mixed inclusive/exclusive
  mixed = 0
  (1..2).each { |a| (1...3).each { |b| (0..1).each { |c| mixed = mixed + a * b + c } } }
  puts mixed
end

part "a range literal reports its first last and exclusivity" do
  r = 1..5
  puts(r.first)
  puts(r.last)
  puts(r.exclude_end?)
  puts(r)

  r2 = 1...5
  puts(r2.exclude_end?)
  puts(r2)
end

part "a range whose bounds are expressions iterates over the" do
  # Range#each over a literal numeric range should fuse to a tight C
  # for-loop with bounds inlined. Output is identical to the unfused
  # path; this test pins behavioural parity. The perf win shows up in
  # the generated C — no sp_Range struct copy on the loop's hot path.

  # --- Non-trivial bounds ---

  # Non-literal bounds (variable-bounded range) — falls back to the
  # generic sp_Range path. Behaviour must still match.
  lo = 2
  hi = 6
  var_sum = 0
  (lo..hi).each { |x| var_sum = var_sum + x }
  puts var_sum

  # Parens-wrapped range — `((1..5))` is a ParenthesesNode wrapping a
  # RangeNode. The fusion recognizer must unwrap parens before
  # deciding whether to inline.
  p_sum = 0
  ((1..5)).each { |i| p_sum = p_sum + i }
  puts p_sum
end

part "a range with one float endpoint keeps each endpoint s own" do
  p((1.5..5).begin)
  p((1.5..5).first)
  p((1.5..5).min)
  p((1.5..5).to_s)
  p((1.5..5).cover?(1.2))
  p((1..5.5).end)
  p((1..5.5).last)
  p((1..5.5).max)
  p((1..5.5).to_s)
  p((1.0..5).begin)
  p((1.0..5).to_s)
  r = (1.5..5); p r.begin
  p((1.5..5.5).begin)
  p((1.0..5.0).to_s)
  p((1..5).to_s)
  p((1..5.5).to_a)
  p((1..5.5).sum)
end

part "a string range answers false for an argument that is not a" do
  # Range#=== (and cover?/include?) on a String range with a non-String argument
  # returns false, like CRuby, rather than feeding a non-pointer to strcmp (which
  # segfaulted). String-in-string-range and numeric ranges are unaffected.
  p(('A'..'C') === 20)
  p(('A'..'C') === 'B')
  p(('A'..'C') === 'Z')
  p(('a'..'z') === 'm')
  p(('a'..'z').cover?(5))
  p((1..5) === 3)
  p((1..5) === 9)
end

part "all any none and one take a block a pattern or nothing" do
  p((1..5).all?)
  p((1..5).any?)
  p((1..5).none?)
  p((1..5).one?)
  p((1..1).one?)
  p((1..5).sum)
  p((1..5).count)
  p((1..5).all? { |x| x > 0 })
  p((1..5).all?(Integer))
  p((1..5).any?(String))
  p((1..5).none?(String))
end

part "and eql compare begin end and exclusivity and nothing" do
  # Range#== / #eql? compare first, last, and exclusivity; a non-range is
  # never equal.
  p((1..5) == (1..5))
  p((1..5) == (1..6))
  p((1...5) == (1..5))
  p((1..5) == 5)
  p((1..5).eql?(1..5))
  p((1..5) != (1..6))
  p((1..5) != (1..5))
end

part "begin and end are the aliases of first and last" do
  # Three small behaviors:
  #   - Range#begin / Range#end (aliases of first / last)
  #   - Array#include? on a mixed array
  #   - String#delete_prefix! / delete_suffix! on a mutable String

  puts (1..10).begin
  puts (1..10).end

  a = [1, "hello", 3.0]
  puts a.include?(1)
  puts a.include?("hello")
  puts a.include?(3.0)
  puts a.include?(99)

  s = String.new("hello world")
  s.delete_prefix!("hello ")
  puts s.to_s

  s2 = String.new("hello world")
  s2.delete_suffix!(" world")
  puts s2.to_s
end

part "boolean range outside a condition" do
  # A `cond..cond` expression is only a flip-flop in a conditional context;
  # anywhere else it builds a Range, and a Range of booleans raises
  # ArgumentError ("bad value for range") the moment it is compared. zr treats
  # the block-body form as a flip-flop and happily yields values. The
  # if-modifier control below is a REAL flip-flop and works on both sides.
  picked = []
  %w[a START b END c].each do |l|
    picked << l if (l == "START")..(l == "END")
  end
  puts picked.inspect

  begin
    r = (1..20).select { |i| (i % 5 == 1)..(i % 5 == 3) }
    puts r.inspect
  rescue ArgumentError => e
    puts "select: #{e.message}"
  end
end

part "each with no block answers an enumerator of the elements" do
  # Range#each without a block returns an Enumerator, and chaining on it
  # works.
  p((1..3).each.to_a)
  p((1...4).each.to_a)
  p((5..8).each.to_a.length)
end

part "endless range count hangs" do
  # `(1..).count` hangs forever. Ruby answers `Infinity`.
  #
  # `Range#count` routes to `enumerable::count_own`, which walks `each`. An
  # endless range's `each` never stops, so the walk never returns. Ruby special-
  # cases a range with no end (and no block/argument) and answers
  # `Float::INFINITY` without iterating (`range.c`'s `range_count`).
  #
  # `size` already answers `Infinity` for the same range, so the information the
  # count needs is present -- `count` just does not ask for it. A block or an
  # argument DOES have to iterate and legitimately never terminates, which is why
  # only the no-argument form can take the shortcut.

  r = (1..)
  p r.size
  p r.count
end

part "endless range refuses to set" do
  # Range#to_set is Range's own row: an endless range raises before
  # Enumerable's walk would run forever.

  p (1..3).to_set, (1...3).to_set, ("a".."c").to_set
  begin
    (1..).to_set
  rescue RangeError => e
    p e
  end
  p Range.instance_method(:to_set).owner, Range.instance_method(:to_set).arity
end

part "find detect and take while over an endless range stop at" do
  # `find`/`detect`/`take_while` over an endless Range stop at their answer
  # rather than trying to walk the whole range.
  #
  p((1..).find { |x001| x001 * x001 > 30 })
  p((1..).detect { |x002| x002 > 3 })
  p((1..).take_while { |x004| x004 < 4 })
  p((1..5).all?(Integer))
  p((1..5).any?(2..4))
  p((1..5).none?(String))
  p((1..5).find { |x| x > 3 })
  p((1..5).take_while { |x| x < 3 })
  r = (1..)
  p r.find { |x| x > 7 }
end

part "lazy range local" do
  # Enumerator::Lazy over a range held in a local variable.
  r = (1..9)
  p r.lazy.map { |x| x * x }.first(3)
  p r.lazy.select { |x| x.even? }.first(2)
end

part "min by and max by take a count and answer that many" do
  # The count form of min_by/max_by over a Range: the Range has to be
  # materialized before it can be indexed. MatchData#values_at with no
  # arguments selects nothing.
  p((1..5).min_by(2) { |x| -x })
  p((1..5).max_by(2) { |x| -x })
  p((1..5).min_by { |x| -x })
  p([3, 1, 2].min_by(2) { |x| x })
  p("hello".match(/(l)(o)/).values_at)
  p("hello".match(/(l)(o)/).values_at(1, 2))
end

part "min max and minmax answer nil for a range whose begin is" do
  # Range conformance
  a = ("a".."e")
  p a.begin
  p a.end
  p((5..1).min)
  p((5..1).max)
  p((5..1).minmax)
  p((1...1).min)
  p((1..5).min)
  p((1..5).minmax)
  p((1..).end)
  p((1..5).entries)
  p((1..10).step(3) { |x| }.class)
  r = (1..5)
  p r.begin
  p r.end
end

part "of a range against a range is false and cover of one is" do
  p((1..5) === (2..4))
  p((1..5) === (1..5))
  p((1..5) === 3)
  p((1...5) === (2..5))
  p (1..5).cover?(2..4)
  p (1..5).cover?(0..4)
  p (1..5).include?(2..4)
  p (1..5).member?(2..4)
end

part "reverse each walks down from the end beginless or not" do
  r = []; (..5).reverse_each { |x| break if x < 3; r << x }; p r

  p((1..5).reverse_each.to_a)   # => [5, 4, 3, 2, 1]
  p(("a".."e").reverse_each.to_a)

  acc = []
  (...4).reverse_each { |x| break if x < 1; acc << x }
  p acc
  n = 0
  (..10).reverse_each { |x| n += x; break if x <= 8 }
  p n
end

part "size take and first answer for an infinite range reached" do
  # Range#size with a Float::INFINITY (or endless) bound, reached through a
  # local variable, answers like the literal receiver (Float Infinity). The
  # size of one range must not leak into the next.
  a = (1..10); p(a.size)
  b = (1..Float::INFINITY); p(b.size)
  c1 = (5..); p(c1.size)

  # take/first on the looked-through infinite range count from the start
  d = (2..Float::INFINITY)
  p d.take(4)
  p d.first(3)

  # exclusive infinite end behaves the same
  f = (1...Float::INFINITY); p(f.size)

  # membership on a materialized infinite-end range
  g = (3..Float::INFINITY)
  p g.include?(1000000)
  p g.cover?(2)
end

part "slice when chunk while and the with index family over a" do
  # Enumerator chains over an Integer Range source: the with_index family
  # materializes the range to an int array and runs the array machinery.
  p((1..10).slice_when { |i, j| j.even? }.to_a)
  p((1..8).chunk_while { |i, j| j == i + 1 }.map { |r| r.sum })
  p((1..10).select.with_index { |v, i| i.even? })
  p((1..5).map.with_index { |v, i| v * i })
  p((1..5).select.with_index(1) { |v, i| i.odd? })
  p((0..4).reject.with_index { |v, i| i < 2 })
end

part "sum takes a numeric seed and an endless range has an" do
  # Range#sum with a numeric init, endless-literal size (Infinity) and
  # take/first(n) (counted prefix), and beginless size raising TypeError.
  p((1..3).sum(10))
  p((1..4).sum(0.5))
  p((1..).size)
  r6 = (begin; (..5).size; rescue TypeError; "TE"; end); p r6
  p((1..).take(3))
  p((1..).first(2))
  p((5..).take(4))
end

part "the block parameter of a fused range loop belongs to the" do
  # Range#each over a literal numeric range should fuse to a tight C
  # for-loop with bounds inlined. Output is identical to the unfused
  # path; this test pins behavioural parity. The perf win shows up in
  # the generated C — no sp_Range struct copy on the loop's hot path.

  # --- Block-param scoping ---

  # Block param doesn't leak when its name is distinct from outer
  # locals.
  outer_v = 42
  (1..5).each { |inner| outer_v = outer_v + inner }
  puts outer_v
end

part "throw out of a range s each carries its value to the" do
  p(catch(:n) { (1..2).each { throw :n, 7 } })
  v = catch(:n2) { x = (1..2).each { throw :n2, 7 }; x }; p v
  p(catch(:m) { [1, 2].each { |i| throw :m, i } })
  v2 = catch(:t) { [1, 2].each { |i| throw :t, i } }; p v2
end

part "to s and inspect print the endpoints the way they were" do
  r = (1..3)
  puts r.to_s
  puts r.inspect
  puts (1...5).to_s
  puts ('a'..'c').inspect
  puts ('a'...'d').to_s
  puts (1..).to_s
  puts (..5).inspect
end

part "two ranges with the same endpoints are one hash key and" do
  p({ ("a".."c") => :s }[("a".."c")])
  p({ (1..3) => :i }[(1..3)])
  p({ (1.0..2.0) => :f }[(1.0..2.0)])
  p [(1..3)].include?(1..3)
  p [(1..3)].index(1..3)
  p [("a".."c")].include?("a".."c")
  p [(1.0..2.0)].include?(1.0..2.0)
  p((1..3) == (1..3))
  p(("a".."c") == ("a".."d"))
end
