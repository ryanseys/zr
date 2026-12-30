# A Proc that the tree-walking interpreter (ZR_EVAL=walk) made is the body
# of a method, runs with the self of an instance_exec or a class_exec, and
# describes the block that the string wrote.
class Holder
  def inspect = "#<Holder>"
end

body = eval("proc { |a, b| [inspect, a, b] }")
Holder.define_method(:bar, &body)
p Holder.new.bar(1, 2)
p((Holder.new.bar(1) rescue $!.message))
p Holder.instance_method(:bar).parameters, Holder.instance_method(:bar).arity, body.arity, body.parameters
p Holder.instance_method(:bar), body.source_location, body.binding.source_location
p Holder.new.instance_exec(1, 2, &body)
p eval("Class.new(Holder) { define_method(:own) { self } }").new.own

class Holder
  WRITER = eval("proc { @x = 1; def zork = 3; self }")
end
holder = Holder.new
holder.instance_exec(&Holder::WRITER)
p holder.instance_variables, holder.singleton_methods
klass = Class.new
klass.class_exec(&eval("proc { def made = :made; Q = 5; @on_class = 1 }"))
p klass.new.made, klass.instance_variables, Q
p 5.instance_eval(&eval("proc { self }"))
holder.define_singleton_method(:twice, &eval("proc { |x| return x * 2; 0 }"))
p holder.twice(4)

# The Method and the UnboundMethod of a walked def.
eval("class Holder; def zz(a, b = 1, *c, d:, **e, &f) = 1; def self.sing(q) = 2; alias yy zz; private def hid = 3; end")
[Holder.instance_method(:zz), Holder.instance_method(:yy), Holder.new.method(:zz), Holder.method(:sing),
 Holder.instance_method(:hid), Holder.new.method(:zz).unbind].each do |method|
  p method, method.arity, method.parameters, method.source_location
end
p Holder.instance_method(:zz) == Holder.instance_method(:yy), Holder.instance_method(:zz).hash == Holder.instance_method(:yy).hash

# The shape of blocks of each kind.
["proc { |a, b = 5, *c| }", "lambda { |a, b = 5| }", "proc { |a = 1| }", "proc { || }", "proc { }", "proc { |(a, b), c| }",
 "proc { _1 + _2 }", "proc { it }", "lambda { it }", "lambda { _1 }", "->(a, *, **nil) { }"].each do |source|
  made = eval(source)
  p [source, made.arity, made.lambda?, made.parameters, made.parameters(lambda: true), made.parameters(lambda: false)]
end

# Procs made of it.
p eval("lambda { |a, b| a + b }").curry[1][2]
p((eval("lambda { |a| a + 1 }") >> eval("proc { |a| a * 2 }")).call(3))
p eval("proc { |*a| a }").ruby2_keywords.call(1, k: 2)
made = eval("proc { |a| a }")
p made.to_proc.equal?(made), made.dup == made, made.clone.call(3), lambda(&eval("lambda { 1 }")).lambda?
class Sub < Proc; end
p Sub.new(&made).then { |sub| [sub.class, sub.arity, sub.parameters, sub.call(1)] }

# A rest that ruby2_keywords marked passes the keywords of its call on.
class Passes
  def take(*list, **options) = [list, options]
  eval(<<~'CODE')
    ruby2_keywords def splat(*list) = take(*list)
    ruby2_keywords def more(*list) = take(0, *list, 9)
    ruby2_keywords def plain(*list) = take(list.last, list.last.class)
    ruby2_keywords def give(*list) = yield(*list)
    ruby2_keywords def call(*list, &block) = block.call(*list)
    define_method(:block, &proc { |*list| take(*list) }.ruby2_keywords)
    def unmarked(*list) = take(*list)
  CODE
end
class Heir < Passes
  eval("ruby2_keywords def take(*list) = super(*list)")
end
%i[splat more plain block unmarked].each { |name| p [name, Passes.new.send(name, 1, k: 2), Passes.new.send(name, 1), Passes.new.send(name, 1, { k: 2 })] }
p Passes.new.give(1, k: 2) { |*list, **options| [list, options] }, Passes.new.call(1, k: 2) { |x, k: 0| [x, k] }, Heir.new.take(1, k: 2)
p((Passes.new.give(1, k: 2, &->(k:) { k }) rescue $!.message))
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
