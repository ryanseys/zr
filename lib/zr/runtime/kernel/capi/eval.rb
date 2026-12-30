module Zr::Kern
  # The C API's evaluation of Ruby source and its loads of files, each one
  # the Kernel method of its name on the main object. The `_protect`
  # forms stop any unwind, as rb_protect does: `*state` gets its tag.

  # rb_eval_string: `eval(text)` of the C string `text`, at the top level.
  #: (ptr) -> value
  def rb_eval_string(text)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_capi_eval(text))
  end

  #: (ptr, ptr) -> value
  def rb_eval_string_protect(text, state)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_protected(zr_capi_eval(text), state)
  end

  # rb_eval_cmd_kw: evaluates the String `cmd` at the top level, or calls
  # any other `cmd` with the elements of the Array `args`, the last one the
  # keywords when `kw_splat` is not 0.
  #: (value, value, i32) -> value
  def rb_eval_cmd_kw(cmd, args, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    rb_check_type(args, Machine.i32(T_ARRAY))
    if zr_cell_p(cmd, T_STRING)
      return zr_c_result(zr_core_send(zr_global(G_MAIN), Machine.id(:eval), 1, zr_capi_one(cmd)))
    end
    zr_c_result(zr_capi_send_maybe_kw(cmd, Machine.id(:call), RArray[args].len, RArray[args].ptr, kw_splat))
  end

  # rb_load: `load(path, wrap)`; a `wrap` that is not 0 runs the file
  # under an anonymous module.
  #: (value, i32) -> void
  def rb_load(path, wrap)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_capi_load(path, wrap))
  end

  # rb_load_protect: the same, protected; unlike rb_protect, it leaves
  # `*state` as it was when the load ends normally.
  #: (value, i32, ptr) -> void
  def rb_load_protect(path, wrap, state)
    Machine.gates_enter
    zr_c_entered()
    if zr_capi_load(path, wrap) == QUNDEF
      zr_capi_protected(Machine.value(QUNDEF), state)
    end
  end

  #: (ptr) -> value
  def zr_capi_eval(text)
    arg = Machine.roots(1)
    Machine.store64(arg, 0, Machine.word(zr_str_new(text, zr_cstr_len(text))))
    zr_core_send(zr_global(G_MAIN), Machine.id(:eval), 1, arg)
  end

  #: (value, i32) -> value
  def zr_capi_load(path, wrap)
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(path))
    Machine.store64(args, 8, Machine.word(zr_bool(Machine.sword(wrap) != 0)))
    zr_core_send(zr_global(G_MAIN), Machine.id(:load), 2, args)
  end

  # ruby_script: `$0 = name`.
  #: (ptr) -> void
  def ruby_script(name)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_gvar_set(Machine.id(:$0), zr_str_new(name, zr_cstr_len(name))))
  end

  # rb_backtrace: the backtrace of the running method on standard error,
  # as ruby prints it (Kernel.c_backtrace).
  #: () -> void
  def rb_backtrace
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_global(G_KERNEL), Machine.id(:c_backtrace), 0, Machine.ptr(0)))
  end

  # rb_make_backtrace: that backtrace as an Array, as `caller(0)` gives it.
  #: () -> value
  def rb_make_backtrace
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_MAIN), Machine.id(:caller), zr_fix(0))
  end

  # rb_binding_new: the Binding of the nearest frame written in Ruby, the
  # one that called the C method, as `binding` there gives it.
  #: () -> value
  def rb_binding_new
    Machine.gates_enter
    zr_c_entered()
    rec = zr_capi_ruby_frame()
    if rec == 0
      return zr_c_result(zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("Can't create Binding from C level function"), 42))
    end
    zr_binding_at(rec)
  end

  # rb_sourcefile and rb_sourceline: the file and the line where the
  # nearest frame written in Ruby is; NULL and 0 with none. The file is
  # an fstring, which lives as long as the program, as CRuby's is the
  # iseq's path.
  #: () -> ptr
  def rb_sourcefile
    Machine.gates_enter
    zr_c_entered()
    rec = zr_capi_ruby_frame()
    if rec == 0
      return Machine.ptr(0)
    end
    meta = Frame[rec].meta
    RString[zr_str_pinned(FrameMeta[meta].file, FrameMeta[meta].file_len, ENC_UTF8)].ptr
  end

  #: () -> i32
  def rb_sourceline
    Machine.gates_enter
    zr_c_entered()
    rec = zr_capi_ruby_frame()
    rec == 0 ? Machine.i32(0) : Machine.i32(zr_frame_line(rec))
  end

  # The nearest frame written in Ruby, past the C method's own, or 0.
  #: () -> ptr
  def zr_capi_ruby_frame
    zr_frame_with_file(Task[zr_task()].top)
  end
end
