module Zr::Kern
  # Strings: a length, a pointer to the bytes, and a capacity, in the
  # order of CRuby's heap RString, so a C extension's inline
  # RSTRING_LEN and RSTRING_PTR read them.
  class RString < Layout
    attr_reader :basic #: RBasic
    attr_accessor :len #: word
    attr_accessor :ptr #: ptr
    attr_accessor :capa #: word
  end

  # A String whose bytes are in its own cell, after the header, with as
  # many bytes as the cell has room for, plus a NUL. A longer String keeps
  # its bytes in a malloc'd buffer of `capa` + 1 bytes. In both cases
  # `ptr` points to the bytes and `capa` gives the room, so a reader does
  # not need to know which. An Array keeps its elements the same way.
  FL_EMBED = 1 << 7
  FL_EMBED_CLEAR = 0 - FL_EMBED - 1

  # CRuby's RSTRING_NOEMBED (FL_USER1). zr's `ptr` points to the bytes
  # whether they are embedded or not, so every String has this bit, and a
  # C extension's inline RSTRING_PTR reads `ptr`. A new String also starts
  # as UTF-8 (FL_STR_NEW).
  FL_STR_NOEMBED = 1 << 13
  FL_STR_NEW = FL_ENC_UTF8 | FL_STR_NOEMBED

  #: (value) -> bool
  def zr_str_embedded_p(s)
    (RBasic[s].flags & FL_EMBED) != 0
  end

  # Returns the number of bytes that the cell of `s` has room for, not
  # counting the NUL: 23 in a 64-byte cell, 87 in 128, 215 in 256.
  #: (value) -> word
  def zr_str_embed_capa(s)
    zr_cell_bytes(s) - RString.size - 1
  end

  # Returns the cell size for a String of `n` bytes: a cell that holds them
  # and the NUL, else the smallest cell, with the bytes malloc'd.
  #: (word) -> word
  def zr_str_cell_bytes(n)
    bytes = RString.size + n + 1
    bytes <= CELL_MAX ? bytes : RString.size
  end

  # Gives `s` a buffer with room for `n` bytes and a NUL, and discards the
  # old bytes. The buffer is the tail of the cell when the bytes fit, else
  # a malloc'd buffer.
  #: (value, word) -> void
  def zr_str_buf_new(s, n)
    if n <= zr_str_embed_capa(s)
      RString[s].ptr = Machine.ptr(s) + RString.size
      RString[s].capa = zr_str_embed_capa(s)
      RBasic[s].flags = (RBasic[s].flags | FL_EMBED) & FL_BUFFER_CLEAR
    else
      RString[s].ptr = zr_xmalloc(n + 1)
      RString[s].capa = n
      RBasic[s].flags = RBasic[s].flags & FL_EMBED_CLEAR & FL_BUFFER_CLEAR
      zr_own(s)
    end
  end

  # A String whose bytes are in the buffer of another String, its `root`,
  # which is frozen. So a frozen copy of a long text, or the rest of one,
  # costs a cell and no copy of the bytes (rb_str_new_frozen, str_subseq).
  # The bytes always go to the end of the root, where the NUL is.
  #
  # `capa` is 0 here. A writer that asks for room then gets a buffer of its
  # own. Each other writer asks `zr_modify_frozen_p` first, which gives the
  # String one too, or `zr_str_own`.
  class SharedString < Layout
    attr_reader :string #: RString
    attr_accessor :root #: value
  end

  FL_SHARED = 1 << 32

  # The longest text that a cell of its own can have. Longer texts are
  # shared.
  STR_EMBED_MOST = CELL_MAX - RString.size - 1

  #: (value) -> bool
  def zr_str_shared_p(s)
    (RBasic[s].flags & FL_SHARED) != 0
  end

  # rb_str_new_frozen: a frozen String with the bytes, the class and the
  # encoding of `s`, and what is known of its bytes. A frozen `s` is that
  # String itself.
  #: (value) -> value
  def zr_str_frozen_copy(s)
    if (RBasic[s].flags & FL_FREEZE) != 0
      return s
    end
    if RString[s].len > STR_EMBED_MOST
      return zr_str_root(s, zr_str_class(s))
    end
    copy = zr_str_exact_copy(zr_str_new(RString[s].ptr, RString[s].len), s)
    RBasic[copy].klass = zr_str_class(s)
    RBasic[copy].flags = RBasic[copy].flags | FL_FREEZE
    copy
  end

  # The class that `s.class` returns, which is String for most.
  #: (value) -> value
  def zr_str_class(s)
    RBasic[s].klass == zr_global(G_STRING) ? zr_global(G_STRING) : zr_real_class(s)
  end

  # A frozen String of the class `klass` with the text of `s`, which is too
  # long for a cell, and no copy of its bytes. A new String takes the buffer
  # of `s`, and `s` shares it from now on. While the text does not change,
  # each call returns the same String.
  #: (value, value) -> value
  def zr_str_root(s, klass)
    if (RBasic[s].flags & (FL_SHARED | FL_FREEZE)) == 0
      copy = zr_str_husk(klass)
      RBasic[copy].flags = RBasic[copy].flags | (zr_str_gap(s) << FL_GAP_SHIFT)
      RString[copy].ptr = RString[s].ptr
      RString[copy].len = RString[s].len
      RString[copy].capa = RString[s].capa
      zr_own(copy)
      zr_str_link(s, copy, RString[s].ptr, RString[s].len)
      return zr_str_exact_copy(copy, s)
    end
    root = zr_str_source(s)
    if RString[root].ptr == RString[s].ptr && zr_str_class(root) == klass && zr_str_encoding_index(root) == zr_str_encoding_index(s)
      return root
    end
    copy = zr_str_husk(klass)
    zr_str_link(copy, root, RString[s].ptr, RString[s].len)
    zr_str_exact_copy(copy, s)
  end

  # The cell of a frozen String whose bytes are elsewhere. The caller writes
  # each field before the next collection.
  #: (value) -> value
  def zr_str_husk(klass)
    zr_alloc(T_STRING | FL_STR_NOEMBED | FL_FREEZE, klass, RString.size)
  end

  # `s` gets the `len` bytes at `bytes`, the last ones of the frozen String
  # `root`, which is long and shares with nothing.
  #: (value, value, ptr, word) -> void
  def zr_str_link(s, root, bytes, len)
    RString[s].ptr = bytes
    RString[s].len = len
    RString[s].capa = 0
    SharedString[s].root = root
    RBasic[s].flags = (RBasic[s].flags & FL_EMBED_CLEAR & FL_BUFFER_CLEAR) | FL_SHARED
    zr_write_barrier(s, root)
  end

  # Gives the String `s`, which shares a buffer, one of its own with room
  # for `n` bytes (str_make_independent).
  #: (value, word) -> void
  def zr_str_unshare(s, n)
    from = RString[s].ptr
    zr_str_buf_new(s, n)
    zr_memcpy(RString[s].ptr, from, RString[s].len + 1)
  end

  # The same for a caller that can raise. When memory has no room, it changes
  # nothing and returns false.
  #: (value, word) -> bool
  def zr_str_unshare_p(s, n)
    if !zr_memory_p(n + 1)
      return false
    end
    zr_str_unshare(s, n)
    true
  end

  # Something writes to the bytes of `s` next, and did not ask whether it
  # may.
  #: (value) -> void
  def zr_str_own(s)
    if zr_str_shared_p(s)
      zr_str_unshare(s, RString[s].len)
    end
  end

  # The same for a caller that can raise: false when memory has no room.
  #: (value) -> bool
  def zr_str_own_p(s)
    !zr_str_shared_p(s) || zr_str_unshare_p(s, RString[s].len)
  end

  # A malloc'd buffer can start after the start of its block: a shift off
  # the front (zr_str_shift_front) moves `ptr` forward and leaves the other
  # bytes where they are. These flag bits keep the size of that gap, so
  # the free gets the whole block back. `capa` counts from `ptr`.
  FL_GAP_SHIFT = 40
  FL_GAP_MAX = (1 << 22) - 1
  FL_GAP_CLEAR = 0 - (FL_GAP_MAX << FL_GAP_SHIFT) - 1
  # Clears what the flags tell of a buffer.
  FL_BUFFER_CLEAR = FL_GAP_CLEAR & (0 - FL_SHARED - 1)

  #: (value) -> word
  def zr_str_gap(s)
    (RBasic[s].flags >> FL_GAP_SHIFT) & FL_GAP_MAX
  end

  # Frees the buffer when it is malloc'd and no other String's. The tail of
  # the cell is freed with the cell.
  #: (value) -> void
  def zr_str_buf_free(s)
    if (RBasic[s].flags & (FL_EMBED | FL_SHARED)) == 0
      gap = zr_str_gap(s)
      zr_sized_xfree(RString[s].ptr - gap, RString[s].capa + gap + 1)
    end
  end

  # Makes room for `n` bytes and a NUL, and keeps the bytes. A buffer that
  # grows leaves the cell, and after that it doubles each time.
  #: (value, word) -> void
  def zr_str_reserve(s, n)
    if n > RString[s].capa
      zr_str_grow(s, n)
    end
  end
  # Most appends fit, so the test is in the writer's code.
  inline :zr_str_reserve

  # The room that `s` gets when `n` bytes are too many for it.
  #: (value, word) -> word
  def zr_str_grown_capa(s, n)
    # A String that shares its bytes has no room of its own.
    capa = (zr_str_shared_p(s) ? RString[s].len : RString[s].capa) * 2
    capa < n ? n : capa
  end

  # zr_str_reserve for a caller that can raise. When memory has no room
  # for the larger buffer, it changes nothing and returns false, and the
  # caller returns zr_no_memory().
  #: (value, word) -> bool
  def zr_str_room_p(s, n)
    n <= RString[s].capa || zr_str_grow_p(s, n)
  end
  inline :zr_str_room_p

  #: (value, word) -> bool
  def zr_str_grow_p(s, n)
    if !zr_memory_p(zr_str_grown_capa(s, n) + 1)
      return false
    end
    zr_str_grow(s, n)
    true
  end
  slow :zr_str_grow_p

  #: (value, word) -> void
  def zr_str_grow(s, n)
    capa = zr_str_grown_capa(s, n)
    if zr_str_shared_p(s)
      zr_str_unshare(s, capa)
      return
    end
    if zr_str_embedded_p(s) || zr_str_gap(s) != 0
      p = zr_xmalloc(capa + 1)
      zr_memcpy(p, RString[s].ptr, RString[s].len)
      zr_str_buf_free(s)
    else
      p = zr_sized_xrealloc(RString[s].ptr, RString[s].capa + 1, capa + 1)
    end
    RString[s].ptr = p
    RString[s].capa = capa
    RBasic[s].flags = RBasic[s].flags & FL_EMBED_CLEAR & FL_BUFFER_CLEAR
    zr_own(s)
  end
  slow :zr_str_grow

  # Room for `n` bytes, the bytes kept, as rb_str_modify_expand gives the
  # buffer of a read (io_setstrbuf) and String.new(capacity:).
  #: (value, value) -> value
  def zr_str_reserve_m(s, n)
    if !zr_memory_made_p(zr_fix2long(n)) || !zr_str_room_p(s, zr_fix2long(n))
      return zr_no_memory()
    end
    Machine.store8(RString[s].ptr + RString[s].len, 0, Machine.i8(0))
    s
  end

  # Gives back the room that a String being frozen cannot use again, as
  # rb_str_freeze's rb_str_resize to its own length does: bytes that fit
  # the cell move into it, and a buffer with more spare room than its
  # length (at most 1 KB) is cut to the length.
  #: (value) -> void
  def zr_str_freeze_trim(s)
    if (RBasic[s].flags & (FL_EMBED | FL_SHARED)) != 0
      return
    end
    len = RString[s].len
    if len <= zr_str_embed_capa(s)
      old = RString[s].ptr
      gap = zr_str_gap(s)
      capa = RString[s].capa
      at = Machine.ptr(s) + RString.size
      zr_memcpy(at, old, len)
      Machine.store8(at + len, 0, Machine.i8(0))
      RString[s].ptr = at
      RString[s].capa = zr_str_embed_capa(s)
      RBasic[s].flags = (RBasic[s].flags | FL_EMBED) & FL_BUFFER_CLEAR
      zr_sized_xfree(old - gap, capa + gap + 1)
      return
    end
    spare = RString[s].capa - len
    if spare > (len < 1024 ? len : 1024)
      p = zr_xmalloc(len + 1)
      zr_memcpy(p, RString[s].ptr, len)
      Machine.store8(p + len, 0, Machine.i8(0))
      zr_str_buf_free(s)
      RString[s].ptr = p
      RString[s].capa = len
      RBasic[s].flags = RBasic[s].flags & FL_GAP_CLEAR
    end
  end

  # A String's coderange, in CRuby's bits (ENC_CODERANGE_MASK), so a C
  # extension reads and clears it inline as ruby does. Neither bit: not
  # known yet. 7BIT: every byte is below 0x80. VALID: the bytes are valid
  # in the encoding, and one is not ASCII. Both bits (BROKEN): the bytes
  # are not valid. A scan finds it once and keeps it, so the runtime scans
  # a String that it reads many times only once. Each write to the bytes
  # clears it, and so does a new encoding, except 7BIT in an encoding that
  # holds ASCII text.
  FL_CR_7BIT = 1 << 20
  FL_CR_VALID = 1 << 21
  FL_CR_BROKEN = FL_CR_7BIT | FL_CR_VALID
  FL_CR_MASK = FL_CR_BROKEN
  FL_CR_CLEAR = 0 - FL_CR_MASK - 1
  # The encoding and the coderange.
  FL_TEXT_MASK = (FL_ENC_MASK << FL_ENC_SHIFT) | FL_CR_MASK

  # The bytes of `s` changed, so the scan results for them are not valid.
  #: (value) -> void
  def zr_str_modified(s)
    RBasic[s].flags = RBasic[s].flags & FL_CR_CLEAR
  end

  # ENC_CODERANGE_CLEAR: nothing is known of the bytes of `s`.
  #: (value) -> value
  def zr_str_forget_m(s)
    zr_str_set_coderange(s, 0)
    s
  end

  # Whether a scan already found every byte of `s` below 0x80. It scans
  # nothing itself.
  #: (value) -> bool
  def zr_str_known_ascii_p(s)
    (RBasic[s].flags & FL_CR_MASK) == FL_CR_7BIT
  end
  inline :zr_str_known_ascii_p

  # Whether a scan already found the bytes of `s` valid (ENC_CODERANGE_CLEAN_P
  # of the kept coderange). It scans nothing itself.
  #: (value) -> value
  def zr_str_known_clean_p(s)
    cr = RBasic[s].flags & FL_CR_MASK
    zr_bool(cr == FL_CR_7BIT || cr == FL_CR_VALID)
  end

  # The coderange that `s` keeps, as ObjectSpace.dump names it: 0 while
  # nothing found one, then 1 (7bit), 2 (valid) or 3 (broken). It scans
  # nothing itself.
  #: (value) -> value
  def zr_str_coderange_m(s)
    zr_fix((RBasic[s].flags & FL_CR_MASK) >> 20)
  end

  # Where the run of characters that `inspect` writes as they are ends in
  # the UTF-8 String `s`, from byte `from`: printable ASCII other than `"`,
  # `\` and `#`, and, when `own` (the String is in the encoding that
  # inspect returns), each whole character of Onigmo's Print class. The
  # caller writes the character at the end its own way.
  #: (value, value, value) -> value
  def zr_str_inspect_run_m(s, from, own)
    n = RString[s].len
    p = RString[s].ptr
    i = zr_fix2long(from)
    # The Print range of the last character: the next one of its script
    # is most often in it too, and needs no search.
    low = 1
    high = 0
    while i < n
      c = Machine.u8(Machine.load8(p + i, 0))
      if c < 128
        if c < 32 || c == 127 || c == 34 || c == 92 || c == 35
          return zr_fix(i)
        end
        i += 1
      else
        if own == QFALSE
          return zr_fix(i)
        end
        len = zr_utf8_char_len(p + i, n - i)
        if len == 0
          return zr_fix(i)
        end
        code = zr_utf8_decode(p + i, len)
        if code < low || code > high
          pair = zr_onig_code_range_at(zr_onig_print_ranges(), code)
          if pair == 0
            return zr_fix(i)
          end
          low = Machine.u32(Machine.load32(pair, 0))
          high = Machine.u32(Machine.load32(pair, 4))
        end
        i += len
      end
    end
    zr_fix(i)
  end

  # Whether each byte of `s` is below 0x80, by the coderange that `s`
  # keeps or else by a scan that keeps nothing (dump_string_ascii_only).
  #: (value) -> value
  def zr_str_ascii_peek_m(s)
    cr = RBasic[s].flags & FL_CR_MASK
    zr_bool(cr == FL_CR_7BIT || (cr == 0 && zr_str_scan_ascii(s)))
  end

  # Keeps `cr`, one of the FL_CR_ values, as the coderange of `s`.
  #: (value, word) -> void
  def zr_str_set_coderange(s, cr)
    RBasic[s].flags = (RBasic[s].flags & FL_CR_CLEAR) | cr
  end
  inline :zr_str_set_coderange

  #: (ptr, word) -> value
  def zr_str_new(bytes, len)
    s = zr_str_room(len)
    zr_copy_bytes(RString[s].ptr, bytes, len)
    s
  end

  # A new String of `len` bytes, which the caller writes. The NUL after them
  # is there.
  #: (word) -> value
  def zr_str_room(len)
    if len > STR_EMBED_MOST
      return zr_str_room_long(len)
    end
    s = zr_alloc(T_STRING | FL_STR_NEW | FL_EMBED, zr_global(G_STRING), RString.size + len + 1)
    RString[s].ptr = Machine.ptr(s) + RString.size
    RString[s].capa = zr_str_embed_capa(s)
    RString[s].len = len
    Machine.store8(Machine.ptr(s) + (RString.size + len), 0, Machine.i8(0))
    s
  end

  # The same for more bytes than a cell has room for.
  #: (word) -> value
  def zr_str_room_long(len)
    s = zr_alloc(T_STRING | FL_STR_NEW, zr_global(G_STRING), RString.size)
    zr_str_buf_new(s, len)
    Machine.store8(RString[s].ptr + len, 0, Machine.i8(0))
    RString[s].len = len
    s
  end

  # zr_str_room for text of any size: undef, with a NoMemoryError, when
  # memory has no room for it.
  #: (word) -> value
  def zr_str_made(len)
    len < MEMORY_ASKED ? zr_str_room(len) : zr_str_made_large(len)
  end
  inline :zr_str_made

  #: (word) -> value
  def zr_str_made_large(len)
    zr_memory_freed_p(len) ? zr_str_room(len) : zr_no_memory()
  end
  slow :zr_str_made_large

  # zr_str_new for a copy of what the program has, as zr_str_made.
  #: (ptr, word) -> value
  def zr_str_copied(bytes, len)
    len < MEMORY_ASKED ? zr_str_new(bytes, len) : zr_str_copied_large(bytes, len)
  end
  inline :zr_str_copied

  #: (ptr, word) -> value
  def zr_str_copied_large(bytes, len)
    zr_memory_freed_p(len) ? zr_str_new(bytes, len) : zr_no_memory()
  end
  slow :zr_str_copied_large

  # `String#initialize(source)`: copies the bytes and encoding of the
  # source into the receiver. A nil source leaves the receiver empty.
  #: (value, value) -> value
  def zr_str_initialize_m(recv, src)
    if src == QNIL
      return recv
    end
    if !zr_cell_p(src, T_STRING)
      return zr_raise_no_conversion(src, Machine.bytes("String"), 6)
    end
    zr_str_take_bytes(recv, src)
  end

  # Puts the text of `src` in place of the text of `recv`, with its
  # encoding: a long one in the buffer of `src`, any other in a buffer of
  # its size. If `src` is `recv`, nothing changes.
  #: (value, value) -> value
  def zr_str_take_bytes(recv, src)
    if Machine.word(recv) == Machine.word(src)
      return recv
    end
    n = RString[src].len
    if n > STR_EMBED_MOST
      root = zr_str_source(src)
      zr_str_buf_free(recv)
      zr_str_link(recv, root, RString[src].ptr, n)
      return zr_str_exact_copy(recv, src)
    end
    zr_str_buf_free(recv)
    zr_str_buf_new(recv, n)
    zr_memcpy(RString[recv].ptr, RString[src].ptr, n)
    Machine.store8(RString[recv].ptr + n, 0, Machine.i8(0))
    RString[recv].len = n
    zr_str_exact_copy(recv, src)
  end

  # rb_str_to_s: a String of a subclass gives one of class String.
  #: (value) -> value
  def zr_str_to_s_m(s)
    if RBasic[s].klass == zr_global(G_STRING)
      return s
    end
    zr_str_to_s_other(s)
  end

  # The same for a String with a singleton class, or one of a subclass.
  #: (value) -> value
  def zr_str_to_s_other(s)
    zr_real_class(s) == zr_global(G_STRING) ? s : zr_str_copy_m(s)
  end
  slow :zr_str_to_s_other

  G_FROZEN_ERROR = 27

  #: (value) -> bool
  def zr_frozen_p(v)
    if zr_special_p(v)
      return true
    end
    (RBasic[v].flags & FL_FREEZE) != 0
  end

  # --debug=frozen-string-literal: where String literal `s` was made, as
  # CRuby's debug_created_info keeps it, a file and a line.
  #: (value, ptr, word, word) -> value
  def zr_str_created(s, file, len, line)
    info = zr_ary_hidden_new(2)
    zr_ary_push(info, zr_str_fstring(file, len, ENC_UTF8))
    zr_ary_push(info, zr_fix(line))
    zr_state_set(s, zr_sym(Machine.id(:__created__)), info)
    s
  end

  # A frozen String literal under --debug=frozen-string-literal: one String
  # for the site, with the place where it was made, which the first run of
  # the site keeps.
  #: (word, value, ptr, word, word) -> value
  def zr_str_debug_frozen(index, s, file, len, line)
    found = zr_site_literal(G_DEBUG_STRINGS, index)
    if found != QNIL
      return found
    end
    zr_str_created(s, file, len, line)
    RBasic[s].flags = RBasic[s].flags | FL_FREEZE
    zr_site_literal_set(G_DEBUG_STRINGS, index, s)
    s
  end

  G_DEBUG_STRINGS = 72

  # The `file:line` where String `s` was made, or nil when no
  # --debug=frozen-string-literal literal made it.
  #: (value) -> value
  def zr_str_created_at(s)
    if !zr_cell_p(s, T_STRING)
      return Machine.value(QNIL)
    end
    info = zr_ivar_get(s, Machine.id(:__created__))
    if info == QNIL
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_str(b, zr_ary_at(info, 0))
    zr_buf_byte(b, 58)
    zr_buf_long(b, zr_fix2long(zr_ary_at(info, 1)))
    zr_buf_take(b)
  end

  # Raises `can't modify frozen String: "abc"`.
  #: (value) -> value
  def zr_frozen_error(v)
    if !zr_special_p(v) && (RBasic[v].flags & T_MASK) == T_STRING && (RBasic[v].flags & FL_FREEZE) == 0
      # str_modifiable: a locked String that is not frozen says so.
      if (RBasic[v].flags & FL_LOCKED) != 0
        return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("can't modify string; temporarily locked"), 39)
      end
      # zr_str_modify_marked_p had no memory for a copy of the shared bytes.
      if zr_str_shared_p(v)
        return zr_no_memory()
      end
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("can't modify frozen "), 20)
    shown = zr_buf_class_shown(b, v)
    if shown == QUNDEF
      zr_buf_free(b)
      return shown
    end
    zr_buf_push(b, Machine.bytes(": "), 2)
    # An `inspect` that writes to its own frozen receiver comes back here for
    # the same object. That second error shows ` ...` and does not call
    # inspect again (rb_error_frozen_object runs inspect_frozen_obj under
    # rb_exec_recursive).
    if zr_guard_enter(v, Machine.id(:__frozen_error__))
      zr_buf_push(b, Machine.bytes(" ..."), 4)
    else
      s = zr_inspect(v)
      zr_guard_leave(v, Machine.id(:__frozen_error__))
      if s == QUNDEF
        zr_buf_free(b)
        return s
      end
      zr_buf_str(b, s)
    end
    created = zr_str_created_at(v)
    if created != QNIL
      zr_buf_push(b, Machine.bytes(", created at "), 13)
      zr_buf_str(b, created)
    end
    e = zr_exc_new_str(zr_global(G_FROZEN_ERROR), zr_buf_take_at(b, ENC_BINARY))
    return e if e == QUNDEF
    zr_exc_detail(e, Machine.id(:receiver), v)
    zr_exc_raise(e)
  end

  # Returns the String operand of a String method: a String, or the result
  # of `to_str`, else raises CRuby's TypeError.
  #: (value) -> value
  def zr_str_operand(v)
    if zr_cell_p(v, T_STRING)
      return v
    end
    zr_str_converted(v)
  end

  # The String that `to_str` gives for a `v` that is none.
  #: (value) -> value
  def zr_str_converted(v)
    out = Machine.slot(8)
    converted = zr_special_p(v) ? Machine.value(QFALSE) : zr_convert_call(v, Machine.id(:to_str), out)
    return converted if converted == QUNDEF
    if converted == QTRUE
      s = Machine.value(Machine.load64(out, 0))
      if zr_cell_p(s, T_STRING)
        return s
      end
      return zr_raise_gives(v, Machine.bytes("String"), 6, Machine.bytes("#to_str gives "), 14, s)
    end
    zr_raise_no_conversion(v, Machine.bytes("String"), 6)
  end

  # Returns the encoding of `s`: ruby's own index into `Encoding.list`.
  #: (value) -> word
  def zr_str_encoding_index(s)
    (RBasic[s].flags >> FL_ENC_SHIFT) & FL_ENC_MASK
  end

  # Whether `index` is one of the three encodings that most text has, whose
  # Strings join and search the short way (rb_str_encindex_fastpath).
  #: (word) -> bool
  def zr_plain_encoding_p(index)
    index <= ENC_USASCII
  end
  inline :zr_plain_encoding_p

  # Returns the symbol table's tag for the encoding `index`. The table that
  # the compiler writes (lib/zr/symbol_numbering.rb) swaps 0 and 1, so a
  # name with no tag is UTF-8.
  #: (word) -> word
  def zr_enc_symbol_tag(index)
    index < 2 ? 1 - index : index
  end

  #: (value, word) -> value
  def zr_str_set_index(s, index)
    flags = (RBasic[s].flags & FL_ENC_KEEP) | (index << FL_ENC_SHIFT)
    # Validity depends on the encoding, so only 7BIT carries over, and only
    # to an encoding that holds ASCII text: ASCII bytes are not ASCII text
    # in UTF-16 or UTF-32.
    if (flags & FL_CR_MASK) != FL_CR_7BIT || !zr_enc_ascii_compat_p(index)
      flags = flags & FL_CR_CLEAR
    end
    RBasic[s].flags = flags
    s
  end
  # Each append sets the receiver's encoding again.
  inline :zr_str_set_index

  # Copies the encoding of `src` to `s`.
  #: (value, value) -> value
  def zr_str_copy_encoding(s, src)
    zr_str_set_index(s, zr_str_encoding_index(src))
  end

  # `String#b`: a binary copy, as rb_str_b makes it. A binary String is
  # never broken, so a known coderange of text in an ASCII-compatible
  # encoding gives 7bit or valid; any other copy is unknown.
  #: (value) -> value
  def zr_str_b_m(s)
    cr = RBasic[s].flags & FL_CR_MASK
    out = zr_str_copied(RString[s].ptr, RString[s].len)
    return out if out == QUNDEF
    zr_str_set_index(out, ENC_BINARY)
    if cr != 0 && zr_enc_ascii_compat_p(zr_str_encoding_index(s))
      zr_str_set_coderange(out, cr == FL_CR_7BIT ? FL_CR_7BIT : FL_CR_VALID)
    end
    out
  end

  # rb_enc_cr_str_exact_copy: the encoding of `src`, and its coderange as
  # it is, scanned or not, as a whole copy of it takes them.
  #: (value, value) -> value
  def zr_str_exact_copy(s, src)
    zr_str_copy_encoding(s, src)
    zr_str_set_coderange(s, RBasic[src].flags & FL_CR_MASK)
    s
  end

  # rb_enc_cr_str_copy_for_substr: the encoding of `src`, and the
  # coderange that `s`, made of some of its bytes, has for sure: an empty
  # or 7-bit `s` is 7bit, a piece of valid text is valid or 7bit, and a
  # piece of other text is unknown.
  #: (value, value) -> value
  def zr_str_copy_coderange(s, src)
    known = RBasic[src].flags & FL_TEXT_MASK
    if (known & FL_CR_MASK) == FL_CR_7BIT
      RBasic[s].flags = (RBasic[s].flags & (0 - 1 - FL_TEXT_MASK)) | known
      return s
    end
    zr_str_copy_coderange_of(s, src)
  end

  # The same when `src` is not known to be all ASCII.
  #: (value, value) -> value
  def zr_str_copy_coderange_of(s, src)
    zr_str_copy_encoding(s, src)
    compat = zr_enc_ascii_compat_p(zr_str_encoding_index(src))
    cr = RBasic[src].flags & FL_CR_MASK
    if RString[s].len == 0
      zr_str_set_coderange(s, compat ? FL_CR_7BIT : FL_CR_VALID)
    elsif cr == FL_CR_7BIT
      zr_str_set_coderange(s, FL_CR_7BIT)
    elsif cr == FL_CR_VALID
      zr_str_set_coderange(s, !compat || !zr_str_scan_ascii(s) ? FL_CR_VALID : FL_CR_7BIT)
    end
    s
  end

  # Whether the String encodes its characters as UTF-8 does: in UTF-8, or
  # in UTF8-MAC or a carrier's UTF-8, which differ from UTF-8 only in the
  # characters that they convert.
  #: (value) -> bool
  def zr_str_wide_p(s)
    index = zr_str_encoding_index(s)
    index == ENC_UTF8 || zr_enc_utf8_like_p(index)
  end

  # Whether the String is in one of the multibyte encodings of
  # lib/zr/runtime/kernel/enc_mb.rb, each of which has its own byte rules for
  # characters.
  #: (value) -> bool
  def zr_str_mb_p(s)
    zr_enc_mb_p(zr_str_encoding_index(s))
  end

  # Returns the byte length of the character at byte `off` of a multibyte
  # String, or 0 when those bytes are not a whole character: a lead byte
  # that the encoding does not use, a byte that cannot follow it, or a
  # character that the text ends in the middle of.
  #: (value, word) -> word
  def zr_str_mb_len(s, off)
    p = RString[s].ptr + off
    if Machine.u8(Machine.load8(p, 0)) < 128
      return 1
    end
    n = zr_onig_precise_len(zr_enc_mb_descriptor(zr_str_encoding_index(s)), p, RString[s].ptr + RString[s].len)
    n > 0 ? n : 0
  end

  # rb_enc_precise_mbclen over bytes `from` up to `to` of a multibyte
  # String. Returns the length of the character, -1 for bytes that make no
  # character, or less than -1 when the bytes stop inside a character.
  #: (value, value, value) -> value
  def zr_str_mb_precise_len_m(s, from, to)
    p = RString[s].ptr
    zr_fix(zr_onig_precise_len(zr_enc_mb_descriptor(zr_str_encoding_index(s)), p + zr_fix2long(from), p + zr_fix2long(to)))
  end

  # rb_enc_mbmaxlen of the encoding of a multibyte String.
  #: (value) -> value
  def zr_str_mb_max_len_m(s)
    zr_fix(OnigEnc[Machine.ptr(zr_enc_mb_descriptor(zr_str_encoding_index(s)))].max_len)
  end

  # Raises the error for a String whose bytes make no character. Encoding
  # writes the message, because the encoding names are there.
  #: (value) -> value
  def zr_str_bad_bytes(s)
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(s))
    zr_core_send(zr_core_class(Machine.id(:Encoding)), Machine.id(:invalid_bytes), 1, slot)
  end

  # rb_must_asciicompat's error for the String or the Symbol `text`, whose
  # encoding is not ASCII-compatible.
  #: (value) -> value
  def zr_ascii_incompatible(text)
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(text))
    zr_core_send(zr_core_class(Machine.id(:Encoding)), Machine.id(:ascii_incompatible), 1, slot)
  end
  slow :zr_ascii_incompatible

  # Whether an ASCII byte is an ASCII character in the encoding `index`.
  # This is true in all encodings but UTF-16 and UTF-32, dummy encodings
  # included.
  #: (word) -> bool
  def zr_enc_ascii_compat_p(index)
    (index < ENC_UTF16BE || index > ENC_UTF32) && !zr_enc_dummy_p(index)
  end

  # The dummy encodings other than UTF-16 and UTF-32, by ruby's numbers:
  # IBM037, ISO-2022-JP, ISO-2022-JP-2, CP50220, CP50221, UTF-7 and
  # ISO-2022-JP-KDDI. None is ASCII-compatible, as in ruby.
  #: (word) -> bool
  def zr_enc_dummy_p(index)
    index == 78 || (index >= 85 && index <= 88) || index == 94 || index == 99
  end

  # Returns the code unit width of UTF-16 (2) and UTF-32 (4), the Unicode
  # encodings that a String walks by units. Returns 0 for all others.
  #: (value) -> word
  def zr_str_unit(s)
    i = zr_str_encoding_index(s)
    if i == ENC_UTF16BE || i == ENC_UTF16LE
      return 2
    end
    if i == ENC_UTF32BE || i == ENC_UTF32LE
      return 4
    end
    0
  end

  #: (value) -> value
  def zr_str_unit_m(s)
    zr_fix(zr_str_unit(s))
  end

  #: (value) -> value
  def zr_str_mb_p_m(s)
    zr_bool(zr_str_mb_p(s))
  end

  # Marks the bytes of the String as valid without a validity scan, as
  # CRuby sets a coderange that it copies from another String: 7BIT when
  # the bytes are ASCII text, else VALID.
  #: (value) -> value
  def zr_str_mark_valid_m(s)
    cr = RBasic[s].flags & FL_CR_MASK
    if cr != FL_CR_7BIT && cr != FL_CR_VALID
      ascii = zr_enc_ascii_compat_p(zr_str_encoding_index(s)) && zr_str_scan_ascii(s)
      zr_str_set_coderange(s, ascii ? FL_CR_7BIT : FL_CR_VALID)
    end
    s
  end

  # Returns the code unit at byte `off`, read in the byte order of the String.
  #: (value, word, word) -> word
  def zr_str_unit_at(s, off, unit)
    i = zr_str_encoding_index(s)
    big = i == ENC_UTF16BE || i == ENC_UTF32BE
    v = 0
    k = 0
    while k < unit
      at = big ? k : unit - 1 - k
      v = (v << 8) | Machine.u8(Machine.load8(RString[s].ptr + off + at, 0))
      k += 1
    end
    v
  end

  # Returns the byte length of the character at byte `off` of a UTF-16 or
  # UTF-32 String: one code unit, a surrogate pair in UTF-16, or the
  # remaining bytes when they are fewer.
  #: (value, word, word) -> word
  def zr_unit_char_len(s, off, unit)
    rest = RString[s].len - off
    if rest < unit
      return rest
    end
    if unit == 2 && rest >= 4
      high = zr_str_unit_at(s, off, 2)
      if high >= 55296 && high <= 56319
        low = zr_str_unit_at(s, off + 2, 2)
        if low >= 56320 && low <= 57343
          return 4
        end
      end
    end
    unit
  end

  # Whether that character is whole: no lone surrogate, no UTF-32 unit
  # past Unicode, and no short tail.
  #: (value, word, word, word) -> bool
  def zr_unit_char_valid_p(s, off, len, unit)
    if len < unit
      return false
    end
    if len == 4 && unit == 2
      return true
    end
    v = zr_str_unit_at(s, off, unit)
    (v < 55296 || v > 57343) && v <= 1114111
  end

  # Returns the code point of a whole character.
  #: (value, word, word, word) -> word
  def zr_unit_point(s, off, len, unit)
    if unit == 2 && len == 4
      high = zr_str_unit_at(s, off, 2)
      low = zr_str_unit_at(s, off + 2, 2)
      return 65536 + ((high - 55296) << 10) + (low - 56320)
    end
    zr_str_unit_at(s, off, unit)
  end

  #: (ptr, word) -> void
  def zr_buf_unit_name(b, index)
    if index == ENC_UTF16BE
      zr_buf_push(b, Machine.bytes("UTF-16BE"), 8)
    elsif index == ENC_UTF16LE
      zr_buf_push(b, Machine.bytes("UTF-16LE"), 8)
    elsif index == ENC_UTF32BE
      zr_buf_push(b, Machine.bytes("UTF-32BE"), 8)
    else
      zr_buf_push(b, Machine.bytes("UTF-32LE"), 8)
    end
  end

  # `clear`, and `String#initialize` with a capacity and no source: removes
  # all bytes and keeps the encoding of the String.
  #: (value) -> value
  def zr_str_discard(s)
    if zr_str_sealed_p(s)
      return zr_frozen_error(s)
    end
    if zr_str_shared_p(s)
      zr_str_buf_new(s, 0)
    end
    RString[s].len = 0
    Machine.store8(RString[s].ptr, 0, Machine.i8(0))
    zr_str_modified(s)
    s
  end

  #: (value) -> value
  def zr_str_set_binary(s)
    zr_str_set_index(s, ENC_BINARY)
  end

  #: (value) -> value
  def zr_str_encoding_index_m(s)
    zr_fix(zr_str_encoding_index(s))
  end

  #: (value, value) -> value
  def zr_str_set_index_m(s, index)
    zr_str_set_index(s, zr_fix2long(index))
  end

  # Returns a String of plain ASCII that the core library writes (digits, a
  # name, brackets). It is US-ASCII, as rb_usascii_str_new makes it.
  #: (ptr, word) -> value
  def zr_usascii_str_new(bytes, len)
    zr_str_set_index(zr_str_new(bytes, len), ENC_USASCII)
  end

  # Tags `s` as US-ASCII, for text that the core library knows is plain ASCII.
  #: (value) -> value
  def zr_str_usascii(s)
    zr_str_set_index(s, ENC_USASCII)
  end

  # Returns the encoding of a String after a piece is appended to it, as
  # rb_enc_cr_str_buf_cat decides. The String is `len` bytes in `index`, all
  # ASCII when `ascii` is true. The piece is in `piece`, all ASCII when
  # `piece_ascii` is true, and has at least one byte. Returns ENC_NONE when
  # the two cannot join.
  #: (word, bool, word, word, bool) -> word
  def zr_enc_append(index, ascii, len, piece, piece_ascii)
    if piece == index
      return index
    end
    if !zr_enc_ascii_compat_p(index) || !zr_enc_ascii_compat_p(piece)
      return len == 0 ? piece : ENC_NONE
    end
    if piece_ascii
      return index
    end
    ascii ? piece : ENC_NONE
  end

  # The same for a String piece. An empty piece does not change the encoding.
  #: (word, bool, word, value) -> word
  def zr_enc_append_str(index, ascii, len, s)
    if RString[s].len == 0 || zr_str_encoding_index(s) == index
      return index
    end
    zr_enc_append(index, ascii, len, zr_str_encoding_index(s), zr_str_ascii_bytes_p(s))
  end

  # Returns the encoding of a join, as rb_enc_compatible decides. An empty
  # side yields to the other, unless the receiver is empty and the other
  # side is not ASCII that the receiver's encoding can hold. Otherwise the
  # side that is not plain ASCII wins. When both sides are plain ASCII, the
  # receiver's encoding wins, so `"a" + "b".b` stays text.
  #: (value, value) -> word
  def zr_str_join_index(a, b)
    ia = zr_str_encoding_index(a)
    if ia == zr_str_encoding_index(b) || RString[b].len == 0
      return ia
    end
    if RString[a].len == 0
      return zr_enc_ascii_compat_p(ia) && zr_str_ascii_bytes_p(b) ? ia : zr_str_encoding_index(b)
    end
    zr_str_ascii_bytes_p(b) ? ia : zr_str_encoding_index(b)
  end
  # The two joins checks run at each append; most join one encoding.
  inline :zr_str_join_index

  # Whether a join of `a` and `b` is ruby's compatibility error: two
  # different encodings, neither side empty, and either one side in UTF-16
  # or UTF-32 or a non-ASCII byte on each side.
  #: (value, value) -> bool
  def zr_str_join_incompatible_p(a, b)
    ia = zr_str_encoding_index(a)
    ib = zr_str_encoding_index(b)
    if ia == ib || RString[a].len == 0 || RString[b].len == 0
      return false
    end
    if !zr_enc_ascii_compat_p(ia) || !zr_enc_ascii_compat_p(ib)
      return true
    end
    !zr_str_ascii_bytes_p(a) && !zr_str_ascii_bytes_p(b)
  end

  inline :zr_str_join_incompatible_p

  # Raises the error, with the encoding of the receiver first. Encoding
  # has the names, so it writes the message.
  #: (value, value) -> value
  def zr_str_join_incompatible(a, b)
    klass = zr_core_class(Machine.id(:Encoding))
    slot = Machine.slot(16)
    Machine.store64(slot, 0, Machine.word(a))
    Machine.store64(slot, 8, Machine.word(b))
    zr_core_send(klass, Machine.id(:incompatible), 2, slot)
  end

  # The coderange of `s`, as rb_enc_str_coderange gives it: FL_CR_7BIT,
  # FL_CR_VALID or FL_CR_BROKEN. The first caller scans the bytes, and `s`
  # keeps what the scan found.
  #: (value) -> word
  def zr_str_coderange(s)
    cr = RBasic[s].flags & FL_CR_MASK
    cr == 0 ? zr_str_coderange_scan(s) : cr
  end
  inline :zr_str_coderange

  #: (value) -> word
  def zr_str_coderange_scan(s)
    # The ASCII scan finds the whole coderange of a String in an encoding
    # that holds ASCII text. Only the others need a scan here.
    if !zr_str_ascii_bytes_p(s) && (RBasic[s].flags & FL_CR_MASK) == 0
      zr_str_set_coderange(s, zr_str_valid_scan(s) == QTRUE ? FL_CR_VALID : FL_CR_BROKEN)
    end
    RBasic[s].flags & FL_CR_MASK
  end

  # Whether each byte of `s` is below 0x80. It scans once and keeps the
  # coderange: 7BIT, or for a String with a byte at or above 0x80, VALID or
  # BROKEN, as CRuby's coderange scan does. So a text with one such byte is
  # not scanned again for each check, for example each Regexp match on it.
  #: (value) -> bool
  def zr_str_ascii_bytes_p(s)
    cr = RBasic[s].flags & FL_CR_MASK
    if cr != 0
      return cr == FL_CR_7BIT
    end
    zr_str_find_ascii_p(s)
  end

  #: (value) -> bool
  def zr_str_find_ascii_p(s)
    if !zr_enc_ascii_compat_p(zr_str_encoding_index(s))
      return false
    end
    if zr_str_scan_ascii(s)
      zr_str_set_coderange(s, FL_CR_7BIT)
      return true
    end
    zr_str_set_coderange(s, zr_str_non_ascii_coderange(s))
    false
  end

  # Whether each byte of `s` is below 0x80, by a scan that keeps nothing.
  #: (value) -> bool
  def zr_str_scan_ascii(s)
    zr_ascii_p(RString[s].ptr, RString[s].len)
  end

  # Whether each of the `n` bytes at `p` is below 0x80.
  #: (ptr, word) -> bool
  def zr_ascii_p(p, n)
    i = 0
    # Eight bytes at a time: one of them has its high bit set, or none has.
    while i + 8 <= n && (Machine.load64(p + i, 0) & Machine.word(0x8080808080808080)) == 0
      i += 8
    end
    while i < n && Machine.u8(Machine.load8(p + i, 0)) < 128
      i += 1
    end
    i == n
  end

  # The coderange of `s`, which has a byte at or above 0x80: US-ASCII
  # cannot hold that byte, and another encoding holds it when the bytes
  # are valid there.
  #: (value) -> word
  def zr_str_non_ascii_coderange(s)
    if zr_str_encoding_index(s) == ENC_USASCII
      return FL_CR_BROKEN
    end
    zr_str_valid_scan(s) == QTRUE ? FL_CR_VALID : FL_CR_BROKEN
  end

  # `String#+`.
  #: (value, value) -> value
  def zr_str_plus(recv, other)
    other = zr_str_operand(other)
    return other if other == QUNDEF
    if zr_str_join_incompatible_p(recv, other)
      return zr_str_join_incompatible(recv, other)
    end
    len = RString[recv].len
    s = zr_str_made(len + RString[other].len)
    return s if s == QUNDEF
    zr_copy_bytes(RString[s].ptr, RString[recv].ptr, len)
    zr_copy_bytes(RString[s].ptr + len, RString[other].ptr, RString[other].len)
    index = zr_str_join_index(recv, other)
    zr_str_set_index(s, index)
    if zr_enc_ascii_compat_p(index)
      zr_str_set_coderange(s, zr_str_coderange_and(RBasic[recv].flags & FL_CR_MASK, RBasic[other].flags & FL_CR_MASK))
    end
    s
  end

  # The coderange of two Strings joined, as ENC_CODERANGE_AND gives it.
  #: (word, word) -> word
  def zr_str_coderange_and(a, b)
    return b if a == FL_CR_7BIT
    return 0 if a != FL_CR_VALID

    b == FL_CR_7BIT ? FL_CR_VALID : b
  end

  # `String#*`.
  #: (value, value) -> value
  def zr_str_times(recv, count)
    out = Machine.slot(8)
    r = zr_index_operand(count, out)
    return r if r == QUNDEF
    n = Machine.load64(out, 0)
    if n < 0
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("negative argument"), 17)
    end
    # Checks the size of the copies before it makes any of them.
    if n != 0 && (9223372036854775807 / n) < RString[recv].len
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("argument too big"), 16)
    end
    total = n * RString[recv].len
    if !zr_memory_made_p(total)
      return zr_no_memory()
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if total > 0
      # As rb_str_times: one copy, then the copied bytes again until the
      # whole length, so the copies number the log of `n`, not `n`.
      zr_buf_str(b, recv)
      zr_buf_reserve(b, total + 1 - Buf[b].len)
      while Buf[b].len < total
        chunk = Buf[b].len <= total - Buf[b].len ? Buf[b].len : total - Buf[b].len
        zr_memcpy(Buf[b].ptr + Buf[b].len, Buf[b].ptr, chunk)
        Buf[b].len = Buf[b].len + chunk
      end
    end
    # No copy keeps no coderange: rb_str_times returns early for 0.
    if n == 0
      return zr_str_copy_encoding(zr_buf_take(b), recv)
    end
    zr_str_copy_coderange(zr_buf_take(b), recv)
  end

  # Appends an Integer as a character: a byte of a binary string, or a
  # UTF-8 sequence of a text string.
  #: (value, word) -> value
  def zr_str_concat_codepoint(recv, c)
    if zr_str_unit(recv) != 0
      # UTF-16 and UTF-32 encode a code point in Ruby code, which knows the
      # code units and their byte order.
      arg = Machine.slot(8)
      Machine.store64(arg, 0, Machine.word(zr_fix(c)))
      return zr_core_send(recv, Machine.id(:append_unit_point), 1, arg)
    end
    # A multibyte encoding encodes a code point in Ruby code, which has its
    # tables. So does UTF-8 under a different name, which an error message
    # gives.
    if zr_enc_mb_p(zr_str_encoding_index(recv)) || zr_enc_utf8_like_p(zr_str_encoding_index(recv))
      arg = Machine.slot(8)
      Machine.store64(arg, 0, Machine.word(zr_fix(c)))
      return zr_core_send(recv, Machine.id(:append_mb_point), 1, arg)
    end
    # rb_str_concat: a binary or US-ASCII String takes a byte, and any
    # other single-byte encoding has no code past one, which Integer#chr
    # names with the encoding (rb_enc_codelen).
    index = zr_str_encoding_index(recv)
    if !zr_str_wide_p(recv) && c > 255 && index != ENC_BINARY && index != ENC_USASCII
      arg = Machine.slot(8)
      Machine.store64(arg, 0, Machine.word(zr_fix(c)))
      return zr_core_send(recv, Machine.id(:append_mb_point), 1, arg)
    end
    limit = zr_str_wide_p(recv) ? 1114111 : 255
    if zr_str_wide_p(recv) && c >= 55296 && c <= 57343
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("invalid codepoint 0x"), 20)
      shift = 12
      while shift >= 0
        digit = (c >> shift) & 15
        zr_buf_byte(b, digit < 10 ? 48 + digit : 55 + digit)
        shift -= 4
      end
      zr_buf_push(b, Machine.bytes(" in UTF-8"), 9)
      return zr_raise_buf(zr_core_class(Machine.id(:RangeError)), b)
    end
    if c < 0 || c > limit
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_long(b, c)
      zr_buf_push(b, Machine.bytes(" out of char range"), 18)
      return zr_raise_buf(zr_core_class(Machine.id(:RangeError)), b)
    end
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    zr_str_forget_broken(recv)
    # Writes one byte directly onto a String whose characters are bytes. A
    # separate String for the one byte costs a cell, a malloc and a copy, and
    # `out << byte` is how a program writes bytes: `Array#pack` writes each
    # byte of each integer that way, which is four cells for an `L<` and
    # eight for a `Q<`.
    if c < 128 || !zr_str_wide_p(recv)
      return zr_str_append_byte(recv, c)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if c < 2048
      zr_buf_byte(b, 192 | (c >> 6))
      zr_buf_byte(b, 128 | (c & 63))
    elsif c < 65536
      zr_buf_byte(b, 224 | (c >> 12))
      zr_buf_byte(b, 128 | ((c >> 6) & 63))
      zr_buf_byte(b, 128 | (c & 63))
    else
      zr_buf_byte(b, 240 | (c >> 18))
      zr_buf_byte(b, 128 | ((c >> 12) & 63))
      zr_buf_byte(b, 128 | ((c >> 6) & 63))
      zr_buf_byte(b, 128 | (c & 63))
    end
    zr_str_append(recv, zr_str_copy_encoding(zr_buf_take(b), recv))
  end

  # Appends one byte. What `s` knows of its bytes is then as
  # rb_str_buf_cat_byte and rb_str_concat have it: a byte above ASCII makes
  # an ASCII String binary if it was US-ASCII.
  #: (value, word) -> value
  def zr_str_append_byte(s, c)
    index = zr_str_encoding_index(s)
    cr = RBasic[s].flags & FL_CR_MASK
    n = RString[s].len + 1
    if n == 1 && (index == ENC_BINARY || index == ENC_USASCII)
      cr = FL_CR_7BIT
    end
    if !zr_str_room_p(s, n)
      return zr_no_memory()
    end
    Machine.store8(RString[s].ptr + n - 1, 0, Machine.i8(c))
    RString[s].len = n
    Machine.store8(RString[s].ptr + n, 0, Machine.i8(0))
    if cr == FL_CR_7BIT
      zr_str_set_coderange(s, c < 128 ? FL_CR_7BIT : FL_CR_VALID)
      if c >= 128 && index == ENC_USASCII
        zr_str_set_binary(s)
      end
    end
    s
  end

  # str_modify_keep_cr: `s` changes, and keeps what it knows of its bytes,
  # unless it is broken text. More bytes can complete a character of that.
  #: (value) -> void
  def zr_str_forget_broken(s)
    if (RBasic[s].flags & FL_CR_MASK) == FL_CR_BROKEN
      zr_str_modified(s)
    end
  end
  inline :zr_str_forget_broken

  # Writes the bytes of `other` after the bytes of `s`, and changes nothing
  # else that `s` knows of itself. The two can be one String. False, and
  # nothing changed, when memory has no room.
  #: (value, value) -> bool
  def zr_str_extend_p(s, other)
    len = RString[s].len
    more = RString[other].len
    if len + more > RString[s].capa
      return zr_str_extend_full_p(s, other)
    end
    zr_copy_bytes(RString[s].ptr + len, RString[other].ptr, more)
    RString[s].len = len + more
    Machine.store8(RString[s].ptr + len + more, 0, Machine.i8(0))
    true
  end

  # zr_str_extend_p for a String whose buffer is too small.
  #: (value, value) -> bool
  def zr_str_extend_full_p(s, other)
    n = RString[s].len + RString[other].len
    if !zr_memory_p(zr_str_grown_capa(s, n) + 1)
      return false
    end
    zr_str_grow(s, n)
    zr_str_extend_p(s, other)
  end
  slow :zr_str_extend_full_p

  # Appends the bytes of `other` to `recv`, whatever the encoding of each.
  # The write buffer of an IO takes text as bytes.
  #: (value, value) -> value
  def zr_str_cat_bytes(recv, other)
    if !zr_str_extend_p(recv, other)
      return zr_no_memory()
    end
    zr_str_modified(recv)
    recv
  end

  # Appends the String `other` to `s`, as rb_str_buf_append does. ASCII
  # onto text in one of the three common encodings changes nothing that `s`
  # knows of its bytes, so a text that grows piece by piece is never
  # scanned as a whole: only each piece is, and it keeps the answer.
  #: (value, value) -> value
  def zr_str_append(s, other)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    zr_str_forget_broken(s)
    if zr_str_coderange(other) == FL_CR_7BIT && zr_plain_encoding_p(zr_str_encoding_index(s))
      zr_str_extend_p(s, other) ? s : zr_no_memory()
    else
      zr_str_append_text(s, other)
    end
  end

  # The other cases of zr_str_append, which rb_enc_cr_str_buf_cat decides.
  # The coderange of `other` is known.
  #: (value, value) -> value
  def zr_str_append_text(s, other)
    index = zr_str_encoding_index(s)
    own = zr_str_encoding_index(other)
    cr = RBasic[s].flags & FL_CR_MASK
    piece = RBasic[other].flags & FL_CR_MASK
    # An empty String is ASCII, scanned or not, except to the short way that
    # ruby has for valid text in one of the three common encodings.
    if RString[s].len == 0 && !(piece == FL_CR_VALID && index == own && zr_plain_encoding_p(index))
      cr = FL_CR_7BIT
    end
    if index != own
      if !zr_enc_ascii_compat_p(index) || !zr_enc_ascii_compat_p(own)
        if RString[other].len == 0
          return s
        end
        if RString[s].len != 0
          return zr_str_join_incompatible(s, other)
        end
        index = own
      else
        if cr == 0 && (index == ENC_BINARY || piece != FL_CR_7BIT)
          cr = zr_str_coderange(s)
        end
        if piece != FL_CR_7BIT
          if cr != FL_CR_7BIT
            return zr_str_join_incompatible(s, other)
          end
          index = own
        end
      end
    end
    if !zr_str_extend_p(s, other)
      return zr_no_memory()
    end
    zr_str_set_index(s, index)
    zr_str_set_coderange(s, zr_str_coderange_and(cr, piece))
    s
  end

  # Appends `len` bytes of `other` from byte `from` to `recv`, another
  # String, with no String between: `gsub` joins the text between its
  # matches this way.
  #: (value, value, value, value) -> value
  def zr_str_cat_range(recv, other, from, len)
    count = zr_fix2long(len)
    n = RString[recv].len + count
    if !zr_str_room_p(recv, n)
      return zr_no_memory()
    end
    zr_memcpy(RString[recv].ptr + RString[recv].len, RString[other].ptr + zr_fix2long(from), count)
    RString[recv].len = n
    Machine.store8(RString[recv].ptr + n, 0, Machine.i8(0))
    zr_str_modified(recv)
    recv
  end

  # `<<` appends in place. A frozen receiver raises before the operand is
  # looked at.
  #: (value, word, ptr, value, value) -> value
  def zr_str_concat(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if zr_fixnum_p(Machine.value(Machine.load64(argv, 0)))
      return zr_str_concat_codepoint(recv, zr_fix2long(Machine.value(Machine.load64(argv, 0))))
    end
    other = Machine.value(Machine.load64(argv, 0))
    if zr_big_p(other)
      # rb_str_concat: no code point is that wide.
      return zr_raise_msg(zr_core_class(Machine.id(:RangeError)), Machine.bytes("bignum out of char range"), 24)
    end
    other = zr_str_operand(other)
    return other if other == QUNDEF
    zr_str_append(recv, other)
  end

  # `concat`: appends the arguments in order, as `<<` appends one. It joins
  # two or more arguments first, as CRuby does, so `s.concat(s, s)` appends
  # `s` as it was and a bad argument appends nothing.
  #: (value, word, ptr, value, value) -> value
  def zr_str_concat_m(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if argc < 2
      return argc == 0 ? recv : zr_str_concat(recv, argc, argv, cref, blk)
    end
    joined = zr_str_new(Machine.bytes(""), 0)
    zr_str_set_index(joined, zr_str_encoding_index(recv))
    i = 0
    while i < argc
      r = zr_str_concat(joined, 1, argv + (i * 8), cref, blk)
      return r if r == QUNDEF
      i += 1
    end
    zr_str_append(recv, joined)
  end

  # Compares two byte strings bytewise; on a shared prefix, the shorter is
  # first. Returns -1, 0 or 1. It compares eight bytes at a time. The words
  # are little-endian, so in two words that differ, the first different
  # byte is the lowest, and its bit is the lowest bit set in their
  # difference.
  #: (ptr, word, ptr, word) -> word
  def zr_bytes_cmp(a, alen, b, blen)
    n = alen < blen ? alen : blen
    i = 0
    while i + 8 <= n
      x = Machine.load64(a + i, 0)
      y = Machine.load64(b + i, 0)
      if x != y
        k = Machine.ctz(x ^ y) & 56
        return ((x >> k) & 255) < ((y >> k) & 255) ? 0 - 1 : 1
      end
      i += 8
    end
    while i < n
      x = Machine.u8(Machine.load8(a + i, 0))
      y = Machine.u8(Machine.load8(b + i, 0))
      if x != y
        return x < y ? 0 - 1 : 1
      end
      i += 1
    end
    if alen == blen
      return 0
    end
    alen < blen ? 0 - 1 : 1
  end

  # `String#<=>`: bytewise, and nil for any other type.
  #: (value, value) -> value
  def zr_str_cmp(recv, other)
    if !zr_cell_p(other, T_STRING)
      return zr_str_cmp_other(recv, other)
    end
    zr_fix(zr_str_order(recv, other))
  end

  # The order of two Strings (rb_str_cmp): -1, 0 or 1. Equal bytes that do
  # not compare are in the order of their encodings.
  #: (value, value) -> word
  def zr_str_order(a, b)
    r = zr_bytes_cmp(RString[a].ptr, RString[a].len, RString[b].ptr, RString[b].len)
    if r != 0 || zr_str_comparable(a, b)
      return r
    end
    zr_str_encoding_index(a) < zr_str_encoding_index(b) ? 0 - 1 : 1
  end

  # rb_str_cmp_m for an operand that is not a String. If the operand has
  # `to_str`, the result of `to_str` compares. Otherwise the code calls the
  # operand's own `<=>` with the receiver and inverts the result, as
  # rb_invcmp does.
  #: (value, value) -> value
  def zr_str_cmp_other(recv, other)
    slot = Machine.slot(8)
    if !zr_special_p(other) && zr_find_method(zr_class_of(other), Machine.id(:to_str)) != 0
      s = zr_send(other, Machine.id(:to_str), 0, 0)
      return s if s == QUNDEF
      if zr_cell_p(s, T_STRING)
        return zr_str_cmp(recv, s)
      end
      # rb_check_string_type: a to_str that gives neither a String nor
      # nil is an error.
      if s != QNIL
        return zr_raise_gives(other, Machine.bytes("String"), 6, Machine.bytes("#to_str gives "), 14, s)
      end
    end
    Machine.store64(slot, 0, Machine.word(recv))
    r = zr_send(other, Machine.id(:<=>), 1, slot)
    if r == QUNDEF || r == QNIL
      return r
    end
    sign = zr_cmpint(r, other, recv)
    return sign if sign == QUNDEF
    zr_fix(0 - zr_fix2long(sign))
  end

  # Two strings compare only when they have the same encoding, or when both
  # are all ASCII.
  #: (value, value) -> bool
  def zr_str_comparable(a, b)
    zr_str_encoding_index(a) == zr_str_encoding_index(b) || RString[a].len == 0 || RString[b].len == 0 || (zr_str_ascii_only(a) && zr_str_ascii_only(b))
  end

  # Same as `zr_str_ascii_bytes_p`, under the name that the rest of the
  # kernel uses. The result is kept as the coderange, so a String-keyed
  # Hash does not scan a key again on each lookup. `zr_str_modified` and a
  # new encoding clear it, so the kept result is never stale.
  #: (value) -> bool
  def zr_str_ascii_only(s)
    zr_str_ascii_bytes_p(s)
  end

  # `String#ascii_only?`, with the same kept result.
  #: (value) -> value
  def zr_str_ascii_only_m(s)
    zr_bool(zr_str_ascii_bytes_p(s))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_str_eq(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if !zr_cell_p(other, T_STRING)
      return Machine.value(QFALSE)
    end
    zr_str_same(recv, other)
  end

  # Whether the Strings `a` and `b` are equal, as `==` and `eql?` compare
  # them (rb_str_hash_cmp).
  #: (value, value) -> value
  def zr_str_same(a, b)
    zr_bool(zr_bytes_eq(RString[a].ptr, RString[a].len, RString[b].ptr, RString[b].len) && zr_str_comparable(a, b))
  end

  # Whether two Strings hold the same bytes, with no send: the core's bang
  # forms ask this of their result, so a String#== that the program
  # writes does not run.
  #: (value, value) -> value
  def zr_str_same_bytes_m(a, b)
    zr_bool(zr_bytes_eq(RString[a].ptr, RString[a].len, RString[b].ptr, RString[b].len))
  end

  # `String#==`: compares another String by its bytes. For any other value
  # that responds to to_str, it calls `other == self`, as CRuby's
  # rb_str_equal does. `eql?` keeps the plain rule of zr_str_eq.
  #: (value, word, ptr, value, value) -> value
  def zr_str_equal(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_cell_p(other, T_STRING)
      return zr_str_eq(recv, argc, argv, cref, blk)
    end
    zr_eq_by_conversion(recv, other, Machine.id(:to_str), Machine.id(:==))
  end

  # The count of characters. A text known as ASCII, the usual one, has as
  # many as bytes.
  #: (value) -> value
  def zr_str_length_m(s)
    if zr_str_known_ascii_p(s)
      return zr_fix(RString[s].len)
    end
    zr_str_length_counted(s)
  end

  #: (value) -> value
  def zr_str_length_counted(s)
    zr_fix(zr_str_char_count(s))
  end

  # Whether each byte is a character: a byte-oriented encoding, or text
  # with no non-ASCII byte.
  #: (value) -> bool
  def zr_str_bytes_are_chars(s)
    if zr_str_unit(s) != 0
      return RString[s].len == 0
    end
    if !zr_str_wide_p(s) && !zr_str_mb_p(s)
      return true
    end
    n = RString[s].len
    i = 0
    while i < n
      if Machine.u8(Machine.load8(RString[s].ptr + i, 0)) >= 128
        return false
      end
      i += 1
    end
    true
  end

  #: (value) -> value
  def zr_str_ascii_check(s)
    zr_bool(zr_str_bytes_are_chars(s))
  end

  # Returns the byte length of the character at byte `off`: a whole UTF-8
  # sequence, a UTF-16 or UTF-32 character, else one byte.
  #: (value, word) -> word
  def zr_str_char_len_at(s, off)
    # Only the flag, never a scan, because this runs once for each character.
    if zr_str_known_ascii_p(s)
      return 1
    end
    if !zr_str_wide_p(s)
      unit = zr_str_unit(s)
      if unit != 0
        return zr_unit_char_len(s, off, unit)
      end
      if zr_str_mb_p(s)
        wide = zr_str_mb_len(s, off)
        return wide == 0 ? 1 : wide
      end
      return 1
    end
    len = zr_utf8_char_len(RString[s].ptr + off, RString[s].len - off)
    len == 0 ? 1 : len
  end

  # str_check_byte_pos: whether a character starts at byte `at`, or the text
  # ends there.
  #: (value, value) -> value
  def zr_str_char_head_m(s, at)
    p = RString[s].ptr
    head = p + zr_fix2long(at)
    zr_bool(zr_onig_left_adjust(zr_enc_descriptor(zr_str_encoding_index(s)), p, head, p + RString[s].len) == head)
  end

  # Whether each byte of `s` is a character (single_byte_optimizable): it is
  # ASCII, or its encoding has no longer character. A scan that found the
  # bytes ASCII gives the result first, with one flag check.
  #: (value) -> bool
  def zr_str_single_byte_p(s)
    zr_str_known_ascii_p(s) || zr_str_bytes_are_chars_p(s)
  end
  inline :zr_str_single_byte_p

  #: (value) -> bool
  def zr_str_bytes_are_chars_p(s)
    (!zr_str_wide_p(s) && zr_str_unit(s) == 0 && !zr_str_mb_p(s)) || zr_str_ascii_bytes_p(s)
  end

  #: (value) -> word
  def zr_str_char_count(s)
    n = RString[s].len
    if zr_str_single_byte_p(s)
      return n
    end
    # Valid UTF-8 is counted eight bytes at a time. One scan decides that it
    # is valid, and the flag then keeps that result.
    if zr_str_encoding_index(s) == ENC_UTF8 && zr_str_valid_p(s) == QTRUE
      return zr_utf8_char_count(RString[s].ptr, n)
    end
    # The count of a UTF-16 text tells whether it is valid (rb_enc_strlen_cr).
    if zr_str_unit(s) == 2
      zr_str_coderange(s)
    end
    count = 0
    i = 0
    while i < n
      i += zr_str_char_len_at(s, i)
      count += 1
    end
    count
  end

  # Returns the byte offset of character `index` in `n` bytes of valid
  # UTF-8, or -1 past the end: the place of the next byte that starts a
  # character once `index` of them are behind. It passes eight bytes at a
  # time while they hold no more starts than it still needs, as
  # `zr_utf8_char_count` counts them.
  #: (ptr, word, word) -> word
  def zr_utf8_char_offset(p, n, index)
    need = index
    i = 0
    while i + 8 <= n
      w = Machine.load64(p + i, 0)
      starts = 8 - Machine.popcnt((w >> 7) & ((w >> 6) ^ (0 - 1)) & 0x0101010101010101)
      if starts > need
        break
      end
      need -= starts
      i += 8
    end
    while i < n
      if (Machine.u8(Machine.load8(p + i, 0)) & 0xC0) != 0x80
        if need == 0
          return i
        end
        need -= 1
      end
      i += 1
    end
    need == 0 ? n : 0 - 1
  end

  # Returns the number of characters in `n` bytes of valid UTF-8: all bytes
  # except the continuation bytes, which are `10xxxxxx`. It counts eight
  # bytes at a time (`popcnt` of one bit for each byte), then one at a time.
  #: (ptr, word) -> word
  def zr_utf8_char_count(p, n)
    count = n
    i = 0
    while i + 8 <= n
      w = Machine.load64(p + i, 0)
      count -= Machine.popcnt((w >> 7) & ((w >> 6) ^ (0 - 1)) & 0x0101010101010101)
      i += 8
    end
    while i < n
      if (Machine.u8(Machine.load8(p + i, 0)) & 0xC0) == 0x80
        count -= 1
      end
      i += 1
    end
    count
  end

  # Returns the byte offset of character `index` (a negative index counts
  # from the end). The character count maps to the end. Past that, -1.
  #: (value, word) -> word
  def zr_str_char_offset(s, index)
    n = RString[s].len
    # One byte for each character: the index is the offset.
    if zr_str_single_byte_p(s)
      if index < 0
        index += n
      end
      if index < 0 || index > n
        return 0 - 1
      end
      return index
    end
    if index < 0
      index += zr_str_char_count(s)
      if index < 0
        return 0 - 1
      end
    end
    if zr_str_encoding_index(s) == ENC_UTF8 && zr_str_valid_p(s) == QTRUE
      return zr_utf8_char_offset(RString[s].ptr, n, index)
    end
    i = 0
    while index > 0
      if i >= n
        return 0 - 1
      end
      i += zr_str_char_len_at(s, i)
      index -= 1
    end
    i
  end

  #: (value, value) -> value
  def zr_str_char_offset_m(s, index)
    off = zr_str_char_offset(s, zr_fix2long(index))
    off < 0 ? Machine.value(QNIL) : zr_fix(off)
  end

  # Returns the character index of byte `off`.
  #: (value, value) -> value
  def zr_str_byte_to_char(s, off)
    stop = zr_fix2long(off)
    # One byte for each character: the offset is the index.
    if zr_str_single_byte_p(s)
      return off
    end
    if zr_str_encoding_index(s) == ENC_UTF8 && zr_str_valid_p(s) == QTRUE && stop <= RString[s].len
      return zr_fix(zr_utf8_char_count(RString[s].ptr, stop))
    end
    i = 0
    count = 0
    while i < stop
      i += zr_str_char_len_at(s, i)
      count += 1
    end
    zr_fix(count)
  end

  # The byte after the `count` characters of `s` that begin at byte `from`,
  # or the end of the text if it has fewer.
  #: (value, word, word) -> word
  def zr_str_after_chars(s, from, count)
    n = RString[s].len
    if zr_str_single_byte_p(s)
      return count < n - from ? from + count : n
    end
    # Each character has at least one byte.
    if count >= n - from
      return n
    end
    if zr_str_encoding_index(s) == ENC_UTF8 && zr_str_valid_p(s) == QTRUE
      at = zr_utf8_char_offset(RString[s].ptr + from, n - from, count)
      return at < 0 ? n : from + at
    end
    to = from
    while count > 0 && to < n
      to += zr_str_char_len_at(s, to)
      count -= 1
    end
    to
  end

  #: (value, value) -> value
  def zr_str_char_len_at_m(s, off)
    zr_fix(zr_str_char_len_at(s, zr_fix2long(off)))
  end

  # Returns the code point that CESU-8 encodes in the `width` bytes at `p`:
  # two or three bytes as in UTF-8, or six bytes that contain a surrogate
  # pair.
  #: (ptr, word) -> word
  def zr_cesu8_point(p, width)
    if width == 2
      return ((Machine.u8(Machine.load8(p, 0)) & 31) << 6) | (Machine.u8(Machine.load8(p + 1, 0)) & 63)
    end
    high = ((Machine.u8(Machine.load8(p, 0)) & 15) << 12) | ((Machine.u8(Machine.load8(p + 1, 0)) & 63) << 6) | (Machine.u8(Machine.load8(p + 2, 0)) & 63)
    if width < 6
      return high
    end
    low = ((Machine.u8(Machine.load8(p + 4, 0)) & 63) << 6) | (Machine.u8(Machine.load8(p + 5, 0)) & 63)
    65536 + ((high - 55296) << 10) + (low & 1023)
  end

  # Returns the code point of the first character.
  #: (value) -> value
  def zr_str_ord(s)
    if RString[s].len == 0
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("empty string"), 12)
    end
    zr_str_ord_at(s, 0)
  end

  # Returns the code point of the character that starts at byte `off`. A
  # loop over the characters reads it without a String for each character.
  #: (value, value) -> value
  def zr_str_ord_at_m(s, off)
    zr_str_ord_at(s, zr_fix2long(off))
  end

  #: (value, word) -> value
  def zr_str_ord_at(s, off)
    n = RString[s].len - off
    unit = zr_str_unit(s)
    if unit != 0
      width = zr_unit_char_len(s, off, unit)
      if !zr_unit_char_valid_p(s, off, width, unit)
        b = Machine.slot(Buf.size)
        zr_buf_init(b)
        zr_buf_push(b, Machine.bytes("invalid byte sequence in "), 25)
        zr_buf_unit_name(b, zr_str_encoding_index(s))
        return zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
      end
      return zr_fix(zr_unit_point(s, off, width, unit))
    end
    p = RString[s].ptr + off
    c = Machine.u8(Machine.load8(p, 0))
    if c >= 128 && zr_str_encoding_index(s) == ENC_USASCII
      return zr_str_bad_bytes(s)
    end
    # In a multibyte encoding, the number of a character is the number that
    # its bytes give, as rb_enc_codepoint does: EUC-JP's A4 A2 is 42146.
    if c >= 128 && zr_str_mb_p(s)
      width = zr_str_mb_len(s, off)
      if width == 0
        return zr_str_bad_bytes(s)
      end
      if zr_str_encoding_index(s) == ENC_CESU8
        return zr_fix(zr_cesu8_point(p, width))
      end
      v = 0
      k = 0
      while k < width
        v = (v << 8) | Machine.u8(Machine.load8(p + k, 0))
        k += 1
      end
      return zr_fix(v)
    end
    if c < 128 || !zr_str_wide_p(s)
      return zr_fix(c)
    end
    len = zr_utf8_char_len(p, n)
    if len == 0
      return zr_str_bad_bytes(s)
    end
    cp = c & ((1 << (7 - len)) - 1)
    i = 1
    while i < len
      cp = (cp << 6) | (Machine.u8(Machine.load8(p + i, 0)) & 63)
      i += 1
    end
    zr_fix(cp)
  end

  # US-ASCII stops at 128, UTF-8 needs whole sequences, and every other
  # encoding of this runtime accepts any byte.
  #: (value) -> value
  def zr_str_valid_p(s)
    zr_bool(zr_str_coderange(s) != FL_CR_BROKEN)
  end

  #: (value) -> value
  def zr_str_valid_scan(s)
    if zr_str_encoding_index(s) == ENC_USASCII
      return zr_bool(zr_str_ascii_bytes_p(s))
    end
    unit = zr_str_unit(s)
    if unit != 0
      at = 0
      while at < RString[s].len
        width = zr_unit_char_len(s, at, unit)
        if !zr_unit_char_valid_p(s, at, width, unit)
          return Machine.value(QFALSE)
        end
        at += width
      end
      return Machine.value(QTRUE)
    end
    if zr_str_mb_p(s)
      stop = RString[s].len
      at = 0
      while at < stop
        width = zr_str_mb_len(s, at)
        if width == 0
          return Machine.value(QFALSE)
        end
        at += width
      end
      return Machine.value(QTRUE)
    end
    if !zr_str_wide_p(s)
      return Machine.value(QTRUE)
    end
    n = RString[s].len
    i = 0
    while i < n
      # A run of ASCII, eight bytes at a time, is valid as it is.
      while i + 8 <= n && (Machine.load64(RString[s].ptr + i, 0) & Machine.word(0x8080808080808080)) == 0
        i += 8
      end
      if i < n
        if Machine.u8(Machine.load8(RString[s].ptr + i, 0)) >= 128 && zr_utf8_char_len(RString[s].ptr + i, n - i) == 0
          return Machine.value(QFALSE)
        end
        i += zr_str_char_len_at(s, i)
      end
    end
    Machine.value(QTRUE)
  end

  # The kinds of zr_str_map_case: capitals, small letters, the other case of
  # each letter, and small letters after a capital.
  CASE_UP = 1
  CASE_DOWN = 2
  CASE_SWAP = 3
  CASE_TITLE = 4

  # The bit that tells a capital from a small letter, set in each byte of
  # `w` that is a letter. `w` has eight ASCII characters. The letters are
  # from the first byte that `from` takes to 128 up to the one before the
  # byte that `after` takes there.
  #: (ptr, ptr, ptr) -> ptr
  def zr_ascii_letters(w, from, after)
    (Machine.uadd_wrap(w, from) & (Machine.uadd_wrap(w, after) ^ Machine.ptr(-1)) & Machine.ptr(-0x7F7F_7F7F_7F7F_7F80)) >> 2
  end

  # Returns a copy of `s`, which is all ASCII, with its letters changed to
  # the kind `how`.
  #: (value, word) -> value
  def zr_str_map_case(s, how)
    up = Machine.ptr((how & 1) == 0 ? 0 : -1)
    down = Machine.ptr(how >= CASE_DOWN ? -1 : 0)
    n = RString[s].len
    copy = zr_str_made(n)
    return copy if copy == QUNDEF
    from = RString[s].ptr
    to = RString[copy].ptr
    i = 0
    while i < n
      # The last eight bytes are read in one piece too, some of them again.
      at = i + 8 <= n ? i : n - 8
      if at >= 0
        w = Machine.ptr(Machine.load64(from + at, 0))
      else
        at = i
        w = Machine.ptr(Machine.u8(Machine.load8(from + i, 0)))
      end
      small = zr_ascii_letters(w, Machine.ptr(0x1F1F_1F1F_1F1F_1F1F), Machine.ptr(0x0505_0505_0505_0505))
      large = zr_ascii_letters(w, Machine.ptr(0x3F3F_3F3F_3F3F_3F3F), Machine.ptr(0x2525_2525_2525_2525))
      w ^= (small & up) | (large & down)
      if n >= 8
        Machine.store64(to + at, 0, Machine.word(w))
        i = at + 8
      else
        Machine.store8(to + at, 0, Machine.i8(Machine.word(w)))
        i += 1
      end
    end
    if how == CASE_TITLE && n > 0
      c = Machine.u8(Machine.load8(from, 0))
      Machine.store8(to, 0, Machine.i8(c >= 97 && c <= 122 ? c - 32 : c))
    end
    zr_str_copy_encoding(copy, s)
  end

  # The core's own case mapping, which skips any String method that a
  # program adds.
  #: (value, value) -> value
  def zr_str_map_case_m(s, how)
    zr_str_map_case(s, zr_fix2long(how))
  end

  # The same for a call with no option. Nil for text that is not ASCII, or in
  # an encoding that can have rules of its own.
  #: (value, value) -> value
  def zr_str_case_plain(s, how)
    index = zr_str_encoding_index(s)
    if !zr_plain_encoding_p(index) || !zr_str_ascii_only(s)
      return Machine.value(QNIL)
    end
    zr_str_map_case(s, zr_fix2long(how))
  end

  # `String#reverse`. It finds the characters from the front, where they
  # start, and puts each one in its place from the back. An invalid byte is
  # one character.
  #: (value) -> value
  def zr_str_reverse(recv)
    n = RString[recv].len
    if n < 2
      return zr_str_copy_m(recv)
    end
    known = RBasic[recv].flags & FL_CR_MASK
    out = zr_str_made(n)
    return out if out == QUNDEF
    from = RString[recv].ptr
    to = RString[out].ptr + n
    i = 0
    if zr_str_single_byte_p(recv)
      while i + 8 <= n
        Machine.store64(to - i, -8, Machine.bswap(Machine.load64(from + i, 0)))
        i += 8
      end
      while i < n
        Machine.store8(to - i, -1, Machine.load8(from + i, 0))
        i += 1
      end
    else
      while i < n
        len = zr_str_char_len_at(recv, i)
        i += len
        zr_copy_bytes(to - i, from + i - len, len)
      end
    end
    zr_str_copy_encoding(out, recv)
    zr_str_set_coderange(out, known == FL_CR_BROKEN ? 0 : known)
    out
  end

  # Returns the byte index of `needle` in `hay` from `from`, or -1. A
  # needle that is not valid in its encoding never matches, as
  # rb_str_index decides.
  #: (value, value, word) -> word
  def zr_str_find(hay, needle, from)
    if zr_str_valid_p(needle) == QFALSE
      return 0 - 1
    end
    zr_bytes_find(RString[hay].ptr, RString[hay].len, RString[needle].ptr, RString[needle].len, from)
  end

  # Returns the offset of the `m` bytes at `needle` in the `n` bytes at
  # `hay`, at or after byte `from`, or -1. An empty needle is found at
  # `from`, which some libc memmem implementations do not return when the
  # rest is empty.
  #: (ptr, word, ptr, word, word) -> word
  def zr_bytes_find(hay, n, needle, m, from)
    if from + m > n
      return 0 - 1
    end
    if m == 0
      return from
    end
    p = Libc.memmem(hay + from, n - from, needle, m)
    if p == 0
      return 0 - 1
    end
    p - hay
  end

  #: (word) -> bool
  def zr_blank_byte_p(b)
    b == 32 || (b >= 9 && b <= 13)
  end

  #: (value) -> value
  def zr_str_empty_p_m(s)
    zr_bool(RString[s].len == 0)
  end

  # `to_sym`: a Symbol is its bytes and their encoding, the key that
  # rb_str_intern uses. ASCII text gives the same Symbol in every encoding.
  # Broken text raises an error, but ruby does not look for it in US-ASCII,
  # UTF-16 and UTF-32 (sym_check_asciionly).
  #: (value) -> value
  def zr_str_to_sym(recv)
    if RString[recv].len == 0 || zr_str_ascii_bytes_p(recv)
      return zr_sym(zr_intern(RString[recv].ptr, RString[recv].len))
    end
    index = zr_str_encoding_index(recv)
    if index != ENC_USASCII && zr_enc_ascii_compat_p(index) && zr_str_valid_p(recv) == QFALSE
      return zr_symbol_broken(recv)
    end
    zr_sym(zr_intern_tagged(RString[recv].ptr, RString[recv].len, zr_enc_symbol_tag(index)))
  end

  # The EncodingError for text that names no Symbol, because it is broken
  # in its encoding.
  #: (value) -> value
  def zr_symbol_broken(str)
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(str))
    zr_core_send(zr_core_class(Machine.id(:Encoding)), Machine.id(:symbol_broken), 1, slot)
  end

  # The Symbol of the String `str`, or nil when there is none yet: it makes
  # none. Broken text is an error, in US-ASCII too.
  #: (value) -> value
  def zr_str_known_symbol(str)
    tag = 0
    unless RString[str].len == 0 || zr_str_ascii_bytes_p(str)
      index = zr_str_encoding_index(str)
      if zr_enc_ascii_compat_p(index) && zr_str_valid_p(str) == QFALSE
        return zr_symbol_broken(str)
      end
      tag = zr_enc_symbol_tag(index)
    end
    id = zr_symbol_index_find(RString[str].ptr, RString[str].len, tag)
    id < 0 ? Machine.value(QNIL) : zr_sym(id)
  end

  # `+str`: returns the string itself unless it is frozen or chilled.
  # Otherwise it returns a copy that is not, with its encoding and class,
  # as rb_str_dup makes it.
  #: (value) -> value
  def zr_str_uplus(recv)
    if zr_frozen_p(recv) || zr_str_chilled_p(recv)
      copy = zr_str_copied(RString[recv].ptr, RString[recv].len)
      return copy if copy == QUNDEF
      zr_str_exact_copy(copy, recv)
      RBasic[copy].klass = zr_real_class(recv)
      return copy
    end
    recv
  end

  # `-str`, as CRuby's str_uminus decides. A bare String (class String, no
  # ivars) is interned: itself when it is frozen, else a copy of its bytes
  # and encoding. Any other String is not interned: a frozen one returns
  # itself, and an unfrozen one returns a frozen copy of its class.
  #: (value) -> value
  def zr_str_uminus(recv)
    bare = RBasic[recv].klass == zr_global(G_STRING) && (RBasic[recv].flags & FL_EXIVAR) == 0
    if zr_frozen_p(recv)
      return bare ? zr_str_intern(recv) : recv
    end
    if zr_real_class(recv) != zr_global(G_STRING)
      copy = zr_str_copied(RString[recv].ptr, RString[recv].len)
      return copy if copy == QUNDEF
      zr_str_exact_copy(copy, recv)
      RBasic[copy].klass = zr_real_class(recv)
      RBasic[copy].flags = RBasic[copy].flags | FL_FREEZE
      return copy
    end
    zr_fstring_copy(recv, zr_value_code(recv))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_obj_freeze(recv, argc, argv, cref, blk)
    if zr_stood_in_p(recv, Machine.id(:freeze))
      return zr_core_send(recv, Machine.id(:freeze), 0, Machine.ptr(0))
    end
    # rb_mod_freeze: only a class's ractor freezes it; a frozen one stays
    # a no-op for every ractor.
    if !zr_special_p(recv) && (zr_type(recv) == T_CLASS || zr_type(recv) == T_MODULE) && !zr_frozen_p(recv)
      owned = zr_class_owner_check(recv)
      return owned if owned == QUNDEF
    end
    unless zr_special_p(recv)
      if zr_type(recv) == T_STRING && !zr_frozen_p(recv)
        # rb_str_freeze resizes the String first, which a locked one refuses.
        return zr_frozen_error(recv) if (RBasic[recv].flags & FL_LOCKED) != 0
        zr_str_freeze_trim(recv)
      end
      zr_freeze_cell(recv)
    end
    recv
  end

  # rb_obj_freeze_inline: marks a heap object frozen, with no check. Its
  # singleton class freezes with it, and that one's own singleton class, up
  # the chain (rb_freeze_singleton_class). A hidden object (a C extension's
  # TypedData of class 0) has no class.
  #: (value) -> void
  def zr_freeze_cell(v)
    RBasic[v].flags = (RBasic[v].flags | FL_FREEZE) & (zr_type(v) == T_STRING ? FL_CHILLED_CLEAR : 0 - 1)
    k = RBasic[v].klass
    while k != 0 && zr_singleton_p(k) && !zr_frozen_p(k) && RClass[k].attached == v
      RBasic[k].flags = RBasic[k].flags | FL_FREEZE
      v = k
      k = RBasic[v].klass
    end
  end

  # Freezes an Array or Hash literal that a
  # `# shareable_constant_value: literal` constant contains, while it is
  # built. It sets only the flag and sends nothing, as compile.c freezes
  # the object that it made at compile time.
  #: (value) -> value
  def zr_literal_freeze(v)
    RBasic[v].flags = RBasic[v].flags | FL_FREEZE
    v
  end

  #: (value, word, ptr, value, value) -> value
  def zr_obj_frozen_p(recv, argc, argv, cref, blk)
    if zr_stood_in_p(recv, Machine.id(:frozen?))
      return zr_core_send(recv, Machine.id(:frozen?), 0, Machine.ptr(0))
    end
    zr_bool(zr_frozen_p(recv))
  end

  # `succ` of an ASCII string: the rightmost alphanumeric run counts up
  # with carries, as in CRuby. A string with no alphanumerics increments
  # its last byte. The core does other strings.
  #: (value) -> value
  def zr_str_succ_ascii(recv)
    n = RString[recv].len
    if n == 0
      return zr_str_new(Machine.bytes(""), 0)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    # A carry can add one byte.
    if !zr_buf_room_p(b, n + 1)
      return zr_no_memory()
    end
    zr_buf_reserve(b, n + 1)
    zr_buf_push(b, RString[recv].ptr, n)
    p = Buf[b].ptr
    i = n - 1
    alnum = false
    while i >= 0
      c = Machine.u8(Machine.load8(p + i, 0))
      if zr_alnum_p(c)
        alnum = true
        break_here = false
        if c == 122
          Machine.store8(p + i, 0, Machine.i8(97))
        elsif c == 90
          Machine.store8(p + i, 0, Machine.i8(65))
        elsif c == 57
          Machine.store8(p + i, 0, Machine.i8(48))
        else
          Machine.store8(p + i, 0, Machine.i8(c + 1))
          break_here = true
        end
        if break_here
          return zr_buf_take(b)
        end
        # A carry past the leftmost alphanumeric inserts a new one. So does a
        # carry that would cross a gap into the other kind (a letter after a
        # digit, or a digit after a letter).
        j = i - 1
        while j >= 0 && !zr_alnum_p(Machine.u8(Machine.load8(p + j, 0)))
          j -= 1
        end
        if j >= 0 && j < i - 1 && (c <= 57) != (Machine.u8(Machine.load8(p + j, 0)) <= 57)
          j = 0 - 1
        end
        if j < 0
          first = c == 122 ? 97 : (c == 90 ? 65 : 49)
          zr_buf_byte(b, 0)
          p = Buf[b].ptr
          k = Buf[b].len - 1
          while k > i
            Machine.store8(p + k, 0, Machine.load8(p + k - 1, 0))
            k -= 1
          end
          Machine.store8(p + i, 0, Machine.i8(first))
          return zr_buf_take(b)
        end
        i = j
      else
        i -= 1
      end
    end
    unless alnum
      Machine.store8(p + n - 1, 0, Machine.i8(Machine.u8(Machine.load8(p + n - 1, 0)) + 1))
    end
    zr_buf_take(b)
  end

  #: (word) -> bool
  def zr_alnum_p(c)
    (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
  end

  # A String that a literal made in a file with no frozen_string_literal
  # setting (STR_CHILLED). It is not frozen, but its first change warns
  # that it will be frozen, and after that it is an ordinary String. The
  # bit is ruby 4.1's STR_CHILLED (RUBY_FL_USER2), which C reads (stringio's
  # str_chilled_p); a class's FL_TEMP_NAME shares it.
  FL_CHILLED = 1 << 14
  FL_CHILLED_CLEAR = 0 - FL_CHILLED - 1

  #: (ptr, word) -> value
  def zr_str_new_chilled(bytes, len)
    s = zr_str_new(bytes, len)
    RBasic[s].flags = RBasic[s].flags | FL_CHILLED
    s
  end

  #: (ptr, word, word) -> value
  def zr_str_new_chilled_at(bytes, len, index)
    s = zr_str_new_at(bytes, len, index)
    RBasic[s].flags = RBasic[s].flags | FL_CHILLED
    s
  end

  # Chills the new String `s`, as a literal of the program is.
  #: (value) -> value
  def zr_str_chill(s)
    RBasic[s].flags = RBasic[s].flags | FL_CHILLED
    s
  end

  #: (value) -> bool
  def zr_str_chilled_p(s)
    zr_cell_p(s, T_STRING) && (RBasic[s].flags & FL_CHILLED) != 0
  end

  # The same question for the core and its extensions (StringIO's
  # str_chilled_p).
  #: (value) -> value
  def zr_str_chilled_m(s)
    zr_bool(zr_str_chilled_p(s))
  end

  # Whether a change to `v` is refused because `v` is frozen, as
  # rb_check_frozen checks. A chilled String changes, and warns first when
  # deprecation warnings are on, as CHILLED_STRING_MUTATED does.
  #: (value) -> bool
  def zr_modify_frozen_p(v)
    if zr_special_p(v)
      true
    elsif (RBasic[v].flags & T_MASK) == T_STRING && (RBasic[v].flags & (FL_CHILLED | FL_SHARED | FL_LOCKED)) != 0
      zr_str_modify_marked_p(v)
    else
      (RBasic[v].flags & FL_FREEZE) != 0
    end
  end
  # Each write to a String checks this first, so the test of the flags is
  # in the writer's code. A String with one of these marks is a call.
  inline :zr_modify_frozen_p

  # The same for a String that is chilled, locked or shared. One that shares
  # its bytes gets a buffer of its own, with the room that it had. When memory
  # has none, the change is refused too, and zr_frozen_error says why.
  #: (value) -> bool
  def zr_str_modify_marked_p(v)
    if zr_str_sealed_p(v)
      return true
    end
    if zr_str_shared_p(v)
      root = SharedString[v].root
      return !zr_str_unshare_p(v, RString[root].ptr == RString[v].ptr ? RString[root].capa : RString[v].len)
    end
    false
  end

  # Whether a change of the whole text of `s` is refused. The String can
  # still share its old bytes, which the change drops.
  #: (value) -> bool
  def zr_str_sealed_p(s)
    if (RBasic[s].flags & FL_CHILLED) != 0
      zr_str_unchill(s)
    end
    (RBasic[s].flags & (FL_FREEZE | FL_LOCKED)) != 0
  end

  # STR_TMPLOCK: a String that IO::Buffer.for lends to its block (as
  # rb_str_locktmp marks it) refuses every change until the block ends.
  FL_LOCKED = 1 << 35

  #: (value) -> value
  def zr_str_locktmp_m(s)
    if (RBasic[s].flags & FL_LOCKED) != 0
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("temporal locking already locked string"), 38)
    end
    RBasic[s].flags = RBasic[s].flags | FL_LOCKED
    s
  end

  #: (value) -> value
  def zr_str_unlocktmp_m(s)
    if (RBasic[s].flags & FL_LOCKED) == 0
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("temporal unlocking already unlocked string"), 42)
    end
    RBasic[s].flags = RBasic[s].flags & (0 - FL_LOCKED - 1)
    s
  end

  #: (value) -> value
  def zr_modify_frozen_m(v)
    zr_bool(zr_modify_frozen_p(v))
  end

  # `Warning[:deprecated]`, as the core last set it.
  #: (value) -> value
  def zr_warn_deprecated_set(flag)
    Machine.store64(Machine.static(:warn_deprecated, 8), 0, flag == QNIL || flag == QFALSE ? 0 : 1)
    flag
  end

  #: (value) -> void
  def zr_str_unchill(s)
    RBasic[s].flags = RBasic[s].flags & FL_CHILLED_CLEAR
    if Machine.load64(Machine.static(:warn_deprecated, 8), 0) == 0 || zr_gvar_get(Machine.id(:$VERBOSE)) == QNIL
      return
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    created = zr_str_created_at(s)
    if created == QNIL
      zr_buf_push(b, Machine.bytes("literal string will be frozen in the future (run with --debug-frozen-string-literal for more information)"), 105)
    else
      # rb_warn_unchilled_literal: a second line names the place.
      zr_buf_push(b, Machine.bytes("literal string will be frozen in the future\n"), 44)
      zr_buf_str(b, created)
      zr_buf_push(b, Machine.bytes(": info: the string was created here"), 35)
    end
    slot = Machine.roots(1)
    Machine.store64(slot, 0, Machine.word(zr_buf_take(b)))
    r = zr_core_send(zr_core_class(Machine.id(:Warning)), Machine.id(:deprecated), 1, slot)
    # The check that called this returns true or false, so a warning that
    # raises is dropped here.
    if r == QUNDEF
      Task[zr_task()].pending = Machine.value(QNIL)
    end
  end

  # The same, for a file whose script encoding is not UTF-8: the literal
  # gets the encoding before any code reads its bytes.
  #: (ptr, word, word) -> value
  def zr_str_new_at(bytes, len, index)
    zr_str_set_index(zr_str_new(bytes, len), index)
  end

  # The one frozen String of a literal, which stays in `cell`, the word of
  # the literal's site. After that, the site reads the word with no call.
  #: (ptr, ptr, word, word) -> value
  def zr_str_literal_cell(cell, bytes, len, index)
    s = zr_str_pinned(bytes, len, index)
    Machine.store64(cell, 0, Machine.word(s))
    s
  end

  # `"lit".freeze`, on the first run of its site, and on each run after
  # the program redefined String#freeze, which then runs as any send does.
  #: (ptr, ptr, word, word) -> value
  def zr_str_literal_freeze(cell, bytes, len, index)
    if (Machine.gates & GATE_FREEZE) != 0
      return zr_send(zr_str_new_at(bytes, len, index), Machine.id(:freeze), 0, 0)
    end
    zr_str_literal_cell(cell, bytes, len, index)
  end

  # `-"lit"`, the same with String#-@.
  #: (ptr, ptr, word, word) -> value
  def zr_str_literal_uminus(cell, bytes, len, index)
    if (Machine.gates & GATE_STR_UMINUS) != 0
      return zr_send(zr_str_new_at(bytes, len, index), Machine.id(:-@), 0, 0)
    end
    zr_str_literal_cell(cell, bytes, len, index)
  end

  GATE_FREEZE = 32768
  GATE_STR_UMINUS = 1 << 55

  GATE_LTLT = 16384

  # `recv << v` as CRuby's opt_ltlt runs it: a String or Array whose `<<`
  # is its own appends directly, with no frame.
  #: (value, word, word, ptr, word) -> value
  def zr_opt_ltlt(recv, mid, argc, argv, mode)
    if !zr_special_p(recv) && (Machine.gates & GATE_LTLT) == 0
      k = RBasic[recv].klass
      other = Machine.value(Machine.load64(argv, 0))
      if k == zr_global(G_STRING) && !zr_special_p(other) && RBasic[other].klass == zr_global(G_STRING)
        return zr_str_append(recv, other)
      end
      # An ASCII codepoint to append: only a frozen receiver can raise, and
      # that does not need the frame of the builtin.
      if k == zr_global(G_STRING) && zr_fixnum_p(other) && Machine.word(other) < 257 && Machine.word(other) > 0
        return zr_str_concat(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
      end
      # `<<` takes one argument, so push it here unless a frozen Array
      # must raise.
      if k == zr_global(G_ARRAY) && argc == 1 && !zr_modify_frozen_p(recv)
        r = zr_ary_pushed(recv, other)
        return r == QUNDEF ? r : recv
      end
      if k == zr_global(G_ARRAY)
        return zr_ary_push_m(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
      end
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  # `recv.getbyte(i)` and `recv.setbyte(i, b)` on a String whose method is
  # its own, with fixnum arguments: calls the primitive directly, with no
  # frame. Without this, `bm_ruby_xor` spent two fifths of its time in the
  # builtin calls. Any other receiver or argument dispatches.
  #: (value, word, word, ptr, word) -> value
  def zr_opt_getbyte(recv, mid, argc, argv, mode)
    if argc == 1 && !zr_special_p(recv) && RBasic[recv].klass == zr_global(G_STRING) && (Machine.gates & GATE_GETBYTE) == 0
      i = Machine.value(Machine.load64(argv, 0))
      if zr_fixnum_p(i)
        return zr_str_byte_at(recv, i)
      end
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  #: (value, word, word, ptr, word) -> value
  def zr_opt_setbyte(recv, mid, argc, argv, mode)
    if argc == 2 && !zr_special_p(recv) && RBasic[recv].klass == zr_global(G_STRING) && (Machine.gates & GATE_SETBYTE) == 0
      i = Machine.value(Machine.load64(argv, 0))
      b = Machine.value(Machine.load64(argv, 8))
      # Only a write that cannot raise or warn: the method raises in its
      # own frame, as String#setbyte's backtrace shows it.
      if zr_fixnum_p(i) && zr_fixnum_p(b) && (RBasic[recv].flags & (FL_FREEZE | FL_CHILLED | FL_LOCKED)) == 0
        n = zr_fix2long(i)
        if n < 0
          n += RString[recv].len
        end
        if n >= 0 && n < RString[recv].len
          return zr_str_setbyte(recv, i, b)
        end
      end
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  # The primitives that lib/zr/runtime/core/string.rb builds its methods on.

  #: (value) -> value
  def zr_str_bytesize(s)
    zr_fix(RString[s].len)
  end

  # Returns the byte at `i`, or nil past the end.
  #: (value, value) -> value
  def zr_str_byte_at(s, i)
    n = zr_fix2long(i)
    if zr_fixnum_p(i) && Machine.ptr(n) < Machine.ptr(RString[s].len)
      return zr_fix(Machine.u8(Machine.load8(RString[s].ptr + n, 0)))
    end
    zr_str_byte_from_end(s, i)
  end

  # The byte at an index that is not from 0 to the length. An index that is
  # not a fixnum is past the end of every String.
  #: (value, value) -> value
  def zr_str_byte_from_end(s, i)
    n = zr_fix2long(i)
    if zr_fixnum_p(i) && n < 0
      n += RString[s].len
      if n >= 0
        return zr_fix(Machine.u8(Machine.load8(RString[s].ptr + n, 0)))
      end
    end
    Machine.value(QNIL)
  end

  # Returns a new String of `len` bytes from `off`. Both are already in
  # range. The core's walks over the characters or lines of a String come
  # here for each, and have no safe point.
  #: (value, value, value) -> value
  def zr_str_byteslice(s, off, len)
    return Machine.value(QUNDEF) if zr_memory_due() == QUNDEF
    zr_str_piece(s, RString[s].ptr + zr_fix2long(off), zr_fix2long(len))
  end

  # A new String of the `len` bytes at `bytes`, which are in `src`, with
  # the encoding of `src` and the coderange that str_byte_substr gives a
  # piece: 7bit from 7-bit text, valid or 7bit when empty, else unknown,
  # because a piece may cut a character. undef when memory has no room.
  #: (value, ptr, word) -> value
  def zr_str_piece(src, bytes, len)
    if len > STR_EMBED_MOST && bytes + len == RString[src].ptr + RString[src].len
      return zr_str_tail(src, len)
    end
    out = zr_str_copied(bytes, len)
    return out if out == QUNDEF
    zr_str_copy_encoding(out, src)
    if len == 0
      zr_str_set_coderange(out, zr_enc_ascii_compat_p(zr_str_encoding_index(src)) ? FL_CR_7BIT : FL_CR_VALID)
    elsif zr_str_known_ascii_p(src)
      zr_str_set_coderange(out, FL_CR_7BIT)
    end
    out
  end

  # The `len` bytes at `bytes` of `src`, which begin and end between
  # characters, as a match gives them (rb_str_subseq). What is known of the
  # bytes of `src` is known of the piece. undef when memory has no room, but
  # never for a piece that fits in a cell.
  #: (value, ptr, word) -> value
  def zr_str_subseq(src, bytes, len)
    if len > STR_EMBED_MOST
      return zr_str_subseq_long(src, bytes, len)
    end
    zr_str_copy_coderange(zr_str_new(bytes, len), src)
  end

  #: (value, ptr, word) -> value
  def zr_str_subseq_long(src, bytes, len)
    if bytes + len == RString[src].ptr + RString[src].len
      return zr_str_copy_coderange(zr_str_tail(src, len), src)
    end
    out = zr_str_copied(bytes, len)
    out == QUNDEF ? out : zr_str_copy_coderange(out, src)
  end

  # str_duplicate(rb_cString, src): the text of `src` as a String of class
  # String.
  #: (value) -> value
  def zr_str_copy_m(src)
    zr_str_exact_copy(zr_str_piece(src, RString[src].ptr, RString[src].len), src)
  end

  # rb_str_dup_m: no `initialize_copy` hears of the copy of a plain String.
  #: (value) -> value
  def zr_str_dup_m(s)
    if RBasic[s].klass == zr_global(G_STRING) && (RBasic[s].flags & FL_EXIVAR) == 0
      return zr_str_copy_m(s)
    end
    zr_obj_dup(s, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL))
  end

  # str_new_empty_String: an empty String in the encoding of `src`. ruby
  # keeps no coderange for one in an encoding like UTF-16.
  #: (value) -> value
  def zr_str_empty_m(src)
    out = zr_str_room(0)
    zr_str_set_coderange(out, FL_CR_7BIT)
    zr_str_copy_encoding(out, src)
  end

  # The last `len` bytes of the long String `src`, in the buffer of `src`.
  #: (value, word) -> value
  def zr_str_tail(src, len)
    root = zr_str_source(src)
    out = zr_alloc(T_STRING, zr_global(G_STRING), RString.size)
    RBasic[out].flags = RBasic[out].flags | FL_STR_NEW
    zr_str_link(out, root, RString[src].ptr + RString[src].len - len, len)
    zr_str_copy_encoding(out, src)
    if zr_str_known_ascii_p(src)
      zr_str_set_coderange(out, FL_CR_7BIT)
    end
    out
  end

  # The String that owns the bytes of the long String `s`, for others to
  # share: `s` itself when it is frozen, or a new one that takes its buffer.
  #: (value) -> value
  def zr_str_source(s)
    if zr_str_shared_p(s)
      return SharedString[s].root
    end
    zr_str_frozen_copy(s)
  end

  # Replaces the bytes of the receiver with the bytes of `other`.
  #: (value, value) -> value
  def zr_str_replace(s, other)
    if zr_str_sealed_p(s)
      return zr_frozen_error(s)
    end
    zr_str_take_bytes(s, other)
  end

  # `setbyte`: sets the byte at the fixnum `i` to the fixnum `byte` modulo
  # 256. An index out of range raises before a frozen String does, in the
  # same order as rb_str_setbyte checks them.
  #: (value, value, value) -> value
  def zr_str_setbyte(s, i, byte)
    n = zr_fix2long(i)
    if n < 0
      n += RString[s].len
    end
    if n >= 0 && n < RString[s].len && zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    if n < 0 || n >= RString[s].len
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("index "), 6)
      zr_buf_long(b, zr_fix2long(i))
      zr_buf_push(b, Machine.bytes(" out of string"), 14)
      return zr_raise_buf(zr_global(G_INDEX_ERROR), b)
    end
    Machine.store8(RString[s].ptr + n, 0, Machine.i8(zr_fix2long(byte) & 255))
    zr_str_modified(s)
    byte
  end

  # Writes `bytes` over the bytes of `s` from byte `at` on, which are in
  # range. An IO::Buffer writes to the String that it locked.
  #: (value, value, value) -> value
  def zr_str_put_bytes(s, at, bytes)
    return zr_no_memory() if !zr_str_own_p(s)
    zr_memmove(RString[s].ptr + zr_fix2long(at), RString[bytes].ptr, RString[bytes].len)
    zr_str_modified(s)
    s
  end

  # Returns a String of one byte.
  #: (value) -> value
  def zr_str_from_byte(byte)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_byte(b, zr_fix2long(byte) & 255)
    s = zr_buf_take(b)
    if zr_fix2long(byte) >= 128
      zr_str_set_binary(s)
    end
    s
  end

  # Returns the byte index of `needle` at or after `start`, or nil.
  #: (value, value, value) -> value
  def zr_str_find_from(s, needle, start)
    i = zr_str_find(s, needle, zr_fix2long(start))
    if i < 0
      return Machine.value(QNIL)
    end
    zr_fix(i)
  end

  # The index of the first `byte` in the bytes of `s` from `from` up to
  # `stop`, or nil. The caller keeps both within the String.
  #: (value, value, value, value) -> value
  def zr_str_byte_index(s, byte, from, stop)
    start = zr_fix2long(from)
    p = RString[s].ptr
    at = Libc.memchr(p + start, Machine.i32(zr_fix2long(byte)), zr_fix2long(stop) - start)
    at == 0 ? Machine.value(QNIL) : zr_fix(at - p)
  end

  # Returns the first `n` bytes of `s` as a new String, and moves the rest
  # to the front of `s`. Thus a read buffer gives out a line and does not
  # copy the rest into a new String. Fewer bytes stay plain ASCII if all of
  # them were, so the 7BIT coderange stays correct.
  #: (value, value) -> value
  def zr_str_shift_front(s, n)
    len = RString[s].len
    k = zr_fix2long(n)
    if k > len
      k = len
    end
    if k < 0
      k = 0
    end
    out = zr_str_piece(s, RString[s].ptr, k)
    if out != QUNDEF
      zr_str_drop_front(s, k)
    end
    out
  end

  # The first byte of `s`, which has one, taken off its front.
  #: (value) -> value
  def zr_str_shift_byte(s)
    byte = Machine.u8(Machine.load8(RString[s].ptr, 0))
    zr_str_drop_front(s, 1)
    zr_fix(byte)
  end

  # Takes the first `n` bytes off `s`, and leaves its coderange as it is.
  #: (value, word) -> void
  def zr_str_drop_front(s, n)
    len = RString[s].len
    flags = RBasic[s].flags
    gap = zr_str_gap(s) + n
    if (flags & FL_SHARED) != 0
      RString[s].ptr = RString[s].ptr + n
      RString[s].len = len - n
    elsif (flags & FL_EMBED) == 0 && gap <= FL_GAP_MAX
      # A malloc'd buffer moves its start past the bytes, so each line of a
      # read buffer costs no copy of the bytes after it.
      RString[s].ptr = RString[s].ptr + n
      RString[s].capa = RString[s].capa - n
      RString[s].len = len - n
      RBasic[s].flags = (flags & FL_GAP_CLEAR) | (gap << FL_GAP_SHIFT)
    else
      zr_memmove(RString[s].ptr, RString[s].ptr + n, len - n)
      RString[s].len = len - n
      Machine.store8(RString[s].ptr + len - n, 0, Machine.i8(0))
    end
  end

  # Takes the `n` bytes at byte `at` out of `s`, which may change. Nothing is
  # known of the bytes that are left (rb_str_drop_bytes).
  #: (value, word, word) -> void
  def zr_str_remove(s, at, n)
    if at == 0
      zr_str_drop_front(s, n)
    else
      zr_str_own(s)
      len = RString[s].len - n
      zr_memmove(RString[s].ptr + at, RString[s].ptr + at + n, len - at)
      RString[s].len = len
      Machine.store8(RString[s].ptr + len, 0, Machine.i8(0))
    end
    zr_str_set_coderange(s, 0)
  end

  # Whether a byte of the word `w` can be a blank: any byte below 0x21, by
  # the carry trick. The trick can also say yes for a byte at or above
  # 0x80, so the caller then checks the bytes.
  #: (word) -> bool
  def zr_blank_word_p(w)
    (Machine.sub_wrap(w, 0x2121212121212121) & (w ^ (0 - 1)) & Machine.word(0x8080808080808080)) != 0
  end

  # `[]=` and `insert` in place: replaces the `len` bytes at `from` with
  # the bytes of `other`, and moves the bytes after them once, as
  # rb_str_update_1 splices. A copy of the whole string for each change
  # would make a loop of small changes quadratic in the string's size.
  #: (value, value, value, value) -> value
  def zr_str_splice(s, from, len, other)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    if zr_str_join_incompatible_p(s, other)
      return zr_str_join_incompatible(s, other)
    end
    index = zr_str_join_index(s, other)
    at = zr_fix2long(from)
    cut = zr_fix2long(len)
    # The warning for a change of a literal is code of the program, which can
    # make the text shorter.
    if at + cut > RString[s].len
      return zr_text_changed()
    end
    m = RString[other].len
    # What goes into ASCII text tells what the whole is. ruby forgets that
    # when it takes bytes off the front.
    cr = 0
    if zr_str_known_ascii_p(s) && at + m > 0
      cr = m == 0 ? FL_CR_7BIT : zr_str_coderange(other)
      if cr == FL_CR_BROKEN
        cr = 0
      end
    end
    old = RString[s].len
    n = old - cut + m
    # Room for the copy that a splice into itself takes too.
    if !zr_memory_p(m) || !zr_str_room_p(s, n)
      return zr_no_memory()
    end
    # When a String is spliced into itself, the code reads its bytes before
    # any of them move.
    src = RString[other].ptr
    if Machine.word(other) == Machine.word(s)
      src = zr_xmalloc(m + 1)
      zr_memcpy(src, RString[s].ptr, m)
    end
    if m != cut
      zr_memmove(RString[s].ptr + at + m, RString[s].ptr + at + cut, old - at - cut)
    end
    zr_memmove(RString[s].ptr + at, src, m)
    if Machine.word(other) == Machine.word(s)
      zr_xfree(src)
    end
    RString[s].len = n
    Machine.store8(RString[s].ptr + n, 0, Machine.i8(0))
    zr_str_set_coderange(s, cr)
    index == zr_str_encoding_index(s) ? s : zr_str_set_index(s, index)
  end

  # Writes the bytes of `other` over those of `s` at `at`, whatever their
  # encodings, and fills a gap before them with NULs, as StringIO writes
  # (strio_extend). `s` keeps its encoding.
  #: (value, value, value) -> value
  def zr_str_overwrite(s, at, other)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    from = zr_fix2long(at)
    m = RString[other].len
    old = RString[s].len
    stop = from + m > old ? from + m : old
    if !zr_str_room_p(s, stop)
      return zr_no_memory()
    end
    if from > old
      Libc.memset(RString[s].ptr + old, Machine.i32(0), from - old)
    end
    zr_memmove(RString[s].ptr + from, RString[other].ptr, m)
    RString[s].len = stop
    Machine.store8(RString[s].ptr + stop, 0, Machine.i8(0))
    zr_str_modified(s)
    s
  end

  # Appends one byte as it is, and does not change the flags
  # (`append_as_bytes`).
  #: (value, value) -> value
  def zr_str_push_byte(recv, byte)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    n = RString[recv].len + 1
    if !zr_str_room_p(recv, n)
      return zr_no_memory()
    end
    Machine.store8(RString[recv].ptr + RString[recv].len, 0, Machine.i8(zr_fix2long(byte)))
    RString[recv].len = n
    Machine.store8(RString[recv].ptr + n, 0, Machine.i8(0))
    # An ASCII byte keeps the code range of an ASCII-compatible String;
    # any byte can break a wide one (UTF-16, UTF-32).
    if (zr_fix2long(byte) & 255) >= 128 || !zr_enc_ascii_compat_p(zr_str_encoding_index(recv))
      zr_str_modified(recv)
    end
    recv
  end

  # Returns the address of the bytes of a string, for the `p` and `P` pack
  # directives.
  #: (value) -> value
  def zr_str_bytes_address(s)
    zr_fix(Machine.word(RString[s].ptr))
  end

  # The bits `lo` to `hi` (0 to 7) of one byte, in the numbering that
  # ruby 4.1's String bit methods use: from the least significant bit
  # when `lsb_first`, else from the most (str_bit_region_byte_mask).
  #: (word, word, bool) -> word
  def zr_bit_region_mask(lo, hi, lsb_first)
    if lsb_first
      return (0xFF >> (7 - hi)) & (0xFF << lo) & 0xFF
    end
    (0xFF >> lo) & (0xFF << (7 - hi)) & 0xFF
  end

  # String#bit_set, bit_clear and bit_flip (ruby 4.1) on `len` bits from
  # bit `beg`, which the caller checked: `op` 0 sets, 1 clears and 2
  # flips them. `lsb` is the lsb_first: keyword.
  #: (value, value, value, value, value) -> value
  def zr_str_bit_mutate_m(s, beg, len, lsb, op)
    return zr_no_memory() if !zr_str_own_p(s)
    first = zr_fix2long(beg)
    last = first + zr_fix2long(len) - 1
    kind = zr_fix2long(op)
    lsb_first = lsb != QFALSE
    byte = first / 8
    while byte <= last / 8
      lo = byte == first / 8 ? first % 8 : 0
      hi = byte == last / 8 ? last % 8 : 7
      mask = zr_bit_region_mask(lo, hi, lsb_first)
      at = RString[s].ptr + byte
      v = Machine.u8(Machine.load8(at, 0))
      if kind == 0
        v = v | mask
      elsif kind == 1
        v = v & (0xFF ^ mask)
      else
        v = v ^ mask
      end
      Machine.store8(at, 0, Machine.i8(v))
      byte += 1
    end
    zr_str_modified(s)
    s
  end

  # String#bit_count (ruby 4.1): the 1 bits among `len` bits from bit
  # `beg`, which the caller checked.
  #: (value, value, value, value) -> value
  def zr_str_bit_count_m(s, beg, len, lsb)
    n = zr_fix2long(len)
    if n == 0
      return zr_fix(0)
    end
    first = zr_fix2long(beg)
    last = first + n - 1
    lsb_first = lsb != QFALSE
    count = 0
    byte = first / 8
    while byte <= last / 8
      lo = byte == first / 8 ? first % 8 : 0
      hi = byte == last / 8 ? last % 8 : 7
      count += Machine.popcnt(Machine.u8(Machine.load8(RString[s].ptr + byte, 0)) & zr_bit_region_mask(lo, hi, lsb_first))
      byte += 1
    end
    zr_fix(count)
  end

  # String#bitwise_not, bitwise_and, bitwise_or and bitwise_xor (ruby
  # 4.1): each byte of `dst` becomes its complement (`op` 0), or its and
  # (1), or (2) or xor (3) with the byte of `other` at the same place. The
  # caller checked that the two have one length.
  #: (value, value, value) -> value
  def zr_str_bitwise_m(dst, other, op)
    return zr_no_memory() if !zr_str_own_p(dst)
    kind = zr_fix2long(op)
    n = RString[dst].len
    i = 0
    while i < n
      at = RString[dst].ptr + i
      v = Machine.u8(Machine.load8(at, 0))
      if kind == 0
        v = 0xFF ^ v
      else
        w = Machine.u8(Machine.load8(RString[other].ptr + i, 0))
        if kind == 1
          v = v & w
        elsif kind == 2
          v = v | w
        else
          v = v ^ w
        end
      end
      Machine.store8(at, 0, Machine.i8(v))
      i += 1
    end
    zr_str_modified(dst)
    dst
  end

  # String#downcase(:fold) of a valid UTF-8 string: each character through
  # Onigmo's case fold (zr_onig_fold_lookup), into a new String in the
  # string's encoding. A character with no fold stays as it is.
  #: (value) -> value
  def zr_str_fold_utf8_m(s)
    n = RString[s].len
    if !zr_memory_p(n + 12)
      return zr_no_memory()
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    # Most folds keep the length of the text.
    zr_buf_reserve(b, n + 12)
    i = 0
    while i < n
      # The longest fold is three characters.
      if !zr_buf_room_p(b, 12)
        zr_buf_free(b)
        return zr_no_memory()
      end
      p = RString[s].ptr + i
      # The fold of an ASCII character is its lower case.
      c = Machine.u8(Machine.load8(p, 0))
      len = 1
      if c < 128
        zr_buf_byte(b, zr_onig_ascii_lower(c))
      else
        len = zr_utf8_char_len(p, n - i)
        code = zr_utf8_decode(p, len)
        row = zr_onig_fold_lookup(code)
        if row != 0
          count = Machine.u32(Machine.load32(row, 4))
          j = 0
          while j < count
            zr_buf_utf8(b, Machine.u32(Machine.load32(row + (j * 4), 8)))
            j += 1
          end
        else
          zr_buf_utf8(b, code)
        end
      end
      i += len
    end
    zr_str_copy_encoding(zr_buf_take(b), s)
  end

  # String#upcase, downcase, capitalize and swapcase of a valid UTF-8
  # String (`kind` 0 to 3, the order of zr-dev gen unicode's tables), each
  # character through the pinned ruby's Unicode mappings, into a new
  # String in the string's encoding. capitalize maps the first character
  # by its title case and the rest down. With `turkic`, the dotted and
  # dotless i take Turkish rules first.
  #: (value, value, value) -> value
  def zr_str_case_utf8_m(s, kind, turkic)
    k = zr_fix2long(kind)
    n = RString[s].len
    if !zr_memory_p(n + 12)
      return zr_no_memory()
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_reserve(b, n + 12)
    step = k
    i = 0
    while i < n
      # The longest mapping is three characters.
      if !zr_buf_room_p(b, 12)
        zr_buf_free(b)
        return zr_no_memory()
      end
      p = RString[s].ptr + i
      len = zr_utf8_char_len(p, n - i)
      code = zr_utf8_decode(p, len)
      mapped = turkic == QTRUE ? zr_case_turkic(step, code) : 0 - 1
      if mapped >= 0
        zr_buf_utf8(b, mapped)
      else
        row = zr_case_row(zr_case_multi_table(step), code, 20)
        if row != 0
          count = Machine.u32(Machine.load32(row, 4))
          j = 0
          while j < count
            zr_buf_utf8(b, Machine.u32(Machine.load32(row + (j * 4), 8)))
            j += 1
          end
        else
          run = zr_case_run(zr_case_runs_table(step), code)
          if run == 0
            zr_buf_push(b, p, len)
          else
            zr_buf_utf8(b, code + Machine.u32(Machine.load32(run, 8)) - CASE_BIAS)
          end
        end
      end
      i += len
      if k == 2
        step = 1
      end
    end
    zr_str_copy_encoding(zr_buf_take(b), s)
  end

  # The Turkish mapping of the dotted and dotless i for case `step`, or -1
  # where it has none.
  #: (word, word) -> word
  def zr_case_turkic(step, code)
    if code == 105 && step != 1
      return 304
    end
    if code == 73 && (step == 1 || step == 3)
      return 305
    end
    if code == 304 && (step == 1 || step == 3)
      return 105
    end
    0 - 1
  end

  #: (word) -> ptr
  def zr_case_runs_table(step)
    return zr_case_up_runs() if step == 0
    return zr_case_down_runs() if step == 1
    return zr_case_title_runs() if step == 2
    zr_case_swap_runs()
  end

  #: (word) -> ptr
  def zr_case_multi_table(step)
    return zr_case_up_multi() if step == 0
    return zr_case_down_multi() if step == 1
    return zr_case_title_multi() if step == 2
    zr_case_swap_multi()
  end

  # The row of `table` (a count, then rows of `size` bytes sorted by their
  # first word) whose first word is `code`, or 0.
  #: (ptr, word, word) -> ptr
  def zr_case_row(table, code, size)
    rows = table + 4
    low = 0
    high = Machine.u32(Machine.load32(table, 0))
    while low < high
      x = (low + high) >> 1
      row = rows + (x * size)
      from = Machine.u32(Machine.load32(row, 0))
      if from == code
        return row
      end
      if from < code
        low = x + 1
      else
        high = x
      end
    end
    Machine.ptr(0)
  end

  # The run of a RUNS table (first, how many, delta) that holds `code`,
  # or 0.
  #: (ptr, word) -> ptr
  def zr_case_run(table, code)
    rows = table + 4
    low = 0
    high = Machine.u32(Machine.load32(table, 0))
    while low < high
      x = (low + high) >> 1
      row = rows + (x * 12)
      first = Machine.u32(Machine.load32(row, 0))
      if code < first
        high = x
      elsif code >= first + Machine.u32(Machine.load32(row, 4))
        low = x + 1
      else
        return row
      end
    end
    Machine.ptr(0)
  end

  # The code point of the `len` bytes at `p`, a sequence that
  # zr_utf8_char_len found whole and valid.
  #: (ptr, word) -> word
  def zr_utf8_decode(p, len)
    c = Machine.u8(Machine.load8(p, 0))
    if len == 1
      return c
    end
    if len == 2
      return ((c & 31) << 6) | (Machine.u8(Machine.load8(p, 1)) & 63)
    end
    if len == 3
      return ((c & 15) << 12) | ((Machine.u8(Machine.load8(p, 1)) & 63) << 6) | (Machine.u8(Machine.load8(p, 2)) & 63)
    end
    ((c & 7) << 18) | ((Machine.u8(Machine.load8(p, 1)) & 63) << 12) | ((Machine.u8(Machine.load8(p, 2)) & 63) << 6) | (Machine.u8(Machine.load8(p, 3)) & 63)
  end
  inline :zr_utf8_decode

  # Appends the UTF-8 bytes of the code point `code`.
  #: (ptr, word) -> void
  def zr_buf_utf8(b, code)
    zr_buf_reserve(b, 4)
    at = Buf[b].ptr + Buf[b].len
    if code < 128
      Machine.store8(at, 0, Machine.i8(code))
      Buf[b].len = Buf[b].len + 1
    elsif code < 2048
      Machine.store8(at, 0, Machine.i8(192 | (code >> 6)))
      Machine.store8(at, 1, Machine.i8(128 | (code & 63)))
      Buf[b].len = Buf[b].len + 2
    elsif code < 65536
      Machine.store8(at, 0, Machine.i8(224 | (code >> 12)))
      Machine.store8(at, 1, Machine.i8(128 | ((code >> 6) & 63)))
      Machine.store8(at, 2, Machine.i8(128 | (code & 63)))
      Buf[b].len = Buf[b].len + 3
    else
      Machine.store8(at, 0, Machine.i8(240 | (code >> 18)))
      Machine.store8(at, 1, Machine.i8(128 | ((code >> 12) & 63)))
      Machine.store8(at, 2, Machine.i8(128 | ((code >> 6) & 63)))
      Machine.store8(at, 3, Machine.i8(128 | (code & 63)))
      Buf[b].len = Buf[b].len + 4
    end
  end
end
