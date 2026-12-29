# Method#parameters gives the keywords that a call must have first, then
# the ones with a default, whatever their order in the def.
def mixed(x = 1, a: 2, b:, c: 3, d:, **rest, &blk) = 1
p method(:mixed).parameters
p method(:mixed).inspect[/\(.*\)/]
p ->(a: 1, b:) {}.parameters
p proc { |a: 1, b:, c: 2| }.parameters
p eval("->(a: 1, b:) {}").parameters
def swapped(a: [], b: a.dup, c:) = [a, b, c]
p swapped(c: 3)
begin
  mixed(a: 1)
rescue ArgumentError => e
  p e.message
end
# zr-test: needs macos linux
