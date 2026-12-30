# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a case arm over a symbol nil true or false answers by" do
  # A `case` arm over a symbol, nil, true or false asks Object#=== of the
  # literal, which is identity where the class's `==` is BasicObject's
  # (FORM_EQQ at the site, and zr_obj_eqq answers with no send); a
  # receiver with a `==` of its own, an Integer, a String and a Float
  # keep their own answers.
  def k(x)
    case x
    when :a then 1
    when :b, :c then 2
    when nil then 3
    when true then 4
    when 1 then 5
    when "s" then 6
    when 1.0 then 7
    else 0
    end
  end
  p [:a, :b, :c, :d, nil, true, false, 1, 1.0, "s", 2**70].map { |x| k(x) }
  class Sym2; def ==(o) = true; end
  p (case 1 when Sym2.new then :yes else :no end)
  p :a === :a, :a === :b, nil === nil, nil === false, Object.new === Object.new
  o = Object.new
  p o === o, o === 1
  n = 0
  100_000.times { |i| n += k(i.even? ? :b : :c) }
  p n
end

part "a case that mixes symbol arms with other values sends each" do
  # A `case` that mixes symbol literals with other `when` values (a class,
  # a range, a string, a splat, a call) sends `===` to each value in order,
  # and the symbol arms keep their identity answers.
  class Matcher
    def ===(other)
      puts "Matcher === #{other.inspect}"
      other == :hidden
    end
  end

  def kind(x)
    case x
    when :a then "sym a"
    when String then "string"
    when 1..3 then "small"
    when :b, "b" then "b"
    when Matcher.new then "matched"
    else "other"
    end
  end

  p [:a, "a", 2, :b, "b", :hidden, :zzz].map { |x| kind(x) }

  LIST = %i[x y]
  def splat(x)
    case x
    when :w then "w"
    when *LIST then "listed"
    else "no"
    end
  end
  p %i[w x y z].map { |x| splat(x) }

  def dynamic(x, tail)
    case x
    when :pre then "pre"
    when :"pre#{tail}" then "dynamic"
    else "no"
    end
  end
  p dynamic(:pre, "x"), dynamic(:prex, "x"), dynamic(:prey, "x")
end

part "a return in a class body block inside a lambda leaves the" do
  # A `return` in a block in a class body that a lambda holds leaves the
  # lambda, as ruby finds the scope at run time, after the ensure clauses
  # on the way. At the toplevel there is no scope to leave.
  def y = yield
  p(-> { class Foo; 1.times { return 1 }; end; :after }.call)
  p(-> { class Foo; y { return 2 }; end; :after }.call)
  p(-> { module Bar; class Baz; [1].each { return 3 }; end; end; :after }.call)
  p(-> { class Foo; begin; y { return 4 }; ensure; puts "ensure"; end; end; :after }.call)
  l = -> { class Foo; y { return 5 }; end; :after }
  p l.call, l.call
  begin
    class Foo; 1.times { return 6 }; end
  rescue LocalJumpError => e
    p [e.message, e.reason]
  end
  p :end
end

part "and arm returns nil" do
  # A method whose body is `nil` returns nil. The call can sit in one arm of
  # `&&` or `? :` beside an arm that holds an object: `a && a.analyze`,
  # `a ? a.analyze : a` and `a ? a.analyze : nil` all answer nil.
  class Att
    def analyze = nil
    def name = "n"
    def count = 3
  end

  class Holder
    attr_accessor :att
    def ensure_analyzed
      att && att.analyze     # what `att&.analyze` lowers to
    end
  end

  a = Att.new
  p(a && a.analyze)
  p(a ? a.analyze : a)
  p(a ? a.analyze : nil)
  p(nil && a.analyze)
  p(a && a.name)
  p(a && a.count)
  p((a || a.analyze).name)

  h = Holder.new
  h.att = a
  p h.ensure_analyzed
  h.att = nil
  p h.ensure_analyzed

  s = "x"
  p(s && a.analyze)
  n = 5
  p(n && a.analyze)
