# An interpolated String is a new String, also where all the text around
# its one embedded value is empty: ruby's compiler joins one part too.
s = +"ab"
cases = {
  "line continuation" => "#{s}\
",
  "empty braces" => "#{s}#{""}",
  "two empty parts" => "#{s}#{""}#{''}",
  "adjacent empty literal" => "#{s}" "",
  "alone" => "#{s}",
  "empty text first" => "#{""}#{s}#{""}",
  "text after" => "#{s}#{"x"}",
  "two values" => "#{s}#{s}#{""}",
}
cases.each { |label, str| puts "#{label}: #{str.equal?(s)} #{str.frozen?}" }

held = "#{s}#{""}"
held << "c"
p s

class Word
  def initialize(text) = @text = text
  def to_s = @text
end
text = +"word"
p "#{Word.new(text)}#{""}".equal?(text)
p "#{Word.new(text)}".equal?(text)
p "#{:sym}#{""}", "#{12}#{""}", "#{nil}#{""}".frozen?

class Silent
  def to_s = 5
  def inspect = "silent"
end
p "#{Silent.new}#{""}".start_with?("#<Silent")

p eval(%q("#{s}#{""}")).equal?(s), eval(%q("#{s}")).equal?(s)
