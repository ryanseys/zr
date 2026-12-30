# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "block forward two level" do
  def outer(&b)
    inner(&b)
  end
  def inner(&b)
    [1, 2].map(&b)
  end
  tri = ->(x) { x * 3 }
  p outer(&tri)
  p(outer { |x| x * 4 })

  def a3(&b) = a2(&b)
  def a2(&b) = a1(&b)
  def a1(&b) = [1, 2].map(&b)
  p a3(&tri)
  p(a3 { |x| x + 1 })

  def s_outer(&b) = s_inner(&b)
  def s_inner(&b) = ["a", "bb"].map(&b)
  len = ->(s) { s.length }
  p s_outer(&len)
  p(s_outer { |s| s.upcase })

  def y_outer(&b) = y_inner(&b)
  def y_inner(&b) = y_leaf(&b)
  def y_leaf
    yield 5
  end
  p y_outer(&tri)
  p(y_outer { |x| x + 100 })

  def twice(&b)
    [10].map(&b) + inner(&b)
  end
  p twice(&tri)
end

part "cycle with a count shadows an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- cycle on an Integer Array with count, outer string x ---
  def f12
    x = "outer"
    [1, 2].cycle(2) do |x|
      puts x * 10
    end
    puts x
  end
  f12
  # 10
  # 20
  # 10
  # 20
  # outer
end

part "each byte s block parameter shadows an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- each_byte on string, outer string b ---
  def f11
    b = "kept"
    "AB".each_byte do |b|
      puts b + 1
    end
    puts b
  end
  f11
  # 66
  # 67
  # kept
end

part "each char s block parameter shadows an outer integer" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- each_char on string, outer int c ---
  def f10
    c = 7
    "abc".each_char do |c|
      puts c + "!"
    end
    puts c
  end
  f10
  # a!
  # b!
  # c!
  # 7
end

part "each cons s block parameter shadows an outer integer" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- each_cons on a String Array, outer int c ---
  def f15
    c = 7
    ["a", "b", "c", "d"].each_cons(3) do |c|
      puts c.length
    end
    puts c
  end
  f15
  # 3
  # 3
  # 7
end

part "each s block parameter shadows an outer string local of" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- each on an Integer Array, outer string v ---
  def f1
    v = "hello"
    [1, 2, 3].each do |v|
      puts v * 10
    end
    puts v
  end
  f1
  # 10
  # 20
  # 30
  # hello
end

part "each slice s block parameter shadows an outer string" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- each_slice on an Integer Array, outer string v ---
  def f14
    v = "hello"
    [1, 2, 3, 4].each_slice(2) do |v|
      puts v.length
    end
    puts v
  end
  f14
  # 2
  # 2
  # hello
end

part "each with index over strings shadows an outer integer" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- each_with_index on a String Array, outer int i ---
  def f3
    i = 99
    ["a", "b", "c"].each_with_index do |s, i|
      puts s + ":" + i.to_s
    end
    puts i
  end
  f3
  # a:0
  # b:1
  # c:2
  # 99
end

part "each with index s index parameter shadows an outer string" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- each_with_index, outer string i ---
  def f2
    i = "outer"
    ["a", "b"].each_with_index do |s, i|
      puts s + i.to_s
    end
    puts i
  end
  f2
  # a0
  # b1
  # outer
end

part "map over strings shadows an outer integer local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- map on a String Array, outer int s ---
  def f5
    s = 42
    words = ["a", "b", "c"]
    up = words.map { |s| s.upcase }
    puts up[0]                # A
    puts up[1]                # B
    puts up[2]                # C
    puts s                    # 42
  end
  f5
end

part "map s block parameter shadows an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- map on an Integer Array, outer string i ---
  def f4
    i = "outer"
    out = [10, 20, 30].map { |i| i + 1 }
    puts out[0]               # 11
    puts out[1]               # 21
    puts out[2]               # 31
    puts i                    # outer
  end
  f4
end

part "partition over strings shadows an outer integer local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- partition on a String Array, outer int x ---
  def f9
    x = 99
    parts = ["a", "bb", "ccc"].partition { |x| x.length > 1 }
    puts parts[0].length      # 2
    puts parts[0][0]          # bb
    puts parts[0][1]          # ccc
    puts parts[1].length      # 1
    puts parts[1][0]          # a
    puts x                    # 99
  end
  f9
end

