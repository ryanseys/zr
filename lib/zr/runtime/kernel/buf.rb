module Zr::Kern
  # A growable byte buffer to build strings and messages. It starts in the
  # 64 bytes of its own tail, on the stack with the rest of the buffer. It
  # moves to malloc'd memory only when it grows past those bytes. Thus a
  # message that raises before a String takes it leaves nothing to free.
  class BufTail < Layout
    attr_accessor :w0 #: word
    attr_accessor :w1 #: word
    attr_accessor :w2 #: word
    attr_accessor :w3 #: word
    attr_accessor :w4 #: word
    attr_accessor :w5 #: word
    attr_accessor :w6 #: word
    attr_accessor :w7 #: word
  end

  class Buf < Layout
    attr_accessor :ptr #: ptr
    attr_accessor :len #: word
    attr_accessor :capa #: word
    attr_reader :tail #: BufTail
  end

  #: (ptr) -> void
  def zr_buf_init(b)
    Buf[b].ptr = Machine.ptr(Buf[b].tail)
    Buf[b].len = 0
    Buf[b].capa = BufTail.size
  end

  # The buffers that grew into malloc'd bytes, in rows of three words: the
  # Buf, its bytes and their size. A copy of a stack has a Buf, but not
  # these bytes (zr_cont_bufs_save). A Buf that an error left behind keeps
  # its row until another one grows at its address, or its stack ends.
  #: () -> ptr
  def zr_grown_bufs
    Machine.static(:grown_bufs, WeakList.size)
  end

  # The words of the row at the index `i` of the list.
  #: (word) -> ptr
  def zr_grown_row_at(i)
    WeakList[zr_grown_bufs()].ptr + (i * 8)
  end

  # The index of the last row of `b`, or a negative number.
  #: (ptr) -> word
  def zr_grown_row(b)
    i = WeakList[zr_grown_bufs()].len - 3
    while i >= 0 && Machine.load64(zr_grown_row_at(i), 0) != Machine.word(b)
      i -= 3
    end
    i
  end

  # `b` has now the `capa` bytes at `p`, from malloc.
  #: (ptr, ptr, word) -> void
  def zr_buf_grown(b, p, capa)
    Buf[b].ptr = p
    Buf[b].capa = capa
    i = zr_grown_row(b)
    if i < 0
      l = zr_grown_bufs()
      zr_weak_list_push(l, Machine.value(Machine.word(b)))
      zr_weak_list_push(l, Machine.value(Machine.word(p)))
      zr_weak_list_push(l, Machine.value(capa))
    else
      Machine.store64(zr_grown_row_at(i), 8, Machine.word(p))
      Machine.store64(zr_grown_row_at(i), 16, capa)
    end
  end

  # `b` no longer has the bytes that it grew into.
  #: (ptr) -> void
  def zr_buf_left(b)
    i = zr_grown_row(b)
    if i >= 0
      zr_grown_row_delete(i)
    end
  end

  #: (word) -> void
  def zr_grown_row_delete(i)
    l = zr_grown_bufs()
    zr_memmove(zr_grown_row_at(i), zr_grown_row_at(i + 3), (WeakList[l].len - i - 3) * 8)
    WeakList[l].len = WeakList[l].len - 3
  end

  # Frees the bytes of each Buf on the stack from `low` to `high`, whose
  # frames do not run again.
  #: (word, word) -> void
  def zr_grown_bufs_drop(low, high)
    i = WeakList[zr_grown_bufs()].len - 3
    while i >= 0
      row = zr_grown_row_at(i)
      b = Machine.load64(row, 0)
      if b >= low && b < high
        zr_sized_xfree(Machine.ptr(Machine.load64(row, 8)), Machine.load64(row, 16))
        zr_grown_row_delete(i)
      end
      i -= 3
    end
  end

  # Whether the bytes are still in the buffer's own tail.
  #: (ptr) -> bool
  def zr_buf_inline_p(b)
    Buf[b].ptr == Machine.ptr(Buf[b].tail)
  end

  # Frees the malloc'd bytes, if the buffer grew into any.
  #: (ptr) -> void
  def zr_buf_free(b)
    if !zr_buf_inline_p(b)
      zr_sized_xfree(Buf[b].ptr, Buf[b].capa)
      zr_buf_left(b)
    end
    Buf[b].ptr = 0
    Buf[b].len = 0
    Buf[b].capa = 0
  end

  #: (ptr, word) -> void
  def zr_buf_reserve(b, n)
    need = Buf[b].len + n
    if need > Buf[b].capa
      zr_buf_grow(b, Buf[b].capa * 2 < need ? need : Buf[b].capa * 2)
    end
  end

  # Moves the bytes to a block of `capa` bytes.
  #: (ptr, word) -> void
  def zr_buf_grow(b, capa)
    p = zr_xmalloc(capa)
    zr_memcpy(p, Buf[b].ptr, Buf[b].len)
    if !zr_buf_inline_p(b)
      zr_sized_xfree(Buf[b].ptr, Buf[b].capa)
    end
    zr_buf_grown(b, p, capa)
  end

  # Adds `n` bytes to the text and returns where they are: the caller
  # writes them.
  #: (ptr, word) -> ptr
  def zr_buf_room(b, n)
    if Buf[b].len + n > Buf[b].capa
      zr_buf_reserve(b, n)
    end
    len = Buf[b].len
    Buf[b].len = len + n
    Buf[b].ptr + len
  end

  # Whether the buffer can take `n` more bytes, for code that builds a
  # String of any size and can raise. When memory has no room, that code
  # frees the buffer and returns zr_no_memory().
  #: (ptr, word) -> bool
  def zr_buf_room_p(b, n)
    need = Buf[b].len + n
    need <= Buf[b].capa || zr_memory_p(Buf[b].capa * 2 < need ? need : Buf[b].capa * 2)
  end

  #: (ptr, ptr, word) -> void
  def zr_buf_push(b, bytes, n)
    zr_buf_reserve(b, n)
    zr_memcpy(Buf[b].ptr + Buf[b].len, bytes, n)
    Buf[b].len = Buf[b].len + n
  end

  #: (ptr, word) -> void
  def zr_buf_byte(b, c)
    zr_buf_reserve(b, 1)
    Machine.store8(Buf[b].ptr + Buf[b].len, 0, Machine.i8(c))
    Buf[b].len = Buf[b].len + 1
  end

  #: (ptr, word) -> void
  def zr_buf_long(b, n)
    digits = Machine.slot(24)
    zr_buf_push(b, digits, zr_long_digits(n, digits))
  end

  #: (ptr, word) -> void
  def zr_buf_sym(b, id)
    zr_buf_push(b, zr_symbol_name_ptr(id), zr_symbol_name_len(id))
  end

  # Appends a String's bytes. Any other object is a bug in the kernel. It
  # stops with a message, and does not read String fields from the object.
  #: (ptr, value) -> void
  def zr_buf_str(b, s)
    if zr_special_p(s) || (RBasic[s].flags & T_MASK) != T_STRING
      zr_bug(Machine.bytes("zr_buf_str was given something that is not a String\n"), 52)
    end
    zr_buf_push(b, RString[s].ptr, RString[s].len)
  end

  # Returns the buffer's bytes as a new String that takes the buffer's
  # memory. The buffer has the correct shape for an RString payload, so
  # no second allocation or copy is necessary for each `String#+` and
  # `"#{}"`. `capa` does not include the byte for the NUL, which agrees
  # with `zr_str_new` and with what `zr_str_concat` reads.
  #: (ptr) -> value
  def zr_buf_take(b)
    n = Buf[b].len
    s = zr_alloc(T_STRING, zr_global(G_STRING), zr_str_cell_bytes(n))
    RBasic[s].flags = RBasic[s].flags | FL_STR_NEW
    if n <= zr_str_embed_capa(s)
      # Copies bytes that fit in the cell, from the tail or from a grown
      # buffer. Then it frees the grown buffer.
      zr_str_buf_new(s, n)
      zr_memcpy(RString[s].ptr, Buf[b].ptr, n)
      zr_buf_free(b)
    else
      # The NUL alone does not double a buffer of the exact size.
      if Buf[b].capa == n
        zr_buf_grow(b, n + 1)
      end
      RString[s].ptr = Buf[b].ptr
      RString[s].capa = Buf[b].capa - 1
      zr_own(s)
      zr_buf_left(b)
      Buf[b].ptr = 0
      Buf[b].len = 0
      Buf[b].capa = 0
    end
    Machine.store8(RString[s].ptr + n, 0, Machine.i8(0))
    RString[s].len = n
    s
  end

  # Returns the buffer's bytes as a new String in encoding `index` while
  # they are plain ASCII, as the core library does for a String it builds
  # from a name or an inspect. A non-ASCII byte came from a UTF-8 piece,
  # so the String then becomes UTF-8, as with rb_str_buf_append.
  #: (ptr, word) -> value
  def zr_buf_take_at(b, index)
    ascii = zr_bytes_ascii_only_p(Buf[b].ptr, Buf[b].len)
    zr_str_set_index(zr_buf_take(b), ascii ? index : ENC_UTF8)
  end
end
