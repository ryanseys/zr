# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a lazy chain bound to a local is still lazy when each cons" do
  # The same laziness, with the lazy chain bound
  # to a local first -- the round trip through a variable keeps the Lazy.
  s = (1..Float::INFINITY).lazy.select { |x| x > 3 }
  p s.each_cons(2).first(2)
end

part "a lazy chain bound to a local stays lazy" do
  b = [10, 20, 30].lazy.map { |x| x + 1 }
  p(b.first(2))
  c = [1, 2, 3].lazy
  p(c.map { |x| x * 2 }.to_a)
  d = (1..Float::INFINITY).lazy.select { |x| x % 3 == 0 }
  p(d.first(3))
  e = [1, 2, 3, 4].lazy
  p(e.select { |x| x.even? }.to_a)
end

part "a lazy chain over an empty array answers empty" do
  p([].lazy.map { |x| x * 2 }.to_a)
  p([].lazy.to_a)
  p([].lazy.first(2))
  p([].lazy.select { |x| x > 0 }.first(2))
  p([1, 2, 3].lazy.to_a)
  p([1, 2, 3].lazy.map { |x| x * 2 }.to_a)
  p([1, 2, 3].lazy.select { |x| x > 1 }.first(2))
end

part "a lazy each cons over a range answers its first windows" do
  p (2..10).lazy.each_cons(2).first(3)
end

part "a lazy prime sieve over an endless range answers its first" do
  primes = (2..Float::INFINITY).lazy.select { |n| (2..Math.sqrt(n)).none? { |d| n % d == 0 } }
  p primes.first(5)
end

part "a lazy select or reject over an empty array answers empty" do
  p([].lazy.select { |x| true }.first(2))
  p([].lazy.reject { |x| false }.to_a)
  p([1, 2].lazy.select { |x| true }.first(2))
end

part "a string range iterates through succ" do
  r = []
  ("a".."c").each { |x| r << x }
  p r
  p ("a".."e").select { |s| s > "b" }
  p ("a".."c").map { |s| s.upcase }
  p ("a".."d").find { |s| s == "c" }
  p ("aa".."ac").to_a
  # int and float ranges unchanged
  sum = 0
  (1..5).each { |n| sum += n }
  p sum
  p (1..3).map { |n| n * 2 }
  fr = []
  (1.0..3.0).step(1.0) { |x| fr << x }
  p fr
end

part "a two parameter block splits each pair whatever the pair" do
  pairs = [["ab", "cd"]]
  pairs.each { |a, b| p a.chars; p b.chars }
  p [["xy", 1]].map { |s, n| s.chars }
end

part "an endless prime sieve stays lazy through a local and a" do
  # The local round trip again, re-`lazy`-ed afterwards.
  # The source is an infinite prime sieve with an inner scan, so any lost
  # laziness here is unbounded work.
  s = (2..Float::INFINITY).lazy.select { |n| (2...n).none? { |d| n % d == 0 } }
  p s.each_cons(2).lazy.first(2)
  s2 = (2..30).lazy.select { |n| (2...n).none? { |d| n % d == 0 } }
  p s2.each_cons(2).lazy.first(2)
end

part "bytesplice and append as bytes reach the string through" do
  # The last three corner cases (P6): bytesplice/append_as_bytes share,
  # poly-container iteration mutates string elements via runtime dispatch,
  # and guard-narrowed poly receivers keep the shared handle.
  s = +"hello"
  t = s
  s.bytesplice(0, 1, "J")
  p t
  u = +"ab"
  v = u
  u.append_as_bytes("c", 100)
  p v
  box = [+"xy"]
  box[0].bytesplice(0, 1, "Z")
  p box
  arr = [+"s1", +"s2", 3]
  arr.each { |x| x << "!" if x.is_a?(String) }
  p arr
end

part "chunk groups neighbouring elements by the block s value" do
  p (1..8).chunk { |x| x.even? }.to_a
  p (1..5).chunk { |x| x % 3 }.to_a
  p (1..6).chunk { |x| x < 4 }.map { |k, xs| [k, xs.sum] }
