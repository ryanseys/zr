# zr writes in Ruby what CRuby writes in C, so its core classes have helper
# methods that CRuby's do not. No call, lookup or reflection of a program
# finds one.
def said
  yield
rescue NameError, ArgumentError, TypeError => e
  e.message.gsub(/0x\h+/, "0xX")
end

class Host
  include Enumerable
  include Comparable
  def method_missing(name, *args) = [name, args]
  def respond_to_missing?(*) = true
  def each = yield(1)
  def go = [wrong_arity(1), conversion_name(2), enumerable_size, cycle_size(1, 2), implicit_float(3), quoted_pattern("x")]
end
p Host.new.go, Host.new.wrong_arity(2), Host.new.send(:wrong_arity, 3)
class Text < String
  def method_missing(name, *) = [:missing, name]
  def go = [quoted_pattern("x"), copied, characters, byteslice_of(1, 2), shrunk("a")]
end
p Text.new("abc").go
class Row < Struct.new(:a)
  def method_missing(name, *) = [:missing, name]
  def go = [member_names, member_index(1), to_h_pairs([])]
end
p Row.new(1).go

class Plain
  def wrong_arity(*) = super
end
name = :conversion_name
puts said { Plain.new.send(name) }, said { Plain.new.public_send(name) }, said { Plain.new.method(name) }
puts said { Plain.new.instance_eval { eval(name.to_s) } }, said { Plain.new.wrong_arity(1) }, said { %w[a].map(&:quoted_pattern) }
p Plain.new.respond_to?(name, true), Plain.private_method_defined?(name), Object.private_instance_methods.include?(name)
p defined?(wrong_arity), defined?(self.wrong_arity(1))
class Plain
  puts said { alias other conversion_name }, said { undef conversion_name }, said { public :implicit_float }
end
puts said { Plain.instance_method(name) }, said { Object.send(:remove_method, name) }

{ File => :open_flags, IO::Buffer => :lent, Marshal => :long_bytes, MatchData => :snapshot, Process => :spawn_command, Regexp => :compile_source,
  Struct => :member_name, Thread => :deadlock, TracePoint => :flag }.each { |owner, helper| puts said { owner.send(helper) } }

# Where Ruby has a method of the helper's name in an included module, that
# one answers.
require "stringio"
p File.open(__FILE__) { |f| f.take(1) }, [1, 2].lazy.chain([3]).to_a, StringIO.new("a\nb\n").find { |line| line > "a\n" }

# An allocator or a flag that CRuby keeps in C is a def in zr. A call
# reaches it, and reflection shows Ruby's own method.
p Thread.current.method(:freeze).owner, Thread.instance_method(:frozen?).owner, Thread.current.respond_to?(:freeze)
p Thread.current.frozen?, Thread.current.freeze.frozen?
p ObjectSpace::WeakMap.method(:allocate).owner, ObjectSpace::WeakMap.allocate.size, ObjectSpace::WeakKeyMap.allocate.inspect[/size=\d+/]
p Thread::Queue.allocate.class, Monitor.instance_method(:initialize).owner
puts said { Process::Status.allocate }, said { Process::Status.new }

# Nor does it meet a class of the core's own, which the core still finds,
# however the program calls it.
puts said { IO.const_get(:Closer) }, said { Object.const_get("IO::Closer") }
p Object.const_defined?("Dir::Glob"), Object.const_source_location("Dir::Glob"), Dir.public_send(:new, ".").class
p File.public_send(:fnmatch, "{a,b}", "b", File::FNM_EXTGLOB), ObjectSpace.public_send(:undefine_finalizer, "x")