end

part "and or empty literal" do
  # An empty `[]` / `{}` on the right of `&&` / `||` carries no element type of
  # its own. The result is still the empty Array or Hash when the right side
  # wins, whatever the type of the LEFT operand (true, an Integer, and so on).
  def show(l, v); puts "#{l}: #{v.inspect}"; end

  show("true && []",     true && [])
  show("true && {}",     true && {})
  show("false && []",    false && [])
  show("1 && []",        1 && [])
  show("'s' && []",      "s" && [])
  show("nil && []",      nil && [])
  show("true || []",     true || [])
  show("nil || []",      nil || [])
  show("false || []",    false || [])
  show("1 || []",        1 || [])
  show("nil || {}",      nil || {})

  # a non-empty literal in the same position was never affected
  show("true && [1]",    true && [1])
  show("true && {1=>2}", true && {1 => 2})

  # the value is a real container, not just one that prints right
  r = true && []
  r << 1
  show("mutated", r)
  h = true && {}
  h["k"] = 1
  show("hash mutated", h)
  show("size", (true && []).size)
  show("each", (true && []).each { |x| x })

  # chains and method bodies reach the same emitter
  show("chain", true && [] || ["x"])
  show("nested", true && (false || []))
  def f(flag); flag && []; end
  show("m true", f(true))
  show("m false", f(false))
  def g(flag); flag || {}; end
  show("g nil", g(nil))
  show("g 1", g(1))
end

part "bang mutator return value" do
  # A successful in-place String mutation returns the receiver, and one that
  # changes nothing returns nil. The test prints the receiver and the return
  # value together.
  a = +"abc"
  v = a.sub!("b", "*")
  p [a, v]

  a = +"abc"
  v = a.gsub!("b", "*")
  p [a, v]

  a = +"abc"
  v = a.upcase!
  p [a, v]

  a = +"abc"
  v = a.sub!("b", "*")
  p [v, a]

  # a mutation that changes nothing still answers nil
  a = +"abc"
  p [a, a.sub!("z", "*")]
  a = +"ABC"
  p [a, a.upcase!]
  a = +"abc"
  p [a.downcase!, a.downcase!]
  a = +" x "
  p [a.strip!, a.strip!]

  # and the non-nil-on-no-change mutators answer the receiver either way
  a = +"abc"
  p [a.reverse!, a]
end

part "bigint poly container" do
  # A Bignum value stored in a heterogeneous Array or Hash keeps its value:
  # display, ==, include?, and hash-key all work. (b becomes a Bignum by the
  # self-referential multiply in the while loop, so this holds in every
  # overflow mode.)
  b = 1
  i = 0
  while i < 70
    b = b * 2
    i = i + 1
  end
  b2 = 1
  j = 0
  while j < 70
    b2 = b2 * 2
    j = j + 1
  end

  arr = [1, "x", b]
  p arr
  puts arr.include?(b2)        # equality across the boxed bigint
  puts arr[2] == b2

  h = { small: 5, big: b }
  p h
  puts h[:big] == b2

  # bigint as a hash key
  hk = {}
  hk[b] = "found"
  p hk[b2]
end

part "bigint propagation chain" do
  # Stress test: bigint propagation through a chain of dependent locals.
  # `a` starts as a small Integer and becomes a Bignum by `a = a * 2`
  # inside the while loop. The later assignments `b = a + 1`,
  # `c = b + 1`, ... each depend on the one before, so each one also
  # holds a Bignum.

  a = 1
  i = 0
  while i < 50
    a = a * 2
    i = i + 1
  end

  b = a + 1
  c = b + 1
  d = c + 1
  e = d + 1
  f = e + 1
  g = f + 1
  h = g + 1

  puts a > 0
  puts b > 0
  puts c > 0
  puts d > 0
  puts e > 0
  puts f > 0
  puts g > 0
  puts h > 0
  puts (h - a) == 7
