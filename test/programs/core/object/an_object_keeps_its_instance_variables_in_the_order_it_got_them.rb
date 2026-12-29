# The names of an object's instance variables, and their order, belong to
# the object, whatever its class and the size of its cell.
class Bag
  def set(name, value) = instance_variable_set(name, value)

  def drop(name) = remove_instance_variable(name)

  def read_a = @a

  def read_z = @z

  def a? = defined?(@a)

  def z? = defined?(@z)
end

def show(label, bag)
  puts "#{label}: #{bag.instance_variables.inspect} #{bag.instance_variables.map { |n| bag.instance_variable_get(n) }.inspect}"
end

one = Bag.new
two = Bag.new
%i[@a @b @c].each_with_index { |n, i| one.set(n, i) }
%i[@c @b @a].each_with_index { |n, i| two.set(n, i) }
show("in order", one)
show("in reverse", two)
p [one.read_a, two.read_a, one.a?, one.z?, one.read_z]

p one.drop(:@b)
show("the middle one gone", one)
one.set(:@b, :again)
show("and back", one)
p one.drop(:@b)
show("the last one gone", one)
one.set(:@d, 4)
show("one more", one)
%i[@a @c @d].each { |n| one.drop(n) }
show("empty", one)
p [one.read_a, one.a?, one.instance_variable_defined?(:@a)]
one.set(:@z, nil)
show("nil is a value", one)
p [one.read_z, one.z?, one.instance_variable_defined?(:@z)]
begin
  one.drop(:@a)
rescue NameError => e
  puts e.message.sub(/0x\h+/, "0x")
end

# More than any cell has room for. The last ones go beside the object, and
# come back when others go.
many = Bag.new
100.times { |i| many.set(:"@v#{i}", i) }
p many.instance_variables.size
p many.instance_variables.values_at(0, 1, 29, 30, 31, 61, 62, 63, 98, 99)
p (0...100).all? { |i| many.instance_variable_get(:"@v#{i}") == i }
50.times { |i| p many.drop(:"@v#{i * 2}") if (i % 10).zero? || many.drop(:"@v#{i * 2}") != i * 2 }
p many.instance_variables.size
p many.instance_variables.first(5)
p many.instance_variables.last(5)
p (0...100).all? { |i| many.instance_variable_get(:"@v#{i}") == (i.odd? ? i : nil) }
many.set(:@a, :new)
p [many.read_a, many.a?, many.read_z, many.z?]

copy = many.dup
p copy.instance_variables == many.instance_variables
copy.set(:@a, :other)
copy.drop(:@v99)
p [many.read_a, copy.read_a, many.instance_variable_get(:@v99), copy.instance_variable_get(:@v99)]
p [many.instance_variables.size, copy.instance_variables.size]