end

part "compact and zip work on an enumerator" do
  p([1, nil, 2, nil].each.compact)
  p([1, 2, 3].each.zip([4, 5, 6]))
end

part "complex real and imaginary answer through a map over a" do
  p [Complex(1, 2), Complex(3, 4)].map { |z| z.real }
  p [Complex(1, 2), Complex(3.5, 4)].map { |z| z.imaginary }
  p [Complex(1.0, 2), 5].map { |z| z.real }
end

part "dig nested poly array" do
  # Array#dig walks through nested arrays of mixed element types with
  # Integer keys, and gives the leaf value.

  p [[1, [2, "3"]]].dig(0, 1, 1) == "3"   # true (string leaf)
  p [[1, [2, "3"]]].dig(0, 0) == 1        # true (int leaf)
  p [[1, [2, "3"]]].dig(0, 1, 0) == 2     # true
  p [[1, [2, "3"]]].dig(0, 1, 5).nil?     # true (OOB at the last step)
end

part "drop reject and select on an each with index enumerator" do
  # Chaining #drop / #reject onto an each_with_index Enumerator: materialize the
  # pairs and apply the array operation.
  a = [1.0, 2.0, 3.0]
  p a.each_with_index.drop(1).map { |c, i| c * i }
  p a.each_with_index.drop(1)
  p a.each_with_index.reject { |c, i| i == 0 }
  p a.each_with_index.select { |c, i| i > 0 }
end

part "each clear empties every element array or hash" do
  items = [[1], {a: 1}]
  items.each(&:clear)
  p items

  mixed = [[1, 2], {a: 1}, [3]]
  mixed.each(&:clear)
  p mixed

  h = {x: 1}
  p [h].map(&:clear)
  p h
end

part "each cons 2 hands its window to a two parameter block" do
  # each_cons(2).map { |a, b| ... } over an Integer array: the window's
  # elements bind to the two block params, one element each.
  codes = (0...8).map { |n| n * 2 }
  d = codes.each_cons(2).map { |a, b| a + b }
  w = codes.last
  p d
  p w
  p [1.0, 2.0, 3.0].each_cons(2).map { |a, b| a * b }
end

part "each cons map chain fusion" do
  # `arr.each_cons(n)` called without a block returns an Enumerator in
  # CRuby. When the very next call is a terminal like
  # `.map { |pair| ... }`, the Enumerator is consumed immediately and
  # the result is the same as a map over each window.
  #
  # The terminal block may take the window as a single param
  # (`|pair|`) or destructure it (`|(a, b)|`, binds individual locals).

  # T1: plain |pair| form, scalar block result
  p [1, 2, 3, 4].each_cons(2).map { |pair| pair[0] + pair[1] }

  # T2: destructure |(a, b)|, scalar block result
  p [10, 20, 30, 40].each_cons(2).map { |(a, b)| b - a }

  # T3: |pair| with array-returning block -> result is an Array of Arrays
  p [1, 2, 3].each_cons(2).map { |pair| [pair[0], pair[1]] }

  # T4: empty / short receiver (length < n) -> empty result
  p [1].each_cons(2).map { |pair| pair[0] }
end

part "each cons with index map chain fusion" do
  # Three-step `arr.each_cons(n).with_index(off).map { ... }` chain. CRuby
  # returns an Enumerator from each_cons, then another from
  # with_index, and consumes both at the terminal .map. The index
  # starts at `off` (default 0) and goes up by one after each pair.
  #
  # Block param shapes:
  #   |pair, i|       -- pair is the sub-array, i is the Integer index
  #   |(a, b), i|     -- nested destructure of pair into individual
  #                      window elements, trailing i as Integer index

  # T1: |pair, i| with explicit offset
  p [10, 20, 30, 40].each_cons(2).with_index(1).map { |pair, i| pair[0] + pair[1] + i }

  # T2: |(a, b), i| destructure, explicit offset
  p [10, 20, 30, 40].each_cons(2).with_index(1).map { |(a, b), i| b - a + i }

  # T3: default offset (0)
  p [1, 2, 3].each_cons(2).with_index.map { |pair, i| pair[1] - pair[0] + i }

  # T4: block returns array -> result is an Array of Arrays
  p [1, 2, 3, 4].each_cons(2).with_index(1).map { |(a, b), i| [b - a, i] }
