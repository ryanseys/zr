# The scope that a `return` ends when the tree-walking interpreter
# (ZR_EVAL=walk) runs the evals and the files that a program loads as it
# runs: the same as in compiled code.
require_relative "../../../lang/eval/eval_returns/methods"
puts
eval(File.read("lang/eval/eval_returns/methods.rb"), TOPLEVEL_BINDING)
puts
require_relative "../../../lang/eval/eval_returns/files"
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
