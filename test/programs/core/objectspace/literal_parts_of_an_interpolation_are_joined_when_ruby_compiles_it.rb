# A String literal inside `#{}` is part of the text beside it, so ruby has
# one literal and knows its coderange. An empty literal at the end is no
# part at all: neither its encoding nor an append counts.
require "objspace"

def `(command) = "ran #{command}"

def known(text) = "#{text.encoding} #{ObjectSpace.dump(text)[/"coderange":"(\w+)"/, 1]}"

bad = "\xfe"
word = "caf\u00e9"
plain = "plain".dup.force_encoding("US-ASCII")

puts known("\xfe#{""}"), known("#{"\xfe"}"), known("\xfe#{"\xfe"}"), known("a#{"\xfe"}")
puts known("a#{"b"}"), known("\u00e9#{"b"}"), known("\u00e9#{""}"), known("a#{"b" "\u00e9"}c"), known("a#{begin; "b"; end}")
puts known("#{""}"), known("#{""}#{""}"), known("#{}"), known("a#{}")

puts known("#{bad}"), known("#{bad}#{""}"), known("#{bad}" ""), known("#{bad}" "" "#{""}"), known("#{bad}#{""}#{""}")
puts known("#{""}#{bad}#{""}"), known("#{bad}#{""}x"), known("#{bad}#{"x"}"), known("a#{bad}#{""}"), known("#{bad}#{}"), known("#{bad}#{nil}")
puts known("#{word}#{""}"), known("#{plain}#{""}"), known("#{plain}#{"".b}"), known("#{""}#{plain}")

p "#{word}#{""}".equal?(word), "#{word}#{""}".frozen?
p :"#{word}#{""}", /#{word}#{""}/, /#{"a"}#{""}/, /a#{"b" "c"}#{word}/, `echo #{word}#{""}`
p %I[#{word}#{""} a#{"b"} #{"c"}]
