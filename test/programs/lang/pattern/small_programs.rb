# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "array mul string" do
  # `Array * sep` (String arg) is equivalent to Array#join(sep) and
  # returns a string. It does not repeat the array.
  puts ([1, 2, 3] * ",")
  puts ([1, 2, 3] * ",").inspect
  puts ([1, 2, 3] * "")
  puts (["a", "b", "c"] * "-")
end

part "array of hash lit" do
  # An array literal of hash literals (`[{n: 3}, {n: 1}]`) holds
  # hashes, and each element reads back as a Hash.
  arr = [{n: 3}, {n: 1}, {n: 2}]
  puts arr.length          # 3
  puts arr[0][:n].to_s     # 3
  puts arr[1][:n].to_s     # 1
  puts arr[2][:n].to_s     # 2

  mixed = [{a: 1}, {b: "x"}]
  puts mixed.length        # 2
end

part "for multi var" do
  # `for a, b in coll` destructures each element into multiple LVs.
  for a, b in [[1, 2], [3, 4]]
    puts "#{a}, #{b}"
  end

  for x, y, z in [[1, 2, 3], [4, 5, 6]]
    puts "#{x},#{y},#{z}"
  end
end

part "integer div" do
  # basic
  puts 7.div(2)
  puts 10.div(5)

  # exact
  puts 6.div(3)

  # negative -- floor division rounds toward -infinity
  puts((-7).div(2))
  puts 7.div(-2)
  puts((-7).div(-2))

  # zero dividend
  puts 0.div(3)

  # one
  puts 1.div(1)
  puts((-1).div(1))

  # large
  puts 1000001.div(1000)
end

part "reduce sym op" do
  # `[1,2,3,4].reduce(:*)`: the symbol-arg form of reduce and inject
  # with binary arithmetic and bitwise ops on an Integer array.
  p [1, 2, 3, 4].reduce(:*)    # 24
  p [1, 2, 3, 4].reduce(:+)    # 10
  p [10, 1, 2].reduce(:-)      # 7
  p [5, 3].inject(:%)          # 2
  p [12, 10].inject(:&)        # 8
  p [5, 3].inject(:|)          # 7
  p [5, 3].inject(:^)          # 6
  p [42].reduce(:+)            # 42 (single-element)
  p [].reduce(:+)              # nil (empty seedless fold, matching CRuby)
end

part "scalar zero truthiness" do
  idx = 0
  if idx
    puts "local zero truthy"
  else
    puts "local zero falsey"
  end

  lookup = { "zero" => 0 }
  value = lookup["zero"]
  if value
    puts "hash zero truthy"
  else
    puts "hash zero falsey"
  end

  width = 0 || 800
  puts width
end

part "split no arg ws" do
  # `s.split` with no arg or a nil arg splits on runs of whitespace and
  # drops leading and trailing whitespace.
  p "1 2 3".split
  p "  leading  trailing  ".split
  p "a\tb\nc".split          # mixed whitespace
  p "".split                  # empty
  p "abc".split(nil)          # explicit nil arg -> same as no-arg
  p "a,b,c".split(",")        # non-whitespace sep
end

part "symbol inspect spl marker" do
  # Symbol#inspect gives the symbol with its `:` prefix, for a literal and
  # for a local.
  puts :hello.inspect          # :hello

  sym = :world
  puts sym.inspect             # :world

  puts "done"
end
