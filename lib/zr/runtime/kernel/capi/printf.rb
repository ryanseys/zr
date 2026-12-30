module Zr::Kern
  # The C API's printf functions. Each takes a C format and variadic
  # arguments (Machine.va_list), or C's va_list, and gives them to the
  # format of core/c_format.rb. RB_WARN_CATEGORY_* are the categories of
  # rb_category_warn.
  WARN_CATEGORY_DEPRECATED = 1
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
    zr_capi_name_error(zr_sym(zr_capi_mid(id)), fmt, Machine.va_list(VA_LIST_KIND))
  end

  # rb_name_error_str: the same, for a name that is any object.
  #: (value, ptr) -> void
  def rb_name_error_str(name, fmt)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_name_error(name, fmt, Machine.va_list(VA_LIST_KIND))
  end

  #: (value, ptr, ptr) -> void
  def zr_capi_name_error(name, fmt, list)
    args = Machine.roots(2)
    Machine.store64(args, 0, Machine.word(zr_c_result(zr_c_format(fmt, list))))
    Machine.store64(args, 8, Machine.word(name))
    zr_c_result(zr_raise(zr_capi_new_instance(zr_global(G_NAME_ERROR), 2, args, Machine.i32(0))))
  end

  # rb_frozen_error_raise: raises FrozenError with the formatted message,
  # for the object `recv` (FrozenError#receiver).
  #: (value, ptr) -> void
  def rb_frozen_error_raise(recv, fmt)
    Machine.gates_enter
    zr_c_entered()
    message = zr_c_result(zr_c_format(fmt, Machine.va_list(VA_LIST_KIND)))
    error = zr_c_result(zr_exc_new_str(zr_global(G_FROZEN_ERROR), message))
    zr_exc_detail(error, Machine.id(:receiver), recv)
    zr_c_result(zr_raise(error))
  end

  # rb_loaderror and rb_loaderror_with_path: raise LoadError with the
  # formatted message in the locale's encoding, for the feature `path`
  # (LoadError#path).
  #: (ptr) -> void
  def rb_loaderror(fmt)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_load_error(Machine.value(QNIL), fmt, Machine.va_list(VA_LIST_KIND))
  end

  #: (value, ptr) -> void
  def rb_loaderror_with_path(path, fmt)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_load_error(path, fmt, Machine.va_list(VA_LIST_KIND))
  end

  #: (value, ptr, ptr) -> void
  def zr_capi_load_error(path, fmt, list)
    message = zr_capi_format_in(zr_capi_encoding(zr_capi_find_index(Machine.bytes("locale\0"))), fmt, list)
    error = zr_c_result(zr_exc_new_str(zr_core_class(Machine.id(:LoadError)), message))
    zr_ivar_set(error, Machine.id(:@path), path)
    zr_c_result(zr_raise(error))
  end

  # rb_invalid_str: raises ArgumentError for a text that is no `type`
  # (`invalid value for Integer(): "x"`).
  #: (ptr, ptr) -> void
  def rb_invalid_str(text, type)
    Machine.gates_enter
    zr_c_entered()
    shown = zr_c_result(zr_inspect(zr_str_new_at(text, zr_cstr_len(text), ENC_BINARY)))
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("invalid value for "), 18)
    zr_buf_push(b, type, zr_cstr_len(type))
    zr_buf_push(b, Machine.bytes(": "), 2)
    zr_buf_str(b, shown)
    zr_c_result(zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b))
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

  # rb_bug_errno: the same, with the text of `errno` after the message.
  #: (ptr, i32) -> void
  def rb_bug_errno(message, errno)
    Machine.gates_enter
    zr_c_entered()
    text = zr_io_strerror(zr_fix(Machine.sword(errno)))
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, message, zr_cstr_len(message))
    zr_buf_push(b, Machine.bytes(": "), 2)
    zr_buf_str(b, text)
    zr_buf_push(b, Machine.bytes(" ("), 2)
    zr_buf_long(b, Machine.sword(errno))
    zr_buf_byte(b, 41)
    zr_capi_bug(zr_buf_take(b))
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
    if zr_gvar_get(Machine.id(:$VERBOSE)) != QNIL
      zr_capi_warn_category(category, fmt, Machine.va_list(VA_LIST_KIND))
    end
  end

  # rb_category_warning: rb_warning, if the category's warnings are on.
  #: (i32, ptr) -> void
  def rb_category_warning(category, fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QTRUE
      zr_capi_warn_category(category, fmt, Machine.va_list(VA_LIST_KIND))
    end
  end

  # rb_compile_warn and rb_compile_warning: rb_warn and rb_warning about
  # the line `line` of the C string `file`, as a compiler gives them.
  #: (ptr, i32, ptr) -> void
  def rb_compile_warn(file, line, fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) != QNIL
      zr_c_result(zr_warning_write(zr_capi_warning_at(file, line, fmt, Machine.va_list(VA_LIST_KIND))))
    end
  end

  #: (ptr, i32, ptr) -> void
  def rb_compile_warning(file, line, fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QTRUE
      zr_c_result(zr_warning_write(zr_capi_warning_at(file, line, fmt, Machine.va_list(VA_LIST_KIND))))
    end
  end

  # rb_category_compile_warn: rb_compile_warn in a category, which
  # `Warning.warn` looks at.
  #: (i32, ptr, i32, ptr) -> void
  def rb_category_compile_warn(category, file, line, fmt)
    Machine.gates_enter
    zr_c_entered()
    if zr_gvar_get(Machine.id(:$VERBOSE)) != QNIL
      zr_capi_emit(zr_capi_warning_at(file, line, fmt, Machine.va_list(VA_LIST_KIND)), zr_capi_category(category))
    end
  end

  # rb_sys_warning: rb_warning with the text of errno after the message.
  #: (ptr) -> void
  def rb_sys_warning(fmt)
    Machine.gates_enter
    zr_c_entered()
    errno = zr_os_errno()
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QTRUE
      message = zr_c_result(zr_c_format(fmt, Machine.va_list(VA_LIST_KIND)))
      zr_capi_str_cat(message, Machine.bytes(": "), 2)
      text = zr_io_strerror(zr_fix(errno))
      zr_capi_str_cat(message, RString[text].ptr, RString[text].len)
      zr_capi_warn(message)
      zr_os_set_errno(errno)
    end
  end

  # Writes `message` as rb_warn does: `file:line: warning: message`.
  #: (value) -> void
  def zr_capi_warn(message)
    zr_c_result(zr_warn_here(RString[message].ptr, RString[message].len))
  end

  # rb_warn in this API's own code, for a format of one number or C string.
  #: (ptr, word) -> void
  def zr_capi_warn_of(fmt, a)
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QNIL
      return
    end
    args = Machine.slot(8)
    Machine.store64(args, 0, a)
    list = Machine.slot(VA_LIST_BYTES)
    zr_va_of_words(list, args)
    zr_capi_warn(zr_c_result(zr_c_format(fmt, list)))
  end

  # rb_category_warn's warning, unless its category is off.
  #: (i32, ptr, ptr) -> void
  def zr_capi_warn_category(category, fmt, list)
    name = zr_capi_category(category)
    if name == QNIL || zr_capi_call1(zr_core_class(Machine.id(:Warning)), Machine.id(:[]), name) == QTRUE
      message = zr_c_result(zr_c_format(fmt, list))
      zr_capi_emit(zr_warning_here(RString[message].ptr, RString[message].len), name)
    end
  end

  # The text of a warning about a line of C's own.
  #: (ptr, i32, ptr, ptr) -> value
  def zr_capi_warning_at(file, line, fmt, list)
    message = zr_c_result(zr_c_format(fmt, list))
    zr_warning_text(file, file == 0 ? 0 : zr_cstr_len(file), Machine.sword(line), RString[message].ptr, RString[message].len)
  end

  # rb_warn_category: `Warning.warn(text, category: name)`.
  #: (value, value) -> void
  def zr_capi_emit(text, name)
    zr_capi_call2(zr_core_class(Machine.id(:Warning)), Machine.id(:emit), text, name)
  end

  # rb_warning_category_to_name: the Symbol of an RB_WARN_CATEGORY_*
  # number, nil for any other number.
  #: (i32) -> value
  def zr_capi_category(number)
    category = Machine.sword(number)
    if category == WARN_CATEGORY_DEPRECATED
      return zr_sym(Machine.id(:deprecated))
    elsif category == WARN_CATEGORY_EXPERIMENTAL
      return zr_sym(Machine.id(:experimental))
    elsif category == WARN_CATEGORY_PERFORMANCE
      return zr_sym(Machine.id(:performance))
    end
    category == WARN_CATEGORY_STRICT_UNUSED_BLOCK ? zr_sym(Machine.id(:strict_unused_block)) : Machine.value(QNIL)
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

  # rb_enc_vsprintf: the same, with C's va_list.
  #: (ptr, ptr, ptr) -> value
  def rb_enc_vsprintf(enc, fmt, ap)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.slot(VA_LIST_BYTES)
    zr_va_from_c(list, ap)
    zr_capi_format_in(enc, fmt, list)
  end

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
