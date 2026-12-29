# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "poly array push handlers" do
  # `<<` and `push` on a mixed-element array append the value.
  #
  # The array starts as a mixed literal. Then `arr << v` and
  # `arr.push(v)` both add an element.

  arr = [1, "two", :three]
  arr << 42
  arr.push("four")
  puts arr.length
  puts arr[0]
  puts arr[1]
  puts arr[2]
  puts arr[3]
  puts arr[4]
end

part "poly fdiv" do
  rings = [[[[-63.1269583, 46.2338358], [-63.1260111, 46.234436]]]]
  array = rings.flat_map { |ring| ring.first.map &:first }
  p array.sum
  p 7.0.fdiv 3
  p array.sum.fdiv array.size
  vals = [1, 2.5, 3]
  p vals[0].fdiv(vals[2])
  p vals.sum.fdiv(2)
  p 7.fdiv(2)
end

part "poly hash" do
  # Test heterogeneous Hash

  h = {name: "Alice", age: 30, active: true}
  puts h[:name]     # Alice
  puts h[:age]      # 30
  puts h[:active]   # true
  puts h.length     # 3

  # Iteration
  h.each do |k, v|
    puts k
  end
  # name, age, active

  puts "done"
end