end

part "each index and each with index answer through an outer" do
  p [[1, 2]].map { |row| row.each_index.map { |c| c } }
  # each_with_index.sum inside an outer map:
  p [[10, 20, 30]].map { |row| row.each_with_index.sum { |v, i| v * i } }
  # => [80]

  # each_index.map on a local array:
  a = [1, 2]
  p a.each_index.map { |c| c }
  # => [0, 1]
end

part "each line and each char with no block chain into an eager" do
  # each_char/each_line (blockless) followed by an eager block method desugars to
  # chars/lines, so the block param types as String -- a multiple assignment from
  # String#split inside the block resolves.
  p "a,1\nb,2\n".each_line.map { |l| k, v = l.strip.split(","); k }
  p "hello".each_char.map { |c| c.upcase }
  p "1,2\n3,4\n".each_line.map { |l| a, b = l.strip.split(","); a.to_i + b.to_i }
  p "abcde".each_char.select { |c| c > "b" }
end

part "each over an array of pairs splits each pair into two" do
  table = [[1000, "M"], [4, "IV"], [1, "I"]]
  out = ""
  table.each { |num, sym| out += sym }
  p out
end

part "encoding names the source s encoding as its canonical" do
  # SourceEncodingNode — the `__ENCODING__` keyword.
  #
  # Sources are UTF-8; __ENCODING__ is an Encoding value whose to_s
  # returns the canonical name.

  puts __ENCODING__.to_s
end

part "equality should be true" do
  # A corpus of `should be true` expressions. Each line is an
  # independent equality predicate, and CRuby returns true for all
  # twelve.

  p ({} == {})                                     # 01
  p ({a: 1} == {a: 1})                             # 02
  p ({:a= => 1} == {:"a=" => 1})                   # 03
  p ({:a! => 1} == {:"a!" => 1})                   # 04
  p ({:a? => 1} == {:"a?" => 1})                   # 05
  a = [1] ; a.shift ; a << :foo ; p (a == [:foo])  # 06
  p ([42, { foo: :bar }].dig(1, :foo) == :bar)     # 07
  a2 = [1, 2, 3, 4, 5] ; p ((a2[2, 3] = 10) == 10) # 08
  p ("hello".chars == ['h', 'e', 'l', 'l', 'o'])   # 09
  p "abc\r\n".chomp(nil) == "abc\r\n"              # 10
  p ((/(.)(.)(.)/ =~ "abc") == 0)                  # 11
  p ((1..).send(:include?, 2.4) == true)           # 12
end

part "find and detect answer nil when the block accepts nothing" do
  p [[1, 2], [3, 4]].map { |row| row.find { |n| n > 2 } }
  p [["a", "bb"], ["ccc"]].map { |row| row.find { |s| s.length > 1 } }
  p [[1, 2], [3, 4]].map { |row| row.detect { |n| n > 5 } }
end

part "first on an enumerator takes one element or the first n" do
  p([1, 2, 3].each.first)
  p([1, 2, 3].each.first(2))
  p([1, 2, 3].each_with_index.first)
  p([1, 2, 3].lazy.map { |x| x * 2 }.first)
  p([].lazy.map { |x| x }.first)
  p((1..Float::INFINITY).lazy.select { |x| x % 7 == 0 }.first)
end

part "lazy compact and zip answer what their eager forms answer" do
  p([1, nil, 2].lazy.compact.to_a)
  p([1, 2, 3].lazy.zip([4, 5, 6]).to_a)
  p([1, 2, 3].lazy.map { |x| x * 2 }.to_a)
end
