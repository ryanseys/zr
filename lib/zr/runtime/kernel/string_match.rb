# What a String does with a pattern, a Regexp or another String: `sub`,
# `gsub`, `scan`, `split`, `partition`, and the searches of `index`. The core
# (lib/zr/runtime/core/string.rb) checks and converts the arguments first.
#
# A walk goes over all matches of a pattern in a text. It is *quiet* if
# nothing else can run before it ends: no block, no conversion, no warning.
# Then one state of the matcher serves all searches, the pieces go into one
# buffer, and `$~` is set once, at the end. Every other walk is *loud*: each
# match is `$~` before other code runs, and after it the walk looks at the
# text again, as ruby does.

module Zr::Kern
  # The encodings that have no table in enc_mb.rb, as the matcher reads them:
  # one byte a character, UTF-8, then UTF-16BE and the three after it.
  ENC_ROWS = 6

  # The encoding `index` for the functions of onig_enc.rb.
  #: (word) -> word
  def zr_enc_descriptor(index)
    row = 0
    if index == ENC_UTF8 || zr_enc_utf8_like_p(index)
      row = 1
    elsif index >= ENC_UTF16BE && index <= ENC_UTF32LE
      row = index - ENC_UTF16BE + 2
    elsif index > ENC_USASCII
      tabled = zr_enc_mb_descriptor(index)
      return tabled if tabled != 0
    end
    rows = Machine.static(:enc_rows, OnigEnc.size * ENC_ROWS)
    if OnigEnc[rows].max_len == 0
      zr_enc_rows_fill(rows)
    end
    Machine.word(rows + (row * OnigEnc.size))
  end

  #: (ptr) -> void
  def zr_enc_rows_fill(rows)
    zr_enc_row(rows, 1, ONIG_ENC_KIND_UTF8, 1, 4)
    zr_enc_row(rows, 2, ONIG_ENC_KIND_UTF16BE, 2, 4)
    zr_enc_row(rows, 3, ONIG_ENC_KIND_UTF16LE, 2, 4)
    zr_enc_row(rows, 4, ONIG_ENC_KIND_UTF32BE, 4, 4)
    zr_enc_row(rows, 5, ONIG_ENC_KIND_UTF32LE, 4, 4)
    zr_enc_row(rows, 0, ONIG_ENC_KIND_SINGLE_BYTE, 1, 1)
  end
  slow :zr_enc_rows_fill

  #: (ptr, word, word, word, word) -> void
  def zr_enc_row(rows, i, kind, min, max)
    row = rows + (i * OnigEnc.size)
    OnigEnc[row].kind = kind
    OnigEnc[row].min_len = min
    OnigEnc[row].max_len = max
  end

  # Whether a search by bytes finds only whole characters, because no part of
  # a character looks like another one.
  #: (word) -> bool
  def zr_enc_bytewise_p(index)
    if zr_plain_encoding_p(index) || zr_enc_utf8_like_p(index)
      return true
    end
    OnigEnc[Machine.ptr(zr_enc_descriptor(index))].max_len == 1
  end

  # rb_enc_ascget: the ASCII character at `p`, or -1 for any other one and at
  # the end `e`.
  #: (word, ptr, ptr) -> word
  def zr_ascii_at(enc, p, e)
    if p >= e
      return -1
    end
    if OnigEnc[Machine.ptr(enc)].min_len == 1
      c = Machine.u8(Machine.load8(p, 0))
      return c < 128 ? c : -1
    end
    if zr_onig_precise_len(enc, p, e) <= 0
      return -1
    end
    code = zr_onig_mbc_to_code(enc, p, e)
    code < 128 ? code : -1
  end

  # rb_enc_mbclen: the length of the character at `p`, or for bytes that make
  # none, the shortest length of the encoding.
  #: (word, ptr, ptr) -> word
  def zr_enc_char_len(enc, p, e)
    rest = Machine.word(e - p)
    n = zr_onig_precise_len(enc, p, e)
    if n > 0 && n <= rest
      return n
    end
    min = OnigEnc[Machine.ptr(enc)].min_len
    min <= rest ? min : rest
  end

  # A search that found nothing, and one whose Strings cannot be compared:
  # their encodings do not go together, which is an error.
  TEXT_MISSING = -1
  TEXT_REFUSED = -2

  # strseq_core: where the `m` bytes at `needle` are in the `n` bytes at `p`
  # at or after byte `from`, or TEXT_MISSING. The needle is valid in the
  # encoding `index`, and a match begins with a character.
  #: (ptr, word, ptr, word, word, word) -> word
  def zr_text_find(p, n, needle, m, from, index)
    if m == 0 || zr_enc_bytewise_p(index)
      return zr_bytes_find(p, n, needle, m, from)
    end
    zr_text_find_whole(p, n, needle, m, from, zr_enc_descriptor(index))
  end

  # The same where the bytes can also be found inside a character.
  #: (ptr, word, ptr, word, word, word) -> word
  def zr_text_find_whole(p, n, needle, m, from, enc)
    at = zr_bytes_find(p, n, needle, m, from)
    start = p + from
    while at >= 0
      head = zr_onig_right_adjust(enc, start, p + at, p + n)
      break if head == p + at
      start = head
      at = zr_bytes_find(p, n, needle, m, Machine.word(head - p))
    end
    at
  end

  # rb_strseq_index: the byte where `needle` is in `s` at or after byte
  # `from`, or one of the two TEXT_ values above.
  #: (value, value, word) -> word
  def zr_str_find_text(s, needle, from)
    if zr_str_join_incompatible_p(s, needle)
      zr_str_join_incompatible(s, needle)
      return TEXT_REFUSED
    end
    if zr_str_coderange(needle) == FL_CR_BROKEN
      return TEXT_MISSING
    end
    zr_text_find(RString[s].ptr, RString[s].len, RString[needle].ptr, RString[needle].len, from, zr_str_join_index(s, needle))
  end

  # rb_str_rindex: the last byte at or before `from` where `needle` is in
  # `s`, or one of the two TEXT_ values above.
  #: (value, value, word) -> word
  def zr_str_rfind_text(s, needle, from)
    if zr_str_join_incompatible_p(s, needle)
      zr_str_join_incompatible(s, needle)
      return TEXT_REFUSED
    end
    n = RString[s].len
    m = RString[needle].len
    if n < m || zr_str_coderange(needle) == FL_CR_BROKEN
      return TEXT_MISSING
    end
    at = n - from < m ? n - m : from
    if m == 0
      return at
    end
    index = zr_str_join_index(s, needle)
    bytewise = zr_enc_bytewise_p(index)
    enc = zr_enc_descriptor(index)
    base = RString[s].ptr
    first = Machine.u8(Machine.load8(RString[needle].ptr, 0))
    while at >= 0
      if Machine.u8(Machine.load8(base + at, 0)) != first
        at -= 1
      else
        head = bytewise ? base + at : zr_onig_left_adjust(enc, base, base + at, base + n)
        if head != base + at
          at = Machine.word(head - base)
        elsif at + m <= n && zr_bytes_eq(base + at, m, RString[needle].ptr, m)
          return at
        else
          at -= 1
        end
      end
    end
    TEXT_MISSING
  end

  # The byte that a search found, for the core: nil when it found nothing.
  #: (word) -> value
  def zr_text_at(at)
    if at >= 0
      return zr_fix(at)
    end
    at == TEXT_MISSING ? Machine.value(QNIL) : Machine.value(QUNDEF)
  end

  #: (value, value, value) -> value
  def zr_str_find_m(s, needle, from)
    zr_text_at(zr_str_find_text(s, needle, zr_fix2long(from)))
  end

  #: (value, value, value) -> value
  def zr_str_rfind_m(s, needle, from)
    zr_text_at(zr_str_rfind_text(s, needle, zr_fix2long(from)))
  end

  # The byte where a search that starts at character `index` begins. `index`
  # goes through NUM2LONG, and counts from the end when it is negative. A
  # character before the text gives nil, and one after it gives nil too, or
  # the end if `clip` is true.
  #: (value, value, value) -> value
  def zr_str_place_m(s, index, clip)
    out = Machine.slot(8)
    r = zr_index_operand(index, out)
    return r if r == QUNDEF
    i = Machine.load64(out, 0)
    at = zr_str_char_offset(s, i)
    if at < 0
      return i > 0 && clip == QTRUE ? zr_fix(RString[s].len) : Machine.value(QNIL)
    end
    zr_fix(at)
  end

  # Whether a character of `s`, whose encoding goes with that of `other`,
  # begins at byte `at` (at_char_boundary). With `after`, whether the one
  # before it ends there (at_char_right_boundary): a stray byte of a broken
  # text can follow a whole character.
  #: (value, value, word, bool) -> bool
  def zr_text_boundary_p(s, other, at, after)
    if zr_str_known_ascii_p(s)
      return true
    end
    base = RString[s].ptr
    stop = base + RString[s].len
    enc = zr_enc_descriptor(zr_str_join_index(s, other))
    head = after ? zr_onig_right_adjust(enc, base, base + at, stop) : zr_onig_left_adjust(enc, base, base + at, stop)
    head == base + at
  end

  # rb_str_start_with for one argument.
  #: (value, value) -> value
  def zr_str_start_with_m(s, prefix)
    if zr_cell_p(prefix, T_REGEXP)
      return zr_regexp_start_m(prefix, s)
    end
    prefix = zr_str_operand(prefix)
    return prefix if prefix == QUNDEF
    if zr_str_join_incompatible_p(s, prefix)
      return zr_str_join_incompatible(s, prefix)
    end
    n = RString[prefix].len
    if n > RString[s].len || !zr_bytes_eq(RString[s].ptr, n, RString[prefix].ptr, n)
      return Machine.value(QFALSE)
    end
    zr_bool(n == 0 || zr_text_boundary_p(s, prefix, n, true))
  end

  # rb_str_end_with for one argument.
  #: (value, value) -> value
  def zr_str_end_with_m(s, suffix)
    suffix = zr_str_operand(suffix)
    return suffix if suffix == QUNDEF
    if zr_str_join_incompatible_p(s, suffix)
      return zr_str_join_incompatible(s, suffix)
    end
    n = RString[suffix].len
    at = RString[s].len - n
    if at < 0 || !zr_bytes_eq(RString[s].ptr + at, n, RString[suffix].ptr, n)
      return Machine.value(QFALSE)
    end
    zr_bool(n == 0 || zr_text_boundary_p(s, suffix, at, false))
  end

  # The end of rb_str_slice_bang: takes the `n` bytes at byte `at` out of `s`
  # and gives them as a new String. What is past the end of `s` does not
  # count.
  #: (value, word, word) -> value
  def zr_str_take_out(s, at, n)
    if at > RString[s].len
      return Machine.value(QNIL)
    end
    if n > RString[s].len - at
      n = RString[s].len - at
    end
    out = zr_str_copied(RString[s].ptr + at, n)
    return out if out == QUNDEF
    zr_str_copy_coderange(out, s)
    if n > 0
      # What gave the place can have frozen `s`.
      if zr_modify_frozen_p(s)
        return zr_frozen_error(s)
      end
      zr_str_remove(s, at, n)
    end
    out
  end

  # `s.slice!(re, n)`: takes the text of the group with the number or the
  # name `n` out of `s`. A group that took no part gives "".
  #: (value, value, value) -> value
  def zr_regexp_slice_m(re, s, n)
    m = zr_regexp_find(zr_backref_home(), re, s, TEXT_KEPT, 0, false, Machine.ptr(0))
    if zr_special_p(m)
      return m
    end
    i = zr_match_index(m, n, false)
    if i == MATCH_NO_INDEX
      return Machine.value(QUNDEF)
    end
    count = zr_match_count(m)
    if i < 0
      i += count
      if i <= 0
        return Machine.value(QNIL)
      end
    elsif i >= count
      return Machine.value(QNIL)
    end
    at = zr_match_begin(m, i)
    at < 0 ? zr_str_empty_m(s) : zr_str_take_out(s, at, zr_match_end(m, i) - at)
  end

  # rb_str_subpat_set, `s[re, n] = val`: `val` goes in place of the group with
  # the number or the name `n`.
  #: (value, value, value, value) -> value
  def zr_regexp_aset_m(re, s, n, val)
    m = zr_regexp_find(zr_backref_home(), re, s, TEXT_KEPT, 0, false, Machine.ptr(0))
    return m if m == QUNDEF
    if m == QNIL
      return zr_raise_msg(zr_global(G_INDEX_ERROR), Machine.bytes("regexp not matched"), 18)
    end
    i = zr_match_index(m, n, false)
    if i == MATCH_NO_INDEX
      return Machine.value(QUNDEF)
    end
    count = zr_match_count(m)
    if i >= count || i + count <= 0
      return zr_group_error(Machine.bytes("index "), 6, i, Machine.bytes(" out of regexp"), 14)
    end
    if i < 0
      i += count
    end
    at = zr_match_begin(m, i)
    to = zr_match_end(m, i)
    if at < 0
      return zr_group_error(Machine.bytes("regexp group "), 13, i, Machine.bytes(" not matched"), 12)
    end
    val = zr_str_operand(val)
    return val if val == QUNDEF
    if to > RString[s].len
      return zr_text_changed()
    end
    if zr_str_join_incompatible_p(s, val)
      return zr_str_join_incompatible(s, val)
    end
    zr_str_splice(s, zr_fix(at), zr_fix(to - at), val)
  end

  # An IndexError that names the number `i`.
  #: (ptr, word, word, ptr, word) -> value
  def zr_group_error(before, n, i, after, m)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, before, n)
    zr_buf_long(b, i)
    zr_buf_push(b, after, m)
    zr_raise_buf(zr_global(G_INDEX_ERROR), b)
  end
  slow :zr_group_error

  # rb_pat_search: the first match of `pattern` in `text` at or after byte
  # `from`. It is `$~` of the frame `home` from now on, and can be spare. nil
  # is no match, undef an error. `how` is one of the TEXT_ values of
  # zr_backref_put.
  #: (ptr, value, value, word, word) -> value
  def zr_pattern_search(home, pattern, text, from, how)
    if zr_cell_p(pattern, T_REGEXP)
      return zr_regexp_find(home, pattern, text, how, from, false, Machine.ptr(0))
    end
    at = zr_str_find_text(text, pattern, from)
    if at == TEXT_REFUSED
      return Machine.value(QUNDEF)
    end
    if at < 0
      zr_backref_clear(home)
      return Machine.value(QNIL)
    end
    region = Machine.slot(16)
    Machine.store64(region, 0, at)
    Machine.store64(region, 8, at + RString[pattern].len)
    zr_backref_put(home, Machine.value(QNIL), text, region, 1, how == TEXT_NEW ? TEXT_NEW : TEXT_STRING)
  end

  # The option of a pattern with /n (ARG_ENC_NONE). ruby warns at each search
  # of a text with other characters than ASCII.
  REGEXP_NO_ENCODING = 32

  # Whether nothing but the matcher runs in the searches of `pattern` in
  # `text`.
  #: (value, value) -> bool
  def zr_pattern_quiet_p(pattern, text)
    cr = zr_str_coderange(text)
    if cr == FL_CR_BROKEN
      return false
    end
    if zr_cell_p(pattern, T_STRING)
      return zr_str_coderange(pattern) != FL_CR_BROKEN && !zr_str_join_incompatible_p(text, pattern)
    end
    (RRegexp[pattern].options & REGEXP_NO_ENCODING) == 0 || cr == FL_CR_7BIT || zr_str_encoding_index(text) == ENC_BINARY
  end

  # The matches of a pattern in a text, one after the other.
  class Finder < Layout
    # 1 for a quiet walk.
    attr_accessor :quiet #: word
    # The groups of the pattern, with the whole match as the first one, or 0
    # before the walk begins.
    attr_accessor :groups #: word
    # The FINDER_REGIONS bytes for two matches.
    attr_accessor :regions #: ptr
    # The groups of the last match, as pairs of byte offsets, and the place
    # for those of the next one.
    attr_accessor :found #: ptr
    attr_accessor :other #: ptr
    # The text, and its encoding.
    attr_accessor :bytes #: ptr
    attr_accessor :len #: word
    attr_accessor :enc #: word
    # The bytes of a String pattern, or 0 for a Regexp, and the encoding that
    # the two Strings have in common.
    attr_accessor :needle #: ptr
    attr_accessor :size #: word
    attr_accessor :index #: word
    # The matcher, for a quiet walk of a Regexp.
    attr_reader :state #: OnigMatch
  end

  # The bytes of two matches of a pattern without many groups.
  FINDER_REGIONS = REGION_GROUPS * 32

  #: (ptr, ptr) -> void
  def zr_finder_init(f, regions)
    Finder[f].groups = 0
    Finder[f].regions = regions
  end

  # Makes `f` ready to find `pattern` in `text`, or to go on there after a
  # pause. False is an error. The root word at `keep` is for a String that has
  # the two matches of a pattern with many groups.
  #: (ptr, ptr, value, value, bool) -> bool
  def zr_finder_open(f, keep, pattern, text, quiet)
    groups = 1
    program = Machine.value(QNIL)
    if zr_cell_p(pattern, T_REGEXP)
      program = zr_regexp_program_for(pattern, text)
      return false if program == QUNDEF
      groups = OnigProg[RString[program].ptr].num_mem + 1
      # A program that the Regexp does not keep is one for a single match.
      quiet = quiet && zr_regexp_ready(pattern, text) == program
    end
    if groups != Finder[f].groups
      zr_finder_seat(f, keep, groups)
    end
    Finder[f].quiet = quiet ? 1 : 0
    Finder[f].bytes = RString[text].ptr
    Finder[f].len = RString[text].len
    Finder[f].enc = zr_enc_descriptor(zr_str_encoding_index(text))
    Finder[f].needle = 0
    if quiet
      if program != QNIL
        base = RString[text].ptr
        state = Machine.ptr(Finder[f].state)
        if !zr_onig_msa_init(state, RString[program].ptr, base, base + RString[text].len, Finder[f].other, zr_regexp_limit_for(pattern))
          return zr_no_memory() != QUNDEF
        end
      else
        Finder[f].needle = RString[pattern].ptr
        Finder[f].size = RString[pattern].len
        Finder[f].index = zr_str_join_index(text, pattern)
      end
    end
    true
  end

  # Gives `f` room for matches with `groups` groups. The last match is an
  # empty one at the start of the text.
  #: (ptr, ptr, word) -> void
  def zr_finder_seat(f, keep, groups)
    regions = Finder[f].regions
    if groups > REGION_GROUPS
      room = zr_str_room(groups * 32)
      RBasic[room].klass = Machine.value(0)
      Machine.store64(keep, 0, Machine.word(room))
      regions = RString[room].ptr
    end
    zr_onig_region_clear(regions, groups - 1)
    Machine.store64(regions, 0, 0)
    Machine.store64(regions, 8, 0)
    Finder[f].groups = groups
    Finder[f].found = regions
    Finder[f].other = regions + (groups * 16)
  end

  # Nothing calls zr_finder_search any more.
  #: (ptr) -> void
  def zr_finder_close(f)
    if Finder[f].quiet != 0 && Finder[f].needle == 0
      zr_onig_msa_free(Machine.ptr(Finder[f].state))
    end
  end

  # The first match at or after byte `from` in a quiet walk: where it begins,
  # or ONIG_MISMATCH or an error below that. Then the last match stays in `f`.
  #: (ptr, word) -> word
  def zr_finder_search(f, from)
    region = Finder[f].other
    if Finder[f].needle != 0
      at = zr_text_find(Finder[f].bytes, Finder[f].len, Finder[f].needle, Finder[f].size, from, Finder[f].index)
      return ONIG_MISMATCH if at < 0
      Machine.store64(region, 0, at)
      Machine.store64(region, 8, at + Finder[f].size)
    else
      m = Machine.ptr(Finder[f].state)
      zr_onig_msa_again(m, region)
      start = Finder[f].bytes + from
      r = zr_onig_search_gpos(m, start, start, Finder[f].bytes + Finder[f].len)
      return r if r < 0
    end
    Finder[f].other = Finder[f].found
    Finder[f].found = region
    Machine.load64(region, 0)
  end

  # What zr_finder_next returns after an error.
  FINDER_FAILED = -1000

  # The same for any walk. A match of a loud one is `$~` of `home`.
  #: (ptr, ptr, value, value, word) -> word
  def zr_finder_next(f, home, pattern, text, from)
    if Finder[f].quiet != 0
      return zr_finder_search(f, from)
    end
    m = zr_pattern_search(home, pattern, text, from, TEXT_KEPT)
    if m == QUNDEF
      return FINDER_FAILED
    end
    if m == QNIL
      return ONIG_MISMATCH
    end
    # A warning is code of the program, too, and can change the text.
    Finder[f].bytes = RString[text].ptr
    Finder[f].len = RString[text].len
    # Code that runs in the walk can make the Regexp another one, with more
    # groups (initialize_copy).
    n = zr_match_count(m)
    n = Finder[f].groups if n > Finder[f].groups
    i = 0
    while i < n
      Machine.store64(Finder[f].found + (i * 16), 0, zr_match_begin(m, i))
      Machine.store64(Finder[f].found + (i * 16), 8, zr_match_end(m, i))
      i += 1
    end
    Machine.load64(Finder[f].found, 0)
  end

  # Where the search after the last match begins: at its end, or one
  # character further if it is empty.
  #: (ptr) -> word
  def zr_finder_after(f)
    to = Machine.load64(Finder[f].found, 8)
    if Machine.load64(Finder[f].found, 0) != to
      return to
    end
    if to >= Finder[f].len
      return to + 1
    end
    to + zr_onig_mbclen(Finder[f].enc, Finder[f].bytes + to, Finder[f].bytes + Finder[f].len)
  end

  # The last match of a quiet walk is `$~` of the frame `home` from now on.
  #: (ptr, ptr, value, value) -> value
  def zr_finder_backref(f, home, pattern, text)
    if zr_cell_p(pattern, T_STRING)
      return zr_backref_put(home, Machine.value(QNIL), text, Finder[f].found, 1, TEXT_STRING)
    end
    zr_backref_put(home, pattern, text, Finder[f].found, Finder[f].groups, TEXT_KEPT)
  end

  # Whether a signal, a finalizer or another thread waits for this one.
  #: () -> bool
  def zr_poll_waits_p
    Machine.load64(zr_poll_slot(), 0) != 0
  end
  inline :zr_poll_waits_p

  # They run now, while `$~` is the last match of a quiet walk, as after each
  # search of ruby's. The walk is closed, and goes on with the text that this
  # returns, which nothing can change. undef is an error.
  #: (ptr, ptr, value, value) -> value
  def zr_finder_pause(f, home, pattern, text)
    m = zr_finder_backref(f, home, pattern, text)
    RBasic[m].flags = RBasic[m].flags & FL_MATCH_COPY_CLEAR
    kept = RMatch[m].text
    r = zr_preempt()
    r == QUNDEF ? r : kept
  end
  slow :zr_finder_pause

  # The longest text that ruby keeps in the cell of its String. Such a text
  # stays at its place when it changes.
  RUBY_EMBED_MOST = 615

  # str_mod_check: whether the String `s`, which had `len` bytes at `bytes`,
  # changed while other code ran. As in ruby, a new text of the same length
  # does not count if it is a short one.
  #: (value, ptr, word) -> bool
  def zr_text_changed_p(s, bytes, len)
    RString[s].len != len || (len > RUBY_EMBED_MOST && RString[s].ptr != bytes)
  end

  #: () -> value
  def zr_text_changed
    zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("string modified"), 15)
  end
  slow :zr_text_changed

  # Whether `v` goes into a text of the encoding `index` with no change of
  # that encoding, and no error.
  #: (value, word) -> bool
  def zr_str_joins_p(v, index)
    cr = zr_str_coderange(v)
    if zr_str_encoding_index(v) == index
      return cr != FL_CR_BROKEN
    end
    cr == FL_CR_7BIT && zr_enc_ascii_compat_p(index)
  end

  # rb_enc_str_buf_cat: adds the `len` bytes of `src` from byte `from` on to
  # `dest`, whose coderange is known. undef is an error.
  #: (value, value, word, word) -> value
  def zr_str_cat_part(dest, src, from, len)
    if len <= 0
      return dest
    end
    known = RBasic[dest].flags & FL_CR_MASK
    own = RBasic[src].flags & FL_CR_MASK
    if own == 0 || own == FL_CR_BROKEN || known == 0 || known == FL_CR_BROKEN || zr_str_encoding_index(dest) != zr_str_encoding_index(src)
      return zr_str_cat_piece(dest, src, from, len)
    end
    n = RString[dest].len
    if !zr_str_room_p(dest, n + len)
      return zr_no_memory()
    end
    to = RString[dest].ptr + n
    zr_copy_bytes(to, RString[src].ptr + from, len)
    Machine.store8(to + len, 0, Machine.i8(0))
    RString[dest].len = n + len
    if known == FL_CR_7BIT && own == FL_CR_VALID && !zr_ascii_p(to, len)
      zr_str_set_coderange(dest, FL_CR_VALID)
    end
    dest
  end

  # The same for bytes that can be broken, or of another encoding.
  #: (value, value, word, word) -> value
  def zr_str_cat_piece(dest, src, from, len)
    index = zr_str_encoding_index(dest)
    own = zr_str_encoding_index(src)
    piece = zr_str_copied(RString[src].ptr + from, len)
    return piece if piece == QUNDEF
    zr_str_set_index(piece, own)
    zr_str_coderange(piece)
    first = RString[dest].len == 0
    r = zr_str_append_text(dest, piece)
    if r != QUNDEF && first && index != own && (!zr_enc_ascii_compat_p(index) || !zr_enc_ascii_compat_p(own))
      zr_str_set_coderange(dest, 0)
    end
    r
  end
  slow :zr_str_cat_piece

  # The escapes in the text of a replacement, one after the other
  # (do_regsub).
  class Escape < Layout
    # Where the next step begins, and the end of the text.
    attr_accessor :at #: ptr
    attr_accessor :stop #: ptr
    attr_accessor :enc #: word
    # 1 if each byte 92 is a backslash.
    attr_accessor :bytewise #: word
    # 1 if `\1` to `\9` are groups. They are not if the pattern is a String,
    # or a Regexp with named groups.
    attr_accessor :digits #: word
    # The text before the escape: from `run` to the backslash at `mark`.
    attr_accessor :run #: ptr
    attr_accessor :mark #: ptr
    # The text in place of the escape, or the name of the group.
    attr_accessor :from #: ptr
    attr_accessor :to #: ptr
    attr_accessor :group #: word
  end

  # What a step found: no other escape, one that is a text of its own, a
  # group by number or by name, `` \` ``, `\'`, `\+`, or `\k<` with no `>`.
  ESCAPE_END = 0
  ESCAPE_TEXT = 1
  ESCAPE_GROUP = 2
  ESCAPE_NAME = 3
  ESCAPE_PRE = 4
  ESCAPE_POST = 5
  ESCAPE_LAST = 6
  ESCAPE_BAD = 7

  # Makes `w` ready for the escapes of `with`. `re` is the Regexp, or nil for
  # a String pattern.
  #: (ptr, value, value) -> void
  def zr_escape_open(w, with, re)
    index = zr_str_encoding_index(with)
    Escape[w].at = RString[with].ptr
    Escape[w].stop = RString[with].ptr + RString[with].len
    Escape[w].enc = zr_enc_descriptor(index)
    Escape[w].bytewise = zr_str_known_ascii_p(with) || zr_plain_encoding_p(index) || zr_enc_utf8_like_p(index) ? 1 : 0
    Escape[w].digits = re != QNIL && RArray[RRegexp[re].names].len == 0 ? 1 : 0
  end

  # The next backslash with something after it, or the end.
  #: (ptr) -> ptr
  def zr_escape_mark(w)
    p = Escape[w].at
    e = Escape[w].stop
    if Escape[w].bytewise != 0
      mark = zr_find_byte(p, e, 92)
      return mark + 1 >= e ? e : mark
    end
    enc = Escape[w].enc
    width = OnigEnc[Machine.ptr(enc)].min_len
    while p < e
      c = zr_ascii_at(enc, p, e)
      if c < 0
        p += zr_enc_char_len(enc, p, e)
      elsif c == 92 && p + width < e
        return p
      else
        p += width
      end
    end
    e
  end

  #: (ptr) -> word
  def zr_escape_next(w)
    e = Escape[w].stop
    mark = zr_escape_mark(w)
    Escape[w].run = Escape[w].at
    Escape[w].mark = mark
    if mark == e
      return ESCAPE_END
    end
    enc = Escape[w].enc
    width = OnigEnc[Machine.ptr(enc)].min_len
    p = mark + width
    c = zr_ascii_at(enc, p, e)
    after = p + (c < 0 ? zr_enc_char_len(enc, p, e) : width)
    Escape[w].at = after
    Escape[w].from = mark
    Escape[w].to = after
    Escape[w].group = 0
    if c >= 49 && c <= 57
      Escape[w].group = c - 48
      Escape[w].from = after
      return Escape[w].digits != 0 ? ESCAPE_GROUP : ESCAPE_TEXT
    end
    return ESCAPE_GROUP if c == 48 || c == 38
    return ESCAPE_PRE if c == 96
    return ESCAPE_POST if c == 39
    return ESCAPE_LAST if c == 43
    if c == 107 && zr_ascii_at(enc, after, e) == 60
      return zr_escape_name(w, after + width)
    end
    if c == 92
      Escape[w].from = p
    end
    ESCAPE_TEXT
  end

  # `\k<name>`, where the name begins at `name`.
  #: (ptr, ptr) -> word
  def zr_escape_name(w, name)
    e = Escape[w].stop
    enc = Escape[w].enc
    width = OnigEnc[Machine.ptr(enc)].min_len
    p = name
    while p < e
      c = zr_ascii_at(enc, p, e)
      if c == 62
        Escape[w].from = name
        Escape[w].to = p
        Escape[w].at = p + width
        return ESCAPE_NAME
      end
      p += c < 0 ? zr_enc_char_len(enc, p, e) : width
    end
    ESCAPE_BAD
  end

  ESCAPE_NO_GROUP = -1
  ESCAPE_FAILED = -2

  # The group of the match `m` that the escape `kind` gives, or
  # ESCAPE_NO_GROUP if it took no part, or ESCAPE_FAILED after an error.
  #: (ptr, word, value, value) -> word
  def zr_escape_group(w, kind, with, m)
    i = Escape[w].group
    if kind == ESCAPE_NAME
      n = Machine.word(Escape[w].to - Escape[w].from)
      i = zr_match_named(m, Escape[w].from, n, zr_str_encoding_index(with))
      if i < 1
        name = zr_str_subseq(with, Escape[w].from, n)
        zr_match_no_name(name) if name != QUNDEF
        return ESCAPE_FAILED
      end
    elsif kind == ESCAPE_BAD
      zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("invalid group name reference format"), 35)
      return ESCAPE_FAILED
    elsif kind == ESCAPE_LAST
      i = zr_match_count(m) - 1
      while i > 0 && zr_match_begin(m, i) < 0
        i -= 1
      end
      return ESCAPE_NO_GROUP if i == 0
    end
    i < zr_match_count(m) && zr_match_begin(m, i) >= 0 ? i : ESCAPE_NO_GROUP
  end

  # Adds the replacement `with` for the match `m` to the buffer `out`, where
  # both texts go in as they are. False is an error.
  #: (ptr, value, value) -> bool
  def zr_regsub_push(out, with, m)
    text = RMatch[m].text
    w = Machine.slot(Escape.size)
    zr_escape_open(w, with, RMatch[m].regexp)
    kind = ESCAPE_TEXT
    while kind != ESCAPE_END
      kind = zr_escape_next(w)
      return false if !zr_buf_add(out, Escape[w].run, Machine.word(Escape[w].mark - Escape[w].run))
      from = RString[text].ptr
      n = 0
      if kind == ESCAPE_TEXT
        from = Escape[w].from
        n = Machine.word(Escape[w].to - from)
      elsif kind == ESCAPE_PRE
        n = zr_match_begin(m, 0)
      elsif kind == ESCAPE_POST
        from += zr_match_end(m, 0)
        n = RString[text].len - zr_match_end(m, 0)
      elsif kind != ESCAPE_END
        i = zr_escape_group(w, kind, with, m)
        return false if i == ESCAPE_FAILED
        if i >= 0
          from += zr_match_begin(m, i)
          n = zr_match_end(m, i) - zr_match_begin(m, i)
        end
      end
      return false if !zr_buf_add(out, from, n)
    end
    true
  end

  # The same in a new String, piece by piece, for two texts that may not go
  # together. undef is an error.
  #: (value, value) -> value
  def zr_regsub_join(with, m)
    text = RMatch[m].text
    base = RString[with].ptr
    w = Machine.slot(Escape.size)
    zr_escape_open(w, with, RMatch[m].regexp)
    dest = zr_str_set_index(zr_str_room(0), ENC_BINARY)
    zr_str_set_coderange(dest, FL_CR_7BIT)
    kind = ESCAPE_TEXT
    while kind != ESCAPE_END
      kind = zr_escape_next(w)
      r = zr_str_cat_part(dest, with, Machine.word(Escape[w].run - base), Machine.word(Escape[w].mark - Escape[w].run))
      return r if r == QUNDEF
      if kind == ESCAPE_TEXT
        r = zr_str_cat_part(dest, with, Machine.word(Escape[w].from - base), Machine.word(Escape[w].to - Escape[w].from))
      elsif kind == ESCAPE_PRE
        r = zr_str_cat_part(dest, text, 0, zr_match_begin(m, 0))
      elsif kind == ESCAPE_POST
        r = zr_str_cat_part(dest, text, zr_match_end(m, 0), RString[text].len - zr_match_end(m, 0))
      elsif kind != ESCAPE_END
        i = zr_escape_group(w, kind, with, m)
        return Machine.value(QUNDEF) if i == ESCAPE_FAILED
        if i >= 0
          r = zr_str_cat_part(dest, text, zr_match_begin(m, i), zr_match_end(m, i) - zr_match_begin(m, i))
        end
      end
      return r if r == QUNDEF
    end
    dest
  end
  slow :zr_regsub_join

  # Whether the String `with` has an escape.
  #: (value) -> bool
  def zr_escapes_p(with)
    w = Machine.slot(Escape.size)
    zr_escape_open(w, with, Machine.value(QNIL))
    zr_escape_mark(w) != Escape[w].stop
  end

  # rb_reg_regsub: what goes in place of the match `m`: `with` itself if it
  # has no escape. undef is an error.
  #: (value, value) -> value
  def zr_regsub(with, m)
    if !zr_escapes_p(with)
      return with
    end
    text = RMatch[m].text
    index = zr_str_encoding_index(text)
    ascii = zr_str_coderange(with) == FL_CR_7BIT
    if zr_str_encoding_index(with) != index && !(ascii && zr_enc_ascii_compat_p(index))
      return zr_regsub_join(with, m)
    end
    out = Machine.slot(Buf.size)
    zr_buf_init(out)
    if !zr_regsub_push(out, with, m)
      zr_buf_free(out)
      return Machine.value(QUNDEF)
    end
    clean = zr_str_coderange(with) != FL_CR_BROKEN && zr_str_coderange(text) != FL_CR_BROKEN
    made = zr_buf_take(out)
    # rb_enc_str_buf_cat begins with a binary String, which takes the
    # encoding of the first piece that is not ASCII.
    if !zr_enc_ascii_compat_p(index)
      return zr_str_set_index(made, RString[made].len == 0 ? ENC_BINARY : index)
    end
    if zr_str_scan_ascii(made)
      zr_str_set_index(made, ENC_BINARY)
      zr_str_set_coderange(made, FL_CR_7BIT)
      return made
    end
    zr_str_set_index(made, index)
    zr_str_set_coderange(made, clean ? FL_CR_VALID : 0)
    made
  end

  # What a block or the Hash `with` gives for the bytes `from` to `to` of
  # `text`, which `pattern` matched as `m`, as a String. `with` is nil for
  # the block. undef is an error, or the way out of the block.
  #: (value, value, value, value, value, word, word) -> value
  def zr_pattern_value(text, pattern, with, blk, m, from, to)
    v = with
    if with == QNIL
      found = zr_cell_p(pattern, T_STRING) ? pattern : zr_match_group(m, 0)
      return found if found == QUNDEF
      v = zr_yield1(blk, found)
    else
      found = zr_str_subseq(text, RString[text].ptr + from, to - from)
      return found if found == QUNDEF
      v = zr_hash_aref_m(with, found)
    end
    return v if v == QUNDEF
    zr_obj_as_string(v)
  end

  # `sub`, or `sub!` with `bang` (rb_str_sub_bang): `s` with the first match
  # of `pattern` replaced, or nil when there is none. `with` is a String, a
  # Hash, or nil for the block of the core method, whose frame is on top.
  #: (value, value, value, value) -> value
  def zr_str_sub_m(s, pattern, with, bang)
    blk = zr_given_block()
    m = zr_pattern_search(zr_backref_home(), pattern, s, 0, bang == QTRUE ? TEXT_KEPT : TEXT_NEW)
    if zr_special_p(m)
      return m
    end
    from = zr_match_begin(m, 0)
    to = zr_match_end(m, 0)
    text = s
    val = with
    if zr_cell_p(with, T_STRING)
      val = zr_regsub(with, m)
      return val if val == QUNDEF
    else
      if bang != QTRUE
        # ruby's `sub` works on a duplicate. The text of the match is one,
        # and stays as it is if nothing writes over it.
        RBasic[m].flags = RBasic[m].flags & FL_MATCH_COPY_CLEAR
        text = RMatch[m].text
      end
      bytes = RString[s].ptr
      len = RString[s].len
      val = zr_pattern_value(text, pattern, with, blk, m, from, to)
      return val if val == QUNDEF
      if bang == QTRUE
        return zr_text_changed() if zr_text_changed_p(s, bytes, len)
        return zr_frozen_error(s) if zr_str_sealed_p(s)
      end
    end
    made = zr_str_spliced(text, from, to, val)
    made == QUNDEF || bang != QTRUE ? made : zr_str_take(s, made)
  end

  # `s` with `val` in place of its bytes `from` to `to`, as `sub` makes it.
  #: (value, word, word, value) -> value
  def zr_str_spliced(s, from, to, val)
    len = RString[s].len
    index = zr_str_encoding_index(s)
    if !zr_str_join_incompatible_p(s, val)
      index = zr_str_join_index(s, val)
    elsif zr_enc_ascii_compat_p(index) && zr_ascii_p(RString[s].ptr, from) && zr_ascii_p(RString[s].ptr + to, len - to)
      index = zr_str_encoding_index(val)
    else
      return zr_str_join_incompatible(s, val)
    end
    cr = RBasic[s].flags & FL_CR_MASK
    if cr == FL_CR_7BIT || cr == FL_CR_VALID
      own = RBasic[val].flags & FL_CR_MASK
      cr = own == FL_CR_BROKEN || (cr == FL_CR_VALID && own == FL_CR_7BIT) ? 0 : own
    end
    size = RString[val].len
    made = zr_str_made(len - (to - from) + size)
    return made if made == QUNDEF
    out = RString[made].ptr
    zr_copy_bytes(out, RString[s].ptr, from)
    zr_copy_bytes(out + from, RString[val].ptr, size)
    zr_copy_bytes(out + from + size, RString[s].ptr + to, len - to)
    zr_str_set_index(made, index)
    zr_str_set_coderange(made, cr)
    made
  end

  # str_shared_replace: `s` gets the text of `made`, which nothing else has,
  # and its buffer.
  #: (value, value) -> value
  def zr_str_take(s, made)
    if zr_str_sealed_p(s)
      return zr_frozen_error(s)
    end
    zr_str_exact_copy(s, made)
    if (RBasic[made].flags & (FL_EMBED | FL_SHARED)) != 0
      zr_str_take_bytes(s, made)
      return s
    end
    zr_str_buf_free(s)
    RString[s].ptr = RString[made].ptr
    RString[s].len = RString[made].len
    RString[s].capa = RString[made].capa
    RBasic[s].flags = (RBasic[s].flags & FL_EMBED_CLEAR & FL_BUFFER_CLEAR) | (zr_str_gap(made) << FL_GAP_SHIFT)
    zr_own(s)
    zr_str_buf_new(made, 0)
    RString[made].len = 0
    Machine.store8(RString[made].ptr, 0, Machine.i8(0))
    s
  end

  # A `gsub` on its way.
  class Gsub < Layout
    # The buffer that a quiet walk writes to.
    attr_accessor :out #: ptr
    # The text before this byte is done, and the next search begins here.
    attr_accessor :offset #: word
    # Where the last search that found something began, or -1.
    attr_accessor :last #: word
    # 1 while all that went into the buffer is ASCII.
    attr_accessor :ascii #: word
    attr_reader :finder #: Finder
  end

  # The bytes of a result that need no memory but the stack.
  GSUB_ROOM = 512

  # How a quiet `gsub` ends: with the whole text, with an error, or before a
  # match that only a loud walk can replace. A pause is only for a while.
  GSUB_DONE = 0
  GSUB_FAILED = 1
  GSUB_LOUD = 2
  GSUB_PAUSED = 3

  # `gsub`, or `gsub!` with `bang` (str_gsub): `s` with each match of
  # `pattern` replaced, or nil when there is none. `with` is as in `sub`.
  #: (value, value, value, value) -> value
  def zr_str_gsub_m(s, pattern, with, bang)
    blk = zr_given_block()
    home = zr_backref_home()
    dest = Machine.value(QNIL)
    g = Machine.slot(Gsub.size)
    Gsub[g].offset = 0
    Gsub[g].last = -1
    if with != QNIL && (bang != QTRUE || (RBasic[s].flags & (FL_FREEZE | FL_LOCKED)) == 0)
      out = Machine.slot(Buf.size - BufTail.size + GSUB_ROOM)
      zr_buf_init(out)
      Buf[out].capa = GSUB_ROOM
      Gsub[g].out = out
      Gsub[g].ascii = zr_str_coderange(s) == FL_CR_7BIT ? 1 : 0
      how = zr_gsub_quiet(g, home, s, pattern, with)
      if how == GSUB_FAILED
        zr_buf_free(out)
        return Machine.value(QUNDEF)
      end
      if Gsub[g].last >= 0
        dest = zr_buf_text(out, zr_str_encoding_index(s), Gsub[g].ascii != 0)
      end
      if how == GSUB_DONE
        return dest == QNIL || bang != QTRUE ? dest : zr_str_take(s, dest)
      end
    end
    zr_gsub_loud(g, home, s, pattern, with, blk, dest, bang)
  end

  # What the buffer `out` has, all of it valid in the encoding `index`, as a
  # String. `ascii` tells that it is ASCII.
  #: (ptr, word, bool) -> value
  def zr_buf_text(out, index, ascii)
    made = zr_buf_inline_p(out) ? zr_str_new(Buf[out].ptr, Buf[out].len) : zr_buf_take(out)
    zr_str_set_index(made, index)
    ascii = ascii || (zr_enc_ascii_compat_p(index) && zr_str_scan_ascii(made))
    zr_str_set_coderange(made, ascii ? FL_CR_7BIT : FL_CR_VALID)
    made
  end

  # Whether what `with` gives for a match in `text` can go into the buffer as
  # it is. Of a Hash that holds for the lookup: see FAST_MAP in str_gsub.
  #: (value, value) -> bool
  def zr_gsub_quiet_p(with, text)
    if zr_cell_p(with, T_STRING)
      return zr_str_joins_p(with, zr_str_encoding_index(text))
    end
    if zr_hash_default_proc(with) != QNIL || !zr_basic_method_p(with, Machine.id(:default))
      return false
    end
    e = zr_find_method(zr_global(G_STRING), Machine.id(:eql?))
    e != 0 && MEntry[e].core != 0
  end

  # The quiet walk of `gsub`.
  #: (ptr, ptr, value, value, value) -> word
  def zr_gsub_quiet(g, home, s, pattern, with)
    # The two are for zr_finder_open and zr_gsub_hash_value.
    keep = Machine.roots(2)
    f = Machine.ptr(Gsub[g].finder)
    zr_finder_init(f, Machine.slot(FINDER_REGIONS))
    text = s
    how = GSUB_PAUSED
    while how == GSUB_PAUSED
      if !zr_pattern_quiet_p(pattern, text) || !zr_gsub_quiet_p(with, text)
        return GSUB_LOUD
      end
      if !zr_finder_open(f, keep, pattern, text, true)
        return GSUB_FAILED
      end
      if Finder[f].quiet == 0
        return GSUB_LOUD
      end
      how = zr_gsub_run(g, keep + 8, home, text, pattern, with)
      zr_finder_close(f)
      if how == GSUB_PAUSED
        text = zr_finder_pause(f, home, pattern, text)
        return GSUB_FAILED if text == QUNDEF
      end
    end
    how
  end

  # The walk up to its end, or up to a pause. The root word at `key` is for the
  # lookups in a Hash.
  #: (ptr, ptr, ptr, value, value, value) -> word
  def zr_gsub_run(g, key, home, text, pattern, with)
    f = Machine.ptr(Gsub[g].finder)
    out = Gsub[g].out
    bytes = RString[text].ptr
    len = RString[text].len
    plain = zr_cell_p(with, T_STRING)
    escapes = plain && zr_escapes_p(with)
    m = Machine.value(QNIL)
    v = with
    if plain && !zr_str_known_ascii_p(with)
      Gsub[g].ascii = 0
    end
    # One byte more for the NUL, or a result of this size would move at the end.
    if !zr_buf_room_p(out, len + 1)
      zr_no_memory()
      return GSUB_FAILED
    end
    zr_buf_reserve(out, len + 1)
    while true
      offset = Gsub[g].offset
      at = offset > len ? ONIG_MISMATCH : zr_finder_search(f, offset)
      if at < 0
        return zr_gsub_end(g, home, pattern, text, at, m != QNIL)
      end
      to = Machine.load64(Finder[f].found, 8)
      if !plain
        v = zr_gsub_hash_value(g, key, with, text, at, to)
        return GSUB_LOUD if v == QUNDEF
      end
      Gsub[g].last = offset
      return GSUB_FAILED if !zr_buf_add(out, bytes + offset, at - offset)
      if escapes
        if m == QNIL
          m = zr_finder_backref(f, home, pattern, text)
        else
          zr_match_put(m, Finder[f].found, Finder[f].groups, len)
        end
        return GSUB_FAILED if !zr_regsub_push(out, with, m)
      elsif v != QNIL
        return GSUB_FAILED if !zr_buf_add(out, RString[v].ptr, RString[v].len)
      end
      # An empty match takes the next character with it, or the walk would
      # not go on.
      after = zr_finder_after(f)
      if after > to && to < len
        return GSUB_FAILED if !zr_buf_add(out, bytes + to, after - to)
      end
      Gsub[g].offset = after
      return GSUB_PAUSED if zr_poll_waits_p()
    end
    GSUB_DONE
  end

  # Adds a piece, most often a few bytes, to a buffer that takes text of any
  # size. False, with a NoMemoryError, when memory has no room.
  #: (ptr, ptr, word) -> bool
  def zr_buf_add(b, bytes, n)
    if n <= 0
      return true
    end
    if Buf[b].len + n > Buf[b].capa && !zr_buf_add_room(b, n)
      return false
    end
    zr_copy_bytes(Buf[b].ptr + Buf[b].len, bytes, n)
    Buf[b].len = Buf[b].len + n
    true
  end

  #: (ptr, word) -> bool
  def zr_buf_add_room(b, n)
    if !zr_buf_room_p(b, n)
      zr_no_memory()
      return false
    end
    zr_buf_reserve(b, n)
    true
  end
  slow :zr_buf_add_room

  # A quiet `gsub` found no other match: `at` is ONIG_MISMATCH, or an error.
  # `seated` tells that the last match is `$~` already.
  #: (ptr, ptr, value, value, word, bool) -> word
  def zr_gsub_end(g, home, pattern, text, at, seated)
    if Gsub[g].last < 0
      if at == ONIG_MISMATCH
        zr_backref_clear(home)
        return GSUB_DONE
      end
    elsif !seated
      zr_finder_backref(Machine.ptr(Gsub[g].finder), home, pattern, text)
    end
    if at < ONIG_MISMATCH
      zr_regexp_failed(at)
      return GSUB_FAILED
    end
    # An empty match at the end put the next search past it.
    offset = Gsub[g].offset
    rest = RString[text].len - offset
    rest <= 0 || zr_buf_add(Gsub[g].out, RString[text].ptr + offset, rest) ? GSUB_DONE : GSUB_FAILED
  end

  # What the Hash `h` has for the bytes `from` to `to` of `text`: a String
  # that goes into the buffer as it is, nil for no text, or undef for a value
  # that a loud walk must convert or refuse. One String, in the root word at
  # `place`, serves all the lookups: the Hash does not keep it.
  #: (ptr, ptr, value, value, word, word) -> value
  def zr_gsub_hash_value(g, place, h, text, from, to)
    n = to - from
    if n >= MEMORY_ASKED
      return Machine.value(QUNDEF)
    end
    key = Machine.value(Machine.load64(place, 0))
    if key == QFALSE || RString[key].capa < n
      key = zr_str_room(n)
      Machine.store64(place, 0, Machine.word(key))
    end
    zr_copy_bytes(RString[key].ptr, RString[text].ptr + from, n)
    Machine.store8(RString[key].ptr + n, 0, Machine.i8(0))
    RString[key].len = n
    zr_str_copy_encoding(key, text)
    zr_str_set_coderange(key, zr_str_known_ascii_p(text) ? FL_CR_7BIT : 0)
    v = zr_hash_lookup(h, key)
    if v == QUNDEF
      v = zr_hash_default_value(h)
    end
    if v == QNIL
      return zr_basic_method_p(v, Machine.id(:to_s)) ? v : Machine.value(QUNDEF)
    end
    if !zr_cell_p(v, T_STRING) || !zr_str_joins_p(v, zr_str_encoding_index(text))
      return Machine.value(QUNDEF)
    end
    if !zr_str_known_ascii_p(v)
      Gsub[g].ascii = 0
    end
    v
  end

  # `gsub` match by match. `dest` has the text that a quiet walk made, or is
  # nil when nothing matched yet.
  #: (ptr, ptr, value, value, value, value, value, value) -> value
  def zr_gsub_loud(g, home, s, pattern, with, blk, dest, bang)
    offset = Gsub[g].offset
    last = Gsub[g].last
    # The code that runs between two matches must not change the text, which
    # zr_gsub_loud_value checks. A signal or another thread can do that when
    # `with` is a String, so its text is one that nothing can change.
    text = zr_cell_p(with, T_STRING) ? zr_str_frozen_copy(s) : s
    enc = zr_enc_descriptor(zr_str_encoding_index(text))
    while offset <= RString[text].len
      m = zr_pattern_search(home, pattern, text, offset, TEXT_KEPT)
      return m if m == QUNDEF
      break if m == QNIL
      if dest == QNIL
        if bang == QTRUE && zr_str_sealed_p(s)
          return zr_frozen_error(s)
        end
        dest = zr_gsub_dest(text)
        return dest if dest == QUNDEF
      end
      from = zr_match_begin(m, 0)
      to = zr_match_end(m, 0)
      val = zr_gsub_loud_value(text, pattern, with, blk, m)
      return val if val == QUNDEF
      if Machine.word(val) == Machine.word(dest)
        return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("block should not cheat"), 22)
      end
      r = zr_str_cat_part(dest, text, offset, from - offset)
      return r if r == QUNDEF
      r = zr_str_append(dest, val)
      return r if r == QUNDEF
      last = offset
      offset = to
      if from == to
        break if RString[text].len <= to
        n = zr_onig_mbclen(enc, RString[text].ptr + to, RString[text].ptr + RString[text].len)
        r = zr_str_cat_part(dest, text, to, n)
        return r if r == QUNDEF
        offset = to + n
      end
    end
    if dest == QNIL
      return dest
    end
    r = zr_str_cat_part(dest, text, offset, RString[text].len - offset)
    return r if r == QUNDEF
    r = zr_pattern_search(home, pattern, text, last, TEXT_KEPT)
    return r if r == QUNDEF
    bang == QTRUE ? zr_str_take(s, dest) : dest
  end

  # An empty String for the result of a loud `gsub` of `s`. undef when memory
  # has no room for it.
  #: (value) -> value
  def zr_gsub_dest(s)
    index = zr_str_encoding_index(s)
    dest = zr_str_set_index(zr_str_room(0), index)
    zr_str_set_coderange(dest, zr_enc_ascii_compat_p(index) ? FL_CR_7BIT : FL_CR_VALID)
    zr_str_room_p(dest, RString[s].len + 30) ? dest : zr_no_memory()
  end

  # What goes in place of the match `m` of a loud `gsub`. undef is an error.
  #: (value, value, value, value, value) -> value
  def zr_gsub_loud_value(s, pattern, with, blk, m)
    if zr_cell_p(with, T_STRING)
      # The text can be long, so signals and other threads get their turn.
      zr_match_keep(m)
      r = zr_preempt()
      return r == QUNDEF ? r : zr_regsub(with, m)
    end
    bytes = RString[s].ptr
    len = RString[s].len
    val = zr_pattern_value(s, pattern, with, blk, m, zr_match_begin(m, 0), zr_match_end(m, 0))
    return val if val == QUNDEF
    zr_text_changed_p(s, bytes, len) ? zr_text_changed() : val
  end

  # `scan` (rb_str_scan): an Array with what each match gives, or `s` when the
  # core method, whose frame is on top, has a block that takes them.
  #: (value, value) -> value
  def zr_str_scan_m(s, pattern)
    if zr_str_coderange(s) == FL_CR_BROKEN
      return zr_str_bad_bytes(s)
    end
    blk = zr_given_block()
    home = zr_backref_home()
    regions = Machine.slot(FINDER_REGIONS)
    keep = Machine.roots(1)
    f = Machine.slot(Finder.size)
    zr_finder_init(f, regions)
    text = s
    out = blk == QNIL ? zr_ary_new(8) : s
    start = 0
    last = -1
    return Machine.value(QUNDEF) if !zr_finder_open(f, keep, pattern, text, blk == QNIL && zr_pattern_quiet_p(pattern, text))
    while true
      at = zr_finder_next(f, home, pattern, text, start)
      break if at < 0
      last = start
      start = zr_finder_after(f)
      item = zr_finder_item(f, text)
      if blk != QNIL
        r = item == QUNDEF ? item : zr_yield1(blk, item)
        return r if r == QUNDEF
        return zr_text_changed() if zr_text_changed_p(text, Finder[f].bytes, Finder[f].len)
      else
        if item == QUNDEF || zr_ary_pushed(out, item) == QUNDEF
          zr_finder_close(f)
          return Machine.value(QUNDEF)
        end
        if zr_poll_waits_p()
          text = zr_scan_pause(f, home, pattern, text)
          return text if text == QUNDEF
          return Machine.value(QUNDEF) if !zr_finder_open(f, keep, pattern, text, zr_pattern_quiet_p(pattern, text))
        end
      end
    end
    zr_scan_end(f, home, pattern, text, at, last) ? out : Machine.value(QUNDEF)
  end

  # A `scan` without a block lets a signal or another thread run.
  #: (ptr, ptr, value, value) -> value
  def zr_scan_pause(f, home, pattern, text)
    zr_finder_close(f)
    zr_finder_pause(f, home, pattern, text)
  end
  slow :zr_scan_pause

  # `$~` after the walk of `scan` is the last match again, whose search began
  # at byte `last`, or nil. False is an error.
  #: (ptr, ptr, value, value, word, word) -> bool
  def zr_scan_end(f, home, pattern, text, at, last)
    if at == FINDER_FAILED
      return false
    end
    if Finder[f].quiet == 0
      return last < 0 || zr_pattern_search(home, pattern, text, last, TEXT_KEPT) != QUNDEF
    end
    zr_finder_close(f)
    if last >= 0
      zr_finder_backref(f, home, pattern, text)
    elsif at == ONIG_MISMATCH
      zr_backref_clear(home)
    end
    at == ONIG_MISMATCH || zr_regexp_failed(at) != QUNDEF
  end

  # What `scan` gives for the last match (scan_once): its text, or an Array
  # of its groups if the pattern has any. undef when memory has no room.
  #: (ptr, value) -> value
  def zr_finder_item(f, text)
    n = Finder[f].groups
    if n == 1
      return zr_finder_group(f, text, 0)
    end
    out = zr_ary_new(n - 1)
    i = 1
    while i < n
      group = zr_finder_group(f, text, i)
      return group if group == QUNDEF
      zr_ary_push(out, group)
      i += 1
    end
    out
  end

  # The text of group `i` of the last match, or nil when it took no part.
  #: (ptr, value, word) -> value
  def zr_finder_group(f, text, i)
    from = Machine.load64(Finder[f].found + (i * 16), 0)
    if from < 0
      return Machine.value(QNIL)
    end
    zr_str_subseq(text, RString[text].ptr + from, Machine.load64(Finder[f].found + (i * 16), 8) - from)
  end

  # A `split` on its way.
  class Split < Layout
    # The text when it began. A block must not change it.
    attr_accessor :bytes #: ptr
    attr_accessor :len #: word
    # How many empty pieces wait for one that is not empty: those at the end
    # do not count. -1 if they do.
    attr_accessor :held #: word
    # The most pieces that there can be, or 0 or less for any number, and the
    # number of the next one.
    attr_accessor :limit #: word
    attr_accessor :count #: word
  end

  # What a `split` looks for between the pieces: runs of blanks, nothing (the
  # pieces are the characters), a text, or the matches of a Regexp.
  SPLIT_BLANKS = 0
  SPLIT_CHARS = 1
  SPLIT_TEXT = 2
  SPLIT_MATCHES = 3

  # literal_split_pattern: the kind of `split` that `sep` asks for: nil, a
  # String or a Regexp. One space is every run of blanks, but a Regexp of one
  # space is that space.
  #: (value) -> word
  def zr_split_kind(sep)
    if sep == QNIL
      return SPLIT_BLANKS
    end
    text = sep
    if zr_cell_p(sep, T_REGEXP)
      text = RRegexp[sep].source
      # The search raises for a Regexp without a pattern.
      if text == QNIL
        return SPLIT_MATCHES
      end
    end
    n = RString[text].len
    if n == 0
      return SPLIT_CHARS
    end
    if zr_blank_text_p(RString[text].ptr, n, zr_str_encoding_index(text))
      return text == sep ? SPLIT_BLANKS : SPLIT_TEXT
    end
    text == sep ? SPLIT_TEXT : SPLIT_MATCHES
  end

  # Whether the `n` bytes at `p`, one at least, are one space in the encoding
  # `index`.
  #: (ptr, word, word) -> bool
  def zr_blank_text_p(p, n, index)
    if zr_enc_ascii_compat_p(index)
      return n == 1 && Machine.u8(Machine.load8(p, 0)) == 32
    end
    enc = zr_enc_descriptor(index)
    zr_ascii_at(enc, p, p + n) == 32 && zr_enc_char_len(enc, p, p + n) == n
  end

  # `split` (rb_str_split_m): an Array of the pieces, or `s` when the core
  # method, whose frame is on top, has a block that takes them. `sep` is nil
  # for runs of blanks, a String or a Regexp.
  #: (value, value, value) -> value
  def zr_str_split_m(s, sep, limit)
    blk = zr_given_block()
    if zr_cell_p(sep, T_STRING) && zr_str_coderange(sep) == FL_CR_BROKEN
      return zr_str_bad_bytes(sep)
    end
    kind = zr_split_kind(sep)
    t = Machine.slot(Split.size)
    Split[t].bytes = RString[s].ptr
    Split[t].len = RString[s].len
    Split[t].limit = zr_fix2long(limit)
    Split[t].held = Split[t].limit == 0 ? 0 : -1
    Split[t].count = 1
    out = blk == QNIL ? zr_ary_new(8) : blk
    done = false
    if kind == SPLIT_BLANKS
      done = zr_split_blanks(t, out, s)
    elsif kind == SPLIT_MATCHES
      done = zr_split_matches(t, out, s, sep, zr_backref_home())
    elsif zr_str_coderange(s) == FL_CR_BROKEN
      zr_str_bad_bytes(s)
    elsif kind == SPLIT_CHARS
      done = zr_split_chars(t, out, s)
    else
      done = zr_split_text(t, out, s, zr_cell_p(sep, T_REGEXP) ? RRegexp[sep].source : sep)
    end
    if !done
      return Machine.value(QUNDEF)
    end
    blk == QNIL ? out : s
  end

  # split_string: the next piece is the `n` bytes of `s` from byte `from` on.
  # It goes into `out`, an Array, or to `out`, a block. False is an error, or
  # the way out of the block.
  #: (ptr, value, value, word, word) -> bool
  def zr_split_give(t, out, s, from, n)
    if n > 0 && Split[t].held <= 0 && from + n <= RString[s].len && zr_cell_p(out, T_ARRAY)
      return zr_split_push(out, s, from, n)
    end
    zr_split_give_any(t, out, s, from, n)
  end

  # The usual piece, into an Array, where no code of the program can run.
  #: (value, value, word, word) -> bool
  def zr_split_push(out, s, from, n)
    piece = zr_str_subseq(s, RString[s].ptr + from, n)
    piece != QUNDEF && zr_ary_pushed(out, piece) != QUNDEF && zr_memory_due() != QUNDEF
  end

  # A piece that is empty or comes after an empty one, and one for a block.
  #: (ptr, value, value, word, word) -> bool
  def zr_split_give_any(t, out, s, from, n)
    if n == 0 && Split[t].held >= 0
      Split[t].held = Split[t].held + 1
      return true
    end
    while Split[t].held > 0
      Split[t].held = Split[t].held - 1
      return false if !zr_piece_give(out, zr_str_empty_m(s))
    end
    # ruby finds out after this piece that a block changed the text.
    if from + n > RString[s].len
      zr_text_changed()
      return false
    end
    zr_piece_give(out, zr_str_subseq(s, RString[s].ptr + from, n)) && zr_split_same_p(t, s)
  end

  # Puts `piece` into `out`, an Array, or gives it to `out`, a block. False is
  # an error, which `piece` can be, or the way out of the block.
  #: (value, value) -> bool
  def zr_piece_give(out, piece)
    if piece == QUNDEF
      return false
    end
    if zr_cell_p(out, T_ARRAY)
      return zr_ary_pushed(out, piece) != QUNDEF && zr_memory_due() != QUNDEF
    end
    zr_yield1(out, piece) != QUNDEF
  end

  # Whether the text of `s` is the one that the `split` began with. False is
  # an error.
  #: (ptr, value) -> bool
  def zr_split_same_p(t, s)
    if zr_text_changed_p(s, Split[t].bytes, Split[t].len)
      zr_text_changed()
      return false
    end
    true
  end

  # Whether the `split` goes on after a piece: with a limit, the last one is
  # the rest of the text.
  #: (ptr) -> bool
  def zr_split_more_p(t)
    Split[t].count = Split[t].count + 1
    Split[t].limit <= 0 || Split[t].count < Split[t].limit
  end

  # The rest of the text from byte `from` on is the last piece.
  #: (ptr, value, value, word) -> bool
  def zr_split_rest(t, out, s, from)
    len = Split[t].len
    if len > 0 && (Split[t].limit != 0 || len > from)
      return zr_split_give(t, out, s, from, len - from)
    end
    true
  end

  # A long `split` into an Array lets a signal or another thread run, and goes
  # on with a text that nothing can change. undef is an error.
  #: (value) -> value
  def zr_split_pause(s)
    kept = zr_str_frozen_copy(s)
    r = zr_preempt()
    r == QUNDEF ? r : kept
  end
  slow :zr_split_pause

  # The pieces between runs of blanks, which are the space and `\t` to `\r`.
  #: (ptr, value, value) -> bool
  def zr_split_blanks(t, out, s)
    cr = zr_str_coderange(s)
    if cr != FL_CR_7BIT && (cr == FL_CR_BROKEN || !zr_enc_bytewise_p(zr_str_encoding_index(s)))
      return zr_split_blank_chars(t, out, s)
    end
    len = Split[t].len
    from = 0
    while true
      p = RString[s].ptr
      while from < len && zr_blank_byte_p(Machine.u8(Machine.load8(p + from, 0)))
        from += 1
      end
      break if from == len || (Split[t].limit > 0 && Split[t].limit <= Split[t].count)
      stop = from + 1
      while stop + 8 <= len && !zr_blank_word_p(Machine.load64(p + stop, 0))
        stop += 8
      end
      while stop < len && !zr_blank_byte_p(Machine.u8(Machine.load8(p + stop, 0)))
        stop += 1
      end
      break if stop == len
      return false if !zr_split_give(t, out, s, from, stop - from)
      Split[t].count = Split[t].count + 1
      from = stop + 1
      if zr_poll_waits_p() && zr_cell_p(out, T_ARRAY)
        s = zr_split_pause(s)
        return false if s == QUNDEF
      end
    end
    zr_split_rest(t, out, s, from)
  end

  # The same character by character, which finds bytes that make none.
  #: (ptr, value, value) -> bool
  def zr_split_blank_chars(t, out, s)
    index = zr_str_encoding_index(s)
    enc = zr_enc_descriptor(index)
    len = Split[t].len
    from = 0
    at = 0
    blank = true
    while at < len
      p = RString[s].ptr + at
      e = RString[s].ptr + len
      n = zr_onig_precise_len(enc, p, e)
      c = zr_ascii_at(enc, p, e)
      if n <= 0 || (c < 0 && index == ENC_USASCII)
        zr_str_bad_bytes(s)
        return false
      end
      at += n
      if c >= 0 && zr_blank_byte_p(c)
        if !blank
          return false if !zr_split_give(t, out, s, from, at - n - from)
          Split[t].count = Split[t].count + 1
          blank = true
        end
        from = at
      elsif blank
        break if Split[t].limit > 0 && Split[t].limit <= Split[t].count
        blank = false
      end
    end
    zr_split_rest(t, out, s, from)
  end
  slow :zr_split_blank_chars

  # Each character is a piece.
  #: (ptr, value, value) -> bool
  def zr_split_chars(t, out, s)
    enc = zr_enc_descriptor(zr_str_encoding_index(s))
    ascii = zr_str_known_ascii_p(s)
    len = Split[t].len
    at = 0
    while at < len
      p = RString[s].ptr
      n = ascii ? 1 : zr_onig_mbclen(enc, p + at, p + len)
      return false if !zr_split_give(t, out, s, at, n)
      at += n
      break if !zr_split_more_p(t)
      if zr_poll_waits_p() && zr_cell_p(out, T_ARRAY)
        s = zr_split_pause(s)
        return false if s == QUNDEF
      end
    end
    zr_split_rest(t, out, s, at)
  end

  # The pieces between the places where the String `sep` is.
  #: (ptr, value, value, value) -> bool
  def zr_split_text(t, out, s, sep)
    if zr_str_join_incompatible_p(s, sep)
      zr_str_join_incompatible(s, sep)
      return false
    end
    index = zr_str_join_index(s, sep)
    bytes = RString[sep].ptr
    size = RString[sep].len
    from = 0
    while true
      at = zr_text_find(RString[s].ptr, Split[t].len, RString[sep].ptr, size, from, index)
      break if at < 0
      return false if !zr_split_give(t, out, s, from, at - from)
      if zr_text_changed_p(sep, bytes, size)
        zr_text_changed()
        return false
      end
      from = at + size
      break if !zr_split_more_p(t)
      if zr_poll_waits_p() && zr_cell_p(out, T_ARRAY)
        sep = zr_str_frozen_copy(sep)
        bytes = RString[sep].ptr
        s = zr_split_pause(s)
        return false if s == QUNDEF
      end
    end
    zr_split_rest(t, out, s, from)
  end

  # The pieces between the matches of the Regexp `re`, and the groups of each
  # match. An empty match separates two characters.
  #: (ptr, value, value, value, ptr) -> bool
  def zr_split_matches(t, out, s, re, home)
    regions = Machine.slot(FINDER_REGIONS)
    keep = Machine.roots(1)
    f = Machine.slot(Finder.size)
    zr_finder_init(f, regions)
    list = zr_cell_p(out, T_ARRAY)
    text = s
    if list && !zr_pattern_quiet_p(re, s)
      # A warning is code of the program, too.
      text = zr_str_frozen_copy(s)
    end
    return false if !zr_finder_open(f, keep, re, text, list && zr_pattern_quiet_p(re, text))
    m = Machine.value(QNIL)
    len = Split[t].len
    from = 0
    start = 0
    # Whether the search began one character after an empty match at `from`.
    passed = false
    more = true
    at = 0
    while more
      at = m == QNIL ? zr_finder_next(f, home, re, text, start) : zr_split_next(f, home, re, m, start)
      break if at < 0
      if !list
        return false if !zr_split_same_p(t, s)
        if m == QNIL
          m = zr_match_keep(zr_backref_at(home))
        end
      end
      to = Machine.load64(Finder[f].found, 8)
      if at == start && at == to && !passed
        start = zr_finder_after(f)
        passed = true
      else
        if at == start && at == to
          # The character between two empty matches.
          to = start
          p = RString[text].ptr
          done = zr_split_give(t, out, list ? text : s, from, zr_onig_mbclen(Finder[f].enc, p + from, p + len))
        else
          done = zr_split_give(t, out, list ? text : s, from, at - from)
        end
        done = done && zr_split_groups(t, out, list ? text : s, f)
        if !done
          zr_finder_close(f)
          return false
        end
        from = to
        start = to
        passed = false
        more = zr_split_more_p(t)
        if more && zr_poll_waits_p() && Finder[f].quiet != 0
          zr_finder_close(f)
          text = zr_finder_pause(f, home, re, text)
          return false if text == QUNDEF
          return false if !zr_finder_open(f, keep, re, text, zr_pattern_quiet_p(re, text))
        end
      end
    end
    zr_split_end(f, home, re, text, at) && zr_split_rest(t, out, list ? text : s, from)
  end

  # Each group of the last match that took part is a piece.
  #: (ptr, value, value, ptr) -> bool
  def zr_split_groups(t, out, s, f)
    i = 1
    while i < Finder[f].groups
      from = Machine.load64(Finder[f].found + (i * 16), 0)
      if from >= 0
        return false if !zr_split_give(t, out, s, from, Machine.load64(Finder[f].found + (i * 16), 8) - from)
      end
      i += 1
    end
    true
  end

  # `$~` after a `split` is nil, or its last match when the limit ended it.
  # `at` is what the last search gave. False is an error.
  #: (ptr, ptr, value, value, word) -> bool
  def zr_split_end(f, home, re, text, at)
    if at == FINDER_FAILED
      return false
    end
    if Finder[f].quiet == 0
      return true
    end
    zr_finder_close(f)
    if at >= 0
      zr_finder_backref(f, home, re, text)
    elsif at < ONIG_MISMATCH
      zr_regexp_failed(at)
      return false
    else
      zr_backref_clear(home)
    end
    true
  end

  # The next match of a `split` with a block. As in ruby, the first match `m`
  # is `$~` again at each search, its text is searched, and the next match is
  # written over it.
  #: (ptr, ptr, value, value, word) -> word
  def zr_split_next(f, home, re, m, from)
    zr_backref_store(home, m)
    text = RMatch[m].text
    program = zr_regexp_program_for(re, text)
    if program == QUNDEF
      return FINDER_FAILED
    end
    r = ONIG_MISMATCH
    if from <= RString[text].len
      base = RString[text].ptr
      stop = base + RString[text].len
      r = zr_onig_search(RString[program].ptr, base, stop, base + from, stop, Finder[f].found, zr_regexp_limit_for(re))
    end
    if r < ONIG_MISMATCH
      zr_regexp_failed(r)
      return FINDER_FAILED
    end
    if r < 0
      zr_backref_store(home, Machine.value(QNIL))
      return r
    end
    zr_match_put(m, Finder[f].found, Finder[f].groups, RString[text].len)
    Machine.load64(Finder[f].found, 0)
  end

  # `partition`, or `rpartition` with `back`: the text before the match of
  # `sep`, the match, and the text after it, or nil when there is none.
  #: (value, value, value) -> value
  def zr_str_partition_m(s, sep, back)
    from = back == QTRUE ? RString[s].len : 0
    middle = sep
    if zr_cell_p(sep, T_REGEXP)
      m = zr_regexp_find(zr_backref_home(), sep, s, TEXT_KEPT, from, back == QTRUE, Machine.ptr(0))
      if zr_special_p(m)
        return m
      end
      at = zr_match_begin(m, 0)
      to = zr_match_end(m, 0)
      middle = zr_str_subseq(s, RString[s].ptr + at, to - at)
      return middle if middle == QUNDEF
    else
      at = back == QTRUE ? zr_str_rfind_text(s, sep, from) : zr_str_find_text(s, sep, from)
      if at < 0
        return zr_text_at(at)
      end
      to = at + RString[sep].len
    end
    before = zr_str_subseq(s, RString[s].ptr, at)
    return before if before == QUNDEF
    out = zr_ary_new(3)
    zr_ary_push(out, before)
    zr_ary_push(out, middle)
    # The rest is the end of `s`, which a long one shares.
    zr_ary_push(out, zr_str_subseq(s, RString[s].ptr + to, RString[s].len - to))
    out
  end
end
