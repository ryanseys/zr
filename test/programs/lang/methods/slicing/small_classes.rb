# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "anon splat forward" do
  # An anonymous positional splat (`def m(a, *) = f(a, *)`, Ruby 3.0) must forward
  # through a receiver call, like a named `*args` does.
  #
  # An anonymous `*` was dropped def-side (only a named rest was registered), and
  # the anonymous `*` at the call site is a SplatNode with no expression, so the
  # argument packer emitted the -1 node and rejected ("no type"). Register the
  # anonymous rest under a synthetic name and resolve the call-site `*` to it.

  # 1. The gap: leading arg + anonymous rest forwarded to a rest-taking method.
  class R
    def call(m, *args) = [m, args]
  end
  class W
    def initialize(r) = (@r = r)
    def invoke(method, *) = @r.call(method, *)
    def go = invoke(:a, 1, 2)
  end
  p W.new(R.new).go                  #=> [:a, [1, 2]]

  # 2. Pure anonymous forward.
  class Q
    def sum(*a) = a.sum
    def fwd(*) = sum(*)
  end
  p Q.new.fwd(1, 2, 3)               #=> 6

  # 3. Leading arg + anon rest, empty and non-empty.
  class Z
    def take(x, *r) = [x, r]
    def pass(y, *) = take(y, *)
  end
  p Z.new.pass(:k)                   #=> [:k, []]
  p Z.new.pass(:k, 1, 2)             #=> [:k, [1, 2]]

  # 4. A named splat.
  class N
    def call(m, *a) = [m, a]
    def inv(method, *args) = call(method, *args)
  end
  p N.new.inv(:x, 9, 8)              #=> [:x, [9, 8]]

  puts "done"
end

part "destructuring params take splats" do
  # A destructuring param may carry a splat, named or anonymous -- the same
  # `before`/`splat`/`after` shape every multi-assignment target group has.

  [[1, [2, 3, 4]]].each { |a, (b, *r)| p [a, b, r] }
  [[1, 2, 3]].each { |a, (*), b| p [a, b] }
  [[[1, 2, 3], 9]].each { |(*init, last), z| p [init, last, z] }
end

part "redefining a method in one class body last def wins" do
  class Foo
    def a
      "first"
    end

    def a
      "second"
    end
  end

  puts Foo.new.a
end