end

part "case when with and without a subject" do
  day = :tue
  case day
  when :sat, :sun
    puts :weekend
  when :mon, :tue, :wed, :thu, :fri
    puts :weekday
  else
    puts :unknown
  end

  n = 7
  case
  when n < 0
    puts :negative
  when n == 0
    puts :zero
  else
    puts :positive
  end

  x = :z
  case x
  when :a
    puts :got_a
  else
    puts :fallback
  end
end

part "enum for each" do
  # enum_for(:each) / to_enum materializes a user class's #each into an array, so
  # the full Enumerable surface (to_a/map/select/count/...) works on a class that
  # only defines #each. The compiler synthesizes a per-class helper that drives
  # the (lowered) #each with a collector block.
  class Bag
    include Enumerable

    def initialize
      @items = []
    end

    def add(x)
      @items << x
      self
    end

    def each
      @items.each { |x| yield x }
    end
  end

  class Counter
    def initialize(n)
      @n = n
    end

    def each
      i = 1
      while i <= @n
        yield i
        i += 1
      end
    end
  end

  b = Bag.new
  b.add("apple").add("banana").add("cherry")

  p b.enum_for(:each).to_a
  p b.to_enum.to_a
  p b.enum_for(:each).map { |s| s.upcase }
  p b.to_enum.select { |s| s.length > 5 }
  puts b.enum_for(:each).count
  puts b.enum_for(:each).include?("banana")

  c = Counter.new(4)
  p c.enum_for(:each).to_a
  p c.to_enum.map { |n| n * n }
  puts c.enum_for(:each).select { |n| n.even? }.length
end

part "flat map poly return" do
  # flat_map whose block value is not statically an array -- a bare poly, or a mix
  # of array and scalar as in `cond ? sub_array : scalar` -- follows CRuby: an array
  # value is spliced one level, a scalar is appended as-is. Distinct per-case
  # helpers keep each receiver's element type clean; the method param defeats
  # constant folding of the receiver.
  def pa(x) = x
  def pb(x) = x
  def pc(x) = x
  def pe(x) = x

  p pa([1, [2, 3], 4]).flat_map { |e| e.is_a?(Array) ? e : e }        # [1, 2, 3, 4]
  p pb([1, [2, 3], 4]).flat_map { |e| e.is_a?(Array) ? e : [e, e] }   # [1, 1, 2, 3, 4, 4]
  p pc([:x, [:y, :z], :w]).flat_map { |e| e.is_a?(Array) ? e : e }    # [:x, :y, :z, :w]

  # a `next` that carries a mixed value flattens like the tail
  p pe([1, [2], 3]).flat_map { |e| next e if e.is_a?(Array); e }      # [1, 2, 3]
end

part "keyword hash elements return splats and for splats with" do
  # Forms that zr refused: a keyword hash as an array element under
  # defined?, splats and a double splat in return, and a splat as a for target.
  p defined?([a: [:b, :c]]), defined?([*b]), defined?([1, k: 2])
  def ret(*args, **kwargs) = (return *args, *args, **kwargs)
  p ret(1, foo: 0), ret(1), ret
  r = []
  for *x in [[1, 2], [3, 4]] do; r << x; end
  p r
  r = []
  for * in [[1, 2], [3, 4]] do; r << :ok; end
  p r
  r = []
  for x, *y in [[1, 2, 3], [4]] do; r << [x, y]; end
  p r
  # `redo` in a for loop runs the body again with the variable as it is.
  seen = []
  for i in 1..5
    seen << i
    if i == 3
      i = 0
      redo
    end
  end
  p seen
  seen = []
  for i in [1, 2, 3]
    seen << i
    if i == 2
      i = 9
      redo
    end
  end
  p seen
  counter = 0
  5.times do |i|
    counter += 1
    redo if i == 2 && counter < 3
  end
  p counter
end

