module Zr::Kern
  # The C API's writes to an IO object, through its Ruby methods, errno,
  # and the SystemCallError of an errno. The IO objects themselves are in
  # io_object.rb.

  # rb_io_write: `io.write(str)`.
  #: (value, value) -> value
  def rb_io_write(io, str)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_funcall1(io, Machine.id(:write), str)
  end

  # rb_io_addstr: `io.write(str)`, then `io`. An extension may define its
  # own `<<` as this function, so it writes through `write`, as ruby's
  # does, not through `<<`.
  #: (value, value) -> value
  def rb_io_addstr(io, str)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_funcall1(io, Machine.id(:write), str)
    io
  end

  # rb_io_print: each argument through `out.write`, with `$,` between and
  # `$\` after, as IO#print writes them; `$_` when there is none.
  #: (i32, ptr, value) -> value
  def rb_io_print(argc, argv, out)
    Machine.gates_enter
    zr_c_entered()
    n = Machine.sword(argc)
    if n == 0
      zr_capi_funcall1(out, Machine.id(:write), zr_lastline_get())
    end
    sep = zr_gvar_get(Machine.id(:$,))
    i = 0
    while i < n
      if i > 0 && sep != QNIL
        zr_capi_funcall1(out, Machine.id(:write), sep)
      end
      zr_capi_funcall1(out, Machine.id(:write), Machine.value(Machine.load64(argv + (i * 8), 0)))
      i += 1
    end
    tail = zr_gvar_get(Machine.id(:$\))
    if tail != QNIL
      zr_capi_funcall1(out, Machine.id(:write), tail)
    end
    Machine.value(QNIL)
  end

  # rb_io_printf: `out.write(format(*args))`.
  #: (i32, ptr, value) -> value
  def rb_io_printf(argc, argv, out)
    Machine.gates_enter
    zr_c_entered()
    text = zr_c_result(zr_core_send(zr_global(G_KERNEL), Machine.id(:format), Machine.sword(argc), argv))
    zr_capi_funcall1(out, Machine.id(:write), text)
    Machine.value(QNIL)
  end

  # rb_io_puts: each argument and a newline through `out.write`, as
  # IO#puts writes them (`IO.c_puts`): an Array's elements one a line, an
  # object marked before its #to_ary runs, so one inside itself is
  # `[...]`, and one newline when there is no argument.
  #: (i32, ptr, value) -> value
  def rb_io_puts(argc, argv, out)
    Machine.gates_enter
    zr_c_entered()
    n = Machine.sword(argc)
    objects = zr_ary_new(n)
    i = 0
    while i < n
      zr_ary_push(objects, Machine.value(Machine.load64(argv + (i * 8), 0)))
      i += 1
    end
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(out))
    Machine.store64(args, 8, Machine.word(objects))
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:IO)), Machine.id(:c_puts), 2, args))
  end

  # rb_write_error and rb_write_error2: C text on $stderr, as the report
  # of an error that ends the program goes there.
  #: (ptr) -> void
  def rb_write_error(text)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_write_error_m(zr_str_new_at(text, zr_cstr_len(text), ENC_BINARY)))
  end

  #: (ptr, word) -> void
  def rb_write_error2(text, len)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_write_error_m(zr_str_new_at(text, len, ENC_BINARY)))
  end

  # rb_p: `p obj`.
  #: (value) -> void
  def rb_p(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_MAIN), Machine.id(:p), obj)
  end

  # rb_eof_error: raises EOFError, `end of file reached`.
  #: () -> void
  def rb_eof_error
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_raise_msg(zr_core_class(Machine.id(:EOFError)), Machine.bytes("end of file reached"), 19))
  end

  # rb_errno_ptr: where this thread's errno is, which C's `errno` reads
  # through, also in C without the GVL.
  any_thread :rb_errno_ptr

  #: () -> ptr
  def rb_errno_ptr
    Machine.gates_enter
    zr_os_errno_ptr()
  end

  # rb_errno and rb_errno_set: reads and writes it.
  any_thread :rb_errno

  #: () -> i32
  def rb_errno
    Machine.gates_enter
    Machine.load32(zr_os_errno_ptr(), 0)
  end

  any_thread :rb_errno_set

  #: (i32) -> void
  def rb_errno_set(errno)
    Machine.gates_enter
    Machine.store32(zr_os_errno_ptr(), 0, errno)
  end

  # rb_syserr_new_str: `SystemCallError.new(message, errno)`, which is the
  # Errno class of `errno` (Errno::ENOENT for 2). `message` may be nil.
  #: (i32, value) -> value
  def rb_syserr_new_str(errno, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_syserr(Machine.sword(errno), message)
  end

  # rb_syserr_new: the same, with a C string or NULL.
  #: (i32, ptr) -> value
  def rb_syserr_new(errno, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_syserr(Machine.sword(errno), zr_capi_cstr_or_nil(message))
  end

  # rb_syserr_fail_str: raises it.
  #: (i32, value) -> void
  def rb_syserr_fail_str(errno, message)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_raise(zr_capi_syserr(Machine.sword(errno), message)))
  end

  # rb_syserr_fail: the same, with a C string or NULL.
  #: (i32, ptr) -> void
  def rb_syserr_fail(errno, message)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_raise(zr_capi_syserr(Machine.sword(errno), zr_capi_cstr_or_nil(message))))
  end

  # rb_sys_fail and rb_sys_fail_str: raise the error of errno as it is now.
  #: (ptr) -> void
  def rb_sys_fail(message)
    Machine.gates_enter
    zr_c_entered()
    errno = zr_os_errno()
    zr_c_result(zr_raise(zr_capi_syserr(errno, zr_capi_cstr_or_nil(message))))
  end

  # A false message is C's 0, which is none.
  #: (value) -> void
  def rb_sys_fail_str(message)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_raise(zr_capi_syserr(zr_os_errno(), message == QFALSE ? Machine.value(QNIL) : message)))
  end

  # rb_mod_sys_fail, rb_mod_syserr_fail and their `_str` forms: the same
  # raises of an error that has the module `mod`, as IO::WaitReadable is
  # in the error of a read that would wait.
  #: (value, ptr) -> void
  def rb_mod_sys_fail(mod, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_mod_fail(mod, zr_os_errno(), zr_capi_cstr_or_nil(message))
  end

  #: (value, value) -> void
  def rb_mod_sys_fail_str(mod, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_mod_fail(mod, zr_os_errno(), message == QFALSE ? Machine.value(QNIL) : message)
  end

  #: (value, i32, ptr) -> void
  def rb_mod_syserr_fail(mod, errno, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_mod_fail(mod, Machine.sword(errno), zr_capi_cstr_or_nil(message))
  end

  #: (value, i32, value) -> void
  def rb_mod_syserr_fail_str(mod, errno, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_mod_fail(mod, Machine.sword(errno), message)
  end

  #: (value, word, value) -> void
  def zr_capi_mod_fail(mod, errno, message)
    error = zr_capi_syserr(errno, message)
    rb_extend_object(error, mod)
    zr_c_result(zr_raise(error))
  end

  # rb_readwrite_sys_fail and rb_readwrite_syserr_fail: the error of a
  # read (`waiting` RB_IO_WAIT_READABLE, 0) or a write (1) that would
  # wait: IO::EAGAINWaitReadable and its kin, else the error of errno with
  # IO::WaitReadable or IO::WaitWritable.
  #: (i32, ptr) -> void
  def rb_readwrite_sys_fail(waiting, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_would_wait(waiting, zr_os_errno(), message)
  end

  #: (i32, i32, ptr) -> void
  def rb_readwrite_syserr_fail(waiting, errno, message)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_would_wait(waiting, Machine.sword(errno), message)
  end

  #: (i32, word, ptr) -> void
  def zr_capi_would_wait(waiting, errno, text)
    message = zr_capi_cstr_or_nil(text)
    reads = Machine.sword(waiting) == 0
    if errno == EAGAIN
      name = reads ? Machine.id(:EAGAINWaitReadable) : Machine.id(:EAGAINWaitWritable)
    elsif errno == EINPROGRESS
      name = reads ? Machine.id(:EINPROGRESSWaitReadable) : Machine.id(:EINPROGRESSWaitWritable)
    else
      waits = reads ? Machine.id(:WaitReadable) : Machine.id(:WaitWritable)
      zr_capi_mod_fail(zr_capi_nested(Machine.id(:IO), waits), errno, message)
      return
    end
    zr_c_result(zr_raise(zr_capi_call1(zr_capi_nested(Machine.id(:IO), name), Machine.id(:new), message)))
  end

  #: (word, value) -> value
  def zr_capi_syserr(errno, message)
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(message))
    Machine.store64(args, 8, Machine.word(zr_fix(errno)))
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:SystemCallError)), Machine.id(:new), 2, args))
  end

  # A C string as a BINARY String, or nil for NULL.
  #: (ptr) -> value
  def zr_capi_cstr_or_nil(text)
    text == 0 ? Machine.value(QNIL) : zr_str_new_at(text, zr_cstr_len(text), ENC_BINARY)
  end

  # rb_get_path: the path that `obj` names, a String or what its
  # `to_path` gives, as File.path checks it.
  #: (value) -> value
  def rb_get_path(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_core_class(Machine.id(:File)), Machine.id(:path), obj)
  end

  #: (value) -> value
  def rb_get_path_no_checksafe(obj) = rb_get_path(obj)

  # C functions that are a method of File, of Dir or of Kernel.
  #: (value, value) -> value
  def rb_file_expand_path(name, dir) = zr_capi_call2(zr_core_class(Machine.id(:File)), Machine.id(:expand_path), name, dir)

  #: (value, value) -> value
  def rb_file_absolute_path(name, dir) = zr_capi_call2(zr_core_class(Machine.id(:File)), Machine.id(:absolute_path), name, dir)

  #: (i32, ptr) -> value
  def rb_file_s_expand_path(argc, argv) = zr_capi_calln(zr_core_class(Machine.id(:File)), Machine.id(:expand_path), argc, argv)

  #: (i32, ptr) -> value
  def rb_file_s_absolute_path(argc, argv) = zr_capi_calln(zr_core_class(Machine.id(:File)), Machine.id(:absolute_path), argc, argv)

  #: (value) -> value
  def rb_file_dirname(name) = zr_capi_file1(Machine.id(:dirname), name)

  #: (value, value) -> value
  def rb_file_directory_p(recv, name) = zr_capi_file1(Machine.id(:directory?), name)

  #: (word, value) -> value
  def zr_capi_file1(mid, arg)
    zr_capi_call1(zr_core_class(Machine.id(:File)), mid, arg)
  end

  #: () -> value
  def rb_dir_getwd = zr_capi_call0(zr_core_class(Machine.id(:Dir)), Machine.id(:pwd))

  # rb_is_absolute_path: whether the C string `path` starts with a slash.
  #: (ptr) -> i32
  def rb_is_absolute_path(path) = Machine.u8(Machine.load8(path, 0)) == 47 ? Machine.i32(1) : Machine.i32(0)

  # rb_file_size: the size of the file of a stream, with what it still has
  # to write, or what the `size` of another object gives.
  #: (value) -> word
  def rb_file_size(file)
    Machine.gates_enter
    zr_c_entered()
    if zr_capi_builtin_type(file) != T_FILE
      return zr_capi_long(zr_c_result(zr_send(file, Machine.id(:size), 0, Machine.ptr(0))))
    end
    zr_capi_call0(file, Machine.id(:flush))
    zr_fix2long(zr_capi_call0(zr_capi_call0(file, Machine.id(:stat)), Machine.id(:size)))
  end

  # rb_require_string, and rb_f_require with the receiver that Kernel's
  # `require` has.
  #: (value) -> value
  def rb_require_string(feature) = zr_capi_call1(zr_global(G_KERNEL), Machine.id(:require), feature)

  #: (value, value) -> value
  def rb_f_require(recv, feature) = zr_capi_call1(zr_global(G_KERNEL), Machine.id(:require), feature)

  # rb_provide: a `require` of the C string `feature` loads nothing from
  # now on.
  #: (ptr) -> void
  def rb_provide(feature)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_gvar_get(Machine.id(:$LOADED_FEATURES)), Machine.id(:<<), zr_str_new(feature, zr_cstr_len(feature)))
  end

  # rb_provided and rb_feature_provided: whether `feature` is loaded. zr
  # tells of no file that a thread is loading now.
  #: (ptr) -> i32
  def rb_provided(feature) = zr_capi_provided(feature)

  #: (ptr, ptr) -> i32
  def rb_feature_provided(feature, loading)
    Machine.gates_enter
    zr_c_entered()
    if loading != 0
      Machine.store64(loading, 0, 0)
    end
    zr_capi_provided(feature)
  end

  #: (ptr) -> i32
  def zr_capi_provided(feature)
    text = zr_str_new(feature, zr_cstr_len(feature))
    zr_capi_call1(zr_global(G_KERNEL), Machine.id(:provided?), text) == QTRUE ? Machine.i32(1) : Machine.i32(0)
  end
end
