# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "dup dispatches dynamically through send" do
  puts [1, 2].send(:dup).length
end

part "public send" do
  # `recv.public_send(:meth, args)` calls a public method the same way
  # `recv.send(:meth, args)` does, in both the Symbol and the String form.

  puts "hello".public_send(:upcase)
  puts "world".public_send("upcase")
  puts 42.public_send(:to_s)

  # __send__ also keeps working (existing path).
  puts "x".__send__(:upcase)
end

part "respond to nil slot" do
  # respond_to? on a nil that arrived through a slot answers the same as on a
  # literal nil.
  a = nil
  p a.respond_to?(:to_a)
  p a.respond_to?(:to_i)
  p a.respond_to?(:inspect)
  p a.respond_to?(:definitely_not_a_method)
  p nil.respond_to?(:to_a)
  xs = [nil, 1]
  p xs[0].respond_to?(:to_a)
  b = true
  p b.respond_to?(:&)
  p b.respond_to?(:definitely_not)
end

part "respond to primitive" do
  # `<primitive>.respond_to?(name)` answers true for the common method
  # set, not just for obj-typed receivers.

  puts 1.respond_to?(:to_s)
  puts "x".respond_to?(:class)
  puts :s.respond_to?(:inspect)
  puts 1.5.respond_to?(:nil?)
  puts [].respond_to?(:dup)
end

part "respond to walks the mro" do
  # `respond_to?` walks the real MRO now: Enumerable names answer true on
  # arrays, Comparable names on strings, and Kernel privates stay invisible.

  puts [1, 2].respond_to?(:map)
  puts "s".respond_to?(:between?)
  puts 5.respond_to?(:puts)
  puts 5.respond_to?(:itself)
  puts "s".respond_to?(:nope)
end
