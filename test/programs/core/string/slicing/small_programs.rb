# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a z in a delete tr or count charset expands to the" do
  # `a-z` range notation inside the charset string argument of
  # String#delete / #tr / #tr_s / #count expands to the codepoint
  # range, not to three literal characters (a, -, z).
  puts "hello world".delete("a-z").inspect
  puts "abc123".tr("a-z", "X").inspect
  puts "Hello World".count("a-z")
  puts "AaBbCc".count("a-zA-Z")
  puts "abc-def".delete("a-c").inspect
end

part "array slice bang bounds" do
  a = [1, 2, 3]
  p a.slice!(1, -1)
  p a
  b = [1, 2, 3]
  p b.slice!(..1)
  p b
  c = [1, 2, 3]
  p c.slice!(9, 2)
  d = [1, 2, 3]
  p d.slice!(0..1)
  p d
  e = [1, 2, 3]
  p e.slice!(1..)
  p e
  f = ["x", "y", "z"]
  p f.slice!(..0)
  p f
  g = [1, 2, 3]
  p g.slice!(0, -2)
  p g
end

part "array slice bang out of range" do
  # slice!(start, len) with a start past the end is nil, not an empty slice --
  # only start == length answers []. The start was clamped to the length, so
  # every out-of-range call answered [].
  a=[1,2,3]; p a.slice!(9,2); p a
  b=[1,2,3]; p b.slice!(3,2); p b
  c=[1,2,3]; p c.slice!(1,2); p c
  d=[1,2,3]; p d.slice!(-1,1); p d
  e=[1,2,3]; p e.slice!(1,0); p e
  f=["a","b"]; p f.slice!(9,1); p f
  g=[1,:x]; p g.slice!(9,1); p g
end

part "array slice before after" do
  # Array#slice_before / #slice_after on int_array with a literal
  # int delimiter.
  puts [1, 2, 3, 4, 5].slice_before(3).to_a.inspect
  puts [1, 2, 3, 4, 5].slice_after(3).to_a.inspect
  # Empty matches: delimiter never appears.
  puts [1, 2, 3].slice_before(99).to_a.inspect
end

part "array slice start oob nil" do
  # Array#[start, len] / #slice(start, len) with start outside [-len, len]
  # returns nil like CRuby (start == len is the empty slice; a negative
  # length is nil) -- on typed int/str arrays and poly arrays, through both
  # the nil-capable and the plain slice arms.
  a = [1, 2, 3]
  p a[3, 1]
  p a[4, 1]
  p a[-4, 1]
  p a[3, 0]
  p a[2, -1]
  p a.slice(3, 1)
  p a.slice(5, 2)
  s = ["x", "y"]
  p s[2, 1]
  p s[3, 1]
  p s[2, 0]
  m = [1, "a", :b]
  p m[3, 1]
  p m[4, 2]
  p m[3, 0]
end

part "array slice when chunk" do
  # Array#slice_when and Array#chunk on int_array. Materialises
  # directly (no Enumerator); .to_a is a no-op on the result.

  puts [1, 2, 3, 4, 5].slice_when { |a, b| b > 3 }.to_a.inspect
  puts [1, 2, 2, 3, 3, 3, 4].chunk { |x| x }.to_a.inspect
  # Empty array: empty result.
  puts [].slice_when { |a, b| true }.to_a.inspect
end

part "begin end first last min and max read a string endpoint" do
  # begin/end/first/last/min/max on a String-endpoint Range read the endpoints
  # as strings (the int-backed sp_Range stores their pointers), and first(n)/
  # last(n) materialize n elements via string succ.
  p(("a".."e").begin)
  p(("a".."e").end)
  p(("a".."e").first)
  p(("a".."e").last)
  p(("a".."e").min)
  p(("a".."e").max)
  p(("a".."e").first(2))
  p(("a".."e").last(2))
  r = ("b".."d")
  p(r.begin)
  p(r.max)
end

