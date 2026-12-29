# C calls a closure on a thread of its own. That thread has no GVL and
# is not Ruby's, so a Ruby thread runs the block while it waits, also in
# a forked child. What the block raises goes nowhere: no Ruby code is
# under that C.
require "ffi"

module Lib
  extend FFI::Library
  ffi_lib FFI::Library::LIBC
  callback :start, [:pointer], :pointer
  attach_function :pthread_create, [:pointer, :pointer, :start, :pointer], :int
  attach_function :pthread_join, [:pointer, :pointer], :int, blocking: true

  def self.on_c_thread(arg, &block)
    id = FFI::MemoryPointer.new(:pointer)
    raise "no thread" unless pthread_create(id, nil, block, FFI::Pointer.new(arg)).zero?

    result = FFI::MemoryPointer.new(:pointer)
    pthread_join(id.read_pointer, result)
    result.read_pointer.address
  end
end

p Lib.on_c_thread(5) { |arg| arg + 1 }

names = []
Lib.on_c_thread(0) do |arg|
  names << Thread.current.name << Thread.current.equal?(Thread.main)
  arg
end
p names
p Thread.list.map(&:name)

p(Lib.on_c_thread(7) { raise "lost" })
p(Lib.on_c_thread(7) { throw :lost })

p(Array.new(8) do |i|
  Thread.new do
    20.times.sum { |j| Lib.on_c_thread(i * j) { |arg| GC.start if (j % 10).zero?; arg + 1 } }
  end
end.map(&:value))

pid = fork do
  p Lib.on_c_thread(40) { |arg| arg + 2 }
  $stdout.flush
  exit!(0)
end
Process.wait(pid)
p $?.success?
# zr-test: needs dlopen
