# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "an array is a hash key by value and 1 and 1 0 are two" do
  counts = Hash.new(0)
  [0].product([0]).each { |k| counts[k] += 1 }
  p counts[[0, 0]]

  grid = Hash.new(0)
  [1, 2].product([3, 4]).each { |pair| grid[pair] += 1 }
  p grid[[1, 4]]
  p grid[[2, 3]]

  # eql? strictness preserved: [1] and [1.0] are distinct keys
  h = {}
  h[[1]] = "int"
  h[[1.0]] = "float"
  p h.size
end

part "interrupt descends from signalexception not from" do
  p Interrupt.new.class.superclass
  p Interrupt.new.class.ancestors
  p RuntimeError.new.class.superclass
  p RuntimeError.new.class.ancestors
end

part "rjust ljust and center take a width that is only known at" do
  # rjust/ljust/center with a width known only at run time (Hash#keys.max)
  counts = Hash.new(0)
  counts[1] = 1; counts[4] = 1
  w = counts.keys.max
  p "x".rjust(w)
  p "y".ljust(w)
  p "z".center(w)
  p "ab".rjust(w, "*")
  p "cd".ljust(w, "-")
  # a literal Integer width
  p "s".rjust(5)
  p "t".ljust(5, ".")
end

part "scripterror and systemexit are exceptions but not" do
  e = LocalJumpError.new("no block given")
  p e.class
  p e.message
  p e.is_a?(StandardError)
  p e.is_a?(Exception)
  s = ScriptError.new("y")
  p s.class
  p s.is_a?(Exception)
  p s.is_a?(StandardError)
  x = SystemExit.new
  p x.is_a?(Exception)
  p x.is_a?(StandardError)
end

part "sort by over a hash orders by a two element key" do
  counts = Hash.new(0)
  counts["the"] = 3
  counts["dog"] = 1
  ranked = counts.sort_by { |w, n| [-n, w] }
  ranked.first(2).each { |w, n| puts "#{w}: #{n}" }
end
