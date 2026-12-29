# What comes off the ends of a String: `strip`, `chomp`, `chop`,
# `delete_prefix` and `delete_suffix`, and their bang forms. Each finds the
# bytes that stay; zr_str_part makes the result of them.

module Zr::Kern
  # An error was raised in place of a length.
  ENDS_FAILED = -1

  # What a bang form still knows of the bytes that stay (`keep` of zr_str_part):
  # all that it knew, no more than that they are ASCII, or nothing.
  KEEP_RANGE = 0
  KEEP_ASCII = 1
  KEEP_NONE = 2

  # The bytes of `s` from `from` to `to`, as a new String of class String. With
  # `change`, they are what is left of `s`, and nil means that nothing leaves.
  #: (value, word, word, value, word) -> value
  def zr_str_part(s, from, to, change, keep)
    n = RString[s].len
    if change != QTRUE
      return from == 0 && to == n ? zr_str_copy_m(s) : zr_str_subseq(s, RString[s].ptr + from, to - from)
    end
    if from == 0 && to == n
      return Machine.value(QNIL)
    end
    # A to_str since the first check can have frozen `s`.
    if zr_str_sealed_p(s)
      return zr_frozen_error(s)
    end
    if to < n
      return zr_no_memory() if !zr_str_own_p(s)
      RString[s].len = to
      Machine.store8(RString[s].ptr + to, 0, Machine.i8(0))
    end
    if from > 0
      zr_str_drop_front(s, from)
    end
    if keep == KEEP_NONE || (keep == KEEP_ASCII && !zr_str_known_ascii_p(s))
      zr_str_set_coderange(s, 0)
    end
    s
  end

  # zr_str_part for a `strip` whose core method picked the characters.
  #: (value, value, value, value) -> value
  def zr_str_part_m(s, from, to, change)
    zr_str_part(s, zr_fix2long(from), zr_fix2long(to), change, KEEP_ASCII)
  end

  # The byte where the last character of the bytes of `s` between `from` and
  # `to` begins.
  #: (value, value, value) -> value
  def zr_str_last_head_m(s, from, to)
    p = RString[s].ptr
    head = zr_onig_left_adjust(zr_enc_descriptor(zr_str_encoding_index(s)), p + zr_fix2long(from), p + zr_fix2long(to) - 1, p + zr_fix2long(to))
    zr_fix(Machine.word(head - p))
  end

  # str_modify_keep_cr: whether a change of `s` is refused. What is known of
  # its bytes stays known, but not that they are broken.
  #: (value) -> bool
  def zr_str_change_refused_p(s)
    if zr_str_sealed_p(s)
      return true
    end
    if (RBasic[s].flags & FL_CR_MASK) == FL_CR_BROKEN
      zr_str_set_coderange(s, 0)
    end
    false
  end

  STRIP_LEFT = 1
  STRIP_RIGHT = 2

  # `strip`, `lstrip` and `rstrip`: takes whitespace and NUL off the ends that
  # `sides` has.
  #: (value, value, value) -> value
  def zr_str_strip_m(s, sides, change)
    if change == QTRUE && zr_str_change_refused_p(s)
      return zr_frozen_error(s)
    end
    ends = zr_fix2long(sides)
    from = 0
    if (ends & STRIP_LEFT) != 0
      from = zr_strip_left(s)
      return Machine.value(QUNDEF) if from == ENDS_FAILED
    end
    to = RString[s].len
    if (ends & STRIP_RIGHT) != 0
      to = zr_strip_right(s, from)
      return Machine.value(QUNDEF) if to == ENDS_FAILED
    end
    zr_str_part(s, from, to, change, KEEP_RANGE)
  end

  # lstrip_offset: the byte of `s` after the blanks at its start. An ASCII byte
  # is a character in each encoding whose shortest one is a byte.
  #: (value) -> word
  def zr_strip_left(s)
    n = RString[s].len
    p = RString[s].ptr
    index = zr_str_encoding_index(s)
    # As in ruby, a text in UTF-8 is looked at first, and what stays of it is
    # known too.
    if n > 0 && index == ENC_UTF8
      zr_str_coderange(s)
    end
    enc = zr_enc_descriptor(index)
    bytewise = OnigEnc[Machine.ptr(enc)].min_len == 1
    i = 0
    while i < n
      c = bytewise ? Machine.u8(Machine.load8(p + i, 0)) : 128
      if c < 128
        return i if c != 0 && !zr_blank_byte_p(c)
        i += 1
      else
        # rb_enc_codepoint_len.
        k = zr_onig_precise_len(enc, p + i, p + n)
        if k <= 0
          zr_str_bad_bytes(s)
          return ENDS_FAILED
        end
        c = zr_onig_mbc_to_code(enc, p + i, p + n)
        return i if c != 0 && !zr_blank_byte_p(c)
        i += k
      end
    end
    i
  end

  # rstrip_offset: the byte of `s` where the blanks at its end start, but none
  # before byte `from`. It walks back over characters, so it refuses a text
  # that is not valid.
  #: (value, word) -> word
  def zr_strip_right(s, from)
    if zr_str_end_check_m(s) == QUNDEF
      return ENDS_FAILED
    end
    p = RString[s].ptr
    to = RString[s].len
    enc = zr_enc_descriptor(zr_str_encoding_index(s))
    if OnigEnc[Machine.ptr(enc)].min_len == 1
      while to > from
        c = Machine.u8(Machine.load8(p + to - 1, 0))
        # A blank is part of no longer character.
        return to if c != 0 && !zr_blank_byte_p(c)
        to -= 1
      end
      return to
    end
    stop = p + to
    while to > from
      head = zr_onig_left_adjust(enc, p + from, p + to - 1, stop)
      c = zr_onig_mbc_to_code(enc, head, stop)
      return to if c != 0 && !zr_blank_byte_p(c)
      to = Machine.word(head - p)
    end
    to
  end

  # What rstrip_offset refuses: a dummy encoding, and a text that is not valid.
  #: (value) -> value
  def zr_str_end_check_m(s)
    if zr_enc_dummy_p(zr_str_encoding_index(s)) || zr_str_coderange(s) == FL_CR_BROKEN
      return zr_str_unreadable_end(s)
    end
    s
  end

  # The error of zr_str_end_check_m. Encoding writes the message.
  #: (value) -> value
  def zr_str_unreadable_end(s)
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(s))
    zr_core_send(zr_core_class(Machine.id(:Encoding)), Machine.id(:unreadable_end), 1, slot)
  end
  slow :zr_str_unreadable_end

  # `chomp(rs)`. nil takes nothing. The bang form looks at an empty text before
  # it converts `rs`.
  #: (value, value, value) -> value
  def zr_str_chomp_m(s, rs, change)
    if change == QTRUE
      return zr_frozen_error(s) if zr_str_sealed_p(s)
      return Machine.value(QNIL) if RString[s].len == 0 || rs == QNIL
    elsif rs == QNIL
      return zr_str_copy_m(s)
    end
    rs = zr_str_operand(rs)
    return rs if rs == QUNDEF
    to = zr_chomp_end(s, rs)
    if to == ENDS_FAILED
      return Machine.value(QUNDEF)
    end
    if change != QTRUE
      return zr_str_subseq(s, RString[s].ptr, to)
    end
    zr_str_part(s, 0, to, change, KEEP_ASCII)
  end

  # chompped_length: the byte of `s` where the line separator `rs` at its end
  # starts. A newline stands for `\n`, `\r\n` and `\r`, and "" for all the
  # newlines at the end. Any other separator is taken once.
  #: (value, value) -> word
  def zr_chomp_end(s, rs)
    n = RString[s].len
    m = RString[rs].len
    if n == 0 || m == 0
      return n == 0 ? 0 : zr_chomp_newlines(s)
    end
    if m > n
      return n
    end
    bytes = RString[rs].ptr
    enc = Machine.ptr(zr_enc_descriptor(zr_str_encoding_index(rs)))
    if m == OnigEnc[enc].min_len && zr_onig_newline_p(Machine.word(enc), bytes, bytes + m)
      return zr_chomp_newline(s, n)
    end
    if zr_str_join_incompatible_p(s, rs)
      zr_str_join_incompatible(s, rs)
      return ENDS_FAILED
    end
    if zr_str_coderange(rs) == FL_CR_BROKEN || !zr_bytes_eq(RString[s].ptr + n - m, m, bytes, m)
      return n
    end
    zr_text_boundary_p(s, rs, n - m, false) ? n - m : n
  end

  # smart_chomp: the byte where the newline that ends at byte `to` of `s`
  # starts, with the carriage return before it, or `to` for none. A carriage
  # return alone counts too.
  #: (value, word) -> word
  def zr_chomp_newline(s, to)
    p = RString[s].ptr
    enc = zr_enc_descriptor(zr_str_encoding_index(s))
    min = OnigEnc[Machine.ptr(enc)].min_len
    if min == 1
      if Machine.u8(Machine.load8(p + to - 1, 0)) == 10
        to -= 1
      end
      return to > 0 && Machine.u8(Machine.load8(p + to - 1, 0)) == 13 ? to - 1 : to
    end
    if to < min
      return to
    end
    head = zr_onig_left_adjust(enc, p, p + to - min, p + to)
    if zr_onig_newline_p(enc, head, p + to)
      to = Machine.word(head - p)
    end
    zr_chomp_return(enc, p, to, min)
  end

  # The byte where the newlines at the end of `s` start. A carriage return goes
  # only with the newline after it.
  #: (value) -> word
  def zr_chomp_newlines(s)
    p = RString[s].ptr
    to = RString[s].len
    enc = zr_enc_descriptor(zr_str_encoding_index(s))
    min = OnigEnc[Machine.ptr(enc)].min_len
    while to >= min
      head = zr_onig_left_adjust(enc, p, p + to - min, p + to)
      if !zr_onig_newline_p(enc, head, p + to)
        return to
      end
      to = zr_chomp_return(enc, p, Machine.word(head - p), min)
    end
    to
  end

  # The byte where the carriage return that ends at byte `to` starts, or `to`
  # for none.
  #: (word, ptr, word, word) -> word
  def zr_chomp_return(enc, p, to, min)
    if to < min
      return to
    end
    head = zr_onig_left_adjust(enc, p, p + to - min, p + to)
    zr_ascii_at(enc, head, p + to) == 13 ? Machine.word(head - p) : to
  end

  # `chop`: without the last character, or without `\r\n`.
  #: (value, value) -> value
  def zr_str_chop_m(s, change)
    if change == QTRUE && zr_str_change_refused_p(s)
      return zr_frozen_error(s)
    end
    to = zr_chop_end(s)
    if change != QTRUE
      return zr_str_subseq(s, RString[s].ptr, to)
    end
    zr_str_part(s, 0, to, change, KEEP_ASCII)
  end

  # chopped_length.
  #: (value) -> word
  def zr_chop_end(s)
    n = RString[s].len
    if n == 0
      return 0
    end
    p = RString[s].ptr
    stop = p + n
    enc = zr_enc_descriptor(zr_str_encoding_index(s))
    head = zr_onig_left_adjust(enc, p, stop - 1, stop)
    if head > p && zr_ascii_at(enc, head, stop) == 10
      before = zr_onig_left_adjust(enc, p, head - 1, stop)
      if zr_ascii_at(enc, before, stop) == 13
        head = before
      end
    end
    Machine.word(head - p)
  end

  # `delete_prefix`.
  #: (value, value, value) -> value
  def zr_str_delete_prefix_m(s, prefix, change)
    if change == QTRUE && zr_str_change_refused_p(s)
      return zr_frozen_error(s)
    end
    prefix = zr_str_operand(prefix)
    return prefix if prefix == QUNDEF
    n = zr_prefix_length(s, prefix)
    if n == ENDS_FAILED
      return Machine.value(QUNDEF)
    end
    zr_str_part(s, n, RString[s].len, change, KEEP_NONE)
  end

  # deleted_prefix_length: the bytes of `prefix` if `s` starts with it, else 0.
  # A broken prefix is part of a broken text only, and there it ends where a
  # character ends.
  #: (value, value) -> word
  def zr_prefix_length(s, prefix)
    broken = zr_str_coderange(prefix) == FL_CR_BROKEN
    plain = zr_enc_ascii_compat_p(zr_str_encoding_index(s)) && zr_enc_ascii_compat_p(zr_str_encoding_index(prefix))
    if !(broken && plain) && zr_str_join_incompatible_p(s, prefix)
      zr_str_join_incompatible(s, prefix)
      return ENDS_FAILED
    end
    n = RString[prefix].len
    if n > RString[s].len || !zr_bytes_eq(RString[s].ptr, n, RString[prefix].ptr, n)
      return 0
    end
    if broken && (zr_str_coderange(s) != FL_CR_BROKEN || !zr_text_boundary_p(s, s, n, true))
      return 0
    end
    n
  end

  # `delete_suffix`.
  #: (value, value, value) -> value
  def zr_str_delete_suffix_m(s, suffix, change)
    if change == QTRUE && zr_str_sealed_p(s)
      return zr_frozen_error(s)
    end
    suffix = zr_str_operand(suffix)
    return suffix if suffix == QUNDEF
    n = zr_suffix_length(s, suffix)
    if n == ENDS_FAILED
      return Machine.value(QUNDEF)
    end
    zr_str_part(s, 0, RString[s].len - n, change, KEEP_ASCII)
  end

  # deleted_suffix_length: the bytes of `suffix` if `s` ends with it, else 0. A
  # broken suffix comes off no text.
  #: (value, value) -> word
  def zr_suffix_length(s, suffix)
    if zr_str_coderange(suffix) == FL_CR_BROKEN
      return 0
    end
    if zr_str_join_incompatible_p(s, suffix)
      zr_str_join_incompatible(s, suffix)
      return ENDS_FAILED
    end
    n = RString[suffix].len
    at = RString[s].len - n
    if n == 0 || at < 0 || !zr_bytes_eq(RString[s].ptr + at, n, RString[suffix].ptr, n)
      return 0
    end
    zr_text_boundary_p(s, suffix, at, false) ? n : 0
  end
end
