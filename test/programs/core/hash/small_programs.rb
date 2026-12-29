# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a literal reads by key takes new keys and reports its" do
  h = { a: 1, b: 2 }
  puts(h[:a])
  puts(h[:b])
  puts(h[:missing])
  h[:c] = 3
  puts(h[:c])
  h[:a] = 10
  puts(h[:a])
  puts(h.length)
  puts(h.size)
  puts(h)
end

part "an operator assignment through reads applies and writes" do
  # Hash#[] op= for string-valued and poly-valued typed hashes.

  # Symbol => String: += str → concat.
  h = {a: "hello", b: "world"}
  h[:a] += "!"
  puts h[:a]

  # String => String: += str → concat.
  h2 = {"a" => "hello", "b" => "world"}
  h2["a"] += "!"
  puts h2["a"]

  # Symbol => mixed: += int on a hash whose values are mixed.
  h3 = {a: 1, b: 2.0}
  h3[:a] += 10
  puts h3[:a]

  # String => mixed: += int.
  h4 = {"a" => 1, "b" => 2.0}
  h4["a"] += 10
  puts h4["a"]
end

part "crashers 536" do
  # Three edge cases:
  #
  # 1. `[].sample` on an empty Array answers nil.
  #
  # 2. `[1,2,3,2].union` (no args) answers the elements without
  #    duplicates.
  #
  # 3. `{ 0 => false, a: 1 }` has an Integer key and a Symbol key
  #    in one literal. Both keys work.

  # Empty Array#sample returns nil, matching CRuby.
  puts [].sample.inspect

  # No-args Array#union reduces to dedup.
  puts [1, 2, 3, 2].union.inspect

  # Mixed-key hash literal.
  h = { 0 => false, a: 1 }
  puts h.size
  puts h[:a]
end

part "empty hash key context" do
  # An empty Hash literal bound to a local takes its variant from the key it is
  # indexed with, not the StrPolyHash fallback.
  h = {}
  p h.fetch(1, "d")
  g = {}
  p g.fetch(:sym, "s")
  begin
    k = {}
    k.fetch(:missing)
  rescue KeyError => e
    p e.key
  end
  begin
    n = {}
    n.fetch(99)
  rescue KeyError => e
    p e.key
  end
  s = {}
  p s.fetch("str", 0)
  # writes still drive the variant when present
  w = {}
  w[:a] = 1
  p w
end

part "fetch raises keyerror with no default and answers the" do
  # Hash#fetch without a default raises KeyError on
  # a missing key, not 0.
  h = {a: 1}

  # With a default — works as before.
  puts h.fetch(:missing, "default")
  puts h.fetch(:a)

  # Without a default — should raise KeyError.
  begin
    h.fetch(:missing)
    puts "no exception"
  rescue KeyError
    puts "caught KeyError"
  end

  # String-keyed hash.
  h2 = {"x" => 1}
  begin
    h2.fetch("y")
  rescue KeyError
    puts "str-hash caught"
  end
end

part "find ifnone tally hash and min max by count" do
  p [1, 2, 3].find(-> { -1 }) { |x| x > 10 }
  p [1, 20, 3].find(-> { -1 }) { |x| x > 10 }
  p [1, nil, 3].find(-> { :fallback }) { |x| x.nil? }
  h = Hash.new(0)
  p [1, 1, 2, 3, 3, 3].tally(h)
  p h
  p [5, 5, 6].tally({ 5 => 10 })
  p %w[bbbb a ccc dd].max_by(2, &:length)
  p %w[bbbb a ccc dd].min_by(2, &:length)
  p [1, 2, 3].min_by(0) { |n| n }
  begin
    [1, 2, 3].max_by(-1) { |n| n }
  rescue ArgumentError => e
    p e.message
  end
end

part "for over hash and bigint when" do
  # for over a hash iterates [key, value] pairs in insertion order; a Bignum
  # scrutinee matches a Bignum when-literal by value.
  k = 0
  l = 0
  for i, j in { 1 => 10, 2 => 20 }
    k += i
    l += j
  end
  p k
  p l
  for pair in { "a" => 1 }
    p pair
  end
  huge = 1267650600228229401496703205376
  case huge
  when 1267650600228229401496703205376 then puts "big"
  else puts "no"
  end
end

part "hash builds from a flat list an array of pairs or another" do
  p Hash[]
  p Hash[1, 2, 3, 4]
  p Hash[[[:a, 1], [:b, 2]]]
  p Hash[{ x: 1 }]
end

part "hash new takes a default value that is not stored or a" do
  # `Hash.new` accepts a per-instance default that a missing key falls back to.

  # A default VALUE: every missing key reads back as it (without being stored).
  counts = Hash.new(0)
  %w[a b a c a b].each { |w| counts[w] += 1 }
  p counts                                  # {"a" => 3, "b" => 2, "c" => 1}
  p counts["missing"]                       # 0
  p counts.size                             # 3 -- the miss above stored nothing

  # A default BLOCK is called with the hash and the missing key, and commonly
  # memoizes by writing the computed value back into the hash.
  squares = Hash.new { |h, k| h[k] = k * k }
  p squares[4]                              # 16
  p squares[9]                              # 81
  p squares                                 # {4 => 16, 9 => 81}

  # With neither, a missing key is nil, and `default` reports what was set.
  plain = Hash.new
  p plain[:nope]                            # nil
  p Hash.new("fallback").default            # "fallback"
end

