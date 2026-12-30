# frozen_string_literal: true

module Zr::Kern
  # String#tr, #tr_s, #delete, #squeeze and #count where the arguments are
  # ASCII, in an encoding that shares ASCII's bytes. A set of characters is
  # then two words, a bit for each character, and the text is read by its
  # bytes. Each function returns nil for any other call, and for arguments
  # that are an error, which core/string.rb handles.

  # The characters that an argument names, one after the other (trnext):
  # `a-z` names a range, and `\` takes the meaning of the character after it.
  class SetWalk < Layout
    attr_accessor :at #: ptr
    attr_accessor :stop #: ptr
    # The last character, and the end of its range.
    attr_accessor :now #: word
    attr_accessor :max #: word
  end

  # A set of characters. `rest` tells whether the characters that are not
  # ASCII are in it.
  class CharSet < Layout
    attr_accessor :low #: word
    attr_accessor :high #: word
    attr_accessor :rest #: word
  end

  # Starts a walk over the argument `spec`, `skip` bytes after its start.
  #: (ptr, value, word) -> void
  def zr_set_walk(walk, spec, skip)
    SetWalk[walk].at = RString[spec].ptr + skip
    SetWalk[walk].stop = RString[spec].ptr + RString[spec].len
    SetWalk[walk].now = 0
    SetWalk[walk].max = 0
  end

  # The next character, -1 at the end, or -2 for a range that ends before
  # it starts, which is an error.
  #: (ptr) -> word
  def zr_set_next(walk)
    if SetWalk[walk].now < SetWalk[walk].max
      SetWalk[walk].now = SetWalk[walk].now + 1
      return SetWalk[walk].now
    end
    at = SetWalk[walk].at
    stop = SetWalk[walk].stop
    if at >= stop
      return 0 - 1
    end
    c = Machine.u8(Machine.load8(at, 0))
    at += 1
    if c == 92 && at < stop
      c = Machine.u8(Machine.load8(at, 0))
      at += 1
    end
    SetWalk[walk].now = c
    SetWalk[walk].max = c
    if at + 1 < stop && Machine.u8(Machine.load8(at, 0)) == 45
      max = Machine.u8(Machine.load8(at, 1))
      at += 2
      if c > max
        return 0 - 2
      end
      SetWalk[walk].max = max
    end
    SetWalk[walk].at = at
    c
  end

  # Whether the argument `spec` names all characters but those after its
  # `^`.
  #: (value) -> bool
  def zr_set_negated_p(spec)
    RString[spec].len > 1 && Machine.u8(Machine.load8(RString[spec].ptr, 0)) == 94
  end

  # Whether the text of `s` can be read by its bytes: it is ASCII, or valid
  # UTF-8, where each byte of another character is above ASCII.
  #: (value) -> bool
  def zr_set_text_p(s)
    index = zr_str_encoding_index(s)
    if index != ENC_UTF8
      return zr_plain_encoding_p(index) && zr_str_ascii_only(s)
    end
    zr_str_valid_p(s) != QFALSE
  end

  # Whether `spec` is an argument that this file can read for the text `s`:
  # a String of ASCII characters in the encoding of `s`.
  #: (value, value) -> bool
  def zr_set_spec_p(s, spec)
    zr_cell_p(spec, T_STRING) && zr_str_encoding_index(spec) == zr_str_encoding_index(s) && zr_str_ascii_only(spec)
  end

  # Fills `set` with the characters that all of `specs` name
  # (tr_setup_table_multi). Returns whether the text of `s` can be read with
  # it.
  #: (ptr, value, value) -> bool
  def zr_char_set(set, s, specs)
    if RArray[specs].len == 0 || !zr_set_text_p(s)
      return false
    end
    CharSet[set].low = 0 - 1
    CharSet[set].high = 0 - 1
    CharSet[set].rest = 1
    walk = Machine.slot(SetWalk.size)
    i = 0
    while i < RArray[specs].len
      spec = zr_ary_at(specs, i)
      if !zr_set_spec_p(s, spec)
        return false
      end
      negated = zr_set_negated_p(spec)
      zr_set_walk(walk, spec, negated ? 1 : 0)
      low = 0
      high = 0
      c = zr_set_next(walk)
      while c >= 0
        if c < 64
          low |= Machine.shl_wrap(1, c)
        else
          high |= Machine.shl_wrap(1, c - 64)
        end
        c = zr_set_next(walk)
      end
      if c != 0 - 1
        return false
      end
      CharSet[set].low = CharSet[set].low & (negated ? low ^ (0 - 1) : low)
      CharSet[set].high = CharSet[set].high & (negated ? high ^ (0 - 1) : high)
      CharSet[set].rest = negated ? CharSet[set].rest : 0
      i += 1
    end
    true
  end

  # 1 if the ASCII character `c` is in the set of `low` and `high`, else 0.
  #: (word, word, word) -> word
  def zr_char_in_set(low, high, c)
    ((c < 64 ? low : high) >> (c & 63)) & 1
  end

  # String#count for the characters that all of `specs` name.
  #: (value, value) -> value
  def zr_str_count_set(s, specs)
    set = Machine.slot(CharSet.size)
    if !zr_char_set(set, s, specs)
      return Machine.value(QNIL)
    end
    low = CharSet[set].low
    high = CharSet[set].high
    rest = CharSet[set].rest
    p = RString[s].ptr
    stop = p + RString[s].len
    n = 0
    while p < stop
      c = Machine.u8(Machine.load8(p, 0))
      if c < 128
        n += zr_char_in_set(low, high, c)
      elsif c >= 192
        # The first byte of a character stands for all of it.
        n += rest
      end
      p += 1
    end
    zr_fix(n)
  end

  # String#delete for the characters that all of `specs` name.
  #: (value, value) -> value
  def zr_str_delete_set(s, specs)
    set = Machine.slot(CharSet.size)
    if !zr_char_set(set, s, specs)
      return Machine.value(QNIL)
    end
    low = CharSet[set].low
    high = CharSet[set].high
    rest = CharSet[set].rest
    len = RString[s].len
    copy = zr_str_made(len)
    return copy if copy == QUNDEF
    zr_str_set_index(copy, zr_str_encoding_index(s))
    from = RString[s].ptr
    to = RString[copy].ptr
    seen = 0
    i = 0
    n = 0
    while i < len
      c = Machine.u8(Machine.load8(from + i, 0))
      # The byte is written in any case, and the next one over it if the
      # set has it.
      Machine.store8(to + n, 0, Machine.i8(c))
      if c < 128
        n += 1 - zr_char_in_set(low, high, c)
      elsif rest == 0
        n += 1
        seen = c
      end
      i += 1
    end
    zr_str_cut(copy, n, seen)
  end

  # String#squeeze for the characters that all of `specs` name, or for all
  # with no argument.
  #: (value, value) -> value
  def zr_str_squeeze_set(s, specs)
    set = Machine.slot(CharSet.size)
    if RArray[specs].len == 0
      if !zr_set_text_p(s)
        return Machine.value(QNIL)
      end
      CharSet[set].low = 0 - 1
      CharSet[set].high = 0 - 1
      CharSet[set].rest = 1
    elsif !zr_char_set(set, s, specs)
      return Machine.value(QNIL)
    end
    if CharSet[set].rest != 0 && !zr_str_ascii_only(s)
      return Machine.value(QNIL)
    end
    low = CharSet[set].low
    high = CharSet[set].high
    len = RString[s].len
    copy = zr_str_made(len)
    return copy if copy == QUNDEF
    zr_str_set_index(copy, zr_str_encoding_index(s))
    from = RString[s].ptr
    to = RString[copy].ptr
    seen = 0
    last = 0 - 1
    i = 0
    n = 0
    while i < len
      c = Machine.u8(Machine.load8(from + i, 0))
      if c != last || c >= 128 || zr_char_in_set(low, high, c) == 0
        Machine.store8(to + n, 0, Machine.i8(c))
        n += 1
        seen |= c
        last = c
      end
      i += 1
    end
    zr_str_cut(copy, n, seen)
  end

  # The new String `s` with its first `n` bytes only, and the coderange that
  # ruby has for them. `high` has the bits of all of them.
  #: (value, word, word) -> value
  def zr_str_cut(s, n, high)
    RString[s].len = n
    Machine.store8(RString[s].ptr + n, 0, Machine.i8(0))
    zr_str_set_coderange(s, high < 128 ? FL_CR_7BIT : FL_CR_VALID)
    s
  end

  # String#tr, and #tr_s if `once` is true: each character of `src` in the
  # text of `s` becomes the one at the same place in `repl`, or the last one
  # there, and with `once` a run of one new character becomes one. A `^`
  # gives all characters but those of `src` the last one of `repl`. False if
  # no character of the text was one of these.
  #: (value, value, value, value) -> value
  def zr_str_tr_set(s, src, repl, once)
    if RString[s].len == 0 || !zr_set_text_p(s) || !zr_set_spec_p(s, src) || !zr_set_spec_p(s, repl) || RString[repl].len == 0
      return Machine.value(QNIL)
    end
    # What each ASCII character becomes. A character of `src` has the high
    # bit set there.
    map = Machine.slot(128)
    if zr_set_negated_p(src) ? !zr_str_ascii_only(s) || !zr_tr_map_others(map, src, repl) : !zr_tr_map(map, src, repl)
      return Machine.value(QNIL)
    end
    len = RString[s].len
    copy = zr_str_made(len)
    return copy if copy == QUNDEF
    zr_str_set_index(copy, zr_str_encoding_index(s))
    from = RString[s].ptr
    to = RString[copy].ptr
    seen = 0
    high = 0
    last = 0
    n = 0
    i = 0
    while i < len
      c = Machine.u8(Machine.load8(from + i, 0))
      if c < 128
        r = Machine.u8(Machine.load8(map + c, 0))
        seen |= r
        if once == QFALSE || r < 128 || r != last
          Machine.store8(to + n, 0, Machine.i8(r & 127))
          n += 1
        end
        last = r
      else
        Machine.store8(to + n, 0, Machine.i8(c))
        n += 1
        high = c
        last = 0
      end
      i += 1
    end
    if seen < 128
      return Machine.value(QFALSE)
    end
    zr_str_cut(copy, n, high)
  end

  # Fills `map` for String#tr: each character of `src` becomes the one at
  # its place in `repl`, and any other stays. False after an error in the
  # arguments.
  #: (ptr, value, value) -> bool
  def zr_tr_map(map, src, repl)
    i = 0
    w = 0x0706_0504_0302_0100
    while i < 128
      Machine.store64(map + i, 0, w)
      w = Machine.add_wrap(w, 0x0808_0808_0808_0808)
      i += 8
    end
    from = Machine.slot(SetWalk.size)
    to = Machine.slot(SetWalk.size)
    zr_set_walk(from, src, 0)
    zr_set_walk(to, repl, 0)
    c = zr_set_next(from)
    while c >= 0
      r = zr_set_next(to)
      if r == 0 - 2
        return false
      end
      # The last character of `repl` stands for all that are not there.
      Machine.store8(map + c, 0, Machine.i8((r < 0 ? SetWalk[to].now : r) | 128))
      c = zr_set_next(from)
    end
    c == 0 - 1
  end

  # Fills `map` for String#tr with a `^`: each character that `src` does not
  # name becomes the last one of `repl`.
  #: (ptr, value, value) -> bool
  def zr_tr_map_others(map, src, repl)
    walk = Machine.slot(SetWalk.size)
    zr_set_walk(walk, repl, 0)
    c = zr_set_next(walk)
    while c >= 0
      c = zr_set_next(walk)
    end
    if c != 0 - 1
      return false
    end
    w = Machine.mul_wrap(SetWalk[walk].now | 128, 0x0101_0101_0101_0101)
    i = 0
    while i < 128
      Machine.store64(map + i, 0, w)
      i += 8
    end
    zr_set_walk(walk, src, 1)
    c = zr_set_next(walk)
    while c >= 0
      Machine.store8(map + c, 0, Machine.i8(c))
      c = zr_set_next(walk)
    end
    c == 0 - 1
  end
end
