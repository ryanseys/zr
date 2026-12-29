# The exception of a callback waits until its C call returns. Callbacks
# of other threads' calls run meanwhile, and each call raises its own.
require "ffi"

module Lib
  extend FFI::Library
  ffi_lib FFI::Library::LIBC
  callback :compare, [:pointer, :pointer], :int
  attach_function :sort, :qsort, [:pointer, :size_t, :size_t, :compare], :void
  attach_function :sort_blocking, :qsort, [:pointer, :size_t, :size_t, :compare], :void, blocking: true
end

results = Array.new(8) do |i|
  Thread.new do
    pair = FFI::MemoryPointer.new(:int, 2)
    Array.new(60) do |j|
      Lib.send(j % 4 < 2 ? :sort : :sort_blocking, pair, 2, 4, proc { |*| Thread.pass; j.odd? ? raise("thread #{i}") : 0 })
      j.odd? ? "missed" : nil
    rescue RuntimeError => e
      e.message
    end.tally
  end
end.map(&:value)
results.each { |result| p result }

# A throw and a break of one thread, while another thread's callback runs.
pair = FFI::MemoryPointer.new(:int, 2)
other = Thread.new { 50.times { Lib.sort_blocking(pair, 2, 4, proc { |*| Thread.pass; 0 }) } }
p(50.times.sum { catch(:out) { Lib.sort_blocking(pair, 2, 4, proc { |*| Thread.pass; throw :out, 1 }) } })
other.join
# zr-test: needs dlopen