part "clamp string and range" do
  # Comparable#clamp — string receiver and Range arg form.
  puts "b".clamp("a", "c")
  puts "z".clamp("a", "c")
  puts "a".clamp("b", "y")

  # Range arg on Integer
  puts 5.clamp(1..10)
  puts 0.clamp(1..10)
  puts 11.clamp(1..10)

  # Range arg on String
  puts "m".clamp("a".."z")
  puts "Z".clamp("a".."z")
end

part "each slice and frozen hash filter error messages" do
  # each_slice(0) says "invalid slice size", each_cons(0) just "invalid
  # size"; an in-place Hash filter on a frozen receiver raises FrozenError.

  begin; [1, 2, 3].each_slice(0).to_a; rescue ArgumentError => e; puts e.message; end
  begin; [1, 2, 3].each_cons(0).to_a; rescue ArgumentError => e; puts e.message; end
  begin; {a: 1}.freeze.reject! { |k, v| true }; rescue => e; puts e.class; end
end

part "each slice cons to a" do
  # Array#each_slice(n) / #each_cons(n) without a block return an Enumerator;
  # materializing it with #to_a yields the array of slices / windows. Also the
  # single-param `.map { |s| ... }` chain binds the whole slice (not an element).
  p [1, 2, 3, 4, 5].each_slice(2).to_a       # [[1, 2], [3, 4], [5]]
  p [1, 2, 3, 4].each_cons(2).to_a           # [[1, 2], [2, 3], [3, 4]]
  p ["a", "b", "c", "d", "e"].each_slice(2).to_a

  nums = [1, 2, 3, 4, 5, 6]
  p nums.each_slice(3).to_a

  # the single-param map chain binds the slice as a whole
  p [1, 2, 3, 4, 5].each_slice(2).map { |s| s.sum }   # [3, 7, 5]
  p [1, 2, 3, 4].each_cons(2).map { |w| w.sum }       # [3, 5, 7]
  # many params destructure the slice into elements
  p [1, 2, 3, 4].each_slice(2).map { |a, b| a * b }   # [2, 12]
end

part "each slice map" do
  # array.each_slice(n).map { |x, y| ... } chains.
  a = [1, 3, 6, 10]
  p a.each_slice(2).map { |x, y| y - x }

  # A second chain to verify reuse.
  b = [2, 4, 8, 16]
  p b.each_slice(2).map { |x, y| y * x }

  # A single destructured param |(lo, hi)| splits the slice into its elements.
  c = [1, 3, 6, 10]
  p c.each_slice(2).map { |(lo, hi)| hi - lo }
end

part "hash slice" do
  # Hash#slice picks the given keys into a fresh hash (missing keys skipped).
  p({ a: 1, b: 2, c: 3 }.slice(:a, :b))
  p({ a: 1 }.slice(:zz))
  h = { "x" => 1, "y" => 2 }
  p h.slice("y")
  p({ a: 1, b: 2 }.except(:a))
end

part "integer bit slice negative start and width" do
  # Integer#[start, len]: a negative start shifts left (5[-1,3] == 2), a
  # negative len keeps the whole shifted value with no mask (5[2,-1] == 1,
  # 255[0,-5] == 255), a zero len selects nothing, and a positive len masks.

  p 0b1011010[1, 3]
  p 255[0, 4]
  p 5[2, -1]
  p 5[-1, 3]
  p 255[0, -5]
  p 7[0, 0]
  p(-1[60, 8])
end

part "lazy drop while each slice" do
  p (1..10).lazy.drop_while { |x| x < 3 }.to_a
  p (1..10).lazy.each_slice(2).to_a
  p (1..10).lazy.each_slice(3).to_a
  p (1..10).lazy.map { |x| x * 2 }.drop_while { |x| x < 9 }.to_a
  p (1..10).lazy.select { |x| x.even? }.each_slice(2).to_a
  p (1..10).lazy.each_slice(4).first(2)
end

part "range arguments across string and array slicing" do
  p "hello".byteslice(1..3)
  p "hello".byteslice(2..)
  p "hello".byteslice(10..12)
  a = [1, 2, 3, 4]
  p a.slice!(1..2)
  p a
  b = [0, 0, 0, 0, 0]
  b.fill(1..2) { |i| i + 100 }
  p b
