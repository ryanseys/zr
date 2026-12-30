module Zr::Kern
  # The C API's printf functions. Each takes a C format and variadic
  # arguments (Machine.va_list), or C's va_list, and gives them to the
  # format of core/c_format.rb. RB_WARN_CATEGORY_* are the categories of
  # rb_category_warn.
  WARN_CATEGORY_EXPERIMENTAL = 2
  WARN_CATEGORY_PERFORMANCE = 3
  WARN_CATEGORY_STRICT_UNUSED_BLOCK = 4

  # rb_sprintf: a new String from the format.
  #: (ptr) -> value
  def rb_sprintf(fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    zr_c_result(zr_c_format(fmt, list))
  end

  # rb_f_sprintf: Kernel#format of the `argc` values at `argv`.
  #: (i32, ptr) -> value
  def rb_f_sprintf(argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_global(G_KERNEL), Machine.id(:format), Machine.sword(argc), argv))
  end

  # rb_vsprintf: the same, with C's va_list.
  #: (ptr, ptr) -> value
  def rb_vsprintf(fmt, ap)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.slot(VA_LIST_BYTES)
    zr_va_from_c(list, ap)
    zr_c_result(zr_c_format(fmt, list))
  end

  # rb_raise: raises `klass` with the formatted message.
  #: (value, ptr) -> void
  def rb_raise(klass, fmt)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_raise_list(klass, fmt, Machine.va_list(VA_LIST_KIND))
  end

  #: (value, ptr, ptr) -> void
  def zr_capi_raise_list(klass, fmt, list)
    message = zr_c_result(zr_c_format(fmt, list))
    zr_c_result(zr_raise(zr_c_result(zr_exc_new_str(klass, message))))
  end

  # rb_raise in this API's own code, with the format's arguments at `args`:
  # numbers and addresses in a Machine.slot, or Values in Machine.roots.
  #: (value, ptr, ptr) -> void
  def zr_capi_raise(klass, fmt, args)
    list = Machine.slot(VA_LIST_BYTES)
    zr_va_of_words(list, args)
    zr_capi_raise_list(klass, fmt, list)
  end

  # The same for a format of at most two numbers or C strings.
  #: (value, ptr, word, word) -> void
  def zr_capi_raise_of(klass, fmt, a, b)
    args = Machine.slot(16)
    Machine.store64(args, 0, a)
    Machine.store64(args, 8, b)
    zr_capi_raise(klass, fmt, args)
  end

  # rb_name_error: raises NameError with the formatted message, for the
  # name `id` (NameError#name).
  #: (word, ptr) -> void
  def rb_name_error(id, fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    message = zr_c_result(zr_c_format(fmt, list))
    name = zr_sym(zr_capi_mid(id))
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(message))
    Machine.store64(args, 8, Machine.word(name))
    error = zr_capi_new_instance(zr_global(G_NAME_ERROR), 2, args, Machine.i32(0))
    zr_c_result(zr_raise(error))
  end

  # rb_enc_raise: the same, with the message in the encoding `enc`.
  #: (ptr, value, ptr) -> void
  def rb_enc_raise(enc, klass, fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    zr_c_result(zr_raise(zr_c_result(zr_exc_new_str(klass, zr_capi_format_in(enc, fmt, list)))))
  end

  # rb_bug: ruby's own bug, which ends the process.
  #: (ptr) -> void
  def rb_bug(fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    zr_capi_bug(zr_c_format(fmt, list))
  end

  # rb_warn: a warning, unless $VERBOSE is nil.
  #: (ptr) -> void
  def rb_warn(fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QNIL
      return
    end
    list = Machine.va_list(VA_LIST_KIND)
    zr_capi_warn(zr_c_result(zr_c_format(fmt, list)))
  end

  # rb_warning: a warning only under -w ($VERBOSE true).
  #: (ptr) -> void
  def rb_warning(fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) != QTRUE
      return
    end
    list = Machine.va_list(VA_LIST_KIND)
    zr_capi_warn(zr_c_result(zr_c_format(fmt, list)))
  end

  # rb_category_warn: rb_warn, if the category's warnings are on.
  #: (i32, ptr) -> void
  def rb_category_warn(category, fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QNIL || !zr_capi_category_on(Machine.sword(category))
      return
    end
    list = Machine.va_list(VA_LIST_KIND)
    zr_capi_warn(zr_c_result(zr_c_format(fmt, list)))
  end

  # rb_category_warning: rb_warning, if the category's warnings are on.
  #: (i32, ptr) -> void
  def rb_category_warning(category, fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) != QTRUE || !zr_capi_category_on(Machine.sword(category))
      return
    end
    list = Machine.va_list(VA_LIST_KIND)
    zr_capi_warn(zr_c_result(zr_c_format(fmt, list)))
  end

  # Writes `message` as rb_warn does: `file:line: warning: message`.
  #: (value) -> void
  def zr_capi_warn(message)
    zr_c_result(zr_warn_here(RString[message].ptr, RString[message].len))
  end

  # Whether `Warning[category]` is on for an RB_WARN_CATEGORY_* number.
  #: (word) -> bool
  def zr_capi_category_on(category)
    name = Machine.id(:deprecated)
    if category == WARN_CATEGORY_EXPERIMENTAL
      name = Machine.id(:experimental)
    elsif category == WARN_CATEGORY_PERFORMANCE
      name = Machine.id(:performance)
    elsif category == WARN_CATEGORY_STRICT_UNUSED_BLOCK
      name = Machine.id(:strict_unused_block)
    end
    arg = Machine.slot(8)
    Machine.store64(arg, 0, Machine.word(zr_sym(name)))
    on = zr_c_result(zr_core_send(zr_core_class(Machine.id(:Warning)), Machine.id(:[]), 1, arg))
    on != QFALSE && on != QNIL
  end

  # rb_bug's end: `[BUG] message` on stderr, then abort.
  #: (value) -> void
  def zr_capi_bug(message)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("[BUG] "), 6)
    if message != QUNDEF
      zr_buf_str(b, message)
    end
    zr_buf_byte(b, 10)
    zr_bug(Buf[b].ptr, Buf[b].len)
  end

  # ruby_snprintf: writes the format into the `n` bytes at `out`, cut to
  # fit with its NUL, and returns the length of the whole text.
  #: (ptr, word, ptr) -> i32
  def ruby_snprintf(out, n, fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    zr_capi_snprintf(out, n, zr_c_result(zr_c_format(fmt, list)))
  end

  # ruby_vsnprintf: the same, with C's va_list.
  #: (ptr, word, ptr, ptr) -> i32
  def ruby_vsnprintf(out, n, fmt, ap)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.slot(VA_LIST_BYTES)
    zr_va_from_c(list, ap)
    zr_capi_snprintf(out, n, zr_c_result(zr_c_format(fmt, list)))
  end

  #: (ptr, word, value) -> i32
  def zr_capi_snprintf(out, n, text)
    len = RString[text].len
    if n > 0
      fits = len < n ? len : n - 1
      zr_memcpy(out, RString[text].ptr, fits)
      Machine.store8(out + fits, 0, Machine.i8(0))
    end
    Machine.i32(len)
  end

  # rb_fatal: ends the program with the formatted message as `fatal`,
  # which no rescue catches: the at_exit handlers run, the message goes to
  # stderr, and the status is 1, as in ruby. (Ruby also runs the ensure
  # clauses on the way out; zr does not.)
  #: (ptr) -> void
  def rb_fatal(fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    message = zr_c_result(zr_c_format(fmt, list))
    zr_capi_fatal(zr_c_result(zr_exc_new_str(zr_fatal_class(), message)))
  end

  # rb_enc_sprintf: rb_sprintf's String in the encoding `enc`.
  #: (ptr, ptr) -> value
  def rb_enc_sprintf(enc, fmt)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_format_in(enc, fmt, Machine.va_list(VA_LIST_KIND))
  end

  # rb_enc_vsprintf: the formatted text in the encoding `enc`.
  #: (ptr, ptr, ptr) -> value
  def zr_capi_format_in(enc, fmt, list)
    empty = zr_str_new_at(fmt, 0, zr_capi_enc_index(enc))
    zr_capi_ascii_text(empty)
    zr_c_result(zr_c_format_after(empty, fmt, list))
  end

  # rb_str_catf and rb_str_vcatf: append the formatted text to `str`.
  #: (value, ptr) -> value
  def rb_str_catf(str, fmt)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_catf(str, fmt, Machine.va_list(VA_LIST_KIND))
  end

  #: (value, ptr, ptr) -> value
  def rb_str_vcatf(str, fmt, ap)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.slot(VA_LIST_BYTES)
    zr_va_from_c(list, ap)
    zr_capi_catf(str, fmt, list)
  end

  # The bytes go in as they are, whatever the String holds.
  #: (value, ptr, ptr) -> value
  def zr_capi_catf(object, fmt, list)
    str = zr_c_result(zr_str_operand(object))
    zr_capi_ascii_text(str)
    if zr_modify_frozen_p(str)
      zr_c_result(zr_frozen_error(str))
    end
    text = zr_c_result(zr_c_format_after(str, fmt, list))
    zr_capi_str_cat(str, RString[text].ptr, RString[text].len)
    zr_str_set_index(str, zr_str_encoding_index(text))
  end
end
