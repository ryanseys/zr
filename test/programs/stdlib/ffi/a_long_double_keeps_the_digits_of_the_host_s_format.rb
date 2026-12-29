# A long double is x87's on x86_64, IEEE's quad on arm64 Linux and a
# double on arm64 macOS: arguments, results, memory and structs all hold
# the host's own.
require "bigdecimal"
require "ffi"

module Lib
  extend FFI::Library
  # macOS has the math functions in its libc.
  ffi_lib(*(FFI::Platform.mac? ? [] : ["libm.so.6"]), FFI::Library::LIBC)
  attach_function :sqrtl, [:long_double], :long_double
  attach_function :ldexpl, [:long_double, :int], :long_double
  attach_function :strtold, [:string, :pointer], :long_double
  attach_function :snprintf, [:pointer, :size_t, :string, :varargs], :int
end

p Lib.sqrtl(6.25)
p Lib.sqrtl(BigDecimal("1e10"))
p Lib.ldexpl(3, -4), Lib.ldexpl(-0.75, 100)

# Every digit that the host's format has goes in and comes back.
p Lib.sqrtl(BigDecimal("1.1")) == Lib.sqrtl(Lib.strtold("1.1", nil))
p Lib.strtold("0.1", nil).round(15)

text = FFI::MemoryPointer.new(64)
Lib.snprintf(text, 64, "%d %.3Lf %s %Lg", :int, 1, :long_double, 2.125, :string, "x", :long_double, 1e30)
p text.read_string

class Row < FFI::Struct
  layout :tag, :char, :value, :long_double, :pair, [:long_double, 2]
end
size = FFI.type_size(:long_double)
p size == FFI::Platform::LONG_DOUBLE_SIZE / 8, Row.size == 4 * size, Row.offset_of(:pair) == 2 * size
row = Row.new
row[:value] = 1.5
row[:pair][1] = BigDecimal("-2.5")
p row[:value], row[:pair].to_a, row.pointer.get(:long_double, size)

double = FFI::Function.new(:long_double, [:int, :long_double]) { |i, x| x * i }
p double.call(3, 0.5)
# zr-test: needs dlopen
