# Fiddle's closure lets an exception leave C at once, so C calls back no
# more after it.
require "fiddle"

calls = 0
closure = Class.new(Fiddle::Closure) do
  define_method(:call) { |*| (calls += 1) == 1 ? raise("first") : 0 }
end.new(Fiddle::TYPE_INT, [Fiddle::TYPE_VOIDP, Fiddle::TYPE_VOIDP])
qsort = Fiddle::Function.new(Fiddle::Handle::DEFAULT["qsort"], [Fiddle::TYPE_VOIDP, Fiddle::TYPE_SIZE_T, Fiddle::TYPE_SIZE_T, Fiddle::TYPE_VOIDP], Fiddle::TYPE_VOID)
begin
  qsort.call([4, 3, 2, 1].pack("l4"), 4, 4, closure)
rescue RuntimeError => e
  p e.message
end
p calls
# zr-test: needs dlopen
