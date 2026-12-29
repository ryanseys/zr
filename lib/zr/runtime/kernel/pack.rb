# frozen_string_literal: true

module Zr::Kern
  # The directives of Array#pack and String#unpack that write or read bytes in
  # one way only: numbers, `U`, `w`, the texts `a`, `A` and `Z`, the digits
  # `H`, `h`, `B` and `b`, base64, and the moves `x`, `X`, `@` and `^`.
  #
  # zr_pack_plain and zr_unpack_plain do a whole template of them. When one
  # raises, needs a method of the program or is no such directive, they give
  # up with nothing changed, and core/pack.rb goes through the template. It
  # converts the elements, raises ruby's errors and has the other directives,
  # and calls zr_pack_directive and zr_unpack_directive for these.

  # A directive of a template, as zr_directive_next reads it.
  class Directive < Layout
    # Where the next directive is, and where the template ends.
    attr_accessor :at #: ptr
    attr_accessor :stop #: ptr
    # The byte that names it, its count (1 if it has none), and whether the
    # count is `*`.
    attr_accessor :code #: word
    attr_accessor :count #: word
    attr_accessor :star #: word
    # The count of an `@` that has none, but at the end of the template: 1 in
    # pack, and 0 in unpack.
    attr_accessor :home #: word
    # Of pack: the bytes at the start of the String that no directive takes
    # away. Of unpack: which values it gives (UNPACK_), and the value of
    # unpack1, or undef while it has none.
    attr_accessor :floor #: word
    attr_accessor :mode #: word
    attr_accessor :found #: value
    # Of a number: what it is (PACK_), its bytes, and whether the most
    # significant one comes first.
    attr_accessor :kind #: word
    attr_accessor :width #: word
    attr_accessor :big #: word
  end

  PACK_TEXT = 0
  PACK_UNSIGNED = 1
  PACK_SIGNED = 2
  PACK_DOUBLE = 3
  PACK_SINGLE = 4
  # A larger count counts as this one: both are past what a machine can
  # address, and sums with this one stay in a word.
  PACK_COUNT_MAX = 1 << 56

  # As pack.c's unpack_mode: all values, those that a block gets (no nil for
  # a number past the end), or the first one.
  UNPACK_ARRAY = 0
  UNPACK_BLOCK = 1
  UNPACK_ONE = 2

  #: (ptr, value, word) -> void
  def zr_directive_start(d, template, home)
    Directive[d].home = home
    Directive[d].at = RString[template].ptr
    Directive[d].stop = RString[template].ptr + RString[template].len
  end

  # Reads the next directive: 1, or 0 at the end of the template, or -1 if
  # core/pack.rb has to read it.
  #: (ptr) -> word
  def zr_directive_next(d)
    p = Directive[d].at
    stop = Directive[d].stop
    c = 32
    while c == 32 || (c >= 9 && c <= 13)
      if p == stop
        return 0
      end
      c = Machine.u8(Machine.load8(p, 0))
      p += 1
    end
    if !zr_directive_kind(d, c)
      return -1
    end
    order = 0
    m = p < stop ? Machine.u8(Machine.load8(p, 0)) : 0
    while m == 60 || m == 62 || m == 95 || m == 33
      # `<`, `>`, `_` and `!` go with the types of the machine only.
      low = c | 32
      if low != 115 && low != 105 && low != 108 && low != 113 && low != 106
        return -1
      end
      if m == 60 || m == 62
        if order != 0
          return -1
        end
        order = m
        Directive[d].big = m == 62 ? 1 : 0
      elsif low == 108
        Directive[d].width = 8
      end
      p += 1
      m = p < stop ? Machine.u8(Machine.load8(p, 0)) : 0
    end
    Directive[d].star = m == 42 ? 1 : 0
    count = c == 64 && p < stop ? Directive[d].home : 1
    if m == 42
      p += 1
    elsif m >= 48 && m <= 57
      count = 0
      while m >= 48 && m <= 57
        # A count past a long is an error (STRTOUL).
        if count > 922337203685477580 || (count == 922337203685477580 && m > 55)
          return -1
        end
        count = (count * 10) + (m - 48)
        p += 1
        m = p < stop ? Machine.u8(Machine.load8(p, 0)) : 0
      end
      if count > PACK_COUNT_MAX
        count = PACK_COUNT_MAX
      end
    elsif m == 33
      return -1
    end
    Directive[d].count = count
    Directive[d].code = c
    Directive[d].at = p
    1
  end

  # What the directive `c` is, or false if it is not one of those here.
  #: (ptr, word) -> bool
  def zr_directive_kind(d, c)
    kind = PACK_TEXT
    width = 0
    big = 0
    if c == 67 || c == 99
      kind = c == 67 ? PACK_UNSIGNED : PACK_SIGNED
      width = 1
    elsif c == 83 || c == 115
      kind = c == 83 ? PACK_UNSIGNED : PACK_SIGNED
      width = 2
    elsif c == 76 || c == 108 || c == 73 || c == 105
      kind = c == 76 || c == 73 ? PACK_UNSIGNED : PACK_SIGNED
      width = 4
    elsif c == 81 || c == 113 || c == 74 || c == 106
      kind = c == 81 || c == 74 ? PACK_UNSIGNED : PACK_SIGNED
      width = 8
    elsif c == 110 || c == 118
      kind = PACK_UNSIGNED
      width = 2
      big = c == 110 ? 1 : 0
    elsif c == 78 || c == 86
      kind = PACK_UNSIGNED
      width = 4
      big = c == 78 ? 1 : 0
    elsif c == 100 || c == 68 || c == 69 || c == 71
      kind = PACK_DOUBLE
      width = 8
      big = c == 71 ? 1 : 0
    elsif c == 102 || c == 70 || c == 101 || c == 103
      kind = PACK_SINGLE
      width = 4
      big = c == 103 ? 1 : 0
    elsif c != 97 && c != 65 && c != 90 && c != 72 && c != 104 && c != 66 && c != 98 && c != 109 && c != 85 && c != 119 && c != 120 && c != 88 && c != 64 && c != 94
      return false
    end
    Directive[d].kind = kind
    Directive[d].width = width
    Directive[d].big = big
    true
  end

  # --- pack -------------------------------------------------------------------

  # What `items.pack(template)` gives, after the bytes of the String `buffer`,
  # which it returns then, or in a new String if `buffer` is nil. False if
  # core/pack.rb has to do it. The encoding is US-ASCII while each directive
  # writes ASCII, UTF-8 if `U` comes before any that does not, and else
  # BINARY, or that of the buffer.
  #: (value, value, value) -> value
  def zr_pack_plain(items, template, buffer)
    # A template that is the buffer changes while it is read.
    if template == buffer || !zr_enc_ascii_compat_p(zr_str_encoding_index(template))
      return Machine.value(QFALSE)
    end
    out = buffer == QNIL ? zr_str_new_at(Machine.ptr(0), 0, ENC_BINARY) : buffer
    first = RString[out].len
    d = Machine.slot(Directive.size)
    zr_directive_start(d, template, 1)
    Directive[d].floor = first
    index = ENC_USASCII
    at = 0
    step = zr_directive_next(d)
    while step == 1
      c = Directive[d].code
      if c == 85
        index = index == ENC_USASCII ? ENC_UTF8 : index
      elsif c != 109
        index = ENC_BINARY
      end
      taken = zr_pack_step(d, items, at, out)
      if taken < 0
        zr_str_shorten(out, first)
        return taken == PACK_NO_MEMORY ? zr_no_memory() : Machine.value(QFALSE)
      end
      at += taken
      step = zr_directive_next(d)
    end
    if step < 0
      zr_str_shorten(out, first)
      return Machine.value(QFALSE)
    end
    zr_str_shorten(out, RString[out].len)
    if index != ENC_BINARY
      zr_str_set_index(out, index)
      if index == ENC_USASCII && first == 0
        zr_str_set_coderange(out, FL_CR_7BIT)
      end
    end
    out
  end

  # Appends what the one directive `text` makes of the elements from `at` on,
  # and returns how many it took. Nil, with `out` as it was, if core/pack.rb
  # has to do it.
  #: (value, value, value, value) -> value
  def zr_pack_directive(out, items, at, text)
    d = Machine.slot(Directive.size)
    zr_directive_start(d, text, 1)
    Directive[d].floor = 0
    len = RString[out].len
    taken = zr_directive_next(d) == 1 ? zr_pack_step(d, items, zr_fix2long(at), out) : -1
    if taken < 0
      zr_str_shorten(out, len)
      return taken == PACK_NO_MEMORY ? zr_no_memory() : Machine.value(QNIL)
    end
    zr_str_shorten(out, RString[out].len)
    zr_fix(taken)
  end

  # Ends the text of `s`, whose bytes changed, after `n` bytes.
  #: (value, word) -> void
  def zr_str_shorten(s, n)
    RString[s].len = n
    Machine.store8(RString[s].ptr + n, 0, Machine.i8(0))
    zr_str_modified(s)
  end

  # What a directive gives, in place of a count or a position, when memory
  # has no room for what it makes.
  PACK_NO_MEMORY = 0 - (1 << 60)

  # Packs one directive with the elements from `at` on, and returns how many
  # it took, or -1 if core/pack.rb has to do it.
  #: (ptr, value, word, value) -> word
  def zr_pack_step(d, items, at, out)
    c = Directive[d].code
    star = Directive[d].star == 1
    count = Directive[d].count
    left = RArray[items].len - at
    if Directive[d].kind != PACK_TEXT
      n = star ? left : count
      if n > left
        return -1
      end
      if !zr_str_room_p(out, RString[out].len + (n * Directive[d].width))
        return PACK_NO_MEMORY
      end
      return zr_pack_numbers(d, items, at, n, out) ? n : -1
    end
    len = RString[out].len
    if c == 120 || c == 64 || c == 88
      # The text ends at `to` now, after NULs if it was shorter.
      n = star ? 0 : count
      to = c == 120 ? len + n : (c == 88 ? len - n : n)
      if to < Directive[d].floor
        return -1
      end
      if to > len
        if !zr_str_room_p(out, to)
          return PACK_NO_MEMORY
        end
        Libc.memset(RString[out].ptr + len, Machine.i32(0), to - len)
      end
      RString[out].len = to
      return 0
    end
    if c == 85 || c == 119
      n = star ? left : count
      if n > left
        return -1
      end
      i = 0
      while i < n
        v = zr_ary_at(items, at + i)
        if !zr_fixnum_p(v) || !zr_pack_groups(c, zr_fix2long(v), out)
          return -1
        end
        i += 1
      end
      return n
    end
    if left < 1 || c == 94
      return -1
    end
    v = zr_ary_at(items, at)
    if v == QNIL && c != 109
      made = zr_pack_text(d, Machine.ptr(0), 0, out)
    elsif zr_cell_p(v, T_STRING) && v != out
      made = zr_pack_text(d, RString[v].ptr, RString[v].len, out)
    else
      return -1
    end
    made ? 1 : PACK_NO_MEMORY
  end

  # Appends the `n` numbers of `items` from `at`, in the room that zr_pack_step
  # made. False if one is no
  # Integer, or no Float where the directive wants one.
  #: (ptr, value, word, word, value) -> bool
  def zr_pack_numbers(d, items, at, n, out)
    kind = Directive[d].kind
    width = Directive[d].width
    big = Directive[d].big == 1
    len = RString[out].len
    p = RString[out].ptr + len
    i = 0
    while i < n
      v = zr_ary_at(items, at + i)
      if kind == PACK_UNSIGNED || kind == PACK_SIGNED
        if zr_fixnum_p(v)
          w = zr_fix2long(v)
        elsif zr_big_p(v)
          w = Machine.word(zr_big_word(zr_big_words(v)))
          if zr_big_neg_p(v)
            w = Machine.sub_wrap(0, w)
          end
        else
          return false
        end
      elsif zr_fixnum_p(v) || zr_float_p(v)
        x = zr_fixnum_p(v) ? Machine.to_f64(zr_fix2long(v)) : zr_float_value(v)
        w = kind == PACK_DOUBLE ? Machine.bits(x) : zr_single_bits(x)
      else
        return false
      end
      zr_put_bytes(p, w, width, big)
      p += width
      i += 1
    end
    RString[out].len = len + (n * width)
    true
  end

  # Writes the low `width` bytes of `w` at `p`.
  #: (ptr, word, word, bool) -> void
  def zr_put_bytes(p, w, width, big)
    if width == 1
      Machine.store8(p, 0, Machine.i8(w & 255))
      return
    end
    if big
      w = Machine.word(Machine.ptr(Machine.bswap(w)) >> (64 - (width * 8)))
    end
    if width == 8
      Machine.store64(p, 0, w)
    elsif width == 4
      Machine.store32(p, 0, Machine.i32(w & 4294967295))
    else
      Machine.store8(p, 0, Machine.i8(w & 255))
      Machine.store8(p, 1, Machine.i8((w >> 8) & 255))
    end
  end

  # The bits of `x` in single precision, as VALUE_to_float makes it: a NaN
  # has no sign, and a number above the largest one is infinite.
  #: (f64) -> word
  def zr_single_bits(x)
    if x != x
      return 2143289344
    end
    bits = Machine.bits(x)
    sign = bits < 0 ? 2147483648 : 0
    size = Machine.fabs(x)
    if size > Machine.f64(5183643170566569984)
      return sign | 2139095040
    end
    if size < Machine.f64(4039728865751334912)
      # Below 2**-126, the unit is 2**-149. The product is exact.
      return sign | Machine.to_int(Machine.nearest(size * Machine.f64(5278218763278221312)))
    end
    # The exponent and 52 bits, with the bias of single precision, rounded
    # to 23 bits: half goes to the even one, and a carry to the exponent.
    all = (Machine.bits(size)) - (896 << 52)
    kept = all >> 29
    rest = all & 536870911
    if rest > 268435456 || (rest == 268435456 && (kept & 1) == 1)
      kept += 1
    end
    sign | kept
  end

  # Appends the bytes of the number `n` in groups of bits: UTF-8, in up to
  # six bytes (rb_uv_to_utf8), or for `w` 7 bits in each byte. False if it
  # has none.
  #: (word, word, value) -> bool
  def zr_pack_groups(c, n, out)
    if n < 0 || (c == 85 && n > 2147483647)
      return false
    end
    len = RString[out].len
    if !zr_str_room_p(out, len + 10)
      return false
    end
    p = RString[out].ptr + len
    if n < 128
      Machine.store8(p, 0, Machine.i8(n))
      RString[out].len = len + 1
      return true
    end
    bits = 64 - Machine.clz(n)
    if c == 85
      group = 6
      count = bits <= 11 ? 2 : (bits + 3) / 5
      # The first byte has a bit for each byte, and then the top bits.
      lead = 256 - (256 >> count)
    else
      group = 7
      count = (bits + 6) / 7
      lead = 128
    end
    left = (count - 1) * group
    Machine.store8(p, 0, Machine.i8(lead | (n >> left)))
    while left > 0
      p += 1
      left -= group
      more = c == 85 || left > 0 ? 128 : 0
      Machine.store8(p, 0, Machine.i8(more | ((n >> left) & ((1 << group) - 1))))
    end
    RString[out].len = len + count
    true
  end

  # Appends the text of `len` bytes at `from` in the form of the directive.
  # False when memory has no room.
  #: (ptr, ptr, word, value) -> bool
  def zr_pack_text(d, from, len, out)
    c = Directive[d].code
    star = Directive[d].star == 1
    n = star ? len : Directive[d].count
    size = RString[out].len
    if c == 109
      return zr_pack_base64(from, len, star ? 1 : n, out)
    end
    if c == 97 || c == 65 || c == 90
      room = star && c == 90 ? n + 1 : n
      take = n < len ? n : len
      if !zr_str_room_p(out, size + room)
        return false
      end
      p = RString[out].ptr + size
      zr_copy_bytes(p, from, take)
      if room > take
        Libc.memset(p + take, Machine.i32(c == 65 ? 32 : 0), room - take)
      end
      RString[out].len = size + room
      return true
    end
    # Digits past the end of the text count as zeros, by ruby's own sums.
    hex = c == 72 || c == 104
    per = hex ? 2 : 8
    extra = 0
    if n > len
      extra = hex ? ((n + 1) / 2) - ((len + 1) / 2) : (n - len + 1) / 2
      n = len
    end
    bytes = (n + per - 1) / per
    if !zr_str_room_p(out, size + bytes + extra)
      return false
    end
    p = RString[out].ptr + size
    zr_pack_digits(p, from, n, hex, c == 72 || c == 66)
    Libc.memset(p + bytes, Machine.i32(0), extra)
    RString[out].len = size + bytes + extra
    true
  end

  # Writes the `n` digits at `from` as bytes: 2 hexadecimal digits in each,
  # or 8 bits, the first one on top if `down` is true. The last byte can
  # have fewer.
  #: (ptr, ptr, word, bool, bool) -> void
  def zr_pack_digits(p, from, n, hex, down)
    per = hex ? 2 : 8
    bits = hex ? 4 : 1
    i = 0
    while i < n
      byte = 0
      k = 0
      while k < per
        digit = 0
        if i + k < n
          digit = Machine.u8(Machine.load8(from + (i + k), 0))
          if hex
            low = digit | 32
            digit = low >= 97 && low <= 122 ? (digit & 15) + 9 : digit
          end
          digit = digit & ((1 << bits) - 1)
        end
        byte |= digit << (down ? (per - 1 - k) * bits : k * bits)
        k += 1
      end
      Machine.store8(p, 0, Machine.i8(byte))
      p += 1
      i += per
    end
  end

  # Appends `len` bytes in base64, as `encodes` does: in lines of `count`
  # bytes rounded down to a multiple of 3, or 45 for a count up to 2, or for
  # 0 with no line end. False when memory has no room.
  #: (ptr, word, word, value) -> bool
  def zr_pack_base64(from, len, count, out)
    line = count == 0 ? len : (count <= 2 ? 45 : count / 3 * 3)
    if len == 0
      return true
    end
    size = RString[out].len
    lines = count == 0 ? 0 : (len + line - 1) / line
    room = count == 0 ? (len + 2) / 3 * 4 : ((len / line) * (line / 3 * 4)) + (((len % line) + 2) / 3 * 4) + lines
    if !zr_str_room_p(out, size + room)
      return false
    end
    p = RString[out].ptr + size
    letters = Machine.bytes("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
    stop = from + len
    while from < stop
      rest = Machine.word(stop - from)
      todo = rest < line ? rest : line
      last = from + todo
      while from + 3 <= last
        w = (Machine.u8(Machine.load8(from, 0)) << 16) | (Machine.u8(Machine.load8(from, 1)) << 8) | Machine.u8(Machine.load8(from, 2))
        Machine.store8(p, 0, Machine.load8(letters + (w >> 18), 0))
        Machine.store8(p, 1, Machine.load8(letters + ((w >> 12) & 63), 0))
        Machine.store8(p, 2, Machine.load8(letters + ((w >> 6) & 63), 0))
        Machine.store8(p, 3, Machine.load8(letters + (w & 63), 0))
        from += 3
        p += 4
      end
      if from < last
        two = from + 1 < last
        w = (Machine.u8(Machine.load8(from, 0)) << 16) | (two ? Machine.u8(Machine.load8(from, 1)) << 8 : 0)
        Machine.store8(p, 0, Machine.load8(letters + (w >> 18), 0))
        Machine.store8(p, 1, Machine.load8(letters + ((w >> 12) & 63), 0))
        Machine.store8(p, 2, two ? Machine.load8(letters + ((w >> 6) & 63), 0) : Machine.i8(61))
        Machine.store8(p, 3, Machine.i8(61))
        from = last
        p += 4
      end
      if count != 0
        Machine.store8(p, 0, Machine.i8(10))
        p += 1
      end
    end
    RString[out].len = size + room
    true
  end

  # --- unpack -----------------------------------------------------------------

  # `s.unpack(template, offset: offset)`, or if `one` is true what unpack1
  # gives. False if core/pack.rb has to do it.
  #: (value, value, value, value) -> value
  def zr_unpack_plain(s, template, offset, one)
    if !zr_enc_ascii_compat_p(zr_str_encoding_index(template))
      return Machine.value(QFALSE)
    end
    at = zr_fix2long(offset)
    if at < 0
      at += RString[s].len
    end
    if at < 0 || at > RString[s].len
      return Machine.value(QFALSE)
    end
    d = Machine.slot(Directive.size)
    zr_directive_start(d, template, 0)
    Directive[d].mode = one == QTRUE ? UNPACK_ONE : UNPACK_ARRAY
    Directive[d].found = Machine.value(QUNDEF)
    out = one == QTRUE ? Machine.value(QNIL) : zr_ary_new(0)
    step = zr_directive_next(d)
    while step == 1
      at = zr_unpack_step(d, s, at, out)
      if at < 0
        return at == PACK_NO_MEMORY ? zr_no_memory() : Machine.value(QFALSE)
      end
      if Directive[d].found != QUNDEF
        return Directive[d].found
      end
      step = zr_directive_next(d)
    end
    step < 0 ? Machine.value(QFALSE) : out
  end

  # Pushes onto the Array `out` what the one directive `text` reads from byte
  # `at` of `s` on, by a mode of UNPACK_, and returns the byte where the next
  # one reads. If core/pack.rb has to go on from byte n of `s`, this returns
  # -1 - n: `out` has the values before it.
  #: (value, value, value, value, value) -> value
  def zr_unpack_directive(out, s, at, text, mode)
    d = Machine.slot(Directive.size)
    zr_directive_start(d, text, 0)
    Directive[d].mode = zr_fix2long(mode)
    if zr_directive_next(d) != 1
      return zr_fix(-1 - zr_fix2long(at))
    end
    stop = zr_unpack_step(d, s, zr_fix2long(at), out)
    stop == PACK_NO_MEMORY ? zr_no_memory() : zr_fix(stop)
  end

  # Gives `v` to the Array `out`, or as the value of unpack1 if `out` is nil.
  #: (ptr, value, value) -> void
  def zr_unpack_put(d, out, v)
    if out == QNIL
      Directive[d].found = v
    else
      zr_ary_push(out, v)
    end
  end

  # Reads one directive from byte `at` of `s` on, and returns where the next
  # one reads, or -1 - n if core/pack.rb has to go on from byte n.
  #: (ptr, value, word, value) -> word
  def zr_unpack_step(d, s, at, out)
    c = Directive[d].code
    star = Directive[d].star == 1
    count = Directive[d].count
    len = RString[s].len
    left = len - at
    if Directive[d].kind != PACK_TEXT
      width = Directive[d].width
      have = left / width
      n = star || count > have ? have : count
      if Directive[d].mode == UNPACK_ONE && n > 1
        n = 1
      end
      # A count past the end gives nil for each value that is not there.
      nils = !star && Directive[d].mode == UNPACK_ARRAY && count > n ? count - n : 0
      if out != QNIL && !zr_ary_room_p(out, RArray[out].len + n + nils)
        return PACK_NO_MEMORY
      end
      zr_unpack_numbers(d, RString[s].ptr + at, n, out)
      zr_ary_push_nils(out, nils)
      return at + (n * width)
    end
    if c == 120 || c == 88 || c == 64
      n = star ? left : count
      to = c == 120 ? at + n : (c == 88 ? at - n : n)
      return to < 0 || to > len ? -1 - at : to
    end
    if c == 94
      zr_unpack_put(d, out, zr_fix(at))
      return at
    end
    if c == 85 || c == 119
      return zr_unpack_groups(d, s, at, star ? left : count, out)
    end
    if c == 109
      return zr_unpack_base64(d, s, at, out)
    end
    if c == 97 || c == 65 || c == 90
      return zr_unpack_text(d, s, at, star || count > left ? left : count, out)
    end
    per = c == 72 || c == 104 ? 2 : 8
    n = star || count > left * per ? left * per : count
    if !zr_memory_made_p(n)
      return PACK_NO_MEMORY
    end
    zr_unpack_put(d, out, zr_unpack_digits(RString[s].ptr + at, n, per == 2, c == 72 || c == 66))
    at + ((n + per - 1) / per)
  end

  # Pushes `n` times nil.
  #: (value, word) -> void
  def zr_ary_push_nils(a, n)
    while n > 0
      zr_ary_push(a, Machine.value(QNIL))
      n -= 1
    end
  end

  # Gives the `n` numbers at `p` to `out`, which has room for them.
  #: (ptr, ptr, word, value) -> void
  def zr_unpack_numbers(d, p, n, out)
    kind = Directive[d].kind
    width = Directive[d].width
    big = Directive[d].big == 1
    unused = 64 - (width * 8)
    i = 0
    while i < n
      w = zr_get_bytes(p, width, big)
      if kind == PACK_UNSIGNED
        v = width == 8 ? zr_int_from_uword(w) : zr_fix(w)
      elsif kind == PACK_SIGNED
        v = zr_int_from_word(Machine.shl_wrap(w, unused) >> unused)
      elsif kind == PACK_DOUBLE
        v = zr_float_from_bits(w)
      else
        v = zr_float_new(zr_single_value(w))
      end
      zr_unpack_put(d, out, v)
      p += width
      i += 1
    end
  end

  # The `width` bytes at `p` as a word, with zeros on top.
  #: (ptr, word, bool) -> word
  def zr_get_bytes(p, width, big)
    if width == 8
      w = Machine.load64(p, 0)
    elsif width == 4
      w = Machine.u32(Machine.load32(p, 0))
    elsif width == 2
      w = Machine.u8(Machine.load8(p, 0)) | (Machine.u8(Machine.load8(p, 1)) << 8)
    else
      return Machine.u8(Machine.load8(p, 0))
    end
    big ? Machine.word(Machine.ptr(Machine.bswap(w)) >> (64 - (width * 8))) : w
  end

  # The number whose bits in single precision are `bits`.
  #: (word) -> f64
  def zr_single_value(bits)
    sign = Machine.shl_wrap(bits >> 31, 63)
    exponent = (bits >> 23) & 255
    fraction = bits & 8388607
    if exponent == 0
      # In units of 2**-149.
      size = Machine.to_f64(fraction) * Machine.f64(3936146074321813504)
      return Machine.f64(Machine.bits(size) | sign)
    end
    if exponent == 255
      # A NaN is a quiet one, and keeps its bits.
      quiet = fraction == 0 ? 0 : 1 << 51
      return Machine.f64(sign | (2047 << 52) | quiet | (fraction << 29))
    end
    Machine.f64(sign | ((exponent + 896) << 52) | (fraction << 29))
  end

  # `U` and `w`: gives up to `n` numbers that are written in groups of bits.
  # core/pack.rb goes on at a byte that UTF-8 has not there, a sequence that is
  # too long for its number, and a `w` of more than 62 bits.
  #: (ptr, value, word, word, value) -> word
  def zr_unpack_groups(d, s, at, n, out)
    c = Directive[d].code
    p = RString[s].ptr
    len = RString[s].len
    if Directive[d].mode == UNPACK_ONE && n > 1
      n = 1
    end
    while n > 0 && at < len
      start = at
      b = Machine.u8(Machine.load8(p + at, 0))
      at += 1
      w = b & 127
      if c == 85 && b >= 128
        # The bits on top of the first byte count the bytes.
        count = Machine.clz(b ^ 255) - 56
        if count < 2 || count > 6 || at + count - 1 > len
          return -1 - start
        end
        w = b & (127 >> count)
        k = 1
        while k < count
          b = Machine.u8(Machine.load8(p + at, 0))
          if (b & 192) != 128
            return -1 - start
          end
          w = (w << 6) | (b & 63)
          at += 1
          k += 1
        end
        if w < 128 || (count > 2 && w < (1 << ((5 * count) - 4)))
          return -1 - start
        end
      elsif c == 119
        while b >= 128 && at < len
          if w >= (1 << 55)
            return -1 - start
          end
          b = Machine.u8(Machine.load8(p + at, 0))
          at += 1
          w = (w << 7) | (b & 127)
        end
        # A number that the text ends in is none.
        if b >= 128
          return at
        end
      end
      if out != QNIL && !zr_ary_room_p(out, RArray[out].len + 1)
        return PACK_NO_MEMORY
      end
      zr_unpack_put(d, out, zr_fix(w))
      n -= 1
    end
    at
  end

  # `a`, `A` and `Z`: gives the text of the `n` bytes at `at`, with `A`
  # without the spaces and NULs at its end, and with `Z` up to a NUL. With
  # `Z*` the next directive reads after this NUL.
  #: (ptr, value, word, word, value) -> word
  def zr_unpack_text(d, s, at, n, out)
    c = Directive[d].code
    from = RString[s].ptr + at
    size = n
    stop = at + n
    if c == 65
      while size > 0 && (Machine.load8(from + (size - 1), 0) == Machine.i8(32) || Machine.load8(from + (size - 1), 0) == Machine.i8(0))
        size -= 1
      end
    elsif c == 90
      size = 0
      while size < n && Machine.load8(from + size, 0) != Machine.i8(0)
        size += 1
      end
      if Directive[d].star == 1
        stop = at + size < RString[s].len ? at + size + 1 : at + size
      end
    end
    if !zr_memory_made_p(size)
      return PACK_NO_MEMORY
    end
    zr_unpack_put(d, out, zr_str_new_at(from, size, ENC_BINARY))
    stop
  end

  # The `n` hexadecimal digits or bits of the bytes at `from`, each byte from
  # its top if `down` is true. Nothing here collects after the String is made.
  #: (ptr, word, bool, bool) -> value
  def zr_unpack_digits(from, n, hex, down)
    s = zr_str_room(n)
    p = RString[s].ptr
    per = hex ? 2 : 8
    bits = hex ? 4 : 1
    i = 0
    while i < n
      byte = Machine.u8(Machine.load8(from, 0))
      from += 1
      k = 0
      while k < per && i < n
        digit = (byte >> (down ? (per - 1 - k) * bits : k * bits)) & ((1 << bits) - 1)
        Machine.store8(p + i, 0, Machine.i8(digit < 10 ? digit + 48 : digit + 87))
        i += 1
        k += 1
      end
    end
    zr_str_set_index(s, ENC_USASCII)
    zr_str_set_coderange(s, FL_CR_7BIT)
    s
  end

  # The 6 bits of a base64 letter, or -1.
  #: (word) -> word
  def zr_base64_bits(b)
    if b >= 65 && b <= 90
      b - 65
    elsif b >= 97 && b <= 122
      b - 71
    elsif b >= 48 && b <= 57
      b + 4
    elsif b == 43
      62
    else
      b == 47 ? 63 : -1
    end
  end

  # `m`: gives the bytes that the base64 text from `at` on has. All other
  # characters count for nothing, and a `=` after two letters of a group ends
  # it: the next directive reads from this `=` on. With `m0` any of them is an
  # error, for core/pack.rb to raise, and the text has `=` at its end so that
  # its length is a multiple of 4 (RFC 4648).
  #: (ptr, value, word, value) -> word
  def zr_unpack_base64(d, s, at, out)
    strict = Directive[d].star == 0 && Directive[d].count == 0
    len = RString[s].len
    size = (len - at + 3) / 4 * 3
    if !zr_memory_made_p(size)
      return PACK_NO_MEMORY
    end
    text = zr_str_room(size)
    p = RString[s].ptr
    to = RString[text].ptr
    group = 0
    have = 0
    pads = 0
    stop = len
    while at < len && pads == 0
      b = Machine.u8(Machine.load8(p + at, 0))
      bits = zr_base64_bits(b)
      if bits >= 0
        group = (group << 6) | bits
        have += 1
        if have == 4
          Machine.store8(to, 0, Machine.i8(group >> 16))
          Machine.store8(to, 1, Machine.i8((group >> 8) & 255))
          Machine.store8(to, 2, Machine.i8(group & 255))
          to += 3
          group = 0
          have = 0
        end
      elsif b == 61 && have >= 2
        # One for each letter that the group has not.
        pads = 4 - have
        stop = at
      elsif strict
        return -1 - at
      end
      at += 1
    end
    if strict && have > 0
      # The bits that no byte has must be 0.
      if pads == 0 || stop + pads != len || Machine.load8(p + (len - 1), 0) != Machine.i8(61) || (group & (have == 2 ? 15 : 3)) != 0
        return -1 - at
      end
      stop = len
    end
    if have >= 2
      Machine.store8(to, 0, Machine.i8(have == 2 ? group >> 4 : group >> 10))
      to += 1
      if have == 3
        Machine.store8(to, 0, Machine.i8((group >> 2) & 255))
        to += 1
      end
    end
    zr_str_set_index(text, ENC_BINARY)
    zr_str_shorten(text, Machine.word(to - RString[text].ptr))
    zr_unpack_put(d, out, text)
    stop
  end
end
