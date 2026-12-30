module Zr::Kern
  # The Linux part of code loading into this process: plain executable
  # mappings, an instruction cache flush after each write, and symbol
  # lookup in the binary's own symbol table.

  PROT_READ_WRITE = 3
  PROT_READ_WRITE_EXEC = 7
  # MAP_PRIVATE | MAP_ANONYMOUS.
  MAP_ANON_PRIVATE = 34
  # dlsym's handle for all images that this process has loaded.
  RTLD_DEFAULT = 0

  # A static binary is at a low address, where the kernel puts a mapping
  # only on request. The JIT reaches the program's data with adrp, which has
  # a range of 4 GiB. Thus a mapping with no hint goes 1 GiB above the
  # program, past the space for its heap, and each next mapping follows
  # the one before. MAP_FIXED_NOREPLACE uses the address only if it is
  # free; else the kernel selects an address.
  MAP_FIXED_NOREPLACE = 1048576
  JIT_GAP = 1073741824
  # 256 MiB steps up to 1 GiB past the gap: the farthest mapping starts
  # 2 GiB above the program.
  JIT_STEP = 268435456
  JIT_TRIES = 4
  PAGE_MASK = 0 - 4096

  # No reservation is necessary: the mapping cursor keeps the mappings
  # next to each other.
  #: (value) -> value
  def zr_os_jit_reserve(size)
    Machine.value(QNIL)
  end

  #: (value, value) -> value
  def zr_os_jit_release(at, size)
    Machine.value(QNIL)
  end

  # Maps `size` bytes, near `hint` if possible.
  #: (value, value, value) -> value
  def zr_os_jit_map(size, exec, hint)
    prot = PROT_READ_WRITE
    if exec != QFALSE && exec != QNIL
      prot = PROT_READ_WRITE_EXEC
    end
    bytes = (zr_fix2long(size) + 4095) & PAGE_MASK
    cursor = Machine.static(:linux_jit_cursor, 8)
    if Machine.load64(cursor, 0) == 0
      Machine.store64(cursor, 0, (Machine.word(Machine.addr(:zr_os_jit_map)) & PAGE_MASK) + JIT_GAP)
    end
    want = zr_fix2long(hint)
    if want == 0
      want = Machine.load64(cursor, 0)
    end
    # The hint can be taken: glibc's malloc grows its heap up from the
    # program's end. Then each later hint is one more step up, while the
    # mapping stays within adrp's and rip's reach of the program.
    at = Libc.mmap(Machine.ptr(want), bytes, Machine.i32(prot), Machine.i32(MAP_ANON_PRIVATE | MAP_FIXED_NOREPLACE), Machine.i32(0 - 1), 0)
    tries = 0
    while Machine.word(at) == 0 - 1 && tries < JIT_TRIES
      want += JIT_STEP
      tries += 1
      at = Libc.mmap(Machine.ptr(want), bytes, Machine.i32(prot), Machine.i32(MAP_ANON_PRIVATE | MAP_FIXED_NOREPLACE), Machine.i32(0 - 1), 0)
    end
    if Machine.word(at) == 0 - 1
      at = Libc.mmap(Machine.ptr(0), bytes, Machine.i32(prot), Machine.i32(MAP_ANON_PRIVATE), Machine.i32(0 - 1), 0)
    end
    if Machine.word(at) == 0 || Machine.word(at) == 0 - 1
      return Machine.value(QNIL)
    end
    Machine.store64(cursor, 0, Machine.word(at) + bytes)
    zr_fix(Machine.word(at))
  end

  # The program's own symbol table. musl's dlsym finds nothing in a static
  # binary, and glibc's finds only the names that the binary exports. But
  # the binary keeps its ELF .symtab (the linker links all of a program
  # that evals), and a non-PIE link puts each symbol at its own value.
  # The slot contains the first symbol entry, the entry count, the string
  # table, and an index: an open-addressed table of the defined global and
  # weak names (an entry number plus 1 in each bin, 0 for an empty bin),
  # with its bin count less 1. The count is 0 if zr cannot read the table.
  ELF_SHOFF = 40
  ELF_SHENTSIZE = 58
  ELF_SHNUM = 60
  SHT_SYMTAB = 2
  SYM_LEN = 24
  PROT_READ = 1
  MAP_PRIVATE = 2
  SEEK_END = 2

  #: () -> ptr
  def zr_linux_symtab
    cell = Machine.static(:linux_symtab, 40)
    if Machine.load64(cell, 8) == 0
      zr_linux_symtab_open(cell)
    end
    if Machine.load64(cell, 8) != 0 && Machine.load64(cell, 24) == 0
      zr_linux_symtab_index(cell)
    end
    cell
  end

  # Maps the program's file, /proc/self/exe, and finds the table from its
  # section headers. A program with eval opens it as it starts
  # (zr_os_main): later it may have no free descriptor, a root directory
  # with no /proc, or a user who cannot read the file.
  #: (ptr) -> void
  def zr_linux_symtab_open(cell)
    fd = zr_os_open(Machine.bytes("/proc/self/exe\0"), Machine.i32(O_CLOEXEC), Machine.i32(0))
    if fd < Machine.i32(0)
      return
    end
    size = Libc.lseek(fd, 0, Machine.i32(SEEK_END))
    image = Libc.mmap(0, size, Machine.i32(PROT_READ), Machine.i32(MAP_PRIVATE), fd, 0)
    Libc.close(fd)
    if Machine.word(image) == 0 - 1
      return
    end
    headers = image + Machine.load64(image, ELF_SHOFF)
    width = Machine.u32(Machine.load32(image, ELF_SHENTSIZE)) & 65535
    count = Machine.u32(Machine.load32(image, ELF_SHNUM)) & 65535
    i = 0
    while i < count
      header = headers + (i * width)
      if Machine.u32(Machine.load32(header, 4)) == SHT_SYMTAB
        strings = headers + (Machine.u32(Machine.load32(header, 40)) * width)
        Machine.store64(cell, 0, Machine.word(image) + Machine.load64(header, 24))
        Machine.store64(cell, 16, Machine.word(image) + Machine.load64(strings, 24))
        Machine.store64(cell, 8, Machine.load64(header, 32) / SYM_LEN)
      end
      i += 1
    end
    if Machine.load64(cell, 8) == 0
      Libc.munmap(image, size)
    end
  end

  # Fills the slot's index. A binary that evals has about 330,000
  # symbols, so a scan for each lookup is too slow for the JIT's loader.
  # The global and weak names go in first, then the local functions and
  # data: mold binds each symbol of an executable that exports nothing
  # LOCAL. A lookup takes the first entry of its name, so a global name
  # comes before a local one of the same name.
  #: (ptr) -> void
  def zr_linux_symtab_index(cell)
    rows = Machine.load64(cell, 8)
    table = Machine.ptr(Machine.load64(cell, 0))
    strings = Machine.ptr(Machine.load64(cell, 16))
    bins = 1024
    while bins < rows * 2
      bins *= 2
    end
    index = zr_xmalloc(bins * 8)
    Libc.memset(index, Machine.i32(0), bins * 8)
    mask = bins - 1
    pass = 0
    while pass < 2
      i = 0
      while i < rows
        row = table + (i * SYM_LEN)
        if zr_linux_symbol_defined(row, pass)
          name = strings + Machine.u32(Machine.load32(row, 0))
          bin = zr_bytes_hash(name, zr_linux_cstr_len(name)) & mask
          while Machine.load64(index + (bin * 8), 0) != 0
            bin = (bin + 1) & mask
          end
          Machine.store64(index + (bin * 8), 0, i + 1)
        end
        i += 1
      end
      pass += 1
    end
    Machine.store64(cell, 24, Machine.word(index))
    Machine.store64(cell, 32, mask)
  end

  # Whether a symbol entry defines a name of the index's pass: on pass 0,
  # a global or weak name; on pass 1, a local function or datum. st_info
  # has the binding in its high nibble and the type in its low nibble.
  # Then come st_other and the section index, which is 0 for a name
  # defined in a different object.
  #: (ptr, word) -> bool
  def zr_linux_symbol_defined(row, pass)
    info = Machine.u32(Machine.load32(row, 4))
    bind = (info & 255) >> 4
    kind = info & 15
    if (info >> 16) == 0
      return false
    end
    if pass == 0
      return bind == 1 || bind == 2
    end
    bind == 0 && (kind == 1 || kind == 2)
  end

  #: (ptr) -> word
  def zr_linux_cstr_len(p)
    n = 0
    while Machine.load8(p + n, 0) != Machine.i8(0)
      n += 1
    end
    n
  end

  # The address of a name that is already in this process, or nil. The
  # name must be a defined global or weak symbol.
  #: (value) -> value
  def zr_os_symbol(name)
    cell = zr_linux_symtab()
    if Machine.load64(cell, 8) == 0
      return zr_os_symbol_loaded(name)
    end
    table = Machine.ptr(Machine.load64(cell, 0))
    strings = Machine.ptr(Machine.load64(cell, 16))
    index = Machine.ptr(Machine.load64(cell, 24))
    mask = Machine.load64(cell, 32)
    want = RString[name].ptr
    len = RString[name].len
    bin = zr_bytes_hash(want, len) & mask
    at = Machine.load64(index + (bin * 8), 0)
    while at != 0
      row = table + ((at - 1) * SYM_LEN)
      shown = strings + Machine.u32(Machine.load32(row, 0))
      if zr_bytes_eq(shown, len, want, len) && Machine.load8(shown + len, 0) == Machine.i8(0)
        return zr_fix(Machine.load64(row, 8))
      end
      bin = (bin + 1) & mask
      at = Machine.load64(index + (bin * 8), 0)
    end
    zr_os_symbol_loaded(name)
  end

  # Writes into the code mapping, then flushes the instruction cache for
  # the changed bytes.
  #: (value, value) -> value
  def zr_os_jit_write(at, bytes)
    to = Machine.ptr(zr_fix2long(at))
    len = RString[bytes].len
    zr_memcpy(to, RString[bytes].ptr, len)
    zr_os_jit_flush(to, len)
    Machine.value(QNIL)
  end

  # libffi's shared library. dlopen cannot open it in a static binary, so
  # the ffi gem's first call returns dlopen's error.
  #: () -> ptr
  def zr_os_libffi_path
    Machine.bytes("libffi.so.8\0")
  end
end