end

part "range each slice answers receiver" do
  v = (1..5).each_cons(2) { |s| s }
  p v

  v = (1..5).each_slice(2) { |s| s }; p v        # => 1..5
  v = (1..5).each_cons(2) { |s| s }; p v.class   # => Range

  p((1..5).each_cons(2) { |s| s })                  # => 1..5
  p((1..5).each_slice(2) { |s| s })                 # => 1..5
  v = [1, 2, 3].each_cons(2) { |s| s }; p v         # => [1, 2, 3]
  v = [1, 2, 3].each_slice(2) { |s| s }; p v        # => [1, 2, 3]
  v = (1..5).each { |s| s }; p v                    # => 1..5
  v = (1..5).each_entry { |s| s }; p v              # => 1..5

  v = (1..5).reverse_each { |s| s }; p v
  h = { a: 1, b: 2 }
  v = h.each_slice(1) { |s| s }; p v
  p((1..6).each_cons(3) { |s| s })
  acc = []; (1..5).each_slice(2) { |s| acc << s }; p acc
end

part "range each slice cons" do
  # Range#each_slice / #each_cons: the block form, the blockless
  # Enumerator form (.to_a), and the .map chain all materialize the
  # integer range once and reuse the array emitters (range_enum_redispatch).
  p (1..6).each_slice(2).to_a
  (1..6).each_slice(2) { |s| p s }
  p (1..6).each_slice(2).map { |s| s.sum }
  p (1..6).each_cons(3).to_a
  (1..5).each_cons(2) { |a, b| puts "#{a}-#{b}" }
  p (1..6).each_cons(2).map { |a, b| a * b }
  r = (2..9)
  p r.each_slice(4).to_a
end

part "range each slice returns receiver" do
  p((1..5).each_cons(2) { |s| s })
  p((1..5).each_slice(2) { |s| s })
  p([1, 2, 3].each_cons(2) { |s| s })
  p([1, 2, 3].each_slice(2) { |s| s })
  p({ a: 1, b: 2 }.each_cons(2) { |s| s })
  p({ a: 1, b: 2 }.each_slice(2) { |s| s })
  p((1..5).to_a.each_slice(2) { |s| s })
end

part "range string cover" do
  # Range#include? / cover? / === on string ranges. The bounds compare
  # as Strings.

  puts ("a".."z").include?("m")
  puts ("a".."z").cover?("m")
  puts ("a".."z").include?("Z")
  puts ("a".."z").cover?("a")
  puts ("a".."z").cover?("z")
  puts ("a"..."z").cover?("z")  # exclusive end
end

part "slice answers the part it removed or nil when it removed" do
  # String#slice! in value position returns the removed part (or nil).
  s = "hello world"
  removed = s.slice!(0, 6)
  p removed
  p s
  t = "hello"
  r2 = t.slice!("ll")
  p r2
  p t
  u = "abc"
  p u.slice!("zz").inspect
  p u
  v = "hello"
  p v.slice!(2, 99)
  p v
end

part "slice before after block" do
  p [1, 2, 4, 9, 10, 11, 12, 0].slice_before { |x| x.even? }.to_a
  p [1, 2, 4, 9, 10, 11, 12, 0].slice_after { |x| x.even? }.to_a
  p %w[a bb c dd].slice_before { |s| s.length == 1 }.to_a
  p [3, 1, 4, 1, 5].slice_after { |x| x == 1 }.to_a
  e = [1, 2, 3, 4].slice_before { |x| x > 2 }
  p e.to_a
end

part "slice takes an inclusive exclusive endless beginless or" do
  # String#slice(Range) — decompose the Range and reuse the same
  # runtime helper as String#[](Range). Inclusive, exclusive,
  # endless, beginless and negative endpoints all supported.
  p "hello".slice(1..3)
  p "hello".slice(1...3)
  p "hello".slice(1..)
  p "hello".slice(..2)
  p "hello".slice(1..-2)
  p "hello".slice(2..10)
  p "hello".slice(0..-1)

  # slice still works with (start, length) and single-index forms.
  p "hello".slice(1, 2)
  p "hello".slice(1)

  # Through a local receiver too.
  s = "spinel"
  p s.slice(2..4)
