# tally counts in the kernel. The keys that it stores, the Hashes that it takes
# and the errors are those of ruby.
def try(label)
  puts "#{label}: #{yield.inspect}"
rescue => e
  puts "#{label}: #{e.class}: #{e.message}"
end

class Several
  include Enumerable

  def each
    yield 1, 2
    yield 1, 2
    yield
    yield 3
  end
end

class NoHash
  def hash = raise("no hash")
end

class Text < String; end

try("a count") { [1, 1, 2, 1].tally({ 1 => 5 }) }
try("a String for a count") { [1].tally({ 1 => "a" }) }
try("nil for a count") { [1].tally({ 1 => nil }) }
try("a Float for a count") { [1].tally({ 1 => 2.5 }) }
try("a Symbol for a count") { [1].tally({ 1 => :a }) }
try("a count that grows into a Bignum") { [1, 1].tally({ 1 => 2**62 - 1 }) }
try("a Bignum for a count") { [1, 1].tally({ 1 => 2**70 }) }
try("into a frozen Hash") { [1].tally({}.freeze) }
try("nothing into a frozen Hash") { [].tally({}.freeze) }
try("into a Hash with a default") { [1].tally(Hash.new(5)) }
try("into a Hash with a default proc") { [1].tally(Hash.new { raise "asked" }) }
try("into nil") { [1].tally(nil) }
try("into an Array") { [1].tally([]) }
try("of Hashes and Ranges") { [{}.tally, { a: 1 }.tally, (1..3).tally, "aab".each_char.tally] }
try("of several values at once") { Several.new.tally }
try("of a key without a hash") { [NoHash.new].tally }
try("of a String that is a key already") { s = +"k"; h = { "k" => 1 }; [[s].tally(h), h.keys[0].equal?(s)] }
try("by identity") { s = +"k"; [s, s, +"k"].tally({}.compare_by_identity) }
try("of a subclass of String") { [Text.new("q")].tally.keys[0].class }
try("in a walk") { h = { a: 1 }; h.each { [:b].tally(h) } }
try("of a known key in a walk") { h = { a: 1 }; h.each { [:a].tally(h) }; h }

# Which String becomes the key.
a = [+"x", +"y", +"x"]
t = a.tally
p t, t.keys[0].frozen?, t.keys[0].equal?(a[0])
g = a.group_by { |x| x }
p g.keys[0].frozen?, g.keys[0].equal?(a[0])
p a.to_h { |x| [x, 1] }.keys[0].equal?(a[0])
u = a.each_with_object({}) { |x, h| h[x] = 1 }
p u.keys[0].equal?(a[0])

# tally does not call an Array's each or an Integer's + that a program defines.
class Array
  alias old_each each

  def each(&b)
    $calls = $calls.to_i + 1
    old_each(&b)
  end
end
try("with an own each") { [[1, 1].tally, $calls] }

class Integer
  alias old_plus +
  def +(_) = 100
end
try("with an own +") { [1, 1, 1].tally }
