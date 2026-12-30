# dig goes through Hashes and Arrays without a call for each step, and sends
# dig to everything else, and to a Hash or Array whose class has its own.
def try(label)
  puts "#{label}: #{yield.inspect}"
rescue => e
  puts "#{label}: #{e.class}: #{e.message.sub(/0x\h+/, "XX")} #{e.backtrace.first(2)}"
end

class DigHash < Hash
  def dig(*keys) = "own #{keys}"
end

class DigArray < Array
  def dig(*keys) = "own #{keys}"
end

class IndexHash < Hash
  def [](key) = [key]
end

class Dig
  def dig(*keys) = keys
end

class PrivateDig
  private def dig(*keys) = keys
end

Row = Struct.new(:cells)

try("hashes and arrays") { { a: [1, { b: 2 }] }.dig(:a, 1, :b) }
try("nil ends it") { [{ a: nil }.dig(:a, :b, :c), {}.dig(1, 2), [].dig(0, 1), [[nil]].dig(0, 0, 0)] }
try("arrays") { [[[1, [2]]].dig(0, 1, 0), [[1, [2]]].dig(0, 1, 5, 6), [1, 2].dig(-1), [[1], [2]].dig(-1, -1)] }
try("one step") { [{ a: 1 }.dig(:a), [1].dig(0)] }
try("defaults") { [Hash.new(5).dig(1), Hash.new { |_, k| { k => k } }.dig(1, 1)] }
try("a Hash as a key") { { { x: 1 } => 2 }.dig(x: 1) }
try("own dig") { [{ a: DigHash.new }.dig(:a, 1, 2), DigHash.new.dig(1), [DigArray.new].dig(0, 3), { a: Dig.new }.dig(:a, 1, 2)] }
try("own []") { [IndexHash.new.dig(1), { a: IndexHash.new }.dig(:a, 1)] }
try("a Struct") { [{ a: Row.new([7]) }.dig(:a, :cells, 0), Row.new([{ b: 1 }]).dig(:cells, 0, :b)] }
try("a private dig") { { a: PrivateDig.new }.dig(:a, 1) }
try("an Integer in the way") { { a: 1 }.dig(:a, :b) }
try("no key") { {}.dig }
try("no index") { [].dig }
try("a String as an index") { [1].dig("a") }
try("a String as an index later on") { { a: [1] }.dig(:a, "x") }
try("a Float as an index") { [1, 2].dig(1.9) }
try("many steps") { (1..50).inject(:end) { |a, i| i.odd? ? { k: a } : [a] }.dig(*[0, :k] * 25) }
p({}.method(:dig).arity, {}.method(:dig).parameters, [].method(:dig).arity, [].method(:dig).parameters)
