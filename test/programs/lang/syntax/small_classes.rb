# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "bang result through shared handle" do
  # A bang mutator on a String read out of a container answers the receiver on a
  # change and nil on none. The String is a shared handle, so the "did it
  # change?" test must not compare the new text against itself.
  h = { a: +"abc" }
  s = h[:a]
  p s.sub!("b", "*")
  p h
  p s

  h2 = { a: +"abc" }
  t = h2[:a]
  p t.sub!("z", "*")
  p h2

  h3 = { a: +"abc" }
  u = h3[:a]
  p u.gsub!("b", "*")
  p u.upcase!
  p u.upcase!
  p u.swapcase!
  p u.reverse!
  p h3

  a = [+"abc"]
  v = a[0]
  p v.sub!("b", "*")
  p a

  # a plain local, which already worked
  w = +"abc"
  p w.sub!("b", "*")
  p w.sub!("z", "*")

  # strip!/squeeze!/chomp! answer nil when they change nothing
  x = { a: +"  pad  " }[:a]
  p x.strip!
  p x.strip!
end

part "branch empty literal" do
  # An empty `[]` / `{}` has no ELEMENT type until something supplies one, but
  # it still has a value. A branch that ends in an empty literal answers that
  # empty container, not nil, "" or 0, whatever the OTHER arm holds.
  #
  # The example covers a `case` arm with a sibling of the same container kind,
  # no sibling at all, a sibling of another kind, and the if / unless /
  # ternary / case-in forms.
  def s(l); v = yield; puts "#{l}: #{v.inspect}"; end

  s("if both empty")   { if true then [] else [] end }
  s("if no else")      { if true then [] end }
  s("if vs string")    { if true then [] else "x" end }
  s("if vs int")       { if true then [] else 1 end }
  s("unless both")     { unless false then [] else [] end }
  s("unless no else")  { unless false then [] end }
  s("ternary both")    { true ? [] : [] }
  s("ternary vs int")  { true ? [] : 1 }
  s("case both empty") { case "s" when String then [] else [] end }
  s("case no else")    { case "s" when String then [] end }
  s("case vs string")  { case "s" when String then [] else "x" end }
  s("case vs int")     { case "s" when String then [] else 1 end }
  s("case hash both")  { case "s" when String then {} else {} end }
  s("case hash vs s")  { case "s" when String then {} else "x" end }
  s("casein both")     { case 1; in Integer; []; else; []; end }
  s("casein vs int")   { case 1; in Integer; []; else; 1; end }
  s("begin both")      { begin; []; rescue; []; end }

  # a `case` arm with a sibling of the same container kind
  s("case vs concrete"){ case "s" when String then [] else ["x"] end }
  s("case hash conc")  { case "s" when String then {} else { "a" => 1 } end }

  # && / || answer the same question about the same literal
  s("and")             { true && [] }
  s("or")              { false || [] }

  # the value is a real container, not one that only prints right
  def use(l); v = yield; v << 9 if v.is_a?(Array); v["k"] = 9 if v.is_a?(Hash); puts "#{l}: #{v.inspect} size=#{v.size}"; end
  use("if no else")    { if true then [] end }
  use("case vs int")   { case "s" when String then [] else 1 end }
  use("casein both")   { case 1; in Integer; []; else; []; end }
  use("hash vs s")     { case "s" when String then {} else "x" end }
end

part "case empty literal branch" do
  # An empty `[]`/`{}` literal as a `case` branch value, merged with a branch
  # of the same container kind, must build a real empty container rather than
  # a null pointer statically typed as one.
  r1 = case "s"
       when String then []
       else ["x"]
       end
  p r1                    # []
  r1.each { |e| puts e }  # nothing printed, no crash

  r2 = case "s"
       when String then {}
       else { "a" => 1 }
       end
  p r2                    # {}
  r2.each { |k, v| puts "#{k}=#{v}" }  # nothing printed, no crash

  # else-branch is the empty one.
  p(case "s"
    when Integer then [1]
    else []
    end)                   # []

  # The `case <int>` jump-table fast path lowers branch values through the same
  # emitter as the if-chain form above; keep it covered separately.
  def by_int(x)
    case x
    when 1 then []
    when 2 then [9]
    else [3]
    end
  end
  p by_int(1)              # []
  p by_int(2)              # [9]
  p by_int(3)              # [3]
  by_int(1).each { |e| puts e }  # nothing printed, no crash

  # A non-empty literal in the same position is unaffected.
  p(case "s"
    when String then ["a"]
    else ["b"]
    end)                   # ["a"]
