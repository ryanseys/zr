# The ffi gem keeps one exception for a C call and forgets it when C calls
# back again, so a call raises only what its last callback raised.
require "ffi"

module Lib
  extend FFI::Library
  ffi_lib FFI::Library::LIBC
  callback :compare, [:pointer, :pointer], :int
  attach_function :qsort, [:pointer, :size_t, :size_t, :compare], :void
end

list = FFI::MemoryPointer.new(:int, 4)
list.write_array_of_int([4, 3, 2, 1])
calls = 0
begin
  Lib.qsort(list, 4, 4, proc { |*| (calls += 1) == 1 ? raise("first") : 0 })
  puts "no exception"
rescue RuntimeError => e
  p e.message
end
p calls > 1

begin
  Lib.qsort(list, 4, 4, proc { |*| raise "every" })
rescue RuntimeError => e
  p e.message
end

# A throw leaves C at once, so no callback comes after it.
calls = 0
p(catch(:out) { Lib.qsort(list, 4, 4, proc { |*| calls += 1; throw :out, :thrown }) })
p calls
# zr-test: needs dlopen
