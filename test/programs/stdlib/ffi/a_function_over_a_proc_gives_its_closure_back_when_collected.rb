# The collector frees the closure of a Function that nothing refers to,
# so later functions get the same addresses. `free` and autorelease end
# that, and a closure is freed one time.
require "ffi"

addresses = 20.times.flat_map do
  round = Array.new(500) { FFI::Function.new(:int, [:int]) { |x| x }.address }
  GC.start
  round
end
p addresses.uniq.size < 5_000

1.times do
  function = FFI::Function.new(:int, [:int]) { |x| x + 1 }
  p function.autorelease?, function.call(1)
  function.autorelease = false
  function.autorelease = true
  p function.free.equal?(function)
  begin
    function.free
  rescue RuntimeError => e
    p e.message
  end
end
GC.start
p FFI::Function.new(:int, [:int]) { |x| x * 2 }.call(4)
# zr-test: needs dlopen
