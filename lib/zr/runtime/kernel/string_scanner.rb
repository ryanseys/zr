# StringScanner: a position in a String, and what the last scan found there.
# The class is in lib/zr/runtime/ext/strscan.so.rb.
#
# Derived from strscan.c of CRuby (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.

module Zr::Kern
  # The offsets of eight groups, which a match writes (RMatch).
  class ScanGroups < Layout
    attr_accessor :g0 #: word
    attr_accessor :g1 #: word
    attr_accessor :g2 #: word
    attr_accessor :g3 #: word
    attr_accessor :g4 #: word
    attr_accessor :g5 #: word
    attr_accessor :g6 #: word
    attr_accessor :g7 #: word
  end

  # The fields of strscan.c's struct, in a cell that only the scanner has.
  #
  # `match` has the String that the scanner reads as its text, and the Regexp
  # of the last scan, also when that scan found nothing: then the match has no
  # groups. The match of a String, of a character or of a byte is a match
  # without a Regexp. Its offsets count from the start of the String, which
  # can be shorter than it was at the scan.
  #
  # `curr` is the scan pointer, and `prev` is where the pointer was before the
  # match. With `fixed`, the anchors of a pattern see the whole String, else
  # only the part from the pointer on.
  class RScan < Layout
    attr_reader :match #: RMatch
    attr_reader :groups #: ScanGroups
    attr_accessor :prev #: word
    attr_accessor :curr #: word
    attr_accessor :fixed #: word
  end

  SCAN_ROOM = 8

  # What `zr_scan_run_m` does: move the pointer past the match, return the
  # text and not its length, match at the pointer only.
  SCAN_ADVANCE = 1
  SCAN_ANSWER = 2
  SCAN_HERE = 4

  # What `zr_scan_step_m` takes and returns.
  SCAN_CHAR = 0
  SCAN_BYTE = 1
  SCAN_NUMBER = 2

  # The state of a scanner at the start of `text`.
  #: (value, value) -> value
  def zr_scan_new_m(text, fixed)
    scan = zr_alloc(T_MATCH, Machine.value(0), RScan.size)
    RMatch[scan].text = text
    RMatch[scan].regexp = Machine.value(QNIL)
    RMatch[scan].count = Machine.i32(0)
    RMatch[scan].room = Machine.i32(SCAN_ROOM)
    RScan[scan].prev = 0
    RScan[scan].curr = 0
    RScan[scan].fixed = fixed == QTRUE ? 1 : 0
    scan
  end

  # strscan_init_copy: a state like `other`, or nil for a scanner without one.
  #: (value) -> value
  def zr_scan_copy_m(other)
    if other == QNIL
      return other
    end
    scan = zr_scan_new_m(RMatch[other].text, Machine.value(QFALSE))
    zr_match_copy_m(scan, other)
    RScan[scan].prev = RScan[other].prev
    RScan[scan].curr = RScan[other].curr
    RScan[scan].fixed = RScan[other].fixed
    scan
  end

  # GET_SCANNER: the error of a scanner that has no String yet.
  #: () -> value
  def zr_scan_uninitialized
    zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("uninitialized StringScanner object"), 34)
  end
  slow :zr_scan_uninitialized

  # CLEAR_MATCH_STATUS: no match, and no Regexp for `named_captures`.
  #: (value) -> void
  def zr_scan_clear(scan)
    RMatch[scan].count = Machine.i32(0)
    RMatch[scan].regexp = Machine.value(QNIL)
  end

  # S_RESTLEN: the bytes from the scan pointer to the end, below zero when
  # the String has become shorter than the pointer.
  #: (value) -> word
  def zr_scan_left(scan)
    RString[RMatch[scan].text].len - RScan[scan].curr
  end

  # The scanner reads `text`, from its start.
  #: (value, value) -> value
  def zr_scan_read_m(scan, text)
    zr_scan_clear(scan)
    RMatch[scan].text = text
    RScan[scan].curr = 0
    Machine.value(QNIL)
  end

  # `reset`, or `terminate` with `finish` true.
  #: (value, value) -> value
  def zr_scan_restart_m(scan, finish)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_scan_clear(scan)
    RScan[scan].curr = finish == QTRUE ? RString[RMatch[scan].text].len : 0
    Machine.value(QNIL)
  end

  #: (value) -> value
  def zr_scan_text_m(scan)
    scan == QNIL ? zr_scan_uninitialized() : RMatch[scan].text
  end

  # The Regexp of the last scan, or nil.
  #: (value) -> value
  def zr_scan_regexp_m(scan)
    scan == QNIL ? zr_scan_uninitialized() : RMatch[scan].regexp
  end

  #: (value) -> value
  def zr_scan_fixed_m(scan)
    zr_bool(scan != QNIL && RScan[scan].fixed != 0)
  end

  #: (value) -> value
  def zr_scan_pos_m(scan)
    scan == QNIL ? zr_scan_uninitialized() : zr_fix(RScan[scan].curr)
  end

  # strscan_set_pos: a negative position counts from the end.
  #: (value, value) -> value
  def zr_scan_seek_m(scan, position)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    out = Machine.slot(8)
    r = zr_index_operand(position, out)
    return r if r == QUNDEF
    at = Machine.load64(out, 0)
    len = RString[RMatch[scan].text].len
    if at < 0
      at += len
    end
    if at < 0 || at > len
      return zr_raise_msg(zr_core_class(Machine.id(:RangeError)), Machine.bytes("index out of range"), 18)
    end
    RScan[scan].curr = at
    zr_fix(at)
  end

  # strscan_get_charpos: the characters before the pointer.
  #: (value) -> value
  def zr_scan_charpos_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    text = RMatch[scan].text
    len = RString[text].len
    at = RScan[scan].curr
    if at > len
      at = len
    end
    if zr_str_known_ascii_p(text)
      return zr_fix(at)
    end
    before = zr_scan_piece(scan, 0, at)
    before == QUNDEF ? before : zr_fix(zr_str_char_count(before))
  end

  # rest_size, which is 0 at the end.
  #: (value) -> value
  def zr_scan_rest_size_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    left = zr_scan_left(scan)
    zr_fix(left < 0 ? 0 : left)
  end

  #: (value) -> value
  def zr_scan_eos_m(scan)
    scan == QNIL ? zr_scan_uninitialized() : zr_bool(zr_scan_left(scan) <= 0)
  end

  # strscan_bol_p: nil past the end.
  #: (value) -> value
  def zr_scan_bol_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    if zr_scan_left(scan) < 0
      return Machine.value(QNIL)
    end
    curr = RScan[scan].curr
    zr_bool(curr == 0 || Machine.load8(RString[RMatch[scan].text].ptr + curr - 1, 0) == Machine.i8(10))
  end

  # extract_range: the bytes from `from` to `to` that the String still has,
  # or nil when it ends before `from`. ruby looks at none of the bytes, so
  # nothing is known of them.
  #: (value, word, word) -> value
  def zr_scan_piece(scan, from, to)
    text = RMatch[scan].text
    len = RString[text].len
    if from > len
      return Machine.value(QNIL)
    end
    if to >= len
      to = len
      if len - from > STR_EMBED_MOST
        return zr_scan_tail(text, len - from)
      end
    end
    if to < from
      # A `\K` in a lookahead can begin the match after its end.
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("negative string size (or size too big)"), 38)
    end
    piece = zr_str_copied(RString[text].ptr + from, to - from)
    piece == QUNDEF ? piece : zr_str_set_index(piece, zr_str_encoding_index(text))
  end

  # The same for a long rest of the text, which shares the buffer.
  #: (value, word) -> value
  def zr_scan_tail(text, len)
    rest = zr_str_tail(text, len)
    zr_str_set_coderange(rest, 0)
    rest
  end

  #: (value) -> value
  def zr_scan_rest_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    len = RString[RMatch[scan].text].len
    zr_scan_left(scan) <= 0 ? zr_scan_piece(scan, len, len) : zr_scan_piece(scan, RScan[scan].curr, len)
  end

  # strscan_peek: up to `count` bytes at the pointer.
  #: (value, value) -> value
  def zr_scan_peek_m(scan, count)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    out = Machine.slot(8)
    r = zr_index_operand(count, out)
    return r if r == QUNDEF
    n = Machine.load64(out, 0)
    left = zr_scan_left(scan)
    if left <= 0
      return zr_scan_rest_m(scan)
    end
    curr = RScan[scan].curr
    zr_scan_piece(scan, curr, curr + (n > left ? left : n))
  end

  #: (value) -> value
  def zr_scan_peek_byte_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_scan_left(scan) <= 0 ? Machine.value(QNIL) : zr_scan_byte_at(scan, RScan[scan].curr)
  end

  #: (value, word) -> value
  def zr_scan_byte_at(scan, at)
    zr_fix(Machine.u8(Machine.load8(RString[RMatch[scan].text].ptr + at, 0)))
  end

  # A match of the bytes from `from` to `to`, with no groups.
  #: (value, word, word) -> void
  def zr_scan_found(scan, from, to)
    region = Machine.slot(16)
    Machine.store64(region, 0, from)
    Machine.store64(region, 8, to)
    zr_match_put(scan, region, 1, RString[RMatch[scan].text].len)
  end

  # `getch`, `get_byte` and `scan_byte`, by the SCAN_ constants: takes the
  # character or the byte at the pointer, or nil at the end.
  #: (value, value) -> value
  def zr_scan_step_m(scan, kind)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_scan_clear(scan)
    left = zr_scan_left(scan)
    if left <= 0
      return Machine.value(QNIL)
    end
    text = RMatch[scan].text
    from = RScan[scan].curr
    n = 1
    if zr_fix2long(kind) == SCAN_CHAR
      p = RString[text].ptr + from
      n = zr_enc_char_len(zr_enc_descriptor(zr_str_encoding_index(text)), p, p + left)
    end
    zr_scan_found(scan, from, from + n)
    RScan[scan].prev = from
    RScan[scan].curr = from + n
    zr_fix2long(kind) == SCAN_NUMBER ? zr_scan_byte_at(scan, from) : zr_scan_piece(scan, from, from + n)
  end

  # strscan_do_scan: what `pattern` matches at the pointer, or at the pointer
  # or after it. `how` has the SCAN_ bits. The result begins at the pointer,
  # also when the match begins after it. nil is no match.
  #: (value, value, value) -> value
  def zr_scan_run_m(scan, pattern, how)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_scan_clear(scan)
    if zr_scan_left(scan) < 0
      return Machine.value(QNIL)
    end
    here = (zr_fix2long(how) & SCAN_HERE) != 0
    found = zr_cell_p(pattern, T_REGEXP) ? zr_scan_regexp(scan, pattern, here) : zr_scan_string(scan, pattern, here)
    if found != QTRUE
      return found
    end
    from = RScan[scan].curr
    to = zr_match_end(scan, 0)
    RScan[scan].prev = from
    if (zr_fix2long(how) & SCAN_ADVANCE) != 0
      RScan[scan].curr = to
    end
    (zr_fix2long(how) & SCAN_ANSWER) != 0 ? zr_scan_piece(scan, from, to) : zr_fix(to - from)
  end

  # Whether a scan can start at byte `at`: a character starts there, or the
  # text is in UTF-8, which ruby does not check (curr_char_head_p).
  #: (value, word) -> bool
  def zr_scan_head_p(text, at)
    index = zr_str_encoding_index(text)
    if index == ENC_UTF8 || at == 0
      return true
    end
    p = RString[text].ptr
    zr_onig_left_adjust(zr_enc_descriptor(index), p, p + at, p + RString[text].len) == p + at
  end

  # onig_match (`here`) or onig_search at the scan pointer. True when it found
  # a match, which is then in `scan`, else nil.
  #: (value, value, bool) -> value
  def zr_scan_regexp(scan, re, here)
    RMatch[scan].regexp = re
    # This can warn, and a program's Warning.warn can change the text.
    program = zr_regexp_program_for(re, RMatch[scan].text)
    return program if program == QUNDEF
    text = RMatch[scan].text
    len = RString[text].len
    curr = RScan[scan].curr
    if curr > len || !zr_scan_head_p(text, curr)
      return Machine.value(QNIL)
    end
    prog = RString[program].ptr
    groups = OnigProg[prog].num_mem + 1
    region = Machine.slot(REGION_GROUPS * 16)
    if groups > REGION_GROUPS
      region = zr_onig_scratch(0, groups * 16)
      return zr_no_memory() if region == 0
    end
    p = RString[text].ptr
    base = RScan[scan].fixed == 0 ? curr : 0
    r = 0
    if here
      r = zr_onig_match(prog, p + base, p + len, p + curr, region, zr_regexp_limit_for(re))
    else
      r = zr_onig_search(prog, p + base, p + len, p + curr, p + len, region, zr_regexp_limit_for(re))
    end
    if r >= 0
      zr_region_shift(region, groups, base)
      zr_match_put(scan, region, groups, len)
    end
    if groups > REGION_GROUPS
      zr_onig_scratch_free(0, region)
    end
    if r < ONIG_MISMATCH
      return zr_regexp_failed(r)
    end
    r < 0 ? Machine.value(QNIL) : Machine.value(QTRUE)
  end

  # The same for the bytes of a String.
  #: (value, value, bool) -> value
  def zr_scan_string(scan, pattern, here)
    pattern = zr_str_operand(pattern)
    return pattern if pattern == QUNDEF
    text = RMatch[scan].text
    if zr_str_encoding_index(text) != zr_str_encoding_index(pattern) && zr_str_join_incompatible_p(text, pattern)
      return zr_str_join_incompatible(text, pattern)
    end
    p = RString[text].ptr
    len = RString[text].len
    curr = RScan[scan].curr
    needle = RString[pattern].ptr
    n = RString[pattern].len
    if len - curr < n || !zr_scan_head_p(text, curr)
      return Machine.value(QNIL)
    end
    at = curr
    if here
      if !zr_bytes_eq(p + curr, n, needle, n)
        return Machine.value(QNIL)
      end
    else
      index = zr_str_join_index(text, pattern)
      if zr_str_coderange(pattern) == FL_CR_BROKEN
        at = zr_text_find_whole(p, len, needle, n, curr, zr_enc_descriptor(index))
      else
        at = zr_text_find(p, len, needle, n, curr, index)
      end
      if at < 0
        return Machine.value(QNIL)
      end
    end
    zr_scan_found(scan, at, at + n)
    Machine.value(QTRUE)
  end

  # `scan_integer` in base 10 or 16 (strscan_scan_base10_integer and
  # strscan_scan_base16_integer): the Integer at the pointer, or nil.
  #: (value, value) -> value
  def zr_scan_integer_m(scan, base)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_scan_clear(scan)
    text = RMatch[scan].text
    if !zr_enc_ascii_compat_p(zr_str_encoding_index(text))
      return zr_ascii_incompatible(text)
    end
    left = zr_scan_left(scan)
    if left <= 0
      return Machine.value(QNIL)
    end
    from = RScan[scan].curr
    start = RString[text].ptr + from
    stop = start + left
    sign = Machine.u8(Machine.load8(start, 0))
    digits = sign == 45 || sign == 43 ? start + 1 : start
    radix = zr_fix2long(base)
    # `0x` is a prefix only before a digit.
    if radix == 16 && Machine.word(stop - digits) >= 3 && Machine.load8(digits, 0) == Machine.i8(48) &&
       Machine.load8(digits, 1) == Machine.i8(120) && zr_scan_digit_p(digits + 2, 16)
      digits = digits + 2
    end
    p = digits
    while p < stop && zr_scan_digit_p(p, radix)
      p = p + 1
    end
    if p == digits
      return Machine.value(QNIL)
    end
    number = zr_int_parse(digits, p, radix, sign == 45)
    to = from + Machine.word(p - start)
    zr_scan_found(scan, from, to)
    RScan[scan].prev = from
    RScan[scan].curr = to
    number
  end

  # Whether the byte at `p` is a digit in base 10 or 16.
  #: (ptr, word) -> bool
  def zr_scan_digit_p(p, radix)
    b = Machine.u8(Machine.load8(p, 0))
    (b >= 48 && b <= 57) || (radix == 16 && (b | 32) >= 97 && (b | 32) <= 102)
  end

  # strscan_unscan: false when there is no match to take back.
  #: (value) -> value
  def zr_scan_unscan_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    if zr_match_count(scan) == 0
      return Machine.value(QFALSE)
    end
    RScan[scan].curr = RScan[scan].prev
    zr_scan_clear(scan)
    Machine.value(QTRUE)
  end

  # The five bytes before the pointer, or those after it, with dots for more, as
  # `inspect` shows them (inspect1 and inspect2).
  #: (value, value) -> value
  def zr_scan_shown_m(scan, after)
    from = RScan[scan].curr
    left = zr_scan_left(scan)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if after == QTRUE
      zr_buf_push(b, RString[RMatch[scan].text].ptr + from, left < 5 ? left : 5)
      if left > 5
        zr_buf_push(b, Machine.bytes("..."), 3)
      end
    else
      if from > 5
        zr_buf_push(b, Machine.bytes("..."), 3)
      end
      n = from < 5 ? from : 5
      zr_buf_push(b, RString[RMatch[scan].text].ptr + (from - n), n)
    end
    zr_str_set_index(zr_buf_take(b), ENC_BINARY)
  end

  # The number of groups with the whole match, or nil without a match.
  #: (value) -> value
  def zr_scan_size_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    n = zr_match_count(scan)
    n == 0 ? Machine.value(QNIL) : zr_fix(n)
  end

  # Group `i`, or nil when it took no part.
  #: (value, word) -> value
  def zr_scan_group(scan, i)
    from = zr_match_begin(scan, i)
    from < 0 ? Machine.value(QNIL) : zr_scan_piece(scan, from, zr_match_end(scan, i))
  end

  #: (value) -> value
  def zr_scan_matched_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_match_count(scan) == 0 ? Machine.value(QNIL) : zr_scan_group(scan, 0)
  end

  # strscan_matched_size: what the String still has of the match.
  #: (value) -> value
  def zr_scan_matched_size_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    if zr_match_count(scan) == 0
      return Machine.value(QNIL)
    end
    from = zr_match_begin(scan, 0)
    to = zr_match_end(scan, 0)
    len = RString[RMatch[scan].text].len
    from > len ? Machine.value(QNIL) : zr_fix((to > len ? len : to) - from)
  end

  #: (value) -> value
  def zr_scan_pre_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_match_count(scan) == 0 ? Machine.value(QNIL) : zr_scan_piece(scan, 0, zr_match_begin(scan, 0))
  end

  #: (value) -> value
  def zr_scan_post_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    zr_match_count(scan) == 0 ? Machine.value(QNIL) : zr_scan_piece(scan, zr_match_end(scan, 0), RString[RMatch[scan].text].len)
  end

  # name_to_backref_number: no group has the name `bytes`. The error is in the
  # encoding `index` of the name.
  #: (value, ptr, word, word) -> value
  def zr_scan_no_name(name, bytes, len, index)
    if !zr_enc_ascii_compat_p(index)
      return zr_ascii_incompatible(name)
    end
    # The text of a Symbol that is ASCII only has that encoding.
    if zr_symbol_p(name) && zr_bytes_ascii_only_p(bytes, len)
      index = ENC_USASCII
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("undefined group name reference: "), 32)
    # rb_enc_raise's %.*s ends at a NUL.
    n = 0
    while n < len && Machine.load8(bytes + n, 0) != Machine.i8(0)
      n += 1
    end
    zr_buf_push(b, bytes, n)
    zr_raise_new(zr_global(G_INDEX_ERROR), zr_str_set_index(zr_buf_take(b), index))
  end
  slow :zr_scan_no_name

  # strscan_aref: the group with the number or the name `index`, or nil.
  #: (value, value) -> value
  def zr_scan_aref_m(scan, index)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    if zr_match_count(scan) == 0
      return Machine.value(QNIL)
    end
    i = 0
    if zr_symbol_p(index)
      id = zr_sym2id(index)
      i = zr_match_named(scan, zr_symbol_name_ptr(id), zr_symbol_name_len(id), -1)
      return zr_scan_no_name(index, zr_symbol_name_ptr(id), zr_symbol_name_len(id), zr_symbol_encoding_index(id)) if i < 1
    elsif zr_cell_p(index, T_STRING)
      i = zr_match_named(scan, RString[index].ptr, RString[index].len, -1)
      return zr_scan_no_name(index, RString[index].ptr, RString[index].len, zr_str_encoding_index(index)) if i < 1
    else
      out = Machine.slot(8)
      r = zr_index_operand(index, out)
      return r if r == QUNDEF
      i = Machine.load64(out, 0)
      if i < 0
        i += zr_match_count(scan)
      end
    end
    # A program's to_int can scan too.
    i < 0 || i >= zr_match_count(scan) ? Machine.value(QNIL) : zr_scan_group(scan, i)
  end

  # The groups in an Array, without the whole match.
  #: (value) -> value
  def zr_scan_captures_m(scan)
    if scan == QNIL
      return zr_scan_uninitialized()
    end
    n = zr_match_count(scan)
    if n == 0
      return Machine.value(QNIL)
    end
    out = zr_ary_new(n - 1)
    i = 1
    while i < n
      group = zr_scan_group(scan, i)
      return group if group == QUNDEF
      zr_ary_push(out, group)
      i += 1
    end
    out
  end
end
