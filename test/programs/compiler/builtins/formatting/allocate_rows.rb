# `allocate` -- a blank instance with no `initialize`. zr raised
# "allocator undefined" for `Object`, `BasicObject`, `Range` and every
# exception class. ruby declares `new` and `allocate` for Class itself on
# `Class`'s own singleton, and its allocate refuses.

def show(label)
  print label, ": "
  p yield
rescue Exception => e # rubocop:disable Lint/RescueException
  p [e.class, e.message]
end

p Class.singleton_methods(false).sort

# A class is never without its superclass, so Class has no blank instance.
show("Class") { Class.allocate }
show("Module") { Module.allocate.class }
show("Class subclass") { Class.new(Class) }
show("Class initialize") { Class.new.send(:initialize) }
show("Class instance_method") { Class.instance_method(:initialize) }

# The value classes answer their empty value.
show("String") { String.allocate }
show("Array") { Array.allocate }
show("Hash") { Hash.allocate }
show("Object") { Object.allocate.class }
show("Range") { Range.allocate.inspect }

# An exception's payload allocates too, so every `Exception` method still
# reads. A blank message defaults to the class name.
show("RuntimeError") { [RuntimeError.allocate.class, RuntimeError.allocate.message] }
show("Exception") { Exception.allocate.inspect }
show("Errno") { Errno::ENOENT.allocate.class }

# The immediates have no allocator, and a module has no `allocate` at all.
show("Integer") { Integer.allocate }
show("Symbol") { Symbol.allocate }
show("Comparable") { Comparable.allocate }

# `first`/`last` are not `begin`/`end`: an open endpoint HAS no element.
show("beginless first") { (..5).first }
show("beginless begin") { (..5).begin }
show("beginless last") { (..5).last }
show("endless last") { (1..).last }
show("endless end") { (1..).end }
show("endless first") { (1..).first }
show("bounded") { [(1..5).first, (1..5).last, (1...5).last] }
show("n-form") { [(1..5).first(2), (1..5).last(2), (1..).first(2)] }
