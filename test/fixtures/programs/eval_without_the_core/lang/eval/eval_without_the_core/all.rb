ANY = Exception
TOP = Object
NAMES = %i[
  ArgumentError TypeError IndexError KeyError NameError RangeError Thread Fiber Process Encoding Comparable Enumerable
  Struct Set Rational Regexp Range Hash Random Method Proc Binding Enumerator ObjectSpace GC Warning File Dir IO Time
  RbConfig Errno StopIteration Data Ractor RubyVM TracePoint StandardError Integer Float String Symbol Array Module
  Class Kernel
].freeze
$VERBOSE = nil

def everything
  a = 1
  p eval("a + 1"), eval("[1, 2].map { it + a }"), eval("a = 5; b = 6; binding.local_variables.size"), a
  p binding.eval("a * 2"), "abc".instance_eval("size"), eval("def made(x, y: 2) = [x, y]\nmade(1)")
  p TOP.class_eval("def self.made_too = self\nmade_too"), eval("->(x) { x.to_s + 'é' }").call(3)
  p eval("case { a: [1, 2] }\nin { a: [x, *] } then x end"), eval('"#{a}" =~ /(\d)/ && $1'), eval("1.0 / 4")
  p eval("begin; raise 'one'; rescue; $!.message; ensure; 1; end"), eval("class Fresh#{TOP.constants.size}; self; end").name[0, 5]
  begin
    eval("1 +")
  rescue ANY => e
    puts "#{e.class}: #{e.message.lines.first}"
  end
  begin
    eval("nope", binding, "given.rb", 7)
  rescue ANY => e
    puts "#{e.class}: #{e.message} #{e.backtrace.first}"
  end
end

puts "replaced"
NAMES.each { |name| TOP.const_set(name, 5) }
everything
puts "removed"
NAMES.each { |name| TOP.send(:remove_const, name) }
everything

puts "methods"
[].class.class_eval do
  remove_method :each, :map, :first, :last, :[]=, :<<, :push
  undef_method :each_with_index, :select, :empty?, :pop, :concat, :join
end
5.class.class_eval do
  remove_method :-, :*, :<, :>, :<=, :>=, :<<, :>>, :&, :|
  define_method(:zero?) { raise "zero?" }
end
"".class.class_eval do
  remove_method :[], :start_with?, :<<, :==, :size, :bytesize
  undef_method :hash, :sub, :gsub
end
({}).class.class_eval do
  remove_method :[], :[]=, :fetch, :key?, :each, :size
  undef_method :merge, :to_a, :map
end
:a.class.class_eval { undef_method :name, :<=>, :to_proc }
p eval("a = 2; [a + 1, a.to_s, { a: a }.to_s, a == 2]")
p eval("def third(*list, **rest, &block) = block.call(list, rest)\nthird(1, 2, k: 3) { |x, y| [x, y] }")
p eval("class Late; def x = @x ||= 'x'; end; Late.new.x")
p binding.eval("eval('__method__.inspect')")
