# frozen_string_literal: true

# The part of a String that an index names: `[]`, `[]=`, `slice!` and
# `byteslice`. An index is a character's place, a Range of them, a text to
# find or a Regexp.

module Zr::Kern
  # More units than any text has.
  NO_END = 0x7fff_ffff_ffff_ffff

  # The Range that `v` is, or that an object acts as when it answers begin,
  # end and exclude_end?. nil is any other value, and undef an error
  # (rb_range_values).
  #: (value) -> value
  def zr_range_operand(v)
    if zr_special_p(v)
      return Machine.value(QNIL)
    end
    if zr_is_a(v, zr_global(G_RANGE))
      return v
    end
    zr_range_duck(v)
  end

  # Whether `v` is nil or a fixnum that counts from the start.
  #: (value) -> bool
  def zr_counts_up_p(v)
    v == QNIL || (Machine.word(v) & -0x7fff_ffff_ffff_ffff) == 1
  end

  # Writes the first character and the count of `index`, which is no fixnum, to
  # `out`. True is a Range, false is one character, nil is a Range that begins
  # outside `s`, and undef is an error. Only when `strict` is every such start
  # found here: a reader sees it when it looks for the place.
  #: (value, value, ptr, bool) -> value
  def zr_str_index_span(s, index, out, strict)
    range = zr_range_operand(index)
    return range if range == QUNDEF
    if range == QNIL
      r = zr_index_operand(index, out)
      return r if r == QUNDEF
      Machine.store64(out, 8, 1)
      return Machine.value(QFALSE)
    end
    # Only an end that counts from the end of the text needs its length (and
    # a UTF-32 text, whose last character can be cut off). A to_int can change
    # `s`, and ruby counts before it.
    n = NO_END
    counted = zr_str_unit(s) == 4
    if !counted && !strict && zr_range_up_p(range, out)
      return Machine.value(QTRUE)
    end
    if counted || !zr_counts_up_p(zr_range_begin(range)) || !zr_counts_up_p(zr_range_end(range))
      n = zr_str_char_count(s)
    end
    r = zr_range_beg_len(range, n, out)
    if r != QTRUE
      return r == QFALSE ? Machine.value(QNIL) : r
    end
    if Machine.load64(out, 8) > n - Machine.load64(out, 0)
      Machine.store64(out, 8, n - Machine.load64(out, 0))
    end
    strict && n == NO_END && zr_str_char_offset(s, Machine.load64(out, 0)) < 0 ? Machine.value(QNIL) : r
  end

  # rb_raise(rb_eRangeError, "%+"PRIsVALUE" out of range", v).
  #: (value) -> value
  def zr_out_of_range(v)
    shown = zr_inspect(v)
    return shown if shown == QUNDEF
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_str(b, shown)
    zr_buf_push(b, Machine.bytes(" out of range"), 13)
    index = zr_str_ascii_bytes_p(shown) ? ENC_BINARY : zr_str_encoding_index(shown)
    zr_raise_new(zr_core_class(Machine.id(:RangeError)), zr_str_set_index(zr_buf_take(b), index))
  end
  slow :zr_out_of_range

  # The byte where the `count` characters at character `i` begin, or -1 for a
  # place outside `s`. The end of the text is a place only when `empty`.
  #: (value, word, word, bool) -> word
  def zr_str_place(s, i, count, empty)
    if count < 0
      return -1
    end
    from = zr_str_char_offset(s, i)
    n = RString[s].len
    if from != n
      return from
    end
    # rb_str_subpos divides the bytes of a UTF-32 text by four, so the
    # character that is cut off at the end has none after it.
    if !empty || (count > 0 && (n & 3) != 0 && zr_str_unit(s) == 4)
      return -1
    end
    from
  end

  # `count` characters of `s` from character `i`, or nil (str_substr).
  #: (value, word, word, bool) -> value
  def zr_str_substr(s, i, count, empty)
    from = zr_str_place(s, i, count, empty)
    if from < 0
      return Machine.value(QNIL)
    end
    zr_str_subseq(s, RString[s].ptr + from, zr_str_after_chars(s, from, count) - from)
  end

  # `s[index]` (rb_str_aref).
  #: (value, value) -> value
  def zr_str_aref_m(s, index)
    if zr_fixnum_p(index)
      return zr_str_substr(s, zr_fix2long(index), 1, false)
    end
    if zr_cell_p(index, T_STRING)
      at = zr_str_find_m(s, index, zr_fix(0))
      if at == QUNDEF || at == QNIL
        return at
      end
      return zr_str_copy_m(index)
    end
    if zr_cell_p(index, T_REGEXP)
      return zr_regexp_group_m(index, s, zr_fix(0))
    end
    span = Machine.slot(16)
    r = zr_str_index_span(s, index, span, false)
    if r == QUNDEF || r == QNIL
      return r
    end
    zr_str_substr(s, Machine.load64(span, 0), Machine.load64(span, 8), r == QTRUE)
  end

  # Writes `index` and `count` as words to `out`. nil, or undef after an error.
  #: (value, value, ptr) -> value
  def zr_index_pair(index, count, out)
    r = zr_index_operand(index, out)
    return r if r == QUNDEF
    zr_index_operand(count, out + 8)
  end

  # `s[index, count]`, or `s[re, group]` (rb_str_aref_m).
  #: (value, value, value) -> value
  def zr_str_aref2_m(s, index, count)
    if zr_cell_p(index, T_REGEXP)
      return zr_regexp_group_m(index, s, count)
    end
    span = Machine.slot(16)
    r = zr_index_pair(index, count, span)
    return r if r == QUNDEF
    zr_str_substr(s, Machine.load64(span, 0), Machine.load64(span, 8), true)
  end

  # `count` bytes of `s` from byte `from`, or nil (str_byte_substr).
  #: (value, word, word, bool) -> value
  def zr_str_byte_substr(s, from, count, empty)
    n = RString[s].len
    if from < 0
      from += n
    end
    if from < 0 || from > n || count < 0 || (from == n && !empty)
      return Machine.value(QNIL)
    end
    if count > n - from
      count = n - from
    end
    zr_str_piece(s, RString[s].ptr + from, count)
  end

  # `s.byteslice(index)` (str_byte_aref).
  #: (value, value) -> value
  def zr_str_byte_aref_m(s, index)
    if zr_fixnum_p(index)
      return zr_str_byte_substr(s, zr_fix2long(index), 1, false)
    end
    range = zr_range_operand(index)
    return range if range == QUNDEF
    span = Machine.slot(16)
    if range == QNIL
      r = zr_index_operand(index, span)
      return r if r == QUNDEF
      return zr_str_byte_substr(s, Machine.load64(span, 0), 1, false)
    end
    r = zr_range_beg_len(range, RString[s].len, span)
    return r if r == QUNDEF
    if r == QFALSE
      return Machine.value(QNIL)
    end
    zr_str_byte_substr(s, Machine.load64(span, 0), Machine.load64(span, 8), true)
  end

  # `s.byteslice(index, count)`.
  #: (value, value, value) -> value
  def zr_str_byte_aref2_m(s, index, count)
    span = Machine.slot(16)
    r = zr_index_pair(index, count, span)
    return r if r == QUNDEF
    zr_str_byte_substr(s, Machine.load64(span, 0), Machine.load64(span, 8), true)
  end

  # Takes `count` characters from character `i` out of `s`. nil is no such
  # place.
  #: (value, word, word, bool) -> value
  def zr_str_take_chars(s, i, count, empty)
    from = zr_str_place(s, i, count, empty)
    if from < 0
      return Machine.value(QNIL)
    end
    zr_str_take_out(s, from, zr_str_after_chars(s, from, count) - from)
  end

  # `s.slice!(index)` (rb_str_slice_bang). A frozen `s` raises, though nothing
  # would change.
  #: (value, value) -> value
  def zr_str_slice_m(s, index)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    if zr_fixnum_p(index)
      return zr_str_take_chars(s, zr_fix2long(index), 1, false)
    end
    if zr_cell_p(index, T_STRING)
      at = zr_str_find_m(s, index, zr_fix(0))
      if at == QUNDEF || at == QNIL
        return at
      end
      part = zr_str_copy_m(index)
      zr_str_remove(s, zr_fix2long(at), RString[part].len)
      return part
    end
    if zr_cell_p(index, T_REGEXP)
      return zr_regexp_slice_m(index, s, zr_fix(0))
    end
    span = Machine.slot(16)
    r = zr_str_index_span(s, index, span, false)
    if r == QUNDEF || r == QNIL
      return r
    end
    zr_str_take_chars(s, Machine.load64(span, 0), Machine.load64(span, 8), r == QTRUE)
  end

  # `s.slice!(index, count)`, or `s.slice!(re, group)`.
  #: (value, value, value) -> value
  def zr_str_slice2_m(s, index, count)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    if zr_cell_p(index, T_REGEXP)
      return zr_regexp_slice_m(index, s, count)
    end
    span = Machine.slot(16)
    r = zr_index_pair(index, count, span)
    return r if r == QUNDEF
    zr_str_take_chars(s, Machine.load64(span, 0), Machine.load64(span, 8), true)
  end

  # `val` takes the place of the `count` characters at character `i` of `s`
  # (rb_str_update).
  #: (value, word, word, value) -> value
  def zr_str_update(s, i, count, val)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    if count < 0
      return zr_group_error(Machine.bytes("negative length "), 16, count, Machine.bytes(""), 0)
    end
    val = zr_str_operand(val)
    return val if val == QUNDEF
    if zr_str_join_incompatible_p(s, val)
      return zr_str_join_incompatible(s, val)
    end
    at = zr_str_char_offset(s, i)
    if at < 0
      return zr_group_error(Machine.bytes("index "), 6, i, Machine.bytes(" out of string"), 14)
    end
    zr_str_splice(s, zr_fix(at), zr_fix(zr_str_after_chars(s, at, count) - at), val)
  end

  # `s[index] = val` (rb_str_aset).
  #: (value, value, value) -> value
  def zr_str_aset_m(s, index, val)
    if zr_fixnum_p(index)
      return zr_str_update(s, zr_fix2long(index), 1, val)
    end
    if zr_cell_p(index, T_STRING)
      at = zr_str_find_m(s, index, zr_fix(0))
      return at if at == QUNDEF
      if at == QNIL
        return zr_raise_msg(zr_global(G_INDEX_ERROR), Machine.bytes("string not matched"), 18)
      end
      return zr_str_update(s, zr_fix2long(zr_str_byte_to_char(s, at)), zr_str_char_count(index), val)
    end
    if zr_cell_p(index, T_REGEXP)
      return zr_regexp_aset_m(index, s, zr_fix(0), val)
    end
    span = Machine.slot(16)
    r = zr_str_index_span(s, index, span, true)
    return r if r == QUNDEF
    if r == QNIL
      return zr_out_of_range(index)
    end
    zr_str_update(s, Machine.load64(span, 0), Machine.load64(span, 8), val)
  end

  # `s[index, count] = val`, or `s[re, group] = val` (rb_str_aset_m).
  #: (value, value, value, value) -> value
  def zr_str_aset2_m(s, index, count, val)
    if zr_cell_p(index, T_REGEXP)
      return zr_regexp_aset_m(index, s, count, val)
    end
    span = Machine.slot(16)
    r = zr_index_pair(index, count, span)
    return r if r == QUNDEF
    zr_str_update(s, Machine.load64(span, 0), Machine.load64(span, 8), val)
  end

  # The first unit and the count that `range` names in a text of `n` units, in
  # an Array (rb_range_beg_len with err 2). nil for a value that is no Range,
  # and a RangeError for a Range that begins outside the text.
  #: (value, value) -> value
  def zr_range_span_m(range, n)
    ends = zr_range_operand(range)
    if ends == QUNDEF || ends == QNIL
      return ends
    end
    span = Machine.slot(16)
    size = zr_fix2long(n)
    r = zr_range_beg_len(ends, size, span)
    return r if r == QUNDEF
    if r == QFALSE
      return zr_out_of_range(range)
    end
    from = Machine.load64(span, 0)
    count = Machine.load64(span, 8)
    if count > size - from
      count = size - from
    end
    pair = zr_ary_new(2)
    zr_ary_push(pair, zr_fix(from))
    zr_ary_push(pair, zr_fix(count))
    pair
  end
end
