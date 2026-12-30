# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "arg forwarding to rest callee" do
  # `...` into a callee with `*rest` / `**kwrest` keeps positionals and keywords apart.
  def h1(*a, **k) = [a, k]
  def h10(...) = h1(...)
  p h10(1, k: 2)
  p h10(3)
  p h10
  p h10(1, 2, k: 3, j: 4)

  # rest only, kwrest only
  def h3(*a) = a
  def h30(...) = h3(...)
  p h30(1, 2)
  p h30
  def h4(**k) = k
  def h40(...) = h4(...)
  p h40(k: 2, j: 3)

  # leading concrete params on both sides, and mixed keyword/kwrest
  def h5(x, *a, k: 0, **r) = [x, a, k, r]
  def h50(x, ...) = h5(x, ...)
  p h50(0, 1, 2, k: 5, z: 6)
  p h50(0)

  # inside a class
  class Fw
    def go(*a, **k) = [a, k]
    def fw(...) = go(...)
  end
  p Fw.new.fw(1, q: 2)

  # fixed-arity callees keep the direct positional forward
  def h2(a, b: 0) = [a, b]
  def h20(...) = h2(...)
  p h20(1, b: 5)
  p h20(7)
end

part "const alias method call" do
  # A constant aliasing a class (`A = M::N`) works as a method-call receiver:
  # the alias receiver is rewritten to the underlying class so `A.foo`
  # dispatches like the direct `M::N.foo`.

  module M
    class N
      def self.foo; 42; end
      def self.bar(x); x + 1; end
    end
  end

  A = M::N
  puts A.foo          # 42
  puts A.bar(10)      # 11

  class Top
    def self.greet; "hi"; end
  end
  B = Top
  puts B.greet        # hi
  puts "done"
end

part "def reflection" do
  def twice(n)
    n * 2
  end
  puts twice(5)
  puts respond_to?(:twice, true)
  p method(:twice).arity
  p method(:twice).parameters
end

part "module instance method unbound" do
  # Module#instance_method builds an unbound method object; #bind supplies the
  # self and the result behaves as an ordinary bound Method.
  class Animal
    def breathe; "inhale"; end
    def speak(x); "say #{x}"; end
  end
  m = Animal.instance_method(:breathe)
  p m.name
  p m.arity
  p m.owner
  a = Animal.new
  bm = m.bind(a)
  p bm.call
  p Animal.instance_method(:speak).bind(a).call("hi")
end

part "runtime undef method on a module reaches its includers" do
  # `Module#undef_method` called at RUNTIME -- from inside a `def self.x` body,
  # where `self` is the module -- retires the name for every class that already
  # includes the module. zr keeps answering with the original body.
  #
  # The name IS collected: `analyze::collect_runtime_undefs` descends into a
  # `def self.x` body precisely so this shape is seen (a `self` that is the
  # module means the undef really does target it), and the name lands on
  # `ClassInfo::runtime_undefs`, which stops codegen emitting a DIRECT call.
  # So the call site correctly goes through dynamic dispatch.
  #
  # What is missing is the runtime half: the dispatched `undef_method` has to
  # write a TOMBSTONE into the overlay that the MRO walk then honours for every
  # includer, the way `zr_rt`'s dynamic definition path installs a body. Today
  # the send resolves and does nothing that a later lookup consults, so the
  # static row keeps winning.
  #
  # The gate is `Module#undef_method` reaching a module that has already been
  # included -- a plain `undef_method` in a class BODY is decided at compile
  # time and works (see `tests/a_nested_class_undef_stays_in_that_class.rb`).
  module Retiring
    def self.retire
      undef_method :doomed
    end

    def doomed
      "still here"
    end
  end

  class UsesRetiring
    include Retiring
  end

  p UsesRetiring.new.doomed
  Retiring.retire
  begin
    p UsesRetiring.new.doomed
  rescue NoMethodError
    p :doomed_undefined
  end
end

part "send with a name held in a variable reaches a method" do
  class Greeter
    define_method(:hello) do
      puts :hi
    end
  end

  name = :hello
  Greeter.new.send(name)
end
