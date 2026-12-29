# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a struct class held in a local types its members the same" do
  # A Struct held in a local is the same class as one held in a constant, so its
  # members and the arithmetic on them work the same way.
  st = Struct.new :x, :y
  a = st.new(1.5, 2.5)
  b = st.new(0.5, 4.0)
  p [a.x - a.y, b.x + b.y]
  p [a.x.class, a.y.class]

  pt = Struct.new :name, :count
  q = pt.new("a", 2)
  p [q.name * q.count, q.count + 1]

  # a member left unsupplied is nil, which keeps the member wide
  part = Struct.new :a, :b
  r = part.new(1)
  p [r.a, r.b]

  # assignment through the writer still lands
  w = st.new(1.0, 2.0)
  w.x = 9.5
  p w.x + w.y
  p w.to_a
  p w == st.new(9.5, 2.0)
end

part "anonymous struct mints a native class at runtime" do
  # `Struct.new` in ANY position mints a native struct class at runtime: an
  # anonymous local/inline struct is a runtime value, exactly like the
  # constant form -- there is no compile-time-synthesized path.

  k = Struct.new(:a, :b)
  o = k.new(1, 2)
  p o
  p o.a
  p o.to_a
  p o.members
  o.a = 9
  p o.a
end

part "struct new with a leading name defines the class under" do
  Struct.new("Named", :a)
  p Struct::Named.new(1).a
  p Struct::Named.name
end
