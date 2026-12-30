# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "bang operator override" do
  # `!` is an ordinary overridable method in ruby (`BasicObject#!`), and a class
  # that defines it decides its own truthiness under `!`. So `!x` calls the
  # override.
  #
  # `not x` is the same send and also calls it. A plain truthiness test
  # (`x ? a : b`) correctly does NOT call it, so the override changes only the
  # explicit operator -- which is why ruby made `!` a real method in 1.9. Null
  # object and Maybe-shaped wrappers use this.

  class Inverted
    def !() = :bang_called
  end

  i = Inverted.new
  p !i
  p (not i)
  p !!i

  class Blank
    def !() = true
  end
  b = Blank.new
  p !b
  p b ? :truthy : :falsy
end

part "call arg int to obj cast" do
  # A method can return an object of one of two classes. A local
  # holds the result, and the program passes that local as an
  # argument to a method that expects one of the classes.

  class Holder
    attr_reader :name
    def initialize(name)
      @name = name
    end
  end

  class Wrapper
    attr_reader :tag
    def initialize(tag)
      @tag = tag
    end
  end

  # The helper returns a Holder or a Wrapper:
  def maybe_holder(flag)
    if flag == 0
      Holder.new("h0")
    else
      Wrapper.new("w0")
    end
  end

  def consume_holder(h)
    h.name
  end

  # Push instances into a heterogeneous array so neither class
  # stays value-typed.
  all = [Holder.new("init"), Wrapper.new("init")]

  h = maybe_holder(0)
  all << h

  # `h` holds a Holder, so consume_holder answers its name.
  puts consume_holder(h)
end

part "operations with the receiver as their own argument" do
  # `s + s` hands the SAME Arc<Mutex<..>> in as both receiver and argument.
  # parking_lot's Mutex is not reentrant, so any implementation taking both
  # guards in one expression deadlocks -- the process hangs with no output
  # and no error, which is strictly worse than a wrong answer. Every
  # self-argument shape is covered here because the bug is silent: it
  # surfaces as a timeout, never as a failed assertion.

  s = "ab"
  p s + s
  p s * 2
  p s.concat(s)
  p Encoding.compatible?(s, s)
  a = [1, 2]
  p(a <=> a)
  p a == a
  p a + a
  p a - a
  p a & a
  p a | a
  h = {x: 1}
  p h == h
  p h.merge(h)
  r = Random.new(5)
  p r == r
end

part "self argument operations" do
  # Operations whose argument IS their receiver. These pass one shared mutable
  # object in twice, so an implementation that takes both locks at once hangs
  # the process -- a silent failure that shows up only as a timeout.
  s = "ab"
  p s + s
  p s * 2
  a = [1, 2]
  p(a <=> a)
  p a == a
  p a + a
  p a - a
  p a & a
  p a | a
  p a.concat(a)
  h = {x: 1}
  p h == h
  p h.merge(h)
  r = Random.new(5)
  p r == r
  p "ab".eql?("ab")
  p Encoding.compatible?(s, s)
  p s.concat(s)
end
