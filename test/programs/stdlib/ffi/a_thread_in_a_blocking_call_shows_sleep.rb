# A thread that runs C without the GVL is stopped for the others.
require "ffi"

module Lib
  extend FFI::Library
  ffi_lib FFI::Library::LIBC
  attach_function :usleep, [:uint], :int, blocking: true
end

thread = Thread.new { Lib.usleep(300_000) }
sleep 0.05
p thread.status, thread.stop?, thread.alive?
p thread.value, thread.status
# zr-test: needs dlopen
