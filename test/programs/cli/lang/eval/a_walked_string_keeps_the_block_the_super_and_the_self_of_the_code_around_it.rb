# What a string that the tree-walking interpreter (ZR_EVAL=walk) runs
# takes from the code around it, also when that code has ended or is a
# walked string too: its block, its `super`, its `return`, its `$~` and
# its self.
def keep_block = eval("$kept = proc { yield 5 }; $scope = binding")
def deep(n) = n == 0 ? 0 : 1 + deep(n - 1)
def go
  x = "local"
  keep_block { |v| p [:got, v, x] }
end
go
deep(200)
GC.start
$kept.call
$scope.eval("yield 6")
$scope.eval("proc { yield 7 }").call
eval("def two_deep = eval('proc { yield 8 }.call')")
two_deep { |v| p v }

# super and super() of a walked def, a walked define_method and an eval.
class Above
  def greet(*args, k: 0, &block) = [args, k, block&.call]
end

class Below < Above
  eval <<~RUBY
    def greet(a, (b, c), d = 4, *r, k: 1, &blk)
      a = a + 100
      d = 5
      super
    end
  RUBY
end
p Below.new.greet(1, [2, 3], k: 9) { :blk }
defined_above = eval("Class.new(Above) { define_method(:greet) { |n| [super(n), __method__] } }")
p defined_above.new.greet(3)
begin
  eval("Class.new(Above) { define_method(:greet) { |n| super } }").new.greet(3)
rescue RuntimeError => e
  p e.message
end
p Class.new(Above) { def greet(n) = eval("super") }.new.greet(8)
p Class.new(Above) { def greet(n, k: 2) = (n = 5; eval("super")) }.new.greet(8)
p Class.new(Above) { def greet(n) = eval("eval('super')") }.new.greet(9)
p Class.new(Above) { eval("def greet(n) = [1].map { super(n) { :walked } }") }.new.greet(10)
p eval("Class.new(BasicObject) { def initialize(x) = super(); def z = 7 }").new(1).z

module Included; end
eval("module Included; def foo(x) = [:included, super]; end")
class Base; def foo(x) = [:base, x]; end
class Includes < Base; include Included; end
p Includes.new.foo(1)
o = Object.new
eval("def o.to_s = super.sub(/0x\\h+/, 'X')")
p o.to_s
class Missing
  def method_missing(name, *args) = [:missing, name, args]
  def respond_to_missing?(*) = true
end
class Asks < Missing; eval("def zork(x) = super"); end
p Asks.new.zork(4)

# With no method, super raises.
["super", "class NoSuper; super; end", "class NoSuper; super(); end"].each do |source|
  eval(source)
rescue NoMethodError, RuntimeError => e
  p e.message
end

# `$~` and `$_` belong to the method around the string.
def matches
  eval("'abc' =~ /b/")
  seen = $~[0]
  eval("[1].each { 'xyz' =~ /y/ }")
  [seen, $~[0], eval("$~[0]"), eval("eval('$~[0]')")]
end
p matches, $~
eval("def walked_matches = ('q1' =~ /\\d/; [1].each { 'z2' =~ /\\d/ }; $~[0])")
p walked_matches, $~

# A Binding made in a string keeps the string's locals and self.
inner = eval("a = 1; b = 2; binding")
p inner.local_variables.first(2), inner.eval("a + b"), inner.receiver
inner.local_variable_set(:c, 3)
inner.eval("d = 4; add = -> { a += 1 }")
p inner.eval("add.call; [a, c, d]"), inner.local_variable_defined?(:d)
copy = inner.dup
copy.eval("a = 50")
p inner.local_variable_get(:a)
p eval("Object.new.instance_eval { [binding.receiver.equal?(self), eval('self').equal?(self)] }")
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
