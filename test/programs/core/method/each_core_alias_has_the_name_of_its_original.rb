# A core method that ruby makes with rb_define_alias, or writes as an alias in
# its Ruby files, has the original's name as its original_name. One that ruby
# defines apart, with the same C function, has its own.
classes = [
  BasicObject, Object, Kernel, Module, Class, Comparable, Enumerable, Array, Hash, String, Symbol, Integer, Float,
  Numeric, Rational, Complex, NilClass, TrueClass, FalseClass, Range, Struct, Data, Set, Proc, Method, UnboundMethod,
  Regexp, MatchData, Time, Exception, NameError, NoMethodError, KeyError, FrozenError, StopIteration, LocalJumpError,
  SystemExit, SignalException, SystemCallError, UncaughtThrowError, Enumerator, Enumerator::Lazy, Enumerator::Yielder,
  Enumerator::Generator, Enumerator::Chain, Enumerator::ArithmeticSequence, Enumerator::Product, IO, File, File::Stat,
  Dir, Thread, Thread::Mutex, Thread::Queue, Thread::SizedQueue, Thread::ConditionVariable, Fiber, Encoding,
  Encoding::Converter, Random, Binding, TracePoint, ObjectSpace::WeakMap, ObjectSpace::WeakKeyMap, Ractor,
  Process::Status, Process::Tms, Refinement, Pathname
]
modules = [
  Array, Hash, String, Symbol, Integer, Float, Rational, Complex, Struct, Regexp, Time, Exception, Enumerator, IO,
  File, Dir, Thread, Fiber, Encoding, Encoding::Converter, Random, Process, GC, ObjectSpace, Math, Marshal, Signal,
  Kernel, FileTest, ENV, Proc, Module, Class, Ractor, Set, Range, Data, Warning, Process::Status, Process::Sys,
  Process::UID, Process::GID, RubyVM, Pathname, Comparable, Random::Formatter
]

def aliases(owner, mark, name)
  (owner.instance_methods(false) + owner.private_instance_methods(false)).sort.each do |method|
    original = owner.instance_method(method).original_name
    puts "#{name}#{mark}#{method} #{original}" if original != method && method != :gem_original_require
  end
end
classes.each { |klass| aliases(klass, "#", klass) }
modules.each { |owner| aliases(owner.singleton_class, ".", owner) }
