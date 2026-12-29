# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a hash literal whose values are all empty arrays still" do
  # A Hash literal whose only values are empty array literals (with no known
  # element type) is still a normal Hash that takes writes.
  p({ "empty" => [] })
  h = { "a" => [1], "empty" => [] }
  p h
  p({ 1 => [] })
  g = { "x" => [], "y" => [] }
  g["x"] << 5
  p g
end

part "a lazy select or reject over an endless range answers its" do
  puts (1..Float::INFINITY).lazy.select { |x| x.odd? }.first(5).inspect
  puts (1..Float::INFINITY).lazy.select { |x| x % 3 == 0 }.first(4).inspect
  puts (1..Float::INFINITY).lazy.reject { |x| x.even? }.first(5).inspect
  puts (1..Float::INFINITY).lazy.first(3).inspect
  puts (10..Float::INFINITY).lazy.select { |x| x.even? }.first(3).inspect
  puts (1..100).lazy.select { |x| x % 7 == 0 }.first(3).inspect
  puts (1..Float::INFINITY).lazy.select { |x| x > 5 }.first
end

part "a proc fills its missing parameters with nil" do
  p = Proc.new { |a, b| puts "a=#{a.inspect} b=#{b.inspect}" }
  p.call(1)
  p.call(1, 2)

  q = Proc.new { |x, y, z| puts "x=#{x} y=#{y} z=#{z}" }
  q.call(10)
  q.call(10, 20)
  q.call(10, 20, 30)
end

part "a string mutated through a container read shows through" do
  # Mutation THROUGH a container read: the element is the shared handle, so
  # the container (and any source local) observes it.
  arr = ["hello", "world"]
  arr[0].upcase!
  arr[1] << "!"
  p arr
  h = { k: "value" }
  h[:k].gsub!("l", "L")
  p h[:k]
  s = "shared"
  box = ["x"]
  box << s
  box[1].reverse!
  p s
  p box
  box[0].succ!
  p box[0]
  # hash string keys stay snapshots (CRuby dups+freezes stored keys)
  k = "key"
  hs = { k => 1 }
  k << "-mut"
  p hs.keys
  p k
end

part "a string range enumerates by succ carrying into the next" do
  puts ("a".."c").to_a.inspect
  puts ("A".."D").to_a.inspect
  puts ("aa".."ac").to_a.inspect
  puts ("az".."bb").to_a.inspect
  puts (1..3).to_a.inspect
end

part "an each block s k and v carry the hash s own key and value" do
  # In `h.each do |k, v|`, `k` is the key and `v` is the value, each
  # with its own type. So `puts k + ": " + v.to_s` joins Strings.

  h = { "a" => 1, "b" => 2 }
  h.each do |k, v|
    puts k + ": " + v.to_s
  end
end

part "comparable clamp string" do
  # Comparable#clamp on a string receiver.
  puts "b".clamp("a", "c")
  puts "z".clamp("a", "c")
  puts "a".clamp("b", "c")
end

part "delete compacts the insertion order so keys and values" do
  # After Hash#delete, #keys / #values / each iteration skip the deleted
  # entry and keep the insertion order of the other entries.

  # String keys
  sh = {"a" => 1, "b" => 2, "c" => 3}
  sh.delete("b")
  puts sh.keys.inspect          # ["a", "c"]
  puts sh.values.inspect        # [1, 3]
  puts sh.length                # 2

  # Symbol keys
  yh = {a: 1, b: 2, c: 3}
  yh.delete(:b)
  puts yh.keys.inspect          # [:a, :c]
  puts yh.values.inspect        # [1, 3]

  # Delete first / last entries (boundary cases for the shift loop)
  fh = {a: 1, b: 2, c: 3}
  fh.delete(:a)
  puts fh.keys.inspect          # [:b, :c]

  lh = {a: 1, b: 2, c: 3}
  lh.delete(:c)
  puts lh.keys.inspect          # [:a, :b]
end

part "fetch answers on an integer keyed hash with and without a" do
  # Hash#fetch on a hash with Integer keys and values: plain lookup and the
  # 2-arg default form.
  h = { 1 => 10, 2 => 20 }
  puts h.fetch(1)
  puts h.fetch(2)
  puts h.fetch(9, -1)
  puts h.fetch(0, 42)
  puts "done"
end

