# attach_variable's writer stores through the library's symbol.
require "ffi"

module Lib
  extend FFI::Library
  ffi_lib FFI::Library::LIBC
  attach_variable :optind, :int
end

p Lib.optind
Lib.optind = 5
p Lib.optind
symbol = FFI::DynamicLibrary.open(nil, FFI::DynamicLibrary::RTLD_LAZY).find_variable("optind")
p symbol.frozen?, symbol.read_int
symbol.write_int(1)
p Lib.optind
# zr-test: needs dlopen
