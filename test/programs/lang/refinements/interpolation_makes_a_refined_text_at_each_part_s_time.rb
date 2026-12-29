# In a file with `using`, each part of an interpolation gets the refined
# `to_s` in its turn, also the last one.

module Texts
  refine Integer do
    def to_s
      puts "Integer#to_s"
      "i#{super}"
    end
  end
  refine NilClass do
    def to_s = 12
  end
  refine Array do
    private def to_s = "private"
  end
  refine String do
    def to_s = "never"
  end
  refine Object do
    def to_s = "object"
  end
end

class Own
  def to_s = "own"
end

def show(x, y) = puts("#{x} #{y} #{x}#{y}")
show(1, nil)

using Texts

def refined(x, y) = puts("#{x} #{(puts "between"; y)}")
refined(1, 2)
refined("text", 3)
refined(4, "text")
puts "#{nil}".sub(/0x\h+/, "XX")
refined([1], [2])
refined(Own.new, Object.new)
refined(:symbol, true)
puts :"a#{1}b#{2}", "#{1}\n#{2}
#{3}"
puts(/#{1}#{:a}/)
puts "#{"a#{1}"}", "#{1 if true}#{"x" unless false}"

[1, "s", :s, nil, 1.5, [2]].each { |x| puts "<#{x}>".sub(/0x\h+/, "XX") }

module Late
  refine(Symbol) { def to_s = "late" }
end
class Symbol
  def to_s = "redefined"
end
using Late
puts "#{:a} #{:b}"
