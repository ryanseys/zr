# Ruby forbids adding a new key to a Hash while iterating it: RuntimeError
# "can't add a new key into hash during iteration". zr's Hash#each takes no
# iteration borrow, so the insert silently succeeds. Updating an EXISTING key
# stays legal on both sides (the control below).
h = { a: 1, b: 2 }
begin
  h.each { |k, v| h[:c] = 3 }
rescue RuntimeError => e
  puts "insert: #{e.message}"
end
puts h.key?(:c).inspect

h2 = { a: 1 }
h2.each { |k, v| h2[:a] = 99 }
puts h2[:a]

# The `inspect` or the `==` of a member cannot add a key either, so a Hash
# whose members make it longer ends.
class Grower
  def initialize(hash) = @hash = hash
  def inspect = @hash[Object.new] = Grower.new(@hash)
  def ==(other) = inspect
end
h3 = {}
h3[:a] = Grower.new(h3)
p((h3.inspect rescue $!), (h3 == h3.merge(a: 1) rescue $!), h3.size)
