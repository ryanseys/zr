# frozen_string_literal: true

# What ffi_c takes from the C library's headers: dlopen(3)'s flags, with
# FFI::DynamicLibrary's names for them, and glibc's soname. A flag that the
# libc does not have is 0. glibc and musl differ in RTLD_DEEPBIND alone.
module FFI
  class << self
    # Whether the process runs on glibc: musl has no such function.
    def glibc?
      Primitive.attr! :hidden
      !Primitive.zr_ffi_dlsym(0, +"gnu_get_libc_version").zero?
    end
  end

  module Platform
    GNU_LIBC = "libc.so.6" if FFI.glibc?
  end

  class DynamicLibrary
    RTLD_LAZY = 0x1
    RTLD_NOW = 0x2
    RTLD_GLOBAL = 0x100
    RTLD_LOCAL = 0
    RTLD_NOLOAD = 0x4
    RTLD_NODELETE = 0x1000
    RTLD_FIRST = 0
    RTLD_DEEPBIND = FFI.glibc? ? 0x8 : 0
    RTLD_MEMBER = 0
    RTLD_BINDING_MASK = 0x3
    RTLD_LOCATION_MASK = 0x100
    RTLD_ALL_MASK = 0x1107 | RTLD_DEEPBIND
  end
end
