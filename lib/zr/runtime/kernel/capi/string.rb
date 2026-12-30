module Zr::Kern
  # The C API's Strings. An extension reads a String's length and bytes
  # inline (RSTRING_LEN, RSTRING_PTR); these make Strings and change them.

  # A new String of the `len` bytes at `bytes` in the encoding `index`. A
  # null `bytes` gives `len` zero bytes, which C then fills, as
  # rb_str_new(NULL, len) does. A negative `len` raises, as in ruby
  # (strscan's peek(-1) asks for one).
  #: (ptr, word, word) -> value
  def zr_capi_str(bytes, len, index)
    zr_capi_str_size(len)
    s = Machine.value(QNIL)
    if bytes == 0
      s = zr_str_new(Machine.bytes(""), 0)
      zr_str_reserve(s, len)
      Libc.memset(RString[s].ptr, Machine.i32(0), len + 1)
      RString[s].len = len
    else
      s = zr_str_new(bytes, len)
    end
    zr_str_set_index(s, index)
  end

  # Raises ruby's errors for a length that no String can have.
  #: (word) -> void
  def zr_capi_str_size(len)
    if len < 0
      zr_c_result(zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("negative string size (or size too big)"), 38))
    end
    zr_capi_memory(len)
  end

  # rb_str_new: a binary String (ASCII-8BIT) of `len` bytes.
  #: (ptr, word) -> value
  def rb_str_new(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(bytes, len, ENC_BINARY)
  end

  # rb_str_new_static: rb_str_new for a C literal; the rb_str_new macro
  # calls it for one.
  #: (ptr, word) -> value
  def rb_str_new_static(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(bytes, len, ENC_BINARY)
  end

  #: (ptr) -> value
  def rb_str_new_cstr(text)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(text, zr_cstr_len(text), ENC_BINARY)
  end

  # rb_utf8_str_new and its forms: the same bytes, in UTF-8.
  #: (ptr, word) -> value
  def rb_utf8_str_new(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(bytes, len, ENC_UTF8)
  end

  #: (ptr, word) -> value
  def rb_utf8_str_new_static(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(bytes, len, ENC_UTF8)
  end

  #: (ptr) -> value
  def rb_utf8_str_new_cstr(text)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(text, zr_cstr_len(text), ENC_UTF8)
  end

  # rb_usascii_str_new and its forms: in US-ASCII.
  #: (ptr, word) -> value
  def rb_usascii_str_new(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(bytes, len, ENC_USASCII)
  end

  #: (ptr, word) -> value
  def rb_usascii_str_new_static(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(bytes, len, ENC_USASCII)
  end

  #: (ptr) -> value
  def rb_usascii_str_new_cstr(text)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(text, zr_cstr_len(text), ENC_USASCII)
  end

  # rb_str_buf_new: an empty binary String with room for `capa` bytes.
  #: (word) -> value
  def rb_str_buf_new(capa)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_memory(capa)
    s = zr_capi_str(Machine.bytes(""), 0, ENC_BINARY)
    zr_str_reserve(s, capa)
    s
  end

  # rb_str_cat: appends `len` bytes to `str`, whatever their encoding.
  #: (value, ptr, word) -> value
  def rb_str_cat(str, bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_cat(str, bytes, len)
  end

  #: (value, ptr) -> value
  def rb_str_cat_cstr(str, text)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_cat(str, text, zr_cstr_len(text))
  end

  # The bytes can be some of `str`, whose buffer can move here.
  #: (value, ptr, word) -> value
  def zr_capi_str_cat(str, bytes, len)
    return str if len == 0
    zr_capi_str_size(len)
    from = -1
    if bytes >= RString[str].ptr && bytes <= RString[str].ptr + RString[str].len
      from = Machine.word(bytes - RString[str].ptr)
    end
    zr_capi_str_modify(str)
    n = RString[str].len + len
    zr_capi_str_room(str, n)
    if from >= 0
      bytes = RString[str].ptr + from
    end
    zr_memcpy(RString[str].ptr + RString[str].len, bytes, len)
    RString[str].len = n
    Machine.store8(RString[str].ptr + n, 0, Machine.i8(0))
    zr_str_modified(str)
    str
  end

  # zr_str_reserve, with ruby's NoMemoryError in the C that asked.
  #: (value, word) -> void
  def zr_capi_str_room(str, n)
    if !zr_str_room_p(str, n)
      zr_c_result(zr_no_memory())
    end
  end

  # rb_str_modify: raises FrozenError if `str` is frozen. C writes the
  # bytes after it, so the String's scan results go.
  #: (value) -> void
  def rb_str_modify(str)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_modify(str)
  end

  #: (value) -> void
  def zr_capi_str_modify(str)
    if zr_modify_frozen_p(str)
      zr_c_result(zr_frozen_error(str))
    end
    zr_str_modified(str)
  end

  # rb_str_resize: sets the length of `str` to `len`, keeping its first
  # bytes and NUL-ending it.
  #: (value, word) -> value
  def rb_str_resize(str, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_size(len)
    zr_capi_str_modify(str)
    if len > RString[str].len
      zr_capi_str_room(str, len)
      Libc.memset(RString[str].ptr + RString[str].len, Machine.i32(0), len - RString[str].len)
    end
    RString[str].len = len
    Machine.store8(RString[str].ptr + len, 0, Machine.i8(0))
    str
  end

  # rb_str_set_len: the length after C wrote the bytes, within the room
  # the String has.
  #: (value, word) -> void
  def rb_str_set_len(str, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_modify(str)
    RString[str].len = len
    Machine.store8(RString[str].ptr + len, 0, Machine.i8(0))
  end

  # rb_string_value (StringValue): the String at `*at`, or the String that
  # its to_str gives, which it also stores at `at`.
  #: (ptr) -> value
  def rb_string_value(at)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_string_at(at)
  end

  # rb_string_value_ptr (StringValuePtr): the bytes of that String.
  #: (ptr) -> ptr
  def rb_string_value_ptr(at)
    Machine.gates_enter
    zr_c_entered()
    RString[zr_capi_string_at(at)].ptr
  end

  # rb_string_value_cstr (StringValueCStr): the bytes, which are a C
  # string: ArgumentError if they hold a NUL, in UTF-16 and UTF-32 a NUL
  # character.
  #: (ptr) -> ptr
  def rb_string_value_cstr(at)
    Machine.gates_enter
    zr_c_entered()
    s = zr_capi_string_at(at)
    unit = zr_capi_enc_min_len(zr_str_encoding_index(s))
    if unit > 1
      i = 0
      while i + unit <= RString[s].len
        p = RString[s].ptr + i
        c = unit == 2 ? Machine.u8(Machine.load8(p, 0)) | Machine.u8(Machine.load8(p, 1)) : Machine.u32(Machine.load32(p, 0))
        if c == 0
          zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("string contains null char"), 25)
        end
        i += unit
      end
    elsif Libc.memchr(RString[s].ptr, Machine.i32(0), RString[s].len) != 0
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("string contains null byte"), 25)
    end
    RString[s].ptr
  end

  #: (ptr) -> value
  def zr_capi_string_at(at)
    s = zr_c_result(zr_str_operand(Machine.value(Machine.load64(at, 0))))
    unit = zr_capi_enc_min_len(zr_str_encoding_index(s))
    if unit > 1
      s = zr_capi_wide_end(s, unit - 1)
    end
    Machine.store64(at, 0, Machine.word(s))
    s
  end

  # `s` with `more` NULs after the one that ends the text of each String:
  # C reads a text in UTF-16 or UTF-32 up to a NUL as wide as its
  # characters (rb_str_fill_terminator). The bytes of a frozen String can be
  # other Strings' too, so one with no room gives a copy.
  #: (value, word) -> value
  def zr_capi_wide_end(s, more)
    n = RString[s].len + more
    if zr_frozen_p(s) && RString[s].capa < n
      copy = zr_str_exact_copy(zr_str_new(RString[s].ptr, RString[s].len), s)
      RBasic[copy].klass = zr_str_class(s)
      zr_capi_str_room(copy, n)
      RBasic[copy].flags = RBasic[copy].flags | FL_FREEZE
      s = copy
    else
      zr_capi_str_room(s, n)
    end
    Libc.memset(RString[s].ptr + RString[s].len, Machine.i32(0), more + 1)
    s
  end

  # rb_check_string_type: `v` as a String through to_str, or nil.
  #: (value) -> value
  def rb_check_string_type(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_STRING), Machine.id(:try_convert), v)
  end

  # rb_str_dup: a new String of `str`'s class with its bytes and
  # encoding, which does not call initialize_copy.
  #: (value) -> value
  def rb_str_dup(str)
    Machine.gates_enter
    zr_c_entered()
    copy = zr_str_copy_encoding(zr_str_new(RString[str].ptr, RString[str].len), str)
    RBasic[copy].klass = zr_real_class(str)
    copy
  end

  # rb_str_replace: replaces `str`'s bytes and encoding with `other`'s.
  #: (value, value) -> value
  def rb_str_replace(str, other)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_str_replace(str, zr_c_result(zr_str_operand(other))))
  end

  # rb_str_substr: `str[beg, len]` by characters, or nil.
  #: (value, word, word) -> value
  def rb_str_substr(str, beg, len)
    Machine.gates_enter
    zr_c_entered()
    # Both Integers come first: a word in `args` roots nothing.
    from = zr_int_from_word(beg)
    count = zr_int_from_word(len)
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(from))
    Machine.store64(args, 8, Machine.word(count))
    zr_c_result(zr_core_send(str, Machine.id(:[]), 2, args))
  end

  # rb_str_intern: the Symbol of a String.
  #: (value) -> value
  def rb_str_intern(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(str, Machine.id(:to_sym), 0, Machine.ptr(0)))
  end

  # rb_sym2str: the frozen name of a Symbol.
  #: (value) -> value
  def rb_sym2str(sym)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(sym, Machine.id(:name), 0, Machine.ptr(0)))
  end

  # rb_str_encode: `str.encode(to, **opts)`. The flags of a C caller
  # that gives no options are the default ones.
  #: (value, value, i32, value) -> value
  def rb_str_encode(str, to, ecflags, ecopts)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(to))
    if ecopts == QNIL
      return zr_c_result(zr_core_send(str, Machine.id(:encode), 1, args))
    end
    Machine.store64(args, 8, Machine.word(ecopts))
    zr_c_result(zr_capi_send_kw(str, Machine.id(:encode), 2, args))
  end

  # rb_str_concat: `str << obj`, a String or a codepoint.
  #: (value, value) -> value
  def rb_str_concat(str, obj)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(str, Machine.id(:<<), obj)
  end

  # rb_str_split: `str.split(sep)` with a C string separator.
  #: (value, ptr) -> value
  def rb_str_split(str, sep)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(str, Machine.id(:split), zr_str_new(sep, zr_cstr_len(sep)))
  end

  # rb_enc_str_buf_cat: appends `len` bytes at `bytes` in `enc`, as
  # rb_enc_cr_str_buf_cat joins two encodings.
  #: (value, ptr, word, ptr) -> value
  def rb_enc_str_buf_cat(str, bytes, len, enc)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_str_append(str, zr_capi_str(bytes, len, zr_capi_enc_index(enc))))
  end

  # rb_str_conv_enc: `str` from `from` (its own encoding for NULL) to
  # `to`, or `str` itself when it needs no conversion or cannot have one.
  #: (value, ptr, ptr) -> value
  def rb_str_conv_enc(str, from, to)
    Machine.gates_enter
    zr_c_entered()
    if to == 0
      return str
    end
    zr_capi_str_conv(str, from == 0 ? zr_str_encoding_index(str) : zr_capi_enc_index(from), zr_capi_enc_index(to))
  end

  # rb_str_encode_ospath: a path as the OS takes it. On an OS that takes
  # UTF-8 (zr_os_ospath_utf8), a path in another encoding, not binary,
  # is converted.
  #: (value) -> value
  def rb_str_encode_ospath(path)
    Machine.gates_enter
    zr_c_entered()
    source = zr_str_encoding_index(path)
    if zr_os_ospath_utf8() == 0 || source == ENC_BINARY || source == ENC_UTF8
      return path
    end
    zr_capi_str_conv(path, source, ENC_UTF8)
  end

  # `str` from the encoding index `source` to `target` (rb_str_conv_enc).
  #: (value, word, word) -> value
  def zr_capi_str_conv(str, source, target)
    if source == target
      return str
    end
    if (zr_enc_ascii_compat_p(target) && zr_enc_ascii_compat_p(source) && zr_str_ascii_bytes_p(str)) || target == ENC_BINARY
      if zr_str_encoding_index(str) == target
        return str
      end
      return zr_str_set_index(zr_str_copy_encoding(zr_str_new(RString[str].ptr, RString[str].len), str), target)
    end
    args = Machine.roots(2)
    Machine.store64(args, 0, Machine.word(zr_capi_encoding_object(target)))
    Machine.store64(args, 8, Machine.word(zr_capi_encoding_object(source)))
    converted = zr_core_send(str, Machine.id(:encode), 2, args)
    if converted == QUNDEF
      # Some error: the String as it was, as CRuby gives it.
      Task[zr_task()].pending = Machine.value(QNIL)
      return str
    end
    converted
  end

  # rb_external_str_new_with_enc and rb_external_str_new, with its _cstr
  # form: bytes read from outside, in `enc` or in Encoding.default_external.
  #: (ptr, word, ptr) -> value
  def rb_external_str_new_with_enc(bytes, len, enc) = zr_capi_external_str(bytes, len, zr_capi_enc_index(enc))

  #: (ptr, word) -> value
  def rb_external_str_new(bytes, len) = zr_capi_external_str(bytes, len, zr_capi_find_index(Machine.bytes("external\0")))

  #: (ptr) -> value
  def rb_external_str_new_cstr(text)
    rb_external_str_new(text, zr_cstr_len(text))
  end

  # The String of those bytes in the encoding `index`, or in
  # Encoding.default_internal when there is one and it can take them.
  #: (ptr, word, word) -> value
  def zr_capi_external_str(bytes, len, index)
    if bytes == 0
      return zr_capi_str(bytes, len, index)
    end
    ascii = zr_bytes_ascii_only_p(bytes, len)
    if index == ENC_BINARY || (index == ENC_USASCII && !ascii)
      return zr_capi_str(bytes, len, ENC_BINARY)
    end
    internal = zr_c_result(zr_core_send(zr_core_class(Machine.id(:Encoding)), Machine.id(:default_internal), 0, Machine.ptr(0)))
    if internal == QNIL
      return zr_capi_str(bytes, len, index)
    end
    inner = zr_fix2long(zr_c_result(zr_core_send(internal, Machine.id(:index), 0, Machine.ptr(0))))
    if inner == index
      return zr_capi_str(bytes, len, index)
    end
    if index == ENC_USASCII || (zr_enc_ascii_compat_p(index) && ascii)
      return zr_capi_str(bytes, len, inner)
    end
    s = zr_capi_str(bytes, len, index)
    args = Machine.slot(8)
    Machine.store64(args, 0, Machine.word(internal))
    converted = zr_core_send(s, Machine.id(:encode), 1, args)
    if converted == QUNDEF
      Task[zr_task()].pending = Machine.value(QNIL)
      return s
    end
    converted
  end

  # rb_str_new_frozen: `str` when it is frozen, else a frozen copy.
  #: (value) -> value
  def rb_str_new_frozen(str)
    Machine.gates_enter
    zr_c_entered()
    zr_str_frozen_copy(str)
  end

  # rb_str_no_gvl_safe_acquire: a String whose bytes stay where they are
  # while C works without the GVL: `orig` when it is frozen, else a
  # frozen copy, which rb_str_no_gvl_safe_release lets go.
  #: (value) -> value
  def rb_str_no_gvl_safe_acquire(orig)
    Machine.gates_enter
    zr_c_entered()
    zr_str_frozen_copy(orig)
  end

  #: (value, value) -> void
  def rb_str_no_gvl_safe_release(orig, tmp)
    Machine.gates_enter
    zr_c_entered()
  end

  # rb_str_freeze: freezes `str` and returns it.
  #: (value) -> value
  def rb_str_freeze(str)
    Machine.gates_enter
    zr_c_entered()
    zr_obj_freeze(str, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL))
  end

  # rb_str_append and rb_str_buf_append: `str << other` for a String,
  # with the encodings that `<<` checks. The first also takes what to_str
  # gives.
  #: (value, value) -> value
  def rb_str_append(str, other)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(str, Machine.id(:<<), zr_c_result(zr_str_operand(other)))
  end

  #: (value, value) -> value
  def rb_str_buf_append(str, other)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(str, Machine.id(:<<), other)
  end

  # rb_str_plus: `a + b`, a new String.
  #: (value, value) -> value
  def rb_str_plus(a, b)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(a, Machine.id(:+), b)
  end

  # rb_str_dump: `str.dump`.
  #: (value) -> value
  def rb_str_dump(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(str, Machine.id(:dump), 0, Machine.ptr(0)))
  end

  # rb_str_times: `str * times`, a new String.
  #: (value, value) -> value
  def rb_str_times(str, times)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(str, Machine.id(:*), times)
  end

  # rb_str_cmp: -1, 0 or 1, as `a <=> b` orders two Strings.
  #: (value, value) -> i32
  def rb_str_cmp(a, b)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(zr_fix2long(zr_capi_call1(a, Machine.id(:<=>), b)))
  end

  # rb_str_export_to_enc: `str` in the encoding `enc`.
  #: (value, ptr) -> value
  def rb_str_export_to_enc(str, enc)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(str, Machine.id(:encode), zr_capi_encoding_object(zr_capi_enc_index(enc)))
  end

  # rbimpl_enc_str_coderange_scan: the scan that the header's inline
  # rb_enc_str_coderange makes when the coderange is not known yet.
  #: (value) -> i32
  def rbimpl_enc_str_coderange_scan(str)
    rb_enc_str_coderange(str)
  end

  # rb_enc_str_coderange: the coderange of `str` (ENC_CODERANGE_7BIT,
  # _VALID or _BROKEN), which this scans for when it is not known yet.
  #: (value) -> i32
  def rb_enc_str_coderange(str)
    Machine.gates_enter
    zr_c_entered()
    zr_str_ascii_bytes_p(str)
    cr = RBasic[str].flags & FL_CR_MASK
    if cr == 0
      valid = zr_c_result(zr_core_send(str, Machine.id(:valid_encoding?), 0, Machine.ptr(0)))
      cr = valid == QTRUE ? FL_CR_VALID : FL_CR_BROKEN
      zr_str_set_coderange(str, cr)
    end
    Machine.i32(cr)
  end

  # rb_enc_strlen: the characters of the bytes from `p` to `e` in `enc`;
  # a byte that starts no character counts as one, as String#length
  # counts it.
  #: (ptr, ptr, ptr) -> word
  def rb_enc_strlen(p, e, enc)
    Machine.gates_enter
    zr_c_entered()
    s = zr_str_new_at(p, e - p, zr_capi_enc_index(enc))
    zr_fix2long(zr_c_result(zr_core_send(s, Machine.id(:length), 0, Machine.ptr(0))))
  end

  # rb_enc_codepoint_len: the codepoint of the character at `p` in `enc`,
  # and its length in bytes into `*len` (when `len` is not NULL). Raises
  # ArgumentError for no bytes or for bytes that are not a character.
  #: (ptr, ptr, ptr, ptr) -> word
  def rb_enc_codepoint_len(p, e, len, enc)
    Machine.gates_enter
    zr_c_entered()
    s = zr_str_new_at(p, e > p ? e - p : 0, zr_capi_enc_index(enc))
    first = zr_capi_call1(s, Machine.id(:[]), zr_fix(0))
    if first == QNIL
      first = s
    end
    code = zr_c_result(zr_core_send(first, Machine.id(:ord), 0, Machine.ptr(0)))
    if len != 0
      Machine.store32(len, 0, Machine.i32(RString[first].len))
    end
    zr_capi_long(code)
  end

  # rb_fix2str: `fix.to_s(base)`.
  #: (value, i32) -> value
  def rb_fix2str(fix, base)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(fix, Machine.id(:to_s), zr_fix(Machine.sword(base)))
  end

  # rb_cstr2inum: rb_cstr_to_inum, strict for base 0.
  #: (ptr, i32) -> value
  def rb_cstr2inum(text, base)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_cstr_to_inum(text, Machine.sword(base), Machine.sword(base) == 0)
  end

  # rb_sym_to_s: `sym.to_s`, a new String.
  #: (value) -> value
  def rb_sym_to_s(sym)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(sym, Machine.id(:to_s), 0, Machine.ptr(0)))
  end

  # rb_str_subseq: the `len` bytes of `str` from byte `beg`, in its
  # encoding.
  #: (value, word, word) -> value
  def rb_str_subseq(str, beg, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_size(len)
    args = Machine.roots(2)
    Machine.store64(args, 0, Machine.word(zr_int_from_word(beg)))
    Machine.store64(args, 8, Machine.word(zr_int_from_word(len)))
    zr_c_result(zr_core_send(str, Machine.id(:byteslice), 2, args))
  end

  # rb_filesystem_str_new and its _cstr form: in the filesystem encoding.
  #: (ptr, word) -> value
  def rb_filesystem_str_new(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_found(bytes, len, Machine.bytes("filesystem"), 10)
  end

  #: (ptr) -> value
  def rb_filesystem_str_new_cstr(text)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_found(text, zr_cstr_len(text), Machine.bytes("filesystem"), 10)
  end

  # rb_locale_str_new and its _cstr form: in the locale encoding.
  #: (ptr, word) -> value
  def rb_locale_str_new(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_found(bytes, len, Machine.bytes("locale"), 6)
  end

  #: (ptr) -> value
  def rb_locale_str_new_cstr(text)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_found(text, zr_cstr_len(text), Machine.bytes("locale"), 6)
  end

  # A String of `len` bytes at `bytes` in the encoding that
  # Encoding.find gives for the `n`-byte name at `name`.
  #: (ptr, word, ptr, word) -> value
  def zr_capi_str_found(bytes, len, name, n)
    arg = Machine.roots(1)
    Machine.store64(arg, 0, Machine.word(zr_str_new(name, n)))
    enc = zr_c_result(zr_core_send(zr_core_class(Machine.id(:Encoding)), Machine.id(:find), 1, arg))
    zr_capi_str(bytes, len, zr_fix2long(zr_c_result(zr_core_send(enc, Machine.id(:index), 0, Machine.ptr(0)))))
  end

  # rb_str_inspect: String#inspect of `str`.
  #: (value) -> value
  def rb_str_inspect(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(str, Machine.id(:inspect), 0, Machine.ptr(0)))
  end

  # rb_str_resurrect: a new, unfrozen String with `str`'s bytes and
  # encoding, as a literal's copy is.
  #: (value) -> value
  def rb_str_resurrect(str)
    Machine.gates_enter
    zr_c_entered()
    zr_str_copy_encoding(zr_str_new(RString[str].ptr, RString[str].len), str)
  end

  # rb_str_locktmp and rb_str_unlocktmp: lock `str` against changes
  # while C holds its bytes, and let it go.
  #: (value) -> value
  def rb_str_locktmp(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_str_locktmp_m(str))
  end

  #: (value) -> value
  def rb_str_unlocktmp(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_str_unlocktmp_m(str))
  end

  # rb_interned_str and its _cstr form: the frozen, deduplicated String of
  # the bytes, in US-ASCII, or in BINARY when they are not ASCII.
  #: (ptr, word) -> value
  def rb_interned_str(bytes, len)
    Machine.gates_enter
    zr_c_entered()
    index = bytes == 0 || zr_bytes_ascii_only_p(bytes, len) ? ENC_USASCII : ENC_BINARY
    zr_str_intern(zr_capi_str(bytes, len, index))
  end

  #: (ptr) -> value
  def rb_interned_str_cstr(text)
    rb_interned_str(text, zr_cstr_len(text))
  end

  # rb_cstr_to_dbl: the Float that the C string `text` writes; with
  # `badcheck`, text that is not one raises as Float() does, else it reads
  # as String#to_f does.
  #: (ptr, i32) -> f64
  def rb_cstr_to_dbl(text, badcheck)
    Machine.gates_enter
    zr_c_entered()
    str = zr_str_new(text, zr_cstr_len(text))
    f = Machine.value(QNIL)
    if Machine.sword(badcheck) != 0
      f = zr_capi_call1(zr_global(G_KERNEL), Machine.id(:Float), str)
    else
      f = zr_c_result(zr_core_send(str, Machine.id(:to_f), 0, Machine.ptr(0)))
    end
    zr_float_value(f)
  end

  # ruby_strtod: C's strtod, which sets `*end` past the number it read.
  #: (ptr, ptr) -> f64
  def ruby_strtod(text, stop)
    Machine.gates_enter
    zr_c_entered()
    Libc.strtod(text, stop)
  end

  # rb_int_parse_cstr: the Integer that the `len` bytes at `str` (to the
  # NUL for a negative `len`) start with, or nil; the first byte that it
  # did not take goes to `*endp`, and the count of bytes before the
  # number and of its digits to `*ndigits`. With no `endp`, text after
  # the number gives nil. Integer.parse_cstr follows ruby's C.
  #: (ptr, word, ptr, ptr, i32, i32) -> value
  def rb_int_parse_cstr(str, len, endp, ndigits, base, flags)
    Machine.gates_enter
    zr_c_entered()
    if Machine.word(str) == 0
      if Machine.word(endp) != 0
        Machine.store64(endp, 0, 0)
      end
      if Machine.word(ndigits) != 0
        Machine.store64(ndigits, 0, 0)
      end
      return Machine.value(QNIL)
    end
    n = Machine.sword(len)
    args = Machine.roots(5)
    Machine.store64(args, 0, Machine.word(zr_capi_unsigned(Machine.word(str))))
    Machine.store64(args, 8, Machine.word(zr_fix(n < 0 ? 0 - 1 : n)))
    Machine.store64(args, 16, Machine.word(zr_fix(Machine.sword(base))))
    Machine.store64(args, 24, Machine.word(zr_fix(Machine.sword(flags))))
    Machine.store64(args, 32, Machine.word(zr_bool(Machine.word(endp) == 0)))
    found = zr_c_result(zr_core_send(zr_global(G_INTEGER), Machine.id(:parse_cstr), 5, args))
    if Machine.word(endp) != 0
      Machine.store64(endp, 0, Machine.word(str) + zr_fix2long(zr_ary_at(found, 1)))
    end
    if Machine.word(ndigits) != 0
      Machine.store64(ndigits, 0, zr_fix2long(zr_ary_at(found, 2)))
    end
    zr_ary_at(found, 0)
  end

  # rb_cstr_to_inum: the Integer that the C string `text` writes in
  # `base`.
  #: (ptr, i32, i32) -> value
  def rb_cstr_to_inum(text, base, badcheck)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_cstr_to_inum(text, Machine.sword(base), Machine.sword(badcheck) != 0)
  end

  # rb_str_to_inum: the same for the String `str`.
  #: (value, i32, i32) -> value
  def rb_str_to_inum(str, base, badcheck)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_to_inum(str, Machine.sword(base), Machine.sword(badcheck) != 0)
  end

  # A C string takes no prefix for base 0, which is 10.
  #: (ptr, word, bool) -> value
  def zr_capi_cstr_to_inum(text, base, badcheck)
    zr_capi_str_to_inum(zr_str_new(text, zr_cstr_len(text)), base == 0 ? 10 : base, badcheck)
  end

  # With `badcheck`, text that is not one whole number raises, as in
  # Integer(str, base). Without it, `str` can go on after the number, as
  # in str.to_i(base). A base of 0 or -1 is that of the number's prefix,
  # such as 0x, or 10, and one below is for a number with no prefix.
  #: (value, word, bool) -> value
  def zr_capi_str_to_inum(str, base, badcheck)
    text = zr_c_result(zr_str_operand(str))
    if badcheck
      args = Machine.slot(16)
      Machine.store64(args, 0, Machine.word(text))
      Machine.store64(args, 8, Machine.word(zr_fix(base)))
      return zr_c_result(zr_core_send(zr_global(G_KERNEL), Machine.id(:Integer), 2, args))
    end
    if base < 0 && base >= -36
      zr_capi_ascii_text(text)
      return zr_c_result(zr_str_to_int(text, zr_fix(base == -1 ? -10 : base)))
    end
    zr_capi_call1(text, Machine.id(:to_i), zr_fix(base < 0 ? 0 - base : base))
  end

  # rb_str_equal: String#== of `a` and `b`, as Qtrue or Qfalse.
  #: (value, value) -> value
  def rb_str_equal(a, b)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(a, Machine.id(:==), b)
  end

  # rb_str_hash: the hash code of `str`, which String#hash gives as an
  # Integer.
  #: (value) -> word
  def rb_str_hash(str)
    Machine.gates_enter
    zr_c_entered()
    zr_fix2long(zr_value_hash(str))
  end

  # rb_memhash: the hash of the `len` bytes at `ptr`, as a String of
  # those bytes hashes.
  #: (ptr, word) -> word
  def rb_memhash(ptr, len)
    Machine.gates_enter
    zr_c_entered()
    zr_fix2long(zr_hash_of_code(zr_bytes_code(ptr, len)))
  end

  # rb_str_format: `format(fmt, *argv)` of the `argc` values at `argv`.
  #: (i32, ptr, value) -> value
  def rb_str_format(argc, argv, fmt)
    Machine.gates_enter
    zr_c_entered()
    n = Machine.sword(argc)
    args = zr_ary_new(n)
    i = 0
    while i < n
      zr_ary_push(args, Machine.value(Machine.load64(argv + (i * 8), 0)))
      i += 1
    end
    zr_capi_call1(fmt, Machine.id(:%), args)
  end

  # rb_str_hash_cmp: 0 when `a` and `b` are the same key of a Hash (the
  # same bytes, and comparable encodings), else 1.
  #: (value, value) -> i32
  def rb_str_hash_cmp(a, b)
    Machine.gates_enter
    zr_c_entered()
    same = zr_bytes_eq(RString[a].ptr, RString[a].len, RString[b].ptr, RString[b].len) && zr_str_comparable(a, b)
    Machine.i32(same ? 0 : 1)
  end

  # rb_str_update: `str[beg, len] = val`.
  #: (value, word, word, value) -> void
  def rb_str_update(str, beg, len, val)
    Machine.gates_enter
    zr_c_entered()
    from = zr_int_from_word(beg)
    count = zr_int_from_word(len)
    args = Machine.slot(24)
    Machine.store64(args, 0, Machine.word(from))
    Machine.store64(args, 8, Machine.word(count))
    Machine.store64(args, 16, Machine.word(val))
    zr_c_result(zr_core_send(str, Machine.id(:[]=), 3, args))
  end

  # rb_str_strlen and rb_str_length: the characters of `str`, as a long
  # and as an Integer.
  #: (value) -> word
  def rb_str_strlen(str)
    Machine.gates_enter
    zr_c_entered()
    zr_fix2long(zr_c_result(zr_core_send(str, Machine.id(:length), 0, Machine.ptr(0))))
  end

  #: (value) -> value
  def rb_str_length(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(str, Machine.id(:length), 0, Machine.ptr(0)))
  end

  # rb_str_to_str: `obj` as a String, through `to_str`.
  #: (value) -> value
  def rb_str_to_str(obj)
    Machine.gates_enter
    zr_c_entered()
    v = zr_capi_check_convert(obj, T_STRING, Machine.bytes("String"), 6, Machine.id(:to_str))
    if v == QNIL
      return zr_capi_convert(obj, Machine.bytes("String"), 6, Machine.id(:to_str), true)
    end
    v
  end

  # rb_str_capacity: the bytes that `str` holds before it grows.
  #: (value) -> word
  def rb_str_capacity(str)
    Machine.gates_enter
    zr_c_entered()
    zr_str_shared_p(str) ? RString[str].len : RString[str].capa
  end

  # rb_str_modify_expand: makes `str` changeable, with room for `expand`
  # bytes past its length.
  #: (value, word) -> void
  def rb_str_modify_expand(str, expand)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_modify(str)
    if expand < 0
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("negative expanding string size"), 30)
    end
    if expand > 9223372036854775806 - RString[str].len
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("string size too big"), 19)
    end
    zr_capi_str_room(str, RString[str].len + expand)
  end

  # rb_str_tmp_new: a binary String of `len` bytes that C fills.
  #: (word) -> value
  def rb_str_tmp_new(len)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str(Machine.ptr(0), len, ENC_BINARY)
  end

  # rb_str_to_dbl: the Float that `str` reads as: a strict read
  # (`Float(str)`) when `badcheck` is not 0, else String#to_f.
  #: (value, i32) -> f64
  def rb_str_to_dbl(str, badcheck)
    Machine.gates_enter
    zr_c_entered()
    if Machine.sword(badcheck) != 0
      return zr_float_value(zr_capi_call1(zr_global(G_KERNEL), Machine.id(:Float), str))
    end
    zr_float_value(zr_c_result(zr_core_send(str, Machine.id(:to_f), 0, Machine.ptr(0))))
  end

  # rb_str2inum: rb_str_to_inum, strict for base 0.
  #: (value, i32) -> value
  def rb_str2inum(str, base)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_to_inum(str, Machine.sword(base), Machine.sword(base) == 0)
  end

  # rb_must_asciicompat: Encoding::CompatibilityError for text whose
  # encoding is not ASCII-compatible, and TypeError for no text.
  #: (value) -> void
  def rb_must_asciicompat(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_ascii_text(obj)
  end

  #: (value) -> void
  def zr_capi_ascii_text(obj)
    index = zr_capi_obj_enc_index(obj)
    if index < 0
      zr_c_raise(zr_global(G_TYPE_ERROR), Machine.bytes("not encoding capable object"), 27)
    end
    if !zr_enc_ascii_compat_p(index)
      zr_c_result(zr_ascii_incompatible(zr_str_new_at(Machine.bytes(""), 0, index)))
    end
  end

  # rb_memsearch: where the `m` bytes at `x` first are in the `n` bytes at
  # `y`, or -1.
  #: (ptr, word, ptr, word, ptr) -> word
  def rb_memsearch(x, m, y, n, enc)
    Machine.gates_enter
    zr_c_entered()
    at = 0
    while at + m <= n
      if zr_bytes_eq(y + at, m, x, m)
        return at
      end
      at += 1
    end
    0 - 1
  end

  # rb_str_free: frees nothing; the collector frees a String.
  #: (value) -> void
  def rb_str_free(str)
    Machine.gates_enter
    zr_c_entered()
  end

  # rb_uv_to_utf8: the UTF-8 bytes of the code point `uv` at `buf`, and
  # their count.
  #: (ptr, word) -> i32
  def rb_uv_to_utf8(buf, uv)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(zr_capi_onig_write(RbEncoding[zr_capi_encoding(ENC_UTF8)].onig, uv, buf))
  end

  # rb_str_new_shared: a new String with the bytes of `str` (CRuby shares
  # its buffer; zr copies it).
  #: (value) -> value
  def rb_str_new_shared(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(str, Machine.id(:dup), 0, Machine.ptr(0)))
  end

  # rb_str_to_interned_str: the frozen, deduplicated String of `str`
  # (`-str`).
  #: (value) -> value
  def rb_str_to_interned_str(str)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(str, Machine.id(:-@), 0, Machine.ptr(0)))
  end

  # rb_str_buf_cat_ascii: appends the ASCII C string `text`, as characters
  # of `str`'s encoding: in an encoding that is not ASCII compatible
  # (UTF-16), each byte becomes that encoding's character.
  #: (value, ptr) -> value
  def rb_str_buf_cat_ascii(str, text)
    Machine.gates_enter
    zr_c_entered()
    index = zr_str_encoding_index(str)
    ascii = zr_capi_str(text, zr_cstr_len(text), ENC_USASCII)
    enc = zr_capi_encoding_object(index)
    if zr_c_result(zr_core_send(enc, Machine.id(:ascii_compatible?), 0, Machine.ptr(0))) != QTRUE
      ascii = zr_capi_call1(ascii, Machine.id(:encode), enc)
    end
    zr_capi_call1(str, Machine.id(:<<), ascii)
  end

  #: (value) -> value
  def rb_str_succ(str) = zr_capi_call0(str, Machine.id(:succ))

  # rb_str_scrub: `str.scrub(repl)` with the C method's block, or nil when
  # `str` is not broken.
  #: (value, value) -> value
  def rb_str_scrub(str, repl)
    Machine.gates_enter
    zr_c_entered()
    whole = zr_capi_call0(str, Machine.id(:valid_encoding?))
    text = zr_capi_call_blk(str, Machine.id(:scrub), Machine.i32(1), zr_capi_one(repl))
    whole == QTRUE ? Machine.value(QNIL) : text
  end

  # rb_str_shared_replace: `str.replace(other)`. CRuby gives the buffer of
  # `other` to `str`, so C does not read `other` after it.
  #: (value, value) -> void
  def rb_str_shared_replace(str, other)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(str, Machine.id(:replace), other)
  end

  # rb_str_export and rb_str_export_locale: `str` in the default external
  # encoding and in the locale's, or as it is when it cannot be.
  #: (value) -> value
  def rb_str_export(str) = zr_capi_str_conv(str, zr_str_encoding_index(str), zr_capi_find_index(Machine.bytes("external\0")))

  #: (value) -> value
  def rb_str_export_locale(str) = zr_capi_str_conv(str, zr_str_encoding_index(str), zr_capi_find_index(Machine.bytes("locale\0")))

  # rb_str_new_with_class: a String of the `len` bytes at `bytes`, with the
  # class and the encoding of the String `like`.
  #: (value, ptr, word) -> value
  def rb_str_new_with_class(like, bytes, len)
    Machine.gates_enter
    zr_c_entered()
    s = zr_capi_str(bytes, len, zr_str_encoding_index(like))
    RBasic[s].klass = zr_real_class(like)
    s
  end

  # rb_str_drop_bytes: takes the first `n` bytes off `str`.
  #: (value, word) -> value
  def rb_str_drop_bytes(str, n)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_modify(str)
    n = 0 if n < 0
    n = RString[str].len if n > RString[str].len
    len = RString[str].len - n
    Libc.memmove(RString[str].ptr, RString[str].ptr + n, len + 1)
    RString[str].len = len
    str
  end

  # rb_str_offset: the byte where the character `pos` of `str` starts, or
  # the length when it has none.
  #: (value, word) -> word
  def rb_str_offset(str, pos)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_offset(str, pos)
  end

  #: (value, word) -> word
  def zr_capi_str_offset(str, pos)
    if pos < 0
      return zr_str_single_byte_p(str) ? pos : 0
    end
    RString[zr_capi_call2(str, Machine.id(:[]), zr_fix(0), zr_int_from_word(pos))].len
  end

  # rb_str_sublen: how many characters start in the first `pos` bytes.
  #: (value, word) -> word
  def rb_str_sublen(str, pos)
    Machine.gates_enter
    zr_c_entered()
    if pos < 0 || zr_str_single_byte_p(str)
      return pos
    end
    n = pos < RString[str].len ? pos : RString[str].len
    zr_fix2long(zr_capi_call0(zr_str_new_at(RString[str].ptr, n, zr_str_encoding_index(str)), Machine.id(:length)))
  end

  # rb_str_subpos: the address of `str[beg, *lenp]`, whose length in bytes
  # goes to `*lenp`, or NULL when `str` has no such part.
  #: (value, word, ptr) -> ptr
  def rb_str_subpos(str, beg, lenp)
    Machine.gates_enter
    zr_c_entered()
    part = zr_capi_call2(str, Machine.id(:[]), zr_int_from_word(beg), zr_int_from_word(Machine.load64(lenp, 0)))
    if part == QNIL
      return Machine.ptr(0)
    end
    first = beg < 0 ? beg + zr_fix2long(zr_capi_call0(str, Machine.id(:length))) : beg
    Machine.store64(lenp, 0, RString[part].len)
    RString[str].ptr + zr_capi_str_offset(str, first)
  end

  # rb_str_ellipsize: `str`, or when it has more than `len` characters, its
  # first ones with "..." after them, `len` in all.
  #: (value, word) -> value
  def rb_str_ellipsize(str, len)
    Machine.gates_enter
    zr_c_entered()
    if len < 0
      zr_capi_raise_of(zr_core_class(Machine.id(:IndexError)), Machine.bytes("negative length %ld\0"), len, 0)
    end
    if zr_fix2long(zr_capi_call0(str, Machine.id(:length))) <= len
      return str
    end
    index = zr_str_encoding_index(str)
    dots = zr_capi_str(Machine.bytes("..."), len < 3 ? len : 3, ENC_USASCII)
    if zr_enc_ascii_compat_p(index)
      zr_str_set_index(dots, index)
    else
      dots = zr_capi_call1(dots, Machine.id(:encode), zr_capi_encoding_object(index))
    end
    if len <= 3
      return dots
    end
    zr_capi_call1(zr_capi_call2(str, Machine.id(:[]), zr_fix(0), zr_fix(len - 3)), Machine.id(:<<), dots)
  end

  # rb_str_comparable: whether the encodings of `a` and `b` are the same, or
  # fit each other as the text of one is ASCII.
  #: (value, value) -> i32
  def rb_str_comparable(a, b)
    Machine.gates_enter
    zr_c_entered()
    fits = zr_str_comparable(a, b) || (zr_str_ascii_only(a) && zr_enc_ascii_compat_p(zr_str_encoding_index(b))) ||
      (zr_str_ascii_only(b) && zr_enc_ascii_compat_p(zr_str_encoding_index(a)))
    fits ? Machine.i32(1) : Machine.i32(0)
  end

  #: (value) -> i32
  def rb_enc_str_asciionly_p(str) = zr_str_ascii_only(str) ? Machine.i32(1) : Machine.i32(0)
end
