# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "delete answers the value it removed and the element kind s" do
  h_si = { a: 1, b: 2, c: 3 }
  v1 = h_si.delete(:a)
  puts v1
  puts h_si.size

  h_ss = { x: "one", y: "two" }
  v2 = h_ss.delete(:x)
  puts v2
  puts h_ss.size

  # delete of a missing key returns nil, as in CRuby
  h2 = { a: 1 }
  puts h2.delete(:b)
  puts h2.size

  # Symbol keys, values of mixed types
  h_sp = { a: 1, b: "two", c: :sym }
  v3 = h_sp.delete(:b)
  puts v3.inspect
  puts h_sp.size
end

part "delete if select and reject change the receiver in place" do
  # Hash#delete_if / #select! / #reject! on typed hashes mutate
  # the receiver in place.

  h = {a: 1, b: 2, c: 3, d: 4}
  h.delete_if { |k, v| v % 2 == 0 }
  puts h.inspect

  h2 = {a: 1, b: 2, c: 3}
  h2.select! { |k, v| v % 2 == 0 }
  puts h2.inspect

  h3 = {a: 1, b: 2, c: 3}
  h3.reject! { |k, v| v > 1 }
  puts h3.inspect

  # String keys, Integer values.
  h4 = {"x" => 10, "y" => 20, "z" => 30}
  h4.delete_if { |k, v| v >= 20 }
  puts h4.inspect
end

part "replace empties the receiver copies the other s entries in" do
  # Hash#replace on the 4 common typed-hash variants — empty
  # receiver and copy entries from `other` in original-key order.
  # Returns the receiver.

  h1 = {a: 1, b: 2}; h2 = {c: 3, d: 4}; h1.replace(h2)
  puts h1.inspect
  puts h1[:c]
  puts h1[:a]

  h3 = {a: "x"}; h4 = {b: "y"}; h3.replace(h4)
  puts h3.inspect

  h5 = {"a" => 1}; h6 = {"b" => 2}; h5.replace(h6)
  puts h5.inspect

  h7 = {"a" => "x"}; h8 = {"b" => "y"}; h7.replace(h8)
  puts h7.inspect
end

part "the delete family and shift answer on an integer keyed" do
  # Integer-keyed Hash delete-family + Hash#shift
  p({ 1 => "a", 2 => "b" }.delete(1))         # delete
  p({ 1 => 10, 2 => 20 }.delete(2))
  p({ 1 => 10, 2 => 20 }.slice(1))            # slice
  p({ 1 => 10, 2 => 20 }.except(1))           # except
  p({ 1 => "a", 2 => "b" }.slice(2))
  h = { a: 1, b: 2 }
  p h.shift                                    # shift
  p h
  p({ 1 => 10, 2 => 20 }.shift)
  p({}.shift) rescue p(:empty_ok)
  h2 = { 1 => 10, 2 => 20 }
  h2.delete_if { |_k, v| v > 15 }              # delete-family mutator
  p h2
  p({ 1 => 10 }.value?(10))                    # value?
  p({ 1 => 10 }.has_value?(99))
end