part "int hash missing nil check" do
  # A missing key in an Integer-valued hash is nil in Ruby. Covers `.nil?`,
  # `== nil` and `|| fallback`, with String, Symbol and Integer keys.

  si = {a: 1, b: 2}
  puts si[:zzz].nil?       # true
  puts si[:a].nil?         # false
  puts (si[:zzz] == nil)   # true
  puts (si[:zzz] || 99)    # 99
  puts (si[:a] || 99)      # 1

  sti = {"x" => 1}
  puts sti["y"].nil?       # true
  puts sti["x"].nil?       # false
  puts (sti["y"] || 7)     # 7

  ii = {1 => 10, 2 => 20}
  puts ii[9].nil?          # true
  puts ii[1].nil?          # false
  puts (ii[9] == nil)      # true
  puts (ii[9] || 5)        # 5

  # Present keys still behave as plain ints
  puts (si[:a] + 100)      # 101
  puts ii[2]               # 20
end

part "int int hash literal" do
  # Int-keyed, int-valued hash literals: reads, []= writes, and length
  # all work.
  h = {1 => 10, 2 => 20, 3 => 30}
  puts h[1]
  puts h[2]
  puts h[3]
  h[4] = 40
  puts h[4]
  puts h.length
  h[2] = 222
  puts h[2]
  puts h.length
end

part "invert swaps every key with its value" do
  # Hash#invert — swap keys and values.
  # String => Integer, String => String, Symbol => Integer and
  # Integer => String hashes all invert correctly.

  h1 = {"a" => 1, "b" => 2}
  p h1.invert

  h2 = {a: 1, b: 2}
  p h2.invert

  h3 = {"a" => "b", "c" => "d"}
  p h3.invert

  h4 = {1 => "a", 2 => "b"}
  p h4.invert
end

part "itself answers the receiver" do
  h = { a: 1 }
  p h.itself
  e = [1, 2, 3].each
  p e.nil?
  pr = ->(x) { x }
  p pr.respond_to?(:call)
end

part "map and find hand a pair to a lambda of two parameters as" do
  h = { a: 1, b: 2 }
  p h.map(&lambda { |k, v| [v, k] })
  p h.find(&lambda { |k, v| v == 2 })
  begin
    h.each(&lambda { |k, v| p [k, v] })
  rescue ArgumentError => e
    p [:each, e.message]
  end
  begin
    p h.select(&lambda { |k, v| v > 1 })
  rescue ArgumentError => e
    p [:select, e.message]
  end
  begin
    p h.count(&lambda { |k, v| v > 1 })
  rescue ArgumentError => e
    p [:count, e.message]
  end
end

part "merge and except take their arguments splatted from an" do
  hs001 = [{ b: 2 }]
  p({ a: 1 }.merge(*hs001))
  ks002 = [:a]
  p({ a: 1, b: 2 }.except(*ks002))
  p({ a: 1 }.merge({ b: 2 }))
  p({ a: 1, b: 2 }.except(:a))
end

part "merge and update take several hashes splatted from an" do
  hs = [{ b: 2 }]
  h = { a: 1 }
  h.merge!(*hs)
  p h
  hs2 = [{ b: 2 }, { c: 3 }]
  h2 = { a: 1 }
  h2.update(*hs2)
  p h2
  g = { "a" => 1 }
  gs = [{ "b" => 2 }]
  g.merge!(*gs)
  p g
  k = { a: 1 }
  k.merge!({ b: 2 })
  p k
  ks = [:a]
  p({ a: 1, b: 2 }.except(*ks))
end

part "transform keys and transform values write back into the" do
  # Hash#transform_keys! / transform_values! on a direct literal
  p({ a: 1, b: 2 }.transform_keys!(&:to_s))       # key type sym -> str
  p({ a: 1, b: 2 }.transform_keys! { |k| k.to_s })
  p({ a: 1, b: 2 }.transform_values!(&:to_s))
  p({ a: 1, b: 2 }.transform_keys! { |k| k })
  h = { a: 1, b: 2 }
  h.transform_values! { |v| v * 10 }               # variable form (same variant)
  p h
end

part "values at answers nil for a missing key where fetch values" do
  # Hash#values_at / #fetch_values on typed hashes. Each key is looked up
  # and the values collected into an array; values_at yields nil for a
  # missing key, fetch_values raises KeyError. The result Array can hold
  # mixed value types and nil.
  h = {a: 1, b: 2, c: 3}
  p h.values_at(:a, :c)
  p h.values_at(:a, :c, :d)
  p h.fetch_values(:a, :b, :c)

  s = {"x" => 10, "y" => 20}
  p s.values_at("x", "z")

  ss = {a: "one", b: "two"}
  p ss.values_at(:a, :b, :c)

  pp = {a: 1, b: "two", c: nil}
  p pp.values_at(:a, :b, :c, :d)

  begin
    h.fetch_values(:a, :z)
  rescue KeyError
    puts "KeyError raised"
  end
end

part "values at assoc compact shift select and the subset" do
  h = { a: 1, b: 2, c: 3 }
  p h.values_at(:a, :c)
  p h.assoc(:b)
  p h.rassoc(2)
  p({ a: 1, b: nil, c: 3 }.compact)
  y = { a: 1, b: 2, c: 3 }; p y.shift; p y
  p({ a: 1, b: 2 }.select! { |_k, v| v > 1 })
  z = { a: 1, b: 2 }; z.transform_values! { |v| v * 10 }; p z
  p({ a: 1, b: 2 } <= { a: 1, b: 2, c: 3 })
  p({ a: 1, b: 2, c: 3 } > { a: 1 })
end
