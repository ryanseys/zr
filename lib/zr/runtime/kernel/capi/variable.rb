module Zr::Kern
  # The C API's global variables. C names one with its `$` or without.

  # rb_gv_get and rb_gv_set: the value of the global variable `name`.
  #: (ptr) -> value
  def rb_gv_get(name) = zr_c_result(zr_capi_global(zr_capi_gvar(zr_capi_gvar_id(name))))

  # The value of a global as a program's read gives it
  # (Expressions#gvar_read). The last line, the last match and the error are
  # those of the method that called C.
  #: (word) -> value
  def zr_capi_global(id)
    if id == Machine.id(:$!)
      zr_gvar_errinfo()
    elsif id == Machine.id(:$@)
      zr_core_send(zr_global(G_EXCEPTION), Machine.id(:errat), 1, zr_capi_one(zr_gvar_errinfo()))
    elsif id == Machine.id(:$-W)
      zr_core_send(zr_global(G_KERNEL), Machine.id(:warning_level), 0, 0)
    elsif id == Machine.id(:$=)
      zr_gvar_ignorecase()
    elsif id == Machine.id(:$_)
      zr_lastline_get()
    elsif id == Machine.id(:$~)
      zr_backref_get()
    elsif id == Machine.id(:$&)
      zr_backref_nth(0)
    elsif id == Machine.id(:$`)
      zr_backref_pre()
    elsif id == Machine.id(:$')
      zr_backref_post()
    elsif id == Machine.id(:$+)
      zr_backref_last()
    else
      zr_gvar_read(id)
    end
  end

  #: (ptr, value) -> value
  def rb_gv_set(name, v)
    Machine.gates_enter
    zr_c_entered()
    shown = zr_capi_gvar_id(name)
    id = zr_capi_gvar(shown)
    if id == Machine.id(:$_)
      zr_lastline_set(v)
    elsif id == Machine.id(:$~)
      zr_c_result(zr_backref_assign(v))
    else
      zr_c_result(zr_gvar_hooked(shown, id, v))
    end
  end

  # The id of the global variable `name`, `$` first.
  #: (ptr) -> word
  def zr_capi_gvar_id(name)
    len = zr_cstr_len(name)
    if len > 0 && Machine.u8(Machine.load8(name, 0)) == 36
      return zr_intern(name, len)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_byte(b, 36)
    zr_buf_push(b, name, len)
    id = zr_intern(Buf[b].ptr, Buf[b].len)
    zr_buf_free(b)
    id
  end

  # The global that has the value of `id`: what an alias names, and for the
  # second names that ruby gives its own globals the first one. The compiler
  # reads those so in a program (Builder::GVAR_ALIASES).
  #: (word) -> word
  def zr_capi_gvar(id)
    id = zr_gvar_resolve(id)
    if id == Machine.id(:$-v) || id == Machine.id(:$-w)
      Machine.id(:$VERBOSE)
    elsif id == Machine.id(:$-d)
      Machine.id(:$DEBUG)
    elsif id == Machine.id(:$:) || id == Machine.id(:$-I)
      Machine.id(:$LOAD_PATH)
    elsif id == Machine.id(:$")
      Machine.id(:$LOADED_FEATURES)
    elsif id == Machine.id(:$-0)
      Machine.id(:$/)
    elsif id == Machine.id(:$-F)
      Machine.id(:$;)
    elsif id == Machine.id(:$>)
      Machine.id(:$stdout)
    elsif id == Machine.id(:$PROGRAM_NAME)
      Machine.id(:$0)
    else
      id
    end
  end

  # rb_define_variable, rb_define_readonly_variable and
  # rb_define_hooked_variable: a global variable whose value is the word at
  # `data`, or what the C functions `getter` and `setter` make of it.
  #: (ptr, ptr) -> void
  def rb_define_variable(name, data)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define_global(name, data, Machine.ptr(0), Machine.ptr(0))
  end

  #: (ptr, ptr) -> void
  def rb_define_readonly_variable(name, data)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define_global(name, data, Machine.ptr(0), Machine.addr(:rb_gvar_readonly_setter))
  end

  #: (ptr, ptr, ptr, ptr) -> void
  def rb_define_hooked_variable(name, data, getter, setter)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define_global(name, data, getter, setter)
  end

  # rb_define_virtual_variable: one that only the two functions know. It is
  # false with no `getter`, and read-only with no `setter`.
  #: (ptr, ptr, ptr) -> void
  def rb_define_virtual_variable(name, getter, setter)
    Machine.gates_enter
    zr_c_entered()
    reads = getter == 0 ? Machine.addr(:rb_gvar_val_getter) : getter
    writes = setter == 0 ? Machine.addr(:rb_gvar_readonly_setter) : setter
    zr_capi_define_global(name, Machine.ptr(0), reads, writes)
  end

  #: (ptr, ptr, ptr, ptr) -> void
  def zr_capi_define_global(name, data, getter, setter)
    g = zr_xmalloc(CGlobal.size)
    CGlobal[g].data = data
    CGlobal[g].getter = getter
    CGlobal[g].setter = setter
    id = zr_capi_gvar(zr_capi_gvar_id(name))
    zr_ivtab_set(zr_c_globals(), id, zr_fix(Machine.word(g)))
    zr_ivtab_set(zr_gvars(), id, Machine.value(QUNDEF))
    if data != 0
      zr_weak_list_push(zr_c_root_addresses(), Machine.value(Machine.word(data)))
    end
  end

  # CRuby's own getters and setters, which C can name as those functions:
  # of the word at `data`, of `data` itself, and of a global with no value.
  #: (word, ptr) -> value
  def rb_gvar_var_getter(id, data)
    data == 0 ? Machine.value(QNIL) : Machine.value(Machine.load64(data, 0))
  end

  #: (value, word, ptr) -> void
  def rb_gvar_var_setter(v, id, data)
    Machine.store64(data, 0, Machine.word(v))
  end

  #: (word, ptr) -> value
  def rb_gvar_val_getter(id, data)
    Machine.value(Machine.word(data))
  end

  #: (word, ptr) -> value
  def rb_gvar_undef_getter(id, data)
    Machine.value(QNIL)
  end

  # From now on, the global has the value `v` as one of the program's does.
  #: (value, word, ptr) -> void
  def rb_gvar_undef_setter(v, id, data)
    Machine.gates_enter
    zr_c_entered()
    zr_ivtab_set(zr_gvars(), zr_capi_mid(id), v)
  end

  #: (value, word, ptr) -> void
  def rb_gvar_readonly_setter(v, id, data)
    Machine.gates_enter
    zr_c_entered()
    name = zr_sym(zr_capi_mid(id))
    words = Machine.roots(1)
    Machine.store64(words, 0, Machine.word(name))
    list = Machine.slot(VA_LIST_BYTES)
    zr_va_of_words(list, words)
    zr_capi_name_error(name, Machine.bytes("%li\v is a read-only variable\0"), list)
  end

  # CRuby's markers of these values. The collector of zr marks the words
  # itself, and calls none.
  #: (ptr) -> void
  def rb_gvar_var_marker(data)
    nil
  end

  #: (ptr) -> void
  def rb_gvar_val_marker(data)
    nil
  end

  #: (ptr) -> void
  def rb_gvar_undef_marker(data)
    nil
  end

  # rb_alias_variable: `alias $new $old`.
  #: (word, word) -> void
  def rb_alias_variable(new_id, old_id)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_gvar_alias(zr_capi_mid(new_id), zr_capi_mid(old_id)))
  end

  # rb_f_trace_var, with the C method's block, and rb_f_untrace_var.
  #: (i32, ptr) -> value
  def rb_f_trace_var(argc, argv) = zr_capi_call_blk(zr_global(G_KERNEL), Machine.id(:trace_var), argc, argv)

  #: (i32, ptr) -> value
  def rb_f_untrace_var(argc, argv) = zr_capi_calln(zr_global(G_KERNEL), Machine.id(:untrace_var), argc, argv)

  # rb_str_setter: the setter of a global variable that takes a String or
  # nil.
  #: (value, word, ptr) -> void
  def rb_str_setter(v, id, data)
    Machine.gates_enter
    zr_c_entered()
    if v != QNIL && !zr_cell_p(v, T_STRING)
      args = Machine.roots(1)
      Machine.store64(args, 0, Machine.word(zr_sym(zr_capi_mid(id))))
      zr_capi_raise(zr_global(G_TYPE_ERROR), Machine.bytes("value of %li\v must be String\0"), args)
    end
    Machine.store64(data, 0, Machine.word(v))
  end

  #: () -> value
  def rb_f_global_variables = zr_capi_call0(zr_global(G_KERNEL), Machine.id(:global_variables))
end
