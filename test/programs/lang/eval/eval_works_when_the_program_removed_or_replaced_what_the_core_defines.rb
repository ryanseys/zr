# ruby's compiler is C, so nothing that the program does to the classes,
# the methods and the constants of the core reaches it. zr's compiler is
# Ruby.
require_relative "eval_without_the_core/all"
# zr-test: needs macos linux
