# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "basicobject new" do
  # BasicObject is instantiable: it gives a blank instance, like Object.new
  # does.
  o = BasicObject.new
  p :created
  q = Object.new
  p q.class
end

part "class in collection" do
  # A Class object stored in a Hash value or Array element must round-trip
  # and print as the class name.

  str_keyed = { "a" => String, "b" => Integer }
  puts str_keyed["a"]
  puts str_keyed["b"]

  sym_keyed = { foo: String, bar: Array }
  puts sym_keyed[:foo]
  puts sym_keyed[:bar]

  int_keyed = { 1 => String, 2 => Integer }
  puts int_keyed[1]
  puts int_keyed[2]

  classes = [String, Integer, Hash]
  puts classes[0]
  puts classes[1]
  puts classes.length
  puts "done"
end

part "class of primitive" do
  # `<primitive>.class` should return the builtin class for
  # each primitive, not just for obj-typed receivers. Coverage:
  # Integer/Float/String/Symbol/NilClass/TrueClass/FalseClass/Array/Hash.

  puts 42.class
  puts 3.14.class
  puts "hi".class
  puts :ok.class
  puts nil.class
  puts true.class
  puts false.class
  puts [1, 2].class
  h = {"a" => 1}
  puts h.class
end

part "defined on a begin expression classifies as expression" do
  puts defined?(begin; 1; end)
end
