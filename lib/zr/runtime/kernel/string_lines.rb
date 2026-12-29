# `lines` and `each_line`: the lines and the paragraphs of a String, as
# rb_str_enumerate_lines finds them.

module Zr::Kern
  # The lines of `s`, each with the separator `rs` at its end, or without it if
  # `chomp` is true: in an Array, or one by one to the block that the core
  # method has, whose frame is on top. Then `s` is the result.
  #: (value, value, value) -> value
  def zr_str_lines_m(s, rs, chomp)
    blk = zr_given_block()
    out = blk == QNIL ? zr_ary_new(8) : blk
    done = true
    if rs == QNIL
      done = zr_piece_give(out, s)
    elsif RString[s].len != 0
      done = zr_lines_walk(out, s, rs, chomp != QNIL && chomp != QFALSE)
    end
    if !done
      return Machine.value(QUNDEF)
    end
    blk == QNIL ? out : s
  end

  # Other code cannot change a text that no block sees, so only a walk with a
  # block, or with a separator to convert, needs a copy of it.
  #: (value, value, value, bool) -> bool
  def zr_lines_walk(out, s, rs, chomp)
    if !zr_cell_p(out, T_ARRAY) || !zr_cell_p(rs, T_STRING)
      s = zr_str_frozen_copy(s)
      rs = zr_str_operand(rs)
      return false if rs == QUNDEF
    end
    index = zr_str_encoding_index(s)
    # A newline is as long as the shortest character. The default separator is
    # one byte, so it counts as no newline in UTF-16 and UTF-32.
    enc = zr_enc_descriptor(index)
    n = RString[rs].len
    newline = n == OnigEnc[Machine.ptr(enc)].min_len && zr_onig_newline_p(enc, RString[rs].ptr, RString[rs].ptr + n)
    if !zr_enc_ascii_compat_p(index)
      rs = zr_lines_separator(s, rs)
      return false if rs == QUNDEF
    end
    # `rs` comes first, because most are ASCII, which spares a look at `s`.
    if zr_str_join_incompatible_p(rs, s)
      zr_str_join_incompatible(s, rs)
      return false
    end
    if RString[rs].len == 0
      return zr_lines_paragraphs(out, s, enc, chomp)
    end
    # The characters are those of the encoding that both go together in.
    index = zr_str_join_index(s, rs)
    if newline && zr_enc_bytewise_p(index)
      return zr_lines_plain(out, s, rs, enc, chomp)
    end
    zr_lines_split(out, s, rs, index, chomp, newline)
  end

  # The separator of a text whose encoding does not go together with ASCII: the
  # default one is written in the encoding of the text.
  #: (value, value) -> value
  def zr_lines_separator(s, rs)
    slot = Machine.slot(16)
    Machine.store64(slot, 0, Machine.word(s))
    Machine.store64(slot, 8, Machine.word(rs))
    zr_core_send(zr_global(G_STRING), Machine.id(:line_separator), 2, slot)
  end
  slow :zr_lines_separator

  # The lines that the newline `rs` ends, where a byte 10 is always a newline.
  #: (value, value, value, word, bool) -> bool
  def zr_lines_plain(out, s, rs, enc, chomp)
    p = RString[s].ptr
    e = p + RString[s].len
    while p < e
      line = zr_find_byte(p, e, 10)
      after = line < e ? line + 1 : line
      stop = after
      if chomp
        stop = line
        last = line < e && line > p ? Machine.u8(Machine.load8(line - 1, 0)) : 0
        if last == 13
          stop = line - 1
        elsif last > 127
          # In a broken text, the byte can count to the carriage return
          # before it.
          stop = p + zr_line_chomped(enc, p, 0, Machine.word(after - p))
        end
      end
      return false if !zr_piece_give(out, zr_str_subseq(s, p, Machine.word(stop - p)))
      # ruby looks at the separator after each line that has one.
      if after > line && RString[rs].len != 1
        zr_text_changed()
        return false
      end
      p = after
    end
    true
  end

  # The lines that `rs` ends. `index` is the encoding that tells where a
  # character begins, and `newline` whether `rs` is a newline, which comes off
  # together with the carriage return before it.
  #: (value, value, value, word, bool, bool) -> bool
  def zr_lines_split(out, s, rs, index, chomp, newline)
    p = RString[s].ptr
    n = RString[s].len
    enc = zr_enc_descriptor(index)
    bytes = RString[rs].ptr
    m = RString[rs].len
    # A character can have the bytes of a broken separator in it.
    plain = zr_enc_bytewise_p(index) && zr_str_coderange(rs) != FL_CR_BROKEN
    from = 0
    while from < n
      at = plain ? zr_bytes_find(p, n, bytes, m, from) : zr_text_find_whole(p, n, bytes, m, from, enc)
      break if at < 0
      stop = at + m
      if chomp
        stop = newline ? zr_line_chomped(enc, p, from, stop) : at
      end
      return false if !zr_piece_give(out, zr_str_subseq(s, p + from, stop - from))
      if zr_text_changed_p(rs, bytes, m)
        zr_text_changed()
        return false
      end
      from = at + m
    end
    if from >= n
      return true
    end
    stop = n
    if chomp && newline
      stop = zr_line_chomped(enc, p, from, n)
    elsif chomp && n - from >= m && zr_bytes_eq(p + n - m, m, bytes, m) && zr_onig_left_adjust(enc, p + from, p + n - m, p + n) == p + n - m
      stop = n - m
    end
    zr_piece_give(out, zr_str_subseq(s, p + from, stop - from))
  end

  # chomp_newline: where the newline at the end of the line from byte `from` to
  # `stop` starts, with the carriage return before it, or `stop` for none.
  #: (word, ptr, word, word) -> word
  def zr_line_chomped(enc, p, from, stop)
    head = zr_onig_left_adjust(enc, p + from, p + stop - 1, p + stop)
    if !zr_onig_newline_p(enc, head, p + stop)
      return stop
    end
    if head > p + from
      before = zr_onig_left_adjust(enc, p + from, head - 1, head)
      if zr_ascii_at(enc, before, head) == 13
        return Machine.word(before - p)
      end
    end
    Machine.word(head - p)
  end

  # The paragraphs: each runs to the end of the blank line after it, and
  # `chomp` leaves no more than its last newline off.
  #: (value, value, word, bool) -> bool
  def zr_lines_paragraphs(out, s, enc, chomp)
    p = RString[s].ptr
    n = RString[s].len
    min = OnigEnc[Machine.ptr(enc)].min_len
    at = 0
    # Where the paragraph starts, or -1 before one.
    from = 0
    while at < n
      # The end of the last newline, and the bytes that it had.
      ended = -1
      last = 0
      # The bytes of the newline that ends the paragraph.
      blank = 0
      while at < n
        cr = zr_ascii_at(enc, p + at, p + n) == 13 ? min : 0
        width = cr + zr_enc_char_len(enc, p + at + cr, p + n)
        if zr_onig_newline_p(enc, p + at + cr, p + n)
          if ended == at
            blank = width
            break
          end
          if from >= 0
            ended = at + width
            last = width
          end
        elsif from < 0
          from = at
        end
        at += width
      end
      break if from < 0
      stop = at + blank
      if chomp
        stop = blank == 0 ? at : at - last
      end
      return false if !zr_piece_give(out, zr_str_subseq(s, p + from, stop - from))
      from = -1
    end
    true
  end
end
