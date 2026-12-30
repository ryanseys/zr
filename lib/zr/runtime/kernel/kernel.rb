# Kernel: puts.

module Zr::Kern
  # Writes one line for `v`: its bytes if it is a String, else its `to_s`.
  # It adds a newline if the bytes do not end in one.
  #: (value) -> value
  def zr_puts_value(v)
    if zr_type(v) == T_ARRAY
      i = 0
      while i < RArray[v].len
        r = zr_puts_value(zr_ary_at(v, i))
        return r if r == QUNDEF
        i += 1
      end
      return Machine.value(QNIL)
    end
    s = v
    if zr_type(v) != T_STRING
      s = zr_obj_as_string(v)
      return s if s == QUNDEF
    end
    len = RString[s].len
    ptr = RString[s].ptr
    zr_write_out(ptr, len)
    if len == 0 || Machine.load8(ptr + len - 1, 0) != 10
      zr_write_out(Machine.bytes("\n"), 1)
    end
    Machine.value(QNIL)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_puts(recv, argc, argv, cref, blk)
    if argc == 0
      zr_write_out(Machine.bytes("\n"), 1)
    end
    i = 0
    while i < argc
      r = zr_puts_value(Machine.value(Machine.load64(argv + (i * 8), 0)))
      return r if r == QUNDEF
      i += 1
    end
    Machine.value(QNIL)
  end

  # `print`: writes the `to_s` of each argument, with nothing between or
  # after them.
  #: (value, word, ptr, value, value) -> value
  def zr_print(recv, argc, argv, cref, blk)
    i = 0
    while i < argc
      v = Machine.value(Machine.load64(argv + (i * 8), 0))
      s = v
      if zr_type(v) != T_STRING
        s = zr_obj_as_string(v)
        return s if s == QUNDEF
      end
      zr_write_out(RString[s].ptr, RString[s].len)
      i += 1
    end
    Machine.value(QNIL)
  end

  G_NIL_TO_S = 55
  G_TRUE_TO_S = 56
  G_FALSE_TO_S = 57

  # The single frozen US-ASCII String that `nil.to_s`, `true.to_s` or
  # `false.to_s` always returns. The first call makes it.
  #: (word, ptr, word) -> value
  def zr_fixed_name(g, bytes, len)
    s = zr_global(g)
    if !zr_special_p(s)
      return s
    end
    zr_fixed_name_new(g, bytes, len)
  end

  #: (word, ptr, word) -> value
  def zr_fixed_name_new(g, bytes, len)
    s = zr_usascii_str_new(bytes, len)
    RBasic[s].flags = RBasic[s].flags | FL_FREEZE
    zr_set_global(g, s)
    s
  end
  slow :zr_fixed_name_new

  #: () -> value
  def zr_nil_to_s
    zr_fixed_name(G_NIL_TO_S, Machine.bytes(""), 0)
  end

  #: () -> value
  def zr_true_to_s
    zr_fixed_name(G_TRUE_TO_S, Machine.bytes("true"), 4)
  end

  #: () -> value
  def zr_false_to_s
    zr_fixed_name(G_FALSE_TO_S, Machine.bytes("false"), 5)
  end

  # `#<Name:0x` and sixteen hex digits of the address, as CRuby prints.
  #: (value, word, ptr, value, value) -> value
  def zr_obj_to_s(recv, argc, argv, cref, blk)
    zr_any_to_s(recv)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_obj_not(recv, argc, argv, cref, blk)
    zr_bool(recv == QNIL || recv == QFALSE)
  end

  # Writes the String `s` to `$stderr`, as CRuby's rb_write_error2 does.
  # While `$stderr` is STDERR, it writes to fd 2. Else it calls `write`.
  # If that `write` raises, it writes the bytes to fd 2.
  #: (value) -> void
  def zr_write_stderr(s)
    out = zr_gvar_get(Machine.id(:$stderr))
    if zr_special_p(out) || out == zr_core_class(Machine.id(:STDERR))
      zr_write_err(RString[s].ptr, RString[s].len)
      return
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(s))
    r = zr_send(out, Machine.id(:write), 1, slot)
    if r == QUNDEF
      Task[zr_task()].pending = Machine.value(QNIL)
      zr_write_err(RString[s].ptr, RString[s].len)
    end
  end

  # rb_write_error_str for the core's warnings: while `$stderr` is STDERR,
  # the bytes go to fd 2 at once, past the stream's buffer, as CRuby's
  # fwrite to C's stderr does. Else `$stderr.write` takes them, and what
  # it raises passes up.
  #: (value) -> value
  def zr_write_error_m(s)
    out = zr_gvar_get(Machine.id(:$stderr))
    if zr_special_p(out) || out == zr_core_class(Machine.id(:STDERR))
      zr_write_err(RString[s].ptr, RString[s].len)
      return Machine.value(QNIL)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(s))
    r = zr_send(out, Machine.id(:write), 1, slot)
    return r if r == QUNDEF

    Machine.value(QNIL)
  end

  # Writes a line on stderr: the output of `warn`.
  #: (value) -> value
  def zr_warn_line(s)
    zr_write_stderr(s)
    zr_write_stderr(zr_str_new(Machine.bytes("\n"), 1))
    Machine.value(QNIL)
  end

  # `rb_warn`: writes `file:line: warning: message` on stderr, with the
  # nearest frame that has a file. It writes nothing if `$VERBOSE` is nil.
  # The program's own Warning.warn can run here (zr_warning_write).
  #: (ptr, word) -> value
  def zr_warn_here(bytes, n)
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QNIL
      return Machine.value(QNIL)
    end
    zr_warning_write(zr_warning_here(bytes, n))
  end

  # The text of zr_warn_here: `file:line: warning: ` before the `n` bytes
  # and a newline after them.
  #: (ptr, word) -> value
  def zr_warning_here(bytes, n)
    rec = zr_frame_with_file(Task[zr_task()].top)
    if rec == 0
      return zr_warning_text(Machine.ptr(0), 0, 0, bytes, n)
    end
    meta = Frame[rec].meta
    zr_warning_text(FrameMeta[meta].file, FrameMeta[meta].file_len, zr_frame_line(rec), bytes, n)
  end

  # warn_vsprintf: the same for a place that the caller names. A `file` of
  # 0 leaves out the place, and a `line` of 0 the line.
  #: (ptr, word, word, ptr, word) -> value
  def zr_warning_text(file, file_len, line, bytes, n)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if file != 0
      zr_buf_push(b, file, file_len)
      if line != 0
        zr_buf_byte(b, 58)
        zr_buf_long(b, line)
      end
      zr_buf_push(b, Machine.bytes(": "), 2)
    end
    zr_buf_push(b, Machine.bytes("warning: "), 9)
    zr_buf_push(b, bytes, n)
    zr_buf_byte(b, 10)
    zr_buf_take(b)
  end

  # A parse-time warning: none under a nil $VERBOSE, and one of the -w
  # level (`verbose`) only under a true one; through Warning.warn.
  #: (ptr, word, word) -> value
  def zr_parse_warning(bytes, n, verbose)
    level = zr_gvar_get(Machine.id(:$VERBOSE))
    if level == QNIL || (verbose != 0 && level != QTRUE)
      return Machine.value(QNIL)
    end
    zr_warning_write(zr_str_new(bytes, n))
  end

  # The same for the text of eval'd code (Eval::Runtime.parse_warning).
  #: (value, value) -> value
  def zr_parse_warning_m(text, verbose)
    zr_parse_warning(RString[text].ptr, RString[text].len, verbose == QTRUE ? 1 : 0)
  end

  # rb_write_warning_str: a warning goes to `Warning.warn`, which a program
  # may override to catch it, also one that this method itself causes.
  # Before the program starts, it goes straight to stderr. Returns nil, or
  # undef when `Warning.warn` raised. That method can do anything, so a
  # table of constants or methods can have moved after this.
  #: (value) -> value
  def zr_warning_write(s)
    if !zr_program_started_p()
      zr_write_stderr(s)
      return Machine.value(QNIL)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(s))
    r = zr_send(zr_core_class(Machine.id(:Warning)), Machine.id(:warn), 1, slot)
    r == QUNDEF ? r : Machine.value(QNIL)
  end

  # The core library's `rb_warn`.
  # Returns `file:line: ` for the program frame that caused a warning, or
  # an empty String if only runtime frames are on the stack.
  #: () -> value
  def zr_warn_position
    rec = zr_frame_with_file(Task[zr_task()].top)
    if rec == 0
      return zr_str_new(0, 0)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    meta = Frame[rec].meta
    zr_buf_push(b, FrameMeta[meta].file, FrameMeta[meta].file_len)
    zr_buf_byte(b, 58)
    zr_buf_long(b, zr_frame_line(rec))
    zr_buf_push(b, Machine.bytes(": "), 2)
    zr_buf_take(b)
  end

  #: (value) -> value
  def zr_warn_here_m(s)
    zr_warn_here(RString[s].ptr, RString[s].len)
  end

  # `#<Thread:0x...` without the closing bracket, for an inspect that
  # adds more.
  #: (value) -> value
  def zr_obj_head(recv)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_obj_head(b, recv)
    zr_buf_take_at(b, ENC_BINARY)
  end

  #: (value) -> value
  def zr_special_p_m(v)
    zr_bool(zr_special_p(v))
  end
end
