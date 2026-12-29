# The scope that a `return` ends, with each kind of scope between: in code
# that is compiled with the program, and in code that the program evals or
# loads as it runs.
require_relative "eval_returns/methods"
puts
eval(File.read("#{__dir__}/eval_returns/methods.rb"), TOPLEVEL_BINDING)
puts
require_relative "eval_returns/files"