part "partition s block parameters shadow an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- partition on an Integer Array, outer string n ---
  def f8
    n = "outer"
    parts = [1, 2, 3, 4, 5].partition { |n| n > 2 }
    puts parts[0].length      # 3
    puts parts[0][0]          # 3
    puts parts[0][1]          # 4
    puts parts[0][2]          # 5
    puts parts[1].length      # 2
    puts parts[1][0]          # 1
    puts parts[1][1]          # 2
    puts n                    # outer
  end
  f8
end

part "proc args published at call" do
  # Two Proc calls in one expression each get their own arguments. A composed
  # Proc passes the result of its first stage to its second stage.
  strip = ->(s) { s.strip }
  down  = ->(s) { s.downcase }
  fwd = strip >> down
  p fwd.call("  AB  ")
  p(fwd.call("  AB  ") == fwd.call("  AB  "))

  # two DIFFERENT arguments in one expression: each call has to see its own
  add = ->(a, b) { a + b }
  p(add.call(1, 2) + add.call(10, 20))
  p [add.call(1, 2), add.call(3, 4), add.call(5, 6)]

  # a plain (uncomposed) lambda on both sides
  up = ->(s) { s.upcase }
  p(up.call("a") + up.call("b"))

  # nested: the inner call publishes while the outer one is being built
  wrap = ->(s) { "[#{s}]" }
  p wrap.call(wrap.call("x"))

  # three stages composed, called twice in one expression
  back = down << strip
  p(back.call("  CD  ") == back.call("  CD  "))
  p [fwd.call("  EF  "), back.call("  GH  ")]
end

part "proc compose intermediate type" do
  a = ->(n) { n.to_s }
  b = ->(s) { s.length }
  p((a >> b).call(100))
  c = ->(s) { s.upcase }
  d = ->(n) { "n#{n}" }
  p((c << d).call(5))
  # variable-bound composition
  comp = a >> b
  p(comp.call(42))
end

part "proc escaped arg types" do
  # A proc/lambda passed as a positional argument escapes into an opaque method
  # parameter and is called through the generic type-erased proc ABI. Its own
  # argument types are not statically knowable, so a Float argument must survive
  # (an int-typed slot would truncate it to 0).
  def call1(pr, x) = pr.call(x)
  def call2(pr, a, b) = pr.call(a, b)

  puts call1(->(a) { a * 2 }, 0.25)
  puts call1(->(a) { a * 2 }, 3)
  puts call2(->(a, b) { a + b }, 0.5, 0.25)
  puts call1(->(s) { s.upcase }, "hi")
  puts call1(proc { |a| a * 10 }, 0.1)

  r = call1(->(a) { a * 2 }, 1.5)
  puts(r + 1)
end

part "reject s block parameter shadows an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- reject on an Integer Array, outer string n ---
  def f7
    n = "drop"
    out = [1, 2, 3, 4].reject { |n| n > 2 }
    puts out.length           # 2
    puts out[0]               # 1
    puts out[1]               # 2
    puts n                    # drop
  end
  f7
end

part "scan with a block shadows an outer integer local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- scan with block on string, outer int m ---
  def f13
    m = 99
    "a1b2c3".scan(/\d+/) do |m|
      puts m + "!"
    end
    puts m
  end
  f13
  # 1!
  # 2!
  # 3!
  # 99
end

part "select s block parameter shadows an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- select on an Integer Array, outer string n ---
  def f6
    n = "kept"
    out = [1, 2, 3, 4].select { |n| n > 2 }
    puts out.length           # 2
    puts out[0]               # 3
    puts out[1]               # 4
    puts n                    # kept
  end
  f6
end

part "tap over a string shadows an outer integer local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- tap on string receiver, outer int s ---
  def f17
    s = 99
    "abc".tap do |s|
      puts s + "!"
    end
    puts s
  end
  f17
  # abc!
  # 99
end

part "tap s block parameter shadows an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- tap on int receiver, outer string v ---
  def f16
    v = "hello"
    42.tap do |v|
      puts v + 1
    end
    puts v
  end
  f16
  # 43
  # hello
end

part "then s block parameter shadows an outer string local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- then on int receiver, outer string v ---
  def f18
    v = "hello"
    out = 42.then { |v| v + 1 }
    puts out
    puts v
  end
  f18
  # 43
  # hello
end

part "yield self s block parameter shadows an outer float local" do
  # Block parameters shadow outer differently-typed locals correctly.
  # Inside the block, the param has its own type, so a call on it goes to
  # the method of that type (e.g. Integer#* for an Integer param, not
  # String#*).

  # --- yield_self with int receiver returning string, outer float v ---
  def f19
    v = 3.14
    out = 42.yield_self { |v| v.to_s + "!" }
    puts out
    puts v
  end
  f19
  # 42!
  # 3.14
end
