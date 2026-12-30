# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a guard on an in clause falls through to the next pattern" do
  def describe7(event)
    case event
    in { type: :move, dx:, dy: } if dx == 0 && dy == 0 then "no movement"
    in { type: :move, dx:, dy: } then "move by #{dx},#{dy}"
    in { type: :stop } | { type: :halt } then "stopping"
    else "unknown"
    end
  end
  puts describe7({ type: :move, dx: 0, dy: 0 })
  puts describe7({ type: :halt })
end

part "a reduce accumulator widens to hold what the pattern" do
  # A method returning a hash, folded once via reduce (concrete seed) and once
  # pushed via each_with_object (poly), widens to poly; the reduce accumulator
  # must widen to match rather than assigning the boxed result into a concrete
  # hash slot.
  def reducer(state, action)
    case action
    in { type: :inc, by: }
      state.merge(count: state[:count] + by)
    else
      state
    end
  end
  actions = [{ type: :inc, by: 5 }]
  final = actions.reduce({ count: 0 }) { |s, a| reducer(s, a) }
  puts final[:count]
  history = actions.each_with_object([{ count: 0 }]) do |action, acc|
    acc << reducer(acc.last, action)
  end
  puts history.length
end

part "an in test in a loop deconstructs each value anew" do
  # `value in pattern` clears its deconstruct caches before each test, as
  # case/in does, so a loop that runs it again in the same scope (`while`,
  # `for`, `loop` in a method) reads each new value, not the last one's.
  values = [nil, [7, 8, 9], [8], [1, 2], { k: [8] }, { k: [1] }]
  for value in values
    p [(value in [*, 8, *]), (value in { k: [*, 8, *] }), (value in [_, *])]
  end

  i = 0
  while i < values.size
    value = values[i]
    p [(value in [*, 8, *]), (value in { k: [8] })]
    i += 1
  end

  class Pair
    def initialize(*parts) = @parts = parts
    def deconstruct = (print "d"; @parts)
  end
  for pair in [Pair.new(1, 8), Pair.new(2, 3)]
    p [(pair in [_, 8]), (pair in [*, 3, *])]
  end
end

part "case in value position" do
  # case/in used as a value: assignment RHS, method receiver, and method-return
  # position. Each gives the value of the matched arm.

  def describe(x)
    s = case x
        in [a, b] then "pair #{a},#{b}"
        in [a] then "one #{a}"
        else "other"
        end
    s
  end
  puts describe([1, 2])
  puts describe([5])
  puts describe([])

  def total(x)
    (case x
     in [a, b] then [a, b]
     else [0]
     end).sum
  end
  p total([3, 4])
  p total([9])
end

part "find and hash patterns say and ask what ruby does" do
  # A find pattern on a too short subject fails on its length, and a hash
  # pattern asks deconstruct_keys for its keys: none for `{**}`, every one
  # (nil) for `{}` and `{**rest}`.
  def t
    yield
  rescue NoMatchingPatternError => e
    p e.message
  end
  t { [] => [*, _, *] }
  t { [0] => [*, 1, *] }
  t { 0 => [*, _, *] }

  class C
    class << self
      attr_accessor :keys
    end

    def initialize(h) = @h = h

    def deconstruct_keys(keys)
      C.keys = keys
      @h
    end
  end
  def keys_for(value)
    C.keys = :unset
    yield value
    p C.keys
  end
  keys_for(C.new({})) { |v| case v; in {} then nil; end }
  keys_for(C.new({ a: 0, b: 0 })) { |v| case v; in { a: 0, b: } then nil; end }
  keys_for(C.new({ a: 0, b: 0 })) { |v| case v; in { a: 0, ** } then nil; end }
  keys_for(C.new({ a: 0, b: 0 })) { |v| case v; in { a: 0, **r } then nil; end }
  keys_for(C.new({ a: 0 })) { |v| case v; in { ** } then nil; end }
end
