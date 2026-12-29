# Ruby turns the value of each `#{}` to text before it runs the next one,
# and joins the texts at the end.

class Loud
  def to_s
    puts "to_s"
    "loud"
  end
end

def later
  puts "later"
  "!"
end

def `(command) = command.delete_prefix("echo ")

puts "#{Loud.new}#{later}"
puts :"#{Loud.new}#{later}"
puts(/#{Loud.new}#{later}/)
puts `echo #{Loud.new}#{later}`

# A String goes in as it is at the end, also one that `to_s` returned.
text = +"abc"
puts "#{text}#{text << "d"}#{text}"

class Same
  def initialize(text) = @text = text
  def to_s = @text << "!"
end

same = Same.new(+"c")
puts "#{same}-#{same}-#{same}"

# An object whose `to_s` gives no String goes in as Kernel#to_s writes it.
[nil, :name, 12, [], Object.new].each do |odd|
  object = Object.new
  object.define_singleton_method(:to_s) { odd }
  puts "a #{object} b #{object}".gsub(/0x\h+/, "XX")
end

class Bare < BasicObject
  def method_missing(name, *args) = "#{name} #{args}"
end

class Silent < BasicObject; end

class Private
  private def to_s = "private"
end

puts "#{Bare.new} #{Private.new}"

begin
  "#{1} #{Silent.new}"
rescue NoMethodError => e
  puts e.message
end

# What a frame shows while a `to_s` runs is the line of its `#{`.
class Where
  def to_s
    at = caller_locations(1, 1).first
    "#{at.lineno} #{at.label}"
  end
end

def here = Where.new

@where = here
puts "one #{here}, two #{
  here}, three #{
  1

  here
}
#@where"

puts <<~TEXT
  #{here}
    #{here} and
  #{
    here
  }
TEXT

def lines(at) = "in #{at}
  #{at}"
puts lines(here)

begin
  "#{1}
   #{raise "in a part"} " \
    "#{2}"
rescue => e
  puts e.message, e.backtrace.first[/:\d+/]
end

begin
  "é
   #{1} #{"\xe9".b}
   #{2}"
rescue => e
  puts e.message, e.backtrace.first[/:\d+/]
end

# Values that are Strings in each case, and values that are not.
[true, false, nil].each do |flag|
  puts "#{flag ? "yes" : "no"} #{"yes" if flag} #{if flag then "a" elsif flag.nil? then :b else "c" end} #{flag && "x"} #{(puts "run"; "x")}"
  puts "#{flag ? "y#{flag}" : __FILE__.size} #{unless flag then "not" end}"
end
puts "#{} #{()} #{nil} #{[nil, 1, "a", :b]} #{{ a: 1 }} #{1.5} #{2**80} #{-(2**62)} #{2**62 - 1} #{-7} #{1..2} #{String} #{Kernel}"

# The long text of a literal part, and many parts.
long = "#{1}#{"x" * 3}#{:y}"
puts "#{long}#{"é" * 40}#{long}".size
many = "#{1}#{2}#{3}#{4}#{5}#{6}#{7}#{8}#{9}#{10}#{-11}#{:twelve}#{13}#{nil}#{15}#{16.0}#{17}#{18}#{19}#{20}"
puts many, many.frozen?, many.encoding
