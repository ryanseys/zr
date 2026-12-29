# RubyVM::DEFAULT_PARAMS takes each stack size from its environment
# variable as ruby starts: at least the minimum, rounded up to a page.
p RubyVM::DEFAULT_PARAMS
p RubyVM::DEFAULT_PARAMS.frozen?
# zr-test: env RUBY_THREAD_VM_STACK_SIZE=0 RUBY_THREAD_MACHINE_STACK_SIZE=10485761 RUBY_FIBER_VM_STACK_SIZE=5000
# zr-test: env RUBY_FIBER_MACHINE_STACK_SIZE=200000x
