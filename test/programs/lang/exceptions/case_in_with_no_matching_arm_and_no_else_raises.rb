# The message names the value and the sub-test that rejected it,
# which is the whole diagnostic for a `case/in` -- oracle-verified.

case 5
in String
  puts "no"
end
# zr-test: exit 1
