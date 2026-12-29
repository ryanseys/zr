# Array#join makes one text of plain elements, and calls to_str, to_ary and
# to_s of any other, with ruby's encoding for each mix. Then +, concat, zip
# and flat_map with lists that are the receiver, or change it.

def try
  yield
rescue StandardError => e
  "#{e.class}: #{e.message}"
end

def show(text) = [text, text.encoding.to_s, text.valid_encoding?, text.ascii_only?]

latin = "é".encode("ISO-8859-1")
p show([1, :a, nil, 2.5, true, false, "b", 2**70, -0.0].join("-")), show([].join), show([nil].join), show([1].join), show([:é].join), show(["a".encode("US-ASCII"), 1].join)
p show(["é", 1].join), show([1, "é"].join("é")), show([latin].join), show([latin, "a"].join), show(["a", latin].join(",")), try { ["é", latin].join }, try { ["é"].join(latin) }, show(["é"].join("x".b)), show(["\xFF", "a"].join), show([].join("é"))
p show(["a".encode("UTF-16LE")].join), try { ["a".encode("UTF-16LE"), "b"].join }, show(["", "".encode("UTF-16LE"), "a"].join), show([1, "a".b].join), show([1, "\xE9".b].join), show(["", latin].join), show(["".b, 1].join)
p [1, [2, [3, []], [[]]], 4].join(","), [[], []].join("-"), [[[]]].join, %w[a b].join(nil), ["a", nil, "b"].join("+"), [[1, nil], nil].join(":")
loop = [1]
loop << [2, loop]
p try { loop.join }, try { [1].join(1) }, try { [1, 2].join(:x) }, try { [BasicObject.new].join }

class Text
  def initialize(name, *kinds)
    @name = name
    kinds.each { |kind| define_singleton_method(kind) { |*| print kind, " "; kind == :to_ary ? [name, 1] : name } }
  end
end
separator = Text.new("/", :to_str)
p [Text.new("a", :to_str, :to_ary, :to_s), Text.new("b", :to_ary, :to_s), Text.new("c", :to_s), 3].join(separator)
p try { [Text.new(5, :to_str)].join }, try { [Text.new(5, :to_ary)].join("~") }, [Text.new(5, :to_s)].join.start_with?("#<Text")

class Quiet
  def respond_to_missing?(name, all) = (print "missing?(#{name},#{all}) "; name == :to_str)
  def method_missing(name, *) = (print "call(#{name}) "; name == :to_str ? "quiet" : super)
end
p [Quiet.new, 1].join(" ")

# An element's to_s that changes the list.
class Grow
  def initialize(list) = @list = list
  def to_s = (@list << "late" if @list.size < 4; "grow")
end
list = ["a"]
list << Grow.new(list) << "b"
p list.join(","), list.size

class Integer
  alias plain_to_s to_s
  def to_s(*) = "<#{plain_to_s}>"
end
p [1, [2], :x].join(","), "#{3}"
class Integer
  alias to_s plain_to_s
end
class NilClass
  def to_s = "none"
end
class Symbol
  def to_str = "sym"
end
p [nil, :a, 1].join(",")
class Symbol
  undef to_str
end

# +, concat, zip, flat_map
a = [1, 2]
p a + a, a + [], [] + a, try { a + 1 }, try { a + nil }, a.concat, a.concat(a), a.concat(a, [9], a), try { a.concat([1], 2) }, a.size, try { [1].freeze.concat }, try { [1].freeze.concat([]) }
other = Object.new
def other.to_ary = [7, 8]
p [1] + other, [1].concat(other), [1, 2, 3].zip([4, 5], other), [1, 2].zip, [].zip([1]), [1, 2].zip(1..), try { [1].zip(1) }, [3, 4].zip([5, 6]) { |x| print x, " " }
p [[1, 2], 3, [[4]], other, nil].flat_map { |x| x }, [1, 2].flat_map { |x| x == 1 ? other : [x, [x]] }, {a: 1}.flat_map { |k, v| [k] * v }, (1..3).each_cons(2).to_a, (1..5).each_slice(2).map(&:sum)
