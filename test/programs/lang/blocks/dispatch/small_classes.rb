# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "block forward poly" do
  # Forwarding a callable value into poly-element collections. Now that poly
  # values round-trip through proc parameters, &proc / &lambda / &:sym / &method
  # forward into poly arrays, and a Method object forwards into Hash#each (the
  # [k, v] pair is passed as a single array argument through the array ABI).
  # Distinct per-type helpers keep the receiver element types monomorphic.
  def poly(a) = a
  def ints(a) = a

  mixed = poly([1, "two", :three, 4.5])

  # proc / lambda / sym / method values into a poly-array map
  dbl = ->(x) { [x, x] }
  p mixed.map(&dbl)                 # [[1, 1], ["two", "two"], [:three, :three], [4.5, 4.5]]
  p mixed.map(&:to_s)              # ["1", "two", "three", "4.5"]
  def insp(x) = x.inspect
  p mixed.map(&method(:insp))      # ["1", "\"two\"", ":three", "4.5"]

  # select over a poly array with a predicate proc value
  is_int = ->(x) { x.is_a?(Integer) }
  p mixed.select(&is_int)          # [1]

  # a forwarded proc with a non-int (String) return over an int array
  nums = ints([1, 2, 3])
  label = ->(x) { "n#{x}" }
  p nums.map(&label)               # ["n1", "n2", "n3"]

  # hash each / each_key / each_value forwarded to a Method object
  def show(pair) = p(pair)
  def showk(k) = p(k)
  def showv(v) = p(v)
  h = { a: 10, b: 20 }
  h.each(&method(:show))           # [:a, 10] / [:b, 20]
  h.each_key(&method(:showk))      # :a / :b
  h.each_value(&method(:showv))    # 10 / 20
end

part "block forward poly receiver" do
  # A &block-forwarding method reached through an Array element (a typed array
  # element = concrete class; a heterogeneous array element = poly value): the
  # block must land, not drop to a C compile error or a silent zero iterations.
  class Roster
    def initialize; @items = {}; end
    def add(key, value); @items[key] = value; end
    def each_item(&block); @items.each_value(&block); end
  end

  # typed array element -> concrete Roster receiver
  wrapped = [Roster.new]
  wrapped[0].add(1, "x")
  count = 0
  wrapped[0].each_item { |v| count += 1 }
  puts "count=#{count}"

  # heterogeneous array element -> poly receiver
  def make_pair
    r = Roster.new
    r.add(1, "x")
    [r, { 1 => false }]
  end
  pair = make_pair
  roster = pair[0]
  c2 = 0
  roster.each_item { |v| c2 += 1 }
  puts "c2=#{c2}"
end

part "poly count block arg hoist" do
  # `cell.neighbors.count { |n| Kind.walkable?(n.kind) }` on a poly receiver.
  #
  # The block's condition is a method call whose argument is itself a call
  # on the block parameter.

  module Kind
    def self.walkable?(k)
      k == 1
    end
  end

  class Cell
    attr_accessor :kind, :neighbors
    def initialize(k)
      @kind = k
      @neighbors = []
    end

    def link(c)
      @neighbors << c
    end
  end

  class Blank
    attr_accessor :kind, :neighbors
    def initialize
      @kind = nil
      @neighbors = {}
    end
  end

  def pick(flag, k)
    flag ? Cell.new(k) : Blank.new
  end

  a = pick(true, 1)
  a.link(pick(true, 1))
  a.link(pick(true, 0))
  a.link(pick(true, 1))
  p a.neighbors.count { |n| Kind.walkable?(n.kind) }
end

part "poly filter bang stmt block" do
  # In-place poly-array filters (select!/filter!/keep_if/reject!/delete_if)
  # with a block that ends in a multi-statement if/else expression. The
  # shape comes from a game: `@projectiles.reject!` whose block ends in
  # `if hit ... else proj.x = new_x; ...; false end`.

  items = [1, "two", 3.5, "four", 5]
  moved = []
  ret = items.reject! do |it|
    if it.is_a?(String)
      true
    else
      moved << it
      false
    end
  end
  p items
  p moved
  p ret.nil?          # something was removed: reject! returns self

  # select! with the same terminal-if shape
  nums = [1, "a", 2, "b", 3]
  kept = []
  nums.select! do |n|
    if n.is_a?(Integer)
      kept << n * 10
      true
    else
      false
    end
  end
  p nums
  p kept

  # nothing removed: reject! answers nil, delete_if answers self
  b = [7, 8.5]
  p b.reject! { |x|
    if x.is_a?(String)
      true
    else
      moved << x
      false
    end
  }.nil?
  p b
  p moved
end

part "proc poly call boxed result" do
  # Calling a proc through a poly slot preserves the boxed result class: an
  # escaping lambda whose body is a container literal over a captured variable
  # returns the container, not a truncated scalar.
  def make
    x = 5
    [-> { [x] }]
  end
  c = make[0]
  p c.call

  def make_h
    y = 7
    [-> { { v: y } }]
  end
  p make_h[0].call

  def make_nested
    z = 3
    [-> { [[z], z + 1] }]
  end
  p make_nested[0].call

  def make_str
    s = "cap"
    [-> { s + "!" }]
  end
  p make_str[0].call

  def make_scalar
    n = 41
    [-> { n + 1 }]
  end
  p make_scalar[0].call

  procs = [-> { 1 }, -> { "two" }, -> { [3] }]
  p procs.map { |pr| pr.call }
end