end

part "line anchors are always line based even without the m" do
  # Real Ruby's `^`/`$` ALWAYS match at line boundaries -- there is no
  # separate opt-in the way most other regex flavors need one. `/m`
  # instead makes `.` match a newline too (verified against real `ruby`
  # directly, since this is a common point of confusion between Ruby's
  # flag vocabulary and most other engines').

  puts("line1\nline2" =~ /^line2/)
  s = "abc\ndef"
  puts(s =~ /c.d/)
  puts(s =~ /c.d/m)
end

part "map bang empty receiver" do
  # An empty receiver leaves the block's tail nothing to widen against, so a
  # statically typed tail (`0`) reached the poly slot raw where a boxed value is
  # what it holds.
  a = []
  a.map! { 0 }
  p a

  a << 1
  a.map! { |x| x + 1 }
  p a

  b = []
  b.map! { "s" }
  p b

  c = []
  c.collect! { nil }
  p c

  d = [1, "x", 2.5]
  d.map! { |v| v.to_s }
  p d

  e = []
  e.map! { |x| x }
  p e
end

part "mutator value forms bang nil" do
  # String mutators as expressions (with lvalue write-back and the
  # nil-when-unchanged bang contract), Array#insert with several values
  # (negative index normalized once), Array#flatten!/uniq!/compact! as
  # expressions returning self-or-nil.
  p "ab".concat("cd")
  s = "ab"
  p s.concat("cd", "ef")
  p s
  p "ab" << "x"
  t = "world"
  p t.prepend("hello ", "big ")
  p t
  u = "hello"
  p u.insert(2, "XX")
  p u
  p "hey".insert(-1, "!")
  v = "abc"
  p v.replace("zzz")
  p v
  w = "Hello World"
  p w.gsub!(/o/, "0")
  p w
  p w.gsub!(/zzz/, "x")
  p "abc".upcase!
  p "ABC".upcase!
  x = "  hi  "
  p x.strip!
  p x
  p "abc".reverse!
  y = "hello"
  p y.slice!(1..2)
  p y
  p "hello".slice!(0)
  p "hi".slice!(99)
  p [1, 2, 3].insert(1, 9, 8)
  p [1, 2, 3].insert(-2, 9, 8)
  p ["a", "c"].insert(1, "b", "x")
  p [1, :a].insert(1, 9, 8)
  p [1, [2, [3]]].flatten!
  p [1, 2].flatten!
  p [1, 2, 3].uniq!
  p [1, 1, 2].uniq!
  p ["a", "a"].uniq!
  p [1, nil, 2].compact!
  p [1, 2].compact!
end

part "nomethod message shapes" do
  # The NoMethodError a gated (unresolved) call raises names the receiver the
  # way CRuby does: nil/true/false read as themselves, everything else as
  # "an instance of <Class>" from the runtime value -- not the lattice name
  # ("for poly").
  class Cell
    def initialize(x)
      @x = x
    end
  end

  begin
    [Cell.new(1), Cell.new(2)].map(&:id)
  rescue NoMethodError => e
    puts e.message
  end

  begin
    [nil].each { |v| v.bogus }
  rescue NoMethodError => e
    puts e.message
  end

  begin
    [true].each { |v| v.bogus }
  rescue NoMethodError => e
    puts e.message
  end

  begin
    [3.5].each { |v| v.bogus }
  rescue NoMethodError => e
    puts e.message
  end
end

