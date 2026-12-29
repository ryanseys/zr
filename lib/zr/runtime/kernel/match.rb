# MatchData: the text that a match read, its Regexp, and where each group
# begins and ends, in one cell.
#
# A match that only the `$~` of a frame has is `spare`: no program has it,
# so the next match writes over it (lib/zr/runtime/kernel/backref.rb), and a
# loop of matches makes no garbage. Whatever gives a match to a program, or
# keeps it elsewhere, calls `zr_match_keep`.

module Zr::Kern
  # `text` is the frozen String that was matched. `regexp` is nil for a String
  # pattern, until MatchData#regexp makes one. `count` is the number of
  # groups, with the whole match as group 0, or 0 while the cell has no match:
  # then it is what `allocate` made, or a spare cell after a search that found
  # nothing. The state of a StringScanner is such a cell too
  # (lib/zr/runtime/kernel/string_scanner.rb).
  #
  # The cell has `room` groups after these fields: the byte offsets of the
  # begin and the end as two i32, both -1 for a group that took no part.
  class RMatch < Layout
    attr_reader :basic #: RBasic
    attr_accessor :text #: value
    attr_accessor :regexp #: value
    attr_accessor :count #: i32
    attr_accessor :room #: i32
  end

  # A match with more groups than its cell has room for, or in a text of
  # 2 GB or more. A hidden String has the offsets, as pairs of words.
  class WideMatch < Layout
    attr_reader :match #: RMatch
    attr_accessor :offsets #: value
  end

  T_MATCH = 13
  G_MATCH_DATA = 78

  # The groups that the largest cell has room for, and the first length of a
  # text whose offsets are no i32.
  MATCH_ROOM = 27
  MATCH_WIDE_TEXT = 1 << 31

  FL_MATCH_WIDE = 1 << 32
  # Only the `$~` of a frame has this match.
  FL_MATCH_SPARE = 1 << 33
  # The frame has it in its record, not in the Array of `$~` and `$_` that a
  # Proc or a Binding can keep: it is free once the frame has returned.
  FL_MATCH_LOOSE = 1 << 34
  # Its text is a short copy that nothing else has.
  FL_MATCH_COPY = 1 << 35
  FL_MATCH_WIDE_CLEAR = 0 - FL_MATCH_WIDE - 1
  FL_MATCH_COPY_CLEAR = 0 - FL_MATCH_COPY - 1
  FL_MATCH_LOOSE_CLEAR = 0 - FL_MATCH_LOOSE - 1
  FL_MATCH_KEEP = 0 - (FL_MATCH_SPARE | FL_MATCH_LOOSE | FL_MATCH_COPY) - 1

  # A MatchData of the class `klass` with room for `n` groups and no match.
  #: (value, word) -> value
  def zr_match_alloc(klass, n)
    room = MATCH_ROOM
    if n <= 3
      room = 3
    elsif n <= 11
      room = 11
    end
    m = zr_alloc(T_MATCH, klass, RMatch.size + (room * 8))
    RMatch[m].text = Machine.value(QNIL)
    RMatch[m].regexp = Machine.value(QNIL)
    RMatch[m].count = Machine.i32(0)
    RMatch[m].room = Machine.i32(room)
    m
  end

  #: (value) -> word
  def zr_match_count(m)
    Machine.sword(RMatch[m].count)
  end

  #: (value) -> void
  def zr_mark_match(m)
    zr_mark(RMatch[m].regexp)
    zr_mark(RMatch[m].text)
    if (RBasic[m].flags & FL_MATCH_WIDE) != 0
      zr_mark(WideMatch[m].offsets)
    end
  end

  # A program has the match `m` from now on, so no later one writes over it.
  #: (value) -> value
  def zr_match_keep(m)
    RBasic[m].flags = RBasic[m].flags & FL_MATCH_KEEP
    m
  end

  # ObjectSpace found the cell `m`, or its text, which a program can have from
  # now on. Whether the match is one: a spare cell with no match is not.
  #: (value) -> bool
  def zr_match_found_p(m)
    if (RBasic[m].flags & FL_MATCH_SPARE) != 0 && zr_match_count(m) == 0
      RMatch[m].text = Machine.value(QNIL)
      RBasic[m].flags = RBasic[m].flags & FL_MATCH_COPY_CLEAR
      return false
    end
    zr_match_keep(m)
    true
  end

  # Where group `i` begins, or -1 when it took no part.
  #: (value, word) -> word
  def zr_match_begin(m, i)
    (RBasic[m].flags & FL_MATCH_WIDE) == 0 ? Machine.sword(Machine.load32(Machine.ptr(m) + (i * 8), RMatch.size)) : zr_match_wide_at(m, i * 2)
  end
  inline :zr_match_begin

  # The byte after the end of group `i`.
  #: (value, word) -> word
  def zr_match_end(m, i)
    (RBasic[m].flags & FL_MATCH_WIDE) == 0 ? Machine.sword(Machine.load32(Machine.ptr(m) + 4 + (i * 8), RMatch.size)) : zr_match_wide_at(m, (i * 2) + 1)
  end
  inline :zr_match_end

  #: (value, word) -> word
  def zr_match_wide_at(m, i)
    Machine.load64(RString[WideMatch[m].offsets].ptr + (i * 8), 0)
  end
  slow :zr_match_wide_at

  # Writes the `n` groups that the matcher left at `region`, as pairs of
  # words, into `m`, for a text of `len` bytes.
  #: (value, ptr, word, word) -> void
  def zr_match_put(m, region, n, len)
    if n > Machine.sword(RMatch[m].room) || len >= MATCH_WIDE_TEXT
      zr_match_put_wide(m, region, n)
      return
    end
    i = 0
    while i < n
      from = region + (i * 16)
      to = Machine.ptr(m) + (i * 8)
      Machine.store32(to, RMatch.size, Machine.i32(Machine.load64(from, 0)))
      Machine.store32(to + 4, RMatch.size, Machine.i32(Machine.load64(from, 8)))
      i += 1
    end
    RBasic[m].flags = RBasic[m].flags & FL_MATCH_WIDE_CLEAR
    RMatch[m].count = Machine.i32(n)
  end

  # The same with a String for the offsets. No later match writes over it.
  #: (value, ptr, word) -> void
  def zr_match_put_wide(m, region, n)
    offsets = zr_str_new(region, n * 16)
    RBasic[offsets].klass = Machine.value(0)
    WideMatch[m].offsets = offsets
    zr_write_barrier(m, offsets)
    RBasic[m].flags = (RBasic[m].flags & FL_MATCH_KEEP) | FL_MATCH_WIDE
    RMatch[m].count = Machine.i32(n)
  end
  slow :zr_match_put_wide

  # The text of group `i`, or nil when it took no part (rb_reg_nth_match).
  #: (value, word) -> value
  def zr_match_group(m, i)
    from = zr_match_begin(m, i)
    if from < 0
      return Machine.value(QNIL)
    end
    text = RMatch[m].text
    zr_str_subseq(text, RString[text].ptr + from, zr_match_end(m, i) - from)
  end

  # Group `i`, where a negative number counts back from the last group, and
  # nil for a number that no group has.
  #: (value, word) -> value
  def zr_match_nth(m, i)
    count = zr_match_count(m)
    if i < 0
      i += count
      return Machine.value(QNIL) if i <= 0
    end
    i < count ? zr_match_group(m, i) : Machine.value(QNIL)
  end

  # `$+`: the last group that took part, but for the whole match.
  #: (value) -> value
  def zr_match_last(m)
    i = zr_match_count(m) - 1
    while i > 0 && zr_match_begin(m, i) < 0
      i -= 1
    end
    i <= 0 ? Machine.value(QNIL) : zr_match_group(m, i)
  end

  # `` $` ``: the text before the match.
  #: (value) -> value
  def zr_match_pre(m)
    text = RMatch[m].text
    zr_str_subseq(text, RString[text].ptr, zr_match_begin(m, 0))
  end

  # `$'`: the text after the match.
  #: (value) -> value
  def zr_match_post(m)
    text = RMatch[m].text
    from = zr_match_end(m, 0)
    zr_str_subseq(text, RString[text].ptr + from, RString[text].len - from)
  end

  # What `zr_match_index` gives after an error.
  MATCH_NO_INDEX = 1 << 32

  # The number that `index` gives: a number, or the name of a group. It can
  # be negative, or a number that no group has. MATCH_NO_INDEX after an error.
  #
  # match_backref_number compares only the bytes of a name. With `strict`, as
  # in MatchData#[], the name must go with the encoding of the pattern
  # (namev_to_backref_number).
  #: (value, value, bool) -> word
  def zr_match_index(m, index, strict)
    if zr_fixnum_p(index) && zr_int_p(zr_fix2long(index))
      return zr_fix2long(index)
    end
    zr_match_index_of(m, index, strict)
  end

  #: (value, value, bool) -> word
  def zr_match_index_of(m, index, strict)
    n = -1
    if zr_symbol_p(index)
      id = zr_sym2id(index)
      n = zr_match_named(m, zr_symbol_name_ptr(id), zr_symbol_name_len(id), strict ? zr_symbol_encoding_index(id) : -1)
    elsif zr_cell_p(index, T_STRING)
      n = zr_match_named(m, RString[index].ptr, RString[index].len, strict ? zr_str_encoding_index(index) : -1)
    else
      # A program's to_int can match too, but not write over this match.
      zr_match_keep(m)
      return zr_int_operand(index)
    end
    n < 1 ? zr_match_no_name(index) : n
  end

  # Whether a C int holds `n`, as NUM2INT asks.
  #: (word) -> bool
  def zr_int_p(n)
    n >= -2147483648 && n <= 2147483647
  end

  # NUM2INT, or MATCH_NO_INDEX after an error.
  #: (value) -> word
  def zr_int_operand(v)
    argv = Machine.slot(8)
    Machine.store64(argv, 0, Machine.word(v))
    n = zr_dispatch(0, zr_core_class(Machine.id(:Integer)), Machine.id(:int_operand), 1, argv, SEND_CORE, Machine.value(QNIL))
    n == QUNDEF ? MATCH_NO_INDEX : zr_fix2long(n)
  end
  slow :zr_int_operand

  # The number of the group with the `len` bytes at `bytes` as its name, or
  # -1. Of several groups with that name it is the last one that took part,
  # else the last one (onig_name_to_backref_number). `index` is the encoding
  # of the name, or -1 to compare only the bytes.
  #: (value, ptr, word, word) -> word
  def zr_match_named(m, bytes, len, index)
    re = RMatch[m].regexp
    if re == QNIL || (index >= 0 && !zr_group_name_fits_p(RRegexp[re].source, bytes, len, index))
      return -1
    end
    rows = RRegexp[re].names
    i = 0
    while i < RArray[rows].len
      row = zr_ary_at(rows, i)
      own = zr_ary_at(row, 0)
      if zr_bytes_eq(RString[own].ptr, RString[own].len, bytes, len)
        return zr_match_taken_of(m, zr_ary_at(row, 1))
      end
      i += 1
    end
    -1
  end

  # Whether a name of the encoding `index` can be a group's name in a pattern
  # with the text `source`: rb_enc_compatible of the two.
  #: (value, ptr, word, word) -> bool
  def zr_group_name_fits_p(source, bytes, len, index)
    own = zr_str_encoding_index(source)
    if own == index
      return true
    end
    zr_enc_ascii_compat_p(own) && zr_enc_ascii_compat_p(index) && (zr_ascii_p(bytes, len) || zr_str_ascii_bytes_p(source))
  end

  # name_to_backref_error: no group has the name `name`.
  #: (value) -> word
  def zr_match_no_name(name)
    argv = Machine.slot(8)
    Machine.store64(argv, 0, Machine.word(name))
    zr_dispatch(0, zr_global(G_MATCH_DATA), Machine.id(:undefined_group), 1, argv, SEND_CORE, Machine.value(QNIL))
    MATCH_NO_INDEX
  end
  slow :zr_match_no_name

  # The last of the group `numbers` that took part, else the last one.
  #: (value, value) -> word
  def zr_match_taken_of(m, numbers)
    last = RArray[numbers].len - 1
    i = last
    while i >= 0
      n = zr_fix2long(zr_ary_at(numbers, i))
      return n if zr_match_begin(m, n) >= 0
      i -= 1
    end
    zr_fix2long(zr_ary_at(numbers, last))
  end

  # match_check: a MatchData that `allocate` made has nothing to tell.
  #: () -> value
  def zr_match_uninitialized
    zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("uninitialized MatchData"), 23)
  end
  slow :zr_match_uninitialized

  # What the methods of MatchData read (lib/zr/runtime/core/regexp.rb).

  #: (value) -> value
  def zr_match_size_m(m)
    n = zr_match_count(m)
    n == 0 ? zr_match_uninitialized() : zr_fix(n)
  end

  #: (value) -> value
  def zr_match_text_m(m)
    zr_match_count(m) == 0 ? zr_match_uninitialized() : RMatch[m].text
  end

  # The Regexp, or nil when the pattern was a String.
  #: (value) -> value
  def zr_match_regexp_m(m)
    zr_match_count(m) == 0 ? zr_match_uninitialized() : RMatch[m].regexp
  end

  # The text and the Regexp of `m`, or nil for each that it has not. A Ractor
  # walks them.
  #: (value) -> value
  def zr_match_refs_m(m)
    refs = zr_ary_new(2)
    zr_ary_push(refs, RMatch[m].text)
    zr_ary_push(refs, RMatch[m].regexp)
    refs
  end

  # `m` is a copy of the match `other` for another Ractor, with copies of its
  # text and its Regexp.
  #: (value, value, value, value) -> value
  def zr_match_cross_m(m, other, text, regexp)
    zr_match_copy_m(m, other)
    RMatch[m].text = text
    RMatch[m].regexp = regexp
    m
  end

  # Keeps the Regexp that MatchData#regexp made of a String pattern, but for
  # a match that ractors share.
  #: (value, value) -> value
  def zr_match_regexp_set(m, re)
    if (RBasic[m].flags & FL_SHAREABLE) == 0
      RMatch[m].regexp = re
    end
    re
  end

  # The groups from number `first` on.
  #: (value, value) -> value
  def zr_match_groups_m(m, first)
    n = zr_match_count(m)
    if n == 0
      return zr_match_uninitialized()
    end
    i = zr_fix2long(first)
    out = zr_ary_new(n - i)
    while i < n
      group = zr_match_group(m, i)
      return group if group == QUNDEF
      zr_ary_push(out, group)
      i += 1
    end
    out
  end

  #: (value) -> value
  def zr_match_pre_m(m)
    zr_match_count(m) == 0 ? zr_match_uninitialized() : zr_match_pre(m)
  end

  #: (value) -> value
  def zr_match_post_m(m)
    zr_match_count(m) == 0 ? zr_match_uninitialized() : zr_match_post(m)
  end

  # MatchData#[] of a number or a name, or false for an index that is
  # neither.
  #: (value, value) -> value
  def zr_match_aref_m(m, index)
    if zr_match_count(m) == 0
      return zr_match_uninitialized()
    end
    if !zr_fixnum_p(index) && !zr_symbol_p(index) && !zr_cell_p(index, T_STRING)
      return Machine.value(QFALSE)
    end
    i = zr_match_index(m, index, true)
    i == MATCH_NO_INDEX ? Machine.value(QUNDEF) : zr_match_nth(m, i)
  end

  # The number of the group with the name `name`, or false for a value that
  # is no name.
  #: (value, value) -> value
  def zr_match_number_m(m, name)
    if zr_match_count(m) == 0
      return zr_match_uninitialized()
    end
    if !zr_symbol_p(name) && !zr_cell_p(name, T_STRING)
      return Machine.value(QFALSE)
    end
    i = zr_match_index(m, name, true)
    i == MATCH_NO_INDEX ? Machine.value(QUNDEF) : zr_fix(i)
  end

  # The text of the group that the Symbol `key` names, or false when there is
  # none (match_deconstruct_keys).
  #: (value, value) -> value
  def zr_match_key_m(m, key)
    id = zr_sym2id(key)
    i = zr_match_named(m, zr_symbol_name_ptr(id), zr_symbol_name_len(id), -1)
    i < 0 ? Machine.value(QFALSE) : zr_match_group(m, i)
  end

  # The text of the last of the group `numbers` that took part, or nil.
  #: (value, value) -> value
  def zr_match_taken_m(m, numbers)
    zr_match_group(m, zr_match_taken_of(m, numbers))
  end

  # The number of the group that a method was asked for, or -1 after an
  # error: there must be such a group (match_backref_number,
  # backref_number_check).
  #: (value, value) -> word
  def zr_match_own(m, index)
    if zr_match_count(m) == 0
      zr_match_uninitialized()
      return -1
    end
    i = zr_match_index(m, index, false)
    if i == MATCH_NO_INDEX
      return -1
    end
    if i < 0 || i >= zr_match_count(m)
      zr_match_no_group(i)
      return -1
    end
    i
  end

  # The byte `at` as a program sees it: nil for -1, the byte itself with
  # `bytes`, else the number of its character.
  #: (value, word, value) -> value
  def zr_match_place(m, at, bytes)
    if at < 0
      return Machine.value(QNIL)
    end
    text = RMatch[m].text
    bytes == QTRUE || zr_str_known_ascii_p(text) ? zr_fix(at) : zr_str_byte_to_char(text, zr_fix(at))
  end

  # MatchData#match: the text of a group.
  #: (value, value) -> value
  def zr_match_nth_m(m, index)
    i = zr_match_own(m, index)
    i < 0 ? Machine.value(QUNDEF) : zr_match_group(m, i)
  end

  # MatchData#match_length: the characters of a group, or nil.
  #: (value, value) -> value
  def zr_match_width_m(m, index)
    i = zr_match_own(m, index)
    if i < 0
      return Machine.value(QUNDEF)
    end
    from = zr_match_place(m, zr_match_begin(m, i), Machine.value(QFALSE))
    if from == QNIL
      return from
    end
    to = zr_match_place(m, zr_match_end(m, i), Machine.value(QFALSE))
    zr_fix(zr_fix2long(to) - zr_fix2long(from))
  end

  # Where a group begins, and where it ends: bytes, or characters. nil when
  # the group took no part.
  #: (value, value, value) -> value
  def zr_match_begin_m(m, index, bytes)
    i = zr_match_own(m, index)
    i < 0 ? Machine.value(QUNDEF) : zr_match_place(m, zr_match_begin(m, i), bytes)
  end

  #: (value, value, value) -> value
  def zr_match_end_m(m, index, bytes)
    i = zr_match_own(m, index)
    i < 0 ? Machine.value(QUNDEF) : zr_match_place(m, zr_match_end(m, i), bytes)
  end

  # The two in one Array.
  #: (value, value, value) -> value
  def zr_match_offset_m(m, index, bytes)
    i = zr_match_own(m, index)
    if i < 0
      return Machine.value(QUNDEF)
    end
    pair = zr_ary_new(2)
    zr_ary_push(pair, zr_match_place(m, zr_match_begin(m, i), bytes))
    zr_ary_push(pair, zr_match_place(m, zr_match_end(m, i), bytes))
    pair
  end

  # Whether `m` has a match: `allocate` makes a MatchData without one.
  #: (value) -> value
  def zr_match_made_m(m)
    zr_bool(zr_match_count(m) != 0)
  end

  # backref_number_check: there is no group `i`.
  #: (word) -> value
  def zr_match_no_group(i)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("index "), 6)
    zr_buf_long(b, i)
    zr_buf_push(b, Machine.bytes(" out of matches"), 15)
    zr_raise_buf(zr_global(G_INDEX_ERROR), b)
  end
  slow :zr_match_no_group

  # The begin and end of each group in one Array, -1 for a group that took
  # no part.
  #: (value) -> value
  def zr_match_offsets_m(m)
    n = zr_match_count(m)
    if n == 0
      return zr_match_uninitialized()
    end
    out = zr_ary_new(n * 2)
    i = 0
    while i < n
      zr_ary_push(out, zr_fix(zr_match_begin(m, i)))
      zr_ary_push(out, zr_fix(zr_match_end(m, i)))
      i += 1
    end
    out
  end

  # Whether the groups of `a` and `b` have the same offsets.
  #: (value, value) -> value
  def zr_match_offsets_eq_m(a, b)
    n = zr_match_count(a)
    if n != zr_match_count(b)
      return Machine.value(QFALSE)
    end
    i = 0
    while i < n
      if zr_match_begin(a, i) != zr_match_begin(b, i) || zr_match_end(a, i) != zr_match_end(b, i)
        return Machine.value(QFALSE)
      end
      i += 1
    end
    Machine.value(QTRUE)
  end

  # match_init_copy: `m` becomes the match that `other` is.
  #: (value, value) -> value
  def zr_match_copy_m(m, other)
    n = zr_match_count(other)
    RMatch[m].text = RMatch[other].text
    RMatch[m].regexp = RMatch[other].regexp
    RMatch[m].count = Machine.i32(0)
    if n > 0
      region = zr_xmalloc(n * 16)
      i = 0
      while i < n
        Machine.store64(region + (i * 16), 0, zr_match_begin(other, i))
        Machine.store64(region + (i * 16), 8, zr_match_end(other, i))
        i += 1
      end
      zr_match_put(m, region, n, (RBasic[other].flags & FL_MATCH_WIDE) == 0 ? 0 : MATCH_WIDE_TEXT)
      zr_sized_xfree(region, n * 16)
    end
    m
  end
end
