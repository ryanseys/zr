# `dup` and `clone` of a struct make a new object whose members are nil, and
# its instance variables are already there. `initialize_copy` copies the
# members, so one that does not call super leaves them nil.

class Quiet < Struct.new(:a, :b)
  attr_reader :seen

  def initialize_copy(other)
    @seen = [to_a, other.to_a, @note]
  end

  def note(text)
    @note = text
    self
  end
end

q = Quiet.new(1, 2).note("kept")
c = q.dup
p c, c.seen, c.instance_variables
c = q.clone
p c, c.seen, q

class Loud < Struct.new(:a, :b)
  def initialize_copy(other)
    super
    self.b = other.b.dup << "!"
  end
end

l = Loud.new("x", "y")
m = l.dup
p m, l, m.a.equal?(l.a)
m = l.freeze.clone
p m.frozen? rescue p $!.class
p l.dup.frozen?

# A struct whose copy starts from another object.
S = Struct.new(:a, :b)
s = S.new(1, 2)
begin
  s.send(:initialize_copy, Struct.new(:a, :b).new(3, 4))
rescue TypeError => e
  puts e.message
end
p s
s.send(:initialize_copy, S.new(5, 6))
p s
begin
  s.freeze.send(:initialize_copy, S.new(7, 8))
rescue FrozenError => e
  puts e.message
end

# A singleton class stays with a clone.
o = S.new([1], 2)
def o.hello = "hello #{a}"
p o.clone.hello, o.dup.respond_to?(:hello)
p o.clone.a.equal?(o.a)

# The copy of a class of structs has the same members.
T = S.dup
t = T.new(8, 9)
p t, T.members, t == S.new(8, 9), T.new(8, 9) == t
U = S.clone
p U.new(1).to_a, U.new(b: 1).to_a
