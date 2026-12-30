module Zr::Kern
  # Linux machine stacks. The main thread's stack grows only to the
  # RLIMIT_STACK limit (8 MiB unless the shell sets a different value), and
  # a binary cannot request more. So the program runs on its own stack,
  # which zr maps as it maps a fiber stack.

  # The program runs on its own stack (zr_main_on_own_stack).
  #: (i32, ptr) -> i32
  def zr_os_main(argc, argv)
    zr_os_fill_standard_fds()
    if LoadTable[zr_load_table()].sources_len > 0
      zr_linux_symtab_open(Machine.static(:linux_symtab, 40))
    end
    zr_main_on_own_stack(argc, argv)
  end

  # The lowest address of the program's stack, or 0 if it runs on the
  # process's own stack.
  #: () -> word
  def zr_os_stack_low
    zr_program_stack_low()
  end

  # The address immediately after the top of the program's stack, or 0 if
  # it runs on the process's own stack.
  #: () -> word
  def zr_os_stack_high
    zr_program_stack_high()
  end

  # This OS thread's id, as gettid gives it.
  any_thread :zr_os_thread_id

  #: () -> word
  def zr_os_thread_id
    Machine.u32(Libc.gettid())
  end

  # PROT_READ | PROT_WRITE, and MAP_PRIVATE | MAP_ANONYMOUS | MAP_STACK.
  STACK_PROT = 3
  STACK_MAP_FLAGS = 131106
  # The guard page at the bottom of each stack, which faults on access.
  STACK_GUARD_BYTES = 4096

  # Maps a stack of `bytes` with a guard as its lowest page. Returns 0 and
  # sets errno on failure. The system supplies the pages only when the
  # stack grows into them.
  #: (word) -> ptr
  def zr_os_stack_map(bytes)
    stack = Libc.mmap(0, bytes, Machine.i32(STACK_PROT), Machine.i32(STACK_MAP_FLAGS), -1, 0)
    if Machine.word(stack) == 0 - 1
      return Machine.ptr(0)
    end
    Libc.mprotect(stack, STACK_GUARD_BYTES, Machine.i32(0))
    stack
  end
end
