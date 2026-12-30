module Zr::Kern
  # zr's symbol id of the C ID `id`: an ID that this API gave, or a
  # character, which names the operator of that one character.
  #: (word) -> word
  def zr_capi_mid(id)
    if id >= C_ID_BASE
      return id - C_ID_BASE
    end
    if id > 0 && id < 128
      ch = Machine.slot(8)
      Machine.store8(ch, 0, Machine.i8(id))
      return zr_intern(ch, 1)
    end
    zr_bug(Machine.bytes("[BUG] a C extension gave an ID that no rb_intern made\n"), 54)
    0
  end

  # rb_intern: the ID of the C string `name`.
  #: (ptr) -> word
  def rb_intern(name)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_id(zr_intern(name, zr_cstr_len(name)))
  end

  # rb_intern2: the ID of the `len` bytes at `name`. The rb_intern macro
  # calls this with a literal's length.
  #: (ptr, word) -> word
  def rb_intern2(name, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_id(zr_intern(name, len))
  end

  # rb_id2sym: the Symbol of an ID.
  #: (word) -> value
  def rb_id2sym(id)
    Machine.gates_enter
    zr_c_entered()
    zr_sym(zr_capi_mid(id))
  end

  # rb_sym2id: the ID of a Symbol.
  #: (value) -> word
  def rb_sym2id(sym)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_id(zr_sym2id(sym))
  end

  # rb_intern3: the ID of the `len` bytes at `name` in `enc`. A name is
  # its bytes here, so the encoding only matters past ASCII, as a Symbol
  # of those bytes.
  #: (ptr, word, ptr) -> word
  def rb_intern3(name, len, enc)
    Machine.gates_enter
    zr_c_entered()
    if enc == 0 || zr_bytes_ascii_only_p(name, len)
      return zr_capi_id(zr_intern(name, len))
    end
    zr_capi_id(zr_sym2id(zr_c_result(zr_str_to_sym(zr_capi_str(name, len, zr_capi_enc_index(enc))))))
  end

  # rb_id2name: the name of an ID as a C string, which stays valid for
  # the program: a NUL-terminated copy for each symbol, made once.
  #: (word) -> ptr
  def rb_id2name(mid)
    Machine.gates_enter
    zr_c_entered()
    id = zr_capi_mid(mid)
    table = Machine.static(:capi_id_names, 16)
    cap = Machine.load64(table, 8)
    if id >= cap
      grown = (id + 1) * 2
      rows = zr_xmalloc(grown * 8)
      Libc.memset(rows, Machine.i32(0), grown * 8)
      if cap > 0
        old = Machine.ptr(Machine.load64(table, 0))
        zr_memcpy(rows, old, cap * 8)
        zr_xfree(old)
      end
      Machine.store64(table, 0, Machine.word(rows))
      Machine.store64(table, 8, grown)
    end
    row = Machine.ptr(Machine.load64(table, 0)) + (id * 8)
    name = Machine.ptr(Machine.load64(row, 0))
    if name == 0
      len = zr_symbol_name_len(id)
      name = zr_xmalloc(len + 1)
      zr_memcpy(name, zr_symbol_name_ptr(id), len)
      Machine.store8(name + len, 0, Machine.i8(0))
      Machine.store64(row, 0, Machine.word(name))
    end
    name
  end

  # rb_id2str: the name of an ID, a frozen String.
  #: (word) -> value
  def rb_id2str(mid)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_sym(zr_capi_mid(mid)), Machine.id(:name), 0, Machine.ptr(0)))
  end

  # The String that gives a Symbol its name: a String itself, or what
  # `to_str` gives. Any other value is a TypeError.
  #: (value) -> value
  def zr_capi_name_string(name)
    str = zr_capi_check_convert(name, T_STRING, Machine.bytes("String"), 6, Machine.id(:to_str))
    if str == QNIL
      args = Machine.roots(1)
      Machine.store64(args, 0, Machine.word(name))
      zr_capi_raise(zr_global(G_TYPE_ERROR), Machine.bytes("%+li\v is not a symbol nor a string\0"), args)
    end
    str
  end

  # `name` as a Symbol: a Symbol itself, or the Symbol of a String (or of
  # what `to_str` gives), which it makes.
  #: (value) -> value
  def zr_capi_to_symbol(name)
    zr_symbol_p(name) ? name : zr_c_result(zr_str_to_sym(zr_capi_name_string(name)))
  end

  # The Symbol of the name at `*namep`, or nil when there is none yet: it
  # makes none. The name is a Symbol, a String, or what `to_str` gives,
  # which goes back to `*namep`.
  #: (ptr) -> value
  def zr_capi_check_name(namep)
    name = Machine.value(Machine.load64(namep, 0))
    if zr_symbol_p(name)
      return name
    end
    str = zr_capi_name_string(name)
    Machine.store64(namep, 0, Machine.word(str))
    zr_c_result(zr_str_known_symbol(str))
  end

  # rb_check_symbol: the Symbol of the name at `*namep`, or nil.
  #: (ptr) -> value
  def rb_check_symbol(namep)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_check_name(namep)
  end

  # rb_check_id: the ID of the name at `*namep`, or 0 for a name that has
  # none yet.
  #: (ptr) -> word
  def rb_check_id(namep)
    Machine.gates_enter
    zr_c_entered()
    sym = zr_capi_check_name(namep)
    sym == QNIL ? 0 : zr_capi_id(zr_sym2id(sym))
  end

  # rb_check_symbol_cstr: the Symbol of the `len` bytes at `name` in
  # `enc`, or nil.
  #: (ptr, word, ptr) -> value
  def rb_check_symbol_cstr(name, len, enc)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_str_known_symbol(zr_capi_str(name, len, zr_capi_enc_index(enc))))
  end

  # rb_check_id_cstr: the ID of the `len` bytes at `name` in `enc`, or 0.
  #: (ptr, word, ptr) -> word
  def rb_check_id_cstr(name, len, enc)
    Machine.gates_enter
    zr_c_entered()
    sym = zr_c_result(zr_str_known_symbol(zr_capi_str(name, len, zr_capi_enc_index(enc))))
    sym == QNIL ? 0 : zr_capi_id(zr_sym2id(sym))
  end

  # rb_to_id: the ID of a Symbol, or of a String (or what `to_str`
  # gives), which it interns; any other value is a TypeError.
  #: (value) -> word
  def rb_to_id(name)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_id(zr_sym2id(zr_capi_to_symbol(name)))
  end

  # rb_to_symbol: the Symbol of the same values.
  #: (value) -> value
  def rb_to_symbol(name)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_to_symbol(name)
  end

  # rb_intern_str: the ID of the String `str`.
  #: (value) -> word
  def rb_intern_str(str)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_id(zr_sym2id(zr_c_result(zr_str_to_sym(str))))
  end

  # rb_is_const_id: whether `id` names a constant, as 1 or 0.
  #: (word) -> i32
  def rb_is_const_id(id)
    Machine.gates_enter
    zr_c_entered()
    zr_const_name_p(zr_capi_mid(id)) ? Machine.i32(1) : Machine.i32(0)
  end
end