part "or empty container literal type" do
  # The empty literal on the right of `||` / `&&` takes the expression's
  # container type, as a ternary arm does, whatever the left side holds.
  a = ["x"]
  p(a || [])
  h = { "a" => 1 }
  p(h.keys || [])
  rows = [{ "a" => 1 }]
  p(rows.first.keys || [])
  f = [1.5]
  p(f || [])
  i = [1]
  p(i || [])
  p(a || ["z"])
  p(a && [])
  p((nil || []).size)
  syms = [:a]
  p(syms || [])
  objs = [[1], [2]]
  p(objs || [])
  p((h.values || []).size)
  def pick(x) = x || []
  p pick(["y"])
  p pick(nil).size
end

part "return break and next with several values each answer an" do
  # Expression shapes: multi-value return/break/next, parenthesized
  # statement sequences, the fuller interpolation forms, and top-level
  # instance variables.

  # --- return / break / next with several values ------------------------------
  # More than one value builds an implicit array -- the same array the
  # equivalent literal would, splats included.
  def pair
    return 1, 2
  end
  p pair

  def triple
    return 1, 2, 3
  end
  p triple

  def with_splat(a)
    return 1, *a
  end
  p with_splat([2, 3])

  # A SINGLE splat is an array too -- `return *a` where a == [1] is [1], not 1.
  def splat_only(a)
    return *a
  end
  p splat_only([1, 2])
  p splat_only([1])
  p splat_only([])

  # A bare `return` is still nil.
  def nothing
    return
  end
  p nothing

  # break/next take the same shape.
  p([1].each { break 1, 2 })
  p([[1, 2]].map { |a, b| next a, b })
end

part "the transforming bang mutators show through a container" do
  # Shared-mutable strings: container-held aliases observe the in-place
  # transforming mutators, not just <<.
  m = "low"
  box = [m]
  m.upcase!
  p box[0]

  s = "a"
  arr = [s]
  s << "b"
  s.upcase!
  p arr[0]

  t = "hello"
  h = { k: t }
  t.gsub!("l", "L")
  p h[:k]

  r = "abc"
  c = [r]
  r.replace("xyz")
  p c[0]

  q = "tail"
  d = [q]
  q.prepend("head-")
  p d[0]

  u = "abc"
  e = [u]
  u.reverse!
  p e[0]
  p e[0].equal?(u)

  w = "  padded  "
  f = [w]
  w.strip!
  p f[0]

  x = "prefix-body"
  g = [x]
  x.delete_prefix!("prefix-")
  p g[0]
end

part "unary minus on negative literal" do
  # `-(-7)` puts two minus signs side by side on a literal. The negation of a
  # negative literal answers the positive value, for Integer and Float.
  p(-(-7))
  p(- -7)
  p(-(-3.5))
  p(-(-(-7)))
  p(-(-7) + 1)
  x = -(-2)
  p x

  # the same doubling with a plus, and the mixed pairs that were never ambiguous
  p(+(+7))
  p(-(+7))
  p(+(-7))
  p(+(+2.5))

  # a bignum negates through its own helper, not a C sign
  p(-(2**70))
  p(-(-(2**70)))

  # and the ordinary spellings keep their tight form
  a = -7
  p(-a)
  p(-7)
  p(- 7)
end

part "unary operator methods" do
  # A unary operator method, `def -@` or `def +@`, answers `-obj` or
  # `+obj`. Gems such as latinum and as-duration negate a value this way.
  class Money
    attr_reader :cents
    def initialize(c)
      @cents = c
    end
    def -@
      Money.new(-@cents)
    end
    def +@
      Money.new(@cents)
    end
  end

  puts((-Money.new(5)).cents)
  puts((+Money.new(7)).cents)
  puts((-(-Money.new(9))).cents)
end

part "user bang value object" do
  # A user-defined #! on an object with ivars: `!obj` calls the user method
  # and answers its value.
  class N1
    def initialize(b); @b = b; end
    def !; @b == 0; end
  end
  p(!N1.new(1))
  p(!N1.new(0))
  x = N1.new(0)
  p(!x)
  p(!!x)

  class N2
    def initialize(b); @b = b; end
    def !=(o); @b != o; end
  end
  p(N2.new(3) != 3)
  p(N2.new(3) != 4)
end
