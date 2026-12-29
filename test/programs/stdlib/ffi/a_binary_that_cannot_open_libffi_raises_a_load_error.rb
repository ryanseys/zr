# A static musl binary has no dynamic loader, so it cannot open libffi. A
# function and a call through one raise LoadError there. Memory and types
# need no libffi.
require "ffi"

def answer
  yield
rescue LoadError => e
  e.class
end

p [2, LoadError].include?(answer { FFI::Function.new(:int, [:int]) { |x| x + 1 }.call(1) })
p [FFI::Function, LoadError].include?(answer { FFI::Function.new(:int, [:int], FFI::Pointer.new(16)).class })
p FFI::MemoryPointer.new(:int, 2).write_array_of_int([3, 4]).read_array_of_int(2), FFI.type_size(:double)
# zr-test: needs ffi