end

part "slice when first class" do
  # int_array.slice_when { |a,b| cond }.to_a returns a first-class array of slices
  # (a new slice starts before b whenever the block is truthy).
  p [1, 2, 4, 5, 7].slice_when { |a, b| b - a > 1 }.to_a
  p [1, 2, 3].slice_when { |a, b| false }.to_a
  p [1, 2, 3].slice_when { |a, b| true }.to_a
  p [42].slice_when { |a, b| a < b }.to_a
  p [1, 3, 5, 2, 4].slice_when { |a, b| a > b }.to_a
  # the result is a real array: chain further
  p [1, 2, 4, 5].slice_when { |a, b| b - a > 1 }.to_a.map { |s| s.sum }
  p [1, 2, 4, 5, 7].slice_when { |a, b| b - a > 1 }.to_a.length
  # chunk_while (the inverse) still works
  p [1, 2, 4, 9, 10, 11, 12, 0].chunk_while { |a, b| b - a == 1 }.to_a
end

part "step and walk a string range every n elements" do
  r001 = []; ("a".."e").step(2) { |s001| r001 << s001 }; p r001
  sr = ("a".."e")
  p sr.step(2).to_a
  p sr.step(2).class
  p (sr % 2).to_a
  p ("a".."e").to_a
  r2 = []; (("a".."e") % 2).each { |s| r2 << s }; p r2
end

part "symbol range enum" do
  # (:a..:e): a symbol-endpoint range enumerates by name succession --
  # the range lowers to a poly array of boxed symbols (to_a/map/each/
  # include?, exclusive ends, multi-char names).
  p (:a..:e).to_a
  p((:a..:c).map(&:to_s))
  p (:a...:d).to_a
  acc = []
  (:x..:z).each { |s| acc << s }
  p acc
  p (:a..:e).include?(:c)
  p (:aa..:ac).to_a
end

part "to a expands a single character string range inclusive or" do
  # String range to_a — single-char ASCII case (the common subset
  # shape). Multi-char ranges need full String#succ with cross-position
  # carry and are out of scope for now (the runtime helper returns
  # an empty array on multi-char input).
  puts ("a".."c").to_a.inspect
  puts ("A".."E").to_a.inspect
  puts ("0".."5").to_a.inspect

  # Exclusive range
  puts ("a"..."c").to_a.inspect
end

part "upto walks from one string to another and numeric strings" do
  z = []
  r = "a".upto("c") { |s| z << s }
  p z
  p r
  p "9".upto("11").to_a
  p "a".upto("e").to_a
  p ("9".."11").to_a
  p ("a".."e").to_a
  p ("y".."ab").to_a
  p ("a"..."d").to_a
  w = []
  "aa".upto("ac") { |s| w << s }
  p w
  p 1.upto(3).to_a
  q = []
  1.upto(3) { |i| q << i }
  p q
  p "a".upto("e", true).to_a
  p "a".upto("e", false).to_a
  x = []
  "a".upto("d", true) { |s| x << s }
  p x
end

part "when string range" do
  # `when ("a".."e")`: the parentheses hid the range from the literal check, so
  # the arm declined and the whole when folded to false. A String range held in a
  # variable had no arm at all.
  case "c" when ("a".."e") then p :in else p :out end
  case "z" when ("a".."e") then p :in else p :out end
  case "c" when "a".."e" then p :in2 else p :out2 end
  p(("a".."e") === "c")
  r = ("a".."e")
  case "c" when r then p :in3 else p :out3 end
  case "z" when r then p :in3 else p :out3 end
  case 3 when (1..5) then p :n_in else p :n_out end
  case 9 when (1..5) then p :n_in else p :n_out end
  case "e" when ("a"..."e") then p :x_in else p :x_out end
end