part "parenthesized body ending in self returns self" do
  # `def m = (@x = 2; self)` -- a method body that is a parenthesized
  # sequence ending in `self` returns the object itself, not a copy.

  class C
    def initialize = (@x = 1)
    def tap_self = (@x = 2; self)
    attr_reader :x
  end
  c = C.new
  p c.tap_self.equal?(c)
  p c.x
end

part "poly recv while family" do
  # find_all / take_while / drop_while on a receiver only known to be a
  # container at run time. select and reject had an arm; these three fell
  # through to the loud NoMethodError.
  rows = [[1, 2, 4, 5], { "a" => 1, "b" => 2 }, "x"]

  arr = rows[0]
  p arr.take_while { |x| x < 4 }
  p arr.drop_while { |x| x < 4 }
  p arr.find_all { |x| x > 2 }
  p arr.select { |x| x > 2 }
  p arr.reject { |x| x > 2 }

  # find_all is not a third spelling of select: on a Hash it answers the pairs
  # as an Array, where select answers a Hash.
  h = rows[1]
  p h.take_while { |k, n| n < 2 }
  p h.drop_while { |k, n| n < 2 }
  p h.find_all { |k, n| n > 1 }
  p h.select { |k, n| n > 1 }

  # and each answers nil through a safe-nav guard
  def pick(n) = n > 0 ? [1, 2, 4, 5] : nil
  [1, 0].each do |k|
    v = pick(k)
    p v&.take_while { |x| x < 4 }
    p v&.drop_while { |x| x < 4 }
    p v&.find_all { |x| x > 2 }
  end
end

part "promote block loop bigint" do
  # promote-only: an accumulator multiplied inside a block-iteration loop grows
  # past 64 bits. In --int-overflow=promote the analyzer widens it to bigint
  # (the same self-referential-multiply detection used for `while`, extended to
  # block loops); in raise/wrap mode this would raise, so the test is filtered
  # out of those runs by the Makefile.

  # .times block, `acc = acc * x` form
  f = 1
  25.times { |i| f = f * (i + 1) }
  puts f

  # range#each block
  g = 1
  (1..30).each { |k| g = g * 2 }
  puts g

  # .times block, operator-assign on a captured accumulator (bigint cell)
  h = 1
  40.times { h *= 3 }
  puts h
end

part "safe nav or nil" do
  class Inner005
    def opacity005; 0.5; end
    def name005; "hi"; end
    def size005; 3; end
  end

  class Outer005
    def initialize(c005); @c005 = c005; end
    def value005(override005); override005 || @c005&.opacity005; end
    def name005(override005); override005 || @c005&.name005; end
    def size005(override005); override005 || @c005&.size005; end
  end

  p Outer005.new(Inner005.new).value005(nil)
  p Outer005.new(nil).value005(nil)
  p Outer005.new(nil).value005(1.5)
  p Outer005.new(Inner005.new).name005(nil)
  p Outer005.new(nil).name005(nil)
  p Outer005.new(Inner005.new).size005(nil)
  p Outer005.new(nil).size005(nil)
end

part "then block always breaks" do
  # A `then` block whose body always `break`s completes normally nowhere, so it
  # published no result type and the value slot the block substrate writes was
  # declared `void`, which cannot declare a C variable. The break delivers its
  # value through the break stack, so the slot is dead on that path -- it just
  # has to have a type. A body that CAN fall through was always fine, which is
  # what the conditional-break lines below hold in place.
  p 1.then { next 2 }
  p 1.tap { next 2 }
  p 1.tap { break 2 }
  p [1].each { break 2 }
  p 1.then { |x| break 2 if x == 1; 3 }
  p 1.then { |x| break 2 if x == 9; 3 }
  p "s".then { break }
  p [1,2].map { |x| x.then { break 9 } }
  def m
    r = 1.then { break 5 }
    r
  end
  p m
  h = {"k" => 1}
  p h.then { break [] }
  p 2.then { break 3.5 }
end
