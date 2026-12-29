# A small Integer and a Symbol need no call of `to_s`, until the program
# gives them another one.

def show = puts("#{1} #{:sym} #{nil} #{true} #{"text"} #{1.5} #{2**70} #{Object}")

show

class Integer
  alias_method :to_s, :hash
end
puts "#{1}".sub(/0x\h+/, "XX")

class Integer
  def twice = "twice"
  alias_method :to_s, :twice
end
show

class Integer
  remove_method :to_s
end
puts "#{3}".sub(/0x\h+/, "XX")

class Integer
  alias_method :to_s, :inspect
end
show

class Symbol
  alias to_s inspect
end
show

class Symbol
  private :to_s
end
show

module Shout
  def to_s = "#{super()}!"
end
Integer.prepend(Shout)
NilClass.prepend(Shout)
Float.include(Shout)
show

class String
  def to_s = "never"
end
class TrueClass
  def to_s = "always"
end
class Module
  def to_s = "a module"
end
show
puts :"#{1}#{:a}", "#{:"b#{2}"}"

# The text is the one of its time: a later part can redefine `to_s`.
class Symbol
  def to_s = "first"
end
puts "#{:a}#{class Symbol; def to_s = "second"; end}#{:a}"
