# A redefined `<=>` or `==` answers at the sites of an Array literal, and a
# refinement of Array turns them back to calls where it is in use.
def max2(a, b) = [a, b].max
def min3(a, b, c) = [a, b, c].min
def in_numbers?(x) = [1, 2, 3].include?(x)
def in_symbols?(x) = %i[a b].include?(x)
def in_words?(x) = %w[a b].include?(x)
3.times { |i| p max2(i, 1), min3(i, 1, 2), in_numbers?(i), in_symbols?(:b), in_words?("b") }

class Symbol
  def ==(other) = "eq"
end
p in_symbols?(:zz), in_numbers?(2)
class String
  alias old_eq ==
  def ==(other) = old_eq("a")
end
p in_words?("zz"), in_words?("b")
class Integer
  alias old_cmp <=>
  def <=>(other) = -old_cmp(other)
end
p max2(1, 2), min3(3, 1, 2)
class Integer
  alias old_eq ==
  def ==(other) = true
end
p in_numbers?(99), in_numbers?(nil)

module Refined
  refine Array do
    def max = "refined max"
    def include?(x) = "refined include? #{x.inspect} #{size}"
  end
end
p max2(5, 4), in_numbers?(7)
using Refined
def refined_max(a, b) = [a, b].max
def refined_in(x) = [1, 2, 3].include?(x)
def refined_in_two(a, x) = [a, x].include?(x)
def refined_min(a, b) = [a, b].min
2.times { |i| p refined_max(i, 1), refined_in(i), refined_in_two(i, 1), refined_min(i, 1), max2(i, 1) }
