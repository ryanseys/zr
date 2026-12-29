# The error for a member that `new` lacks, or for one that it does not
# know, does not depend on methods of Array and Enumerator that the
# program changed.
D = Data.define(:a, :b, :c)

def try(**given)
  D.new(**given)
rescue ArgumentError => e
  puts e.message
end

class Array
  def reject = nil
  def select = nil
  def each_with_index = nil
end

class Enumerator
  def each(*) = nil
  def with_index(*) = nil
end

try(a: 1)
try(b: 1, d: 2)
try(a: 1, b: 2, c: 3, d: 4, e: 5)
p D.new(a: 1, b: 2, c: 3)
p [1, 2].reject, [1, 2].each.with_index
