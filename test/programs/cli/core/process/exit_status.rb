# The linked binary's exit path: `exit` unwinds, at_exit still runs, and the
# status reaches the shell.
at_exit { $stderr.puts "leaving" }
puts "before"
exit 3
puts "unreachable"
# zr-test: exit 3
# zr-test: env ZR_WASM_SPLIT=0
