# The parser reads every regexp literal, so a pattern that the engine
# refuses is a SyntaxError also where nothing takes its value, and in a
# branch that never runs. An interpolated one is read as it runs.
def read(text)
  eval(text)
  p :ran
rescue SyntaxError => e
  p e.message[/empty range.*/]
end

read("/[z-a]/; 1")
read("def m; /[z-a]/; 2; end")
read("[3].each { /[z-a]/; nil }")
read("while false do /[z-a]/ end")
read("true && /[z-a]/")
read("(/[z-a]/)")
read("begin; 1; ensure; /[z-a]/; end")
read("case 3; when 3 then /[z-a]/; end")
read("case [3]; in [x] then /[z-a]/; end")
read("if false then /[q-a]/ end")
read("unless true then /[q-a]/ end")
read("if true then puts 4 else /[q-a]/ end")
read("/\#{puts 5}/")
read("if false then /[q-a\#{1}]/ end")
puts 6
