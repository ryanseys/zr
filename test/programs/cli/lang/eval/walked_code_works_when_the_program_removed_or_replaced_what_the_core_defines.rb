# The same for the tree-walking interpreter (ZR_EVAL=walk): its parser and
# the walk itself use the core's own classes, methods and constants.
require_relative "../../../lang/eval/eval_without_the_core/all"
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
