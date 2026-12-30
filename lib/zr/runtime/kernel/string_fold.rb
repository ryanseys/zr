# Strings in a field of a width (`center`, `ljust` and `rjust`), and the
# comparisons that do not see the case of letters (`casecmp`, `casecmp?`).

module Zr::Kern
  # The spaces that the text gets: all of them after it, all before it, or
  # half of them on each side.
  JUSTIFY_LEFT = 0
  JUSTIFY_RIGHT = 1
  JUSTIFY_CENTER = 2

  # `recv` with `pad` around it, in a field of `width` characters
  # (rb_str_justify). With no pad, true in `bare`, it is a space.
  #: (value, value, value, value, value) -> value
  def zr_str_justify(recv, width, pad, bare, side)
    # @type var room: word
    out = Machine.slot(8)
    r = zr_index_operand(width, out)
    return r if r == QUNDEF
    index = zr_str_encoding_index(recv)
    # The space of UTF-32BE, UTF-16BE, a one-byte encoding, UTF-16LE and
    # UTF-32LE, each a piece of these bytes.
    fill = Machine.bytes("\x00\x00\x00 \x00\x00\x00") + 3
    bytes = 1
    chars = 1
    if bare != QTRUE
      pad = zr_str_operand(pad)
      return pad if pad == QUNDEF
      if zr_str_join_incompatible_p(recv, pad)
        return zr_str_join_incompatible(recv, pad)
      end
      index = zr_str_join_index(recv, pad)
      bytes = RString[pad].len
      chars = zr_str_char_count(pad)
      if chars == 0
        return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("zero width padding"), 18)
      end
    elsif zr_str_unit(recv) != 0
      bytes = zr_str_unit(recv)
      if index == ENC_UTF16BE || index == ENC_UTF32BE
        fill = fill + (1 - bytes)
      end
    end
    len = zr_str_char_count(recv)
    room = Machine.load64(out, 0)
    if room <= len
      return zr_str_copy_m(recv)
    end
    room -= len
    before = side == zr_fix(JUSTIFY_LEFT) ? 0 : room
    if side == zr_fix(JUSTIFY_CENTER)
      before = room >> 1
    end
    after = room - before
    # Whole pads on each side, and the bytes of the part of one.
    front = before / chars
    back = after / chars
    front_part = 0
    back_part = 0
    if chars > 1
      front_part = zr_str_char_offset(pad, before % chars)
      back_part = zr_str_char_offset(pad, after % chars)
    end
    size = RString[recv].len
    # Checks the size before it makes the String.
    if front + back >= 9223372036854775807 / bytes || (front + back) * bytes >= 9223372036854775807 - front_part - back_part - size
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("argument too big"), 16)
    end
    total = ((front + back) * bytes) + front_part + back_part + size
    s = zr_str_made(total)
    return s if s == QUNDEF
    if bare != QTRUE
      fill = RString[pad].ptr
    end
    p = zr_pad_fill(RString[s].ptr, fill, bytes, front, front_part)
    zr_copy_bytes(p, RString[recv].ptr, size)
    zr_pad_fill(p + size, fill, bytes, back, back_part)
    known = size == 0 && zr_str_encoding_index(recv) != index ? FL_CR_7BIT : RBasic[recv].flags & FL_CR_MASK
    if bare != QTRUE
      # Only the start of the pad may be there, without its other bytes.
      given = RBasic[pad].flags & FL_CR_MASK
      known = zr_str_coderange_and(known, given == FL_CR_7BIT || front + back > 0 ? given : 0)
    end
    zr_str_set_index(s, index)
    if known != FL_CR_BROKEN
      zr_str_set_coderange(s, known)
    end
    s
  end

  # Writes the `bytes` bytes at `fill` to `p`, `times` times, and then the
  # first `part` of them. Returns the place after them.
  #: (ptr, ptr, word, word, word) -> ptr
  def zr_pad_fill(p, fill, bytes, times, part)
    if bytes == 1
      Libc.memset(p, Machine.i32(Machine.u8(Machine.load8(fill, 0))), times)
      return p + times
    end
    while times > 0
      zr_copy_bytes(p, fill, bytes)
      p += bytes
      times -= 1
    end
    zr_copy_bytes(p, fill, part)
    p + part
  end

  # `w`, eight bytes of text, with its ASCII capital letters made small.
  #: (ptr) -> ptr
  def zr_ascii_small(w)
    letters = zr_ascii_letters(w & Machine.ptr(0x7F7F_7F7F_7F7F_7F7F), Machine.ptr(0x3F3F_3F3F_3F3F_3F3F), Machine.ptr(0x2525_2525_2525_2525))
    w ^ (letters & ((w ^ Machine.ptr(-1)) >> 2))
  end

  # zr_bytes_cmp for texts whose ASCII letters count as small ones.
  #: (ptr, word, ptr, word) -> word
  def zr_bytes_casecmp(a, alen, b, blen)
    n = alen < blen ? alen : blen
    i = 0
    while i < n
      # The last eight bytes are read in one piece too, some of them again.
      at = i + 8 <= n ? i : n - 8
      if at >= 0
        x = zr_ascii_small(Machine.ptr(Machine.load64(a + at, 0)))
        y = zr_ascii_small(Machine.ptr(Machine.load64(b + at, 0)))
        i = at + 8
      else
        x = zr_ascii_small(Machine.ptr(Machine.u8(Machine.load8(a + i, 0))))
        y = zr_ascii_small(Machine.ptr(Machine.u8(Machine.load8(b + i, 0))))
        i += 1
      end
      if x != y
        k = Machine.ctz(Machine.word(x ^ y)) & 56
        return ((x >> k) & 255) < ((y >> k) & 255) ? 0 - 1 : 1
      end
    end
    if alen == blen
      return 0
    end
    alen < blen ? 0 - 1 : 1
  end

  # Whether the bytes of `s` compare one by one as its characters do: each
  # is a character, or `s` is valid UTF-8.
  #: (value) -> bool
  def zr_str_by_bytes_p(s)
    zr_str_single_byte_p(s) || (zr_str_encoding_index(s) == ENC_UTF8 && zr_str_valid_p(s) == QTRUE)
  end

  # `casecmp` of two texts: -1, 0 or 1, or nil if they have no encoding in
  # common (str_casecmp).
  #: (value, value) -> value
  def zr_str_casecmp(recv, other)
    if zr_str_join_incompatible_p(recv, other)
      return Machine.value(QNIL)
    end
    if zr_str_by_bytes_p(recv) && zr_str_by_bytes_p(other)
      return zr_fix(zr_bytes_casecmp(RString[recv].ptr, RString[recv].len, RString[other].ptr, RString[other].len))
    end
    zr_fix(zr_str_casecmp_chars(recv, other))
  end

  # The same, character by character. One that is not ASCII compares by its
  # bytes, and a shorter one is first.
  #: (value, value) -> word
  def zr_str_casecmp_chars(a, b)
    n = RString[a].len
    m = RString[b].len
    i = 0
    j = 0
    while i < n && j < m
      p = RString[a].ptr + i
      q = RString[b].ptr + j
      k = zr_str_char_len_at(a, i)
      l = zr_str_char_len_at(b, j)
      if zr_str_ascii_char_p(a, p, k) && zr_str_ascii_char_p(b, q, l)
        r = zr_bytes_casecmp(p, k, q, l)
      else
        r = zr_bytes_cmp(p, k, q, l)
      end
      return r if r != 0
      i += k
      j += l
    end
    return 0 if i == n && j == m

    i == n ? 0 - 1 : 1
  end

  # Whether the character of `n` bytes at `p` in the text `s` is ASCII.
  #: (value, ptr, word) -> bool
  def zr_str_ascii_char_p(s, p, n)
    unit = zr_str_unit(s)
    if unit == 0
      return Machine.u8(Machine.load8(p, 0)) < 128
    end
    if n != unit
      return false
    end
    index = zr_str_encoding_index(s)
    big = index == ENC_UTF16BE || index == ENC_UTF32BE
    i = 0
    all = 0
    while i < unit
      c = Machine.u8(Machine.load8(p + i, 0))
      all |= i == (big ? unit - 1 : 0) ? c & 128 : c
      i += 1
    end
    all == 0
  end

  # `casecmp?` of two ASCII texts: true or false. Nil for other texts, which
  # the core folds by the rules of Unicode.
  #: (value, value) -> value
  def zr_str_casecmp_p(recv, other)
    if !zr_cell_p(other, T_STRING) || !zr_plain_encoding_p(zr_str_encoding_index(recv)) || !zr_plain_encoding_p(zr_str_encoding_index(other)) ||
       !zr_str_ascii_only(recv) || !zr_str_ascii_only(other)
      return Machine.value(QNIL)
    end
    n = RString[recv].len
    zr_bool(n == RString[other].len && zr_bytes_casecmp(RString[recv].ptr, n, RString[other].ptr, n) == 0)
  end
end