part "h k rhs answers rhs on a miss not the value type s zero" do
  # `hash[k] || rhs` returns rhs when the key is missing, because the
  # lookup gives nil. It must not give the value type's zero (0 / ""):
  # 0 / "" are truthy in Ruby, so `||` would not use the fallback.

  # Empty hash, no writes.
  h1 = {}
  puts (h1[:missing] || "fallback")

  # String-valued hash via prior write.
  h2 = {}
  h2[:set_key] = "value"
  puts (h2[:missing] || "fallback")

  # Int-valued hash via prior write -- the fallback wins, not 0.
  h3 = {}
  h3[:set] = 1
  puts (h3[:missing] || -1)

  # Present key returns the value, not the fallback.
  h4 = {}
  h4[:found] = "got it"
  puts (h4[:found] || "fallback")
end

part "hash to proc answers a proc that looks a key up" do
  h = {a: 1, b: 2}
  p = h.to_proc
  puts p.call(:a)
  puts p.call(:b)

  g = {"x" => 10, "y" => 20}.to_proc
  puts g.call("x")
  puts g.call("y")
end

part "kernel string coercion" do
  # Kernel#String() coercion calls .to_s for each primitive type.
  # nil -> "".
  puts String(42)
  puts String(nil).inspect
  puts String(true)
  puts String("hi")
  puts String(:sym)
  puts String(3.14)
end

part "merge between two hashes whose value types differ widens" do
  # Hash#merge of two hashes with the same key type but different value
  # types. The result holds the values of both types.

  # Sym + Sym with mixed value types.
  h1 = { a: 1, b: 2 }
  h2 = { c: "x", d: "y" }
  h3 = h1.merge(h2)
  puts h3[:a].inspect
  puts h3[:c].inspect

  # Str + Str with mixed value types.
  s1 = { "a" => 1, "b" => 2 }
  s2 = { "c" => "x", "d" => "y" }
  s3 = s1.merge(s2)
  puts s3["a"].inspect
  puts s3["c"].inspect

  puts "ok"
end

part "nil to h" do
  # NilClass#to_h returns an empty hash.
  p nil.to_h
  p nil.to_h.length
  p nil.to_h.empty?
end

part "nil to h is an empty hash and compares equal to one" do
  p(nil.to_h == {})
  p({} == nil.to_h)
  p({} == {})
  h = {"a" => 1}
  p(h == {})
  p({} == h)
  p({}.eql?(nil.to_h))
  p({} != nil.to_h)
end

part "sort min max and sort by answer for a hash read out of a" do
  # A Hash read out of a container keeps #sort / #min / #max / #sort_by --
  # the receiver gives its pairs, and does not raise NoMethodError or answer nil.
  h = [{ 20 => 2, 3 => 1 }].first
  p h.sort
  p h.min
  p h.max
  p h.sort_by { |k, v| v }
  p h.sort_by { |k, v| k }
end

part "sym int hash key value" do
  # Hash#key(value) / #value? / #has_value? on a hash with Symbol keys.
  h = {a: 1, b: 2, c: 3}
  puts h.key(2).inspect
  puts h.has_value?(2)
  puts h.has_value?(99)
  puts h.value?(3)
end

part "symbol name" do
  # Symbol#name returns the symbol's name as a string.
  puts :hello.name
  puts :foo.name.length
end

part "the comparison operators min max invert values at and" do
  # Hash conformance
  p({} < { a: 1 })
  p({ a: 1 } > {})
  p({} <= {})
  p({} >= { a: 1 })
  p({}.min)
  p({}.max)
  p({}.minmax)
  p({ a: 1, b: 2 }.invert.invert)
  p({ a: 1 }.values_at)
  p(Hash.new(0).values_at(:x, :y))
  p(Hash.new(7).default(:x))
  h = Hash.new(9)
  p h.default(:zz)
  p({}.to_h)
  p({}.sum)
  p({}.sum(5))
  r = { a: 1, b: 2 }.each_with_index { |_pair, _i| nil }
  p r
end

part "time subtraction returns float" do
  # Time - Time returns Float (elapsed seconds).
  start = Time.now
  diff = Time.now - start
  puts diff >= 0
  puts diff.class
end

part "transform values answers a hash in whatever type the block" do
  p({ "a" => 85 }.transform_values { |v| v / 10.0 })
  p({ "a" => 1, "b" => 2 }.transform_values { |v| v.to_s })
  p({ "a" => 1 }.transform_values { |v| v * 2 })
  p({ "a" => 1 }.transform_values { |v| [v, v] })
  p({ 1 => 5 }.transform_values { |v| v / 2.0 })
end
