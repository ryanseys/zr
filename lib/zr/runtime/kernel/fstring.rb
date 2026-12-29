module Zr::Kern
  # The fstring table, as CRuby's (rb_fstring): the one frozen String for
  # each text in each encoding. `-str`, a frozen literal and a String key
  # of a Hash give this String.
  #
  # The table does not keep its Strings alive. After marking, a collection
  # takes out each one that nothing else refers to (`zr_fstrings_prune`).
  # The word of a literal's site is not in the heap, so no mark comes from
  # there. A String that such a word refers to is pinned: the table marks
  # it (`zr_mark_fstrings`).
  #
  # `rows` has the Strings in the order in which they came in. So the ones
  # that a minor collection can free are at the end, from `young` on, and
  # it reads no others. A row is one word: the String, with FSTRING_PIN set
  # when it is pinned, or 0 when the String died.
  #
  # `bins` is a hash table of `mask` + 1 words with linear probing. A bin
  # has the number of a row, counted from 1, in its high half, and the low
  # half of the text's hash code in its low half. An empty bin is 0. The
  # bin of a dead row stays until the table is made again
  # (`zr_fstrings_rebuild`), so that a probe goes on past it.
  class FStrings < Layout
    attr_accessor :rows #: ptr
    attr_accessor :len #: word
    attr_accessor :cap #: word
    attr_accessor :live #: word
    attr_accessor :young #: word
    attr_accessor :bins #: ptr
    attr_accessor :mask #: word
  end

  FSTRING_PIN = 1
  FSTRING_TAG = 4294967295

  # The fewest bins of the table. Three quarters of the bins have a row.
  FSTRING_BINS = 64

  # A String in the fstring table, which cannot have a singleton class
  # (CRuby's RSTRING_FSTR).
  FL_FSTR = 1 << 29

  #: () -> ptr
  def zr_fstrings
    Machine.static(:fstrings, FStrings.size)
  end

  # The row of the text of `s` in the encoding of `s`, or 0. `code` is the
  # hash code of the text (`zr_value_code`). Two Strings of ASCII text in
  # different encodings are equal and have one code, but they are not one
  # fstring.
  #: (value, word) -> ptr
  def zr_fstring_row(s, code)
    t = zr_fstrings()
    if FStrings[t].live == 0
      return Machine.ptr(0)
    end
    bins = FStrings[t].bins
    mask = FStrings[t].mask
    tag = code & FSTRING_TAG
    i = tag & mask
    while true
      bin = Machine.load64(bins + (i * 8), 0)
      if bin == 0
        return Machine.ptr(0)
      end
      if (bin & FSTRING_TAG) == tag
        row = FStrings[t].rows + (((bin >> 32) - 1) * 8)
        word = Machine.load64(row, 0)
        if word != 0 && zr_fstring_text_p(Machine.value(word & -2), s)
          return row
        end
      end
      i = (i + 1) & mask
    end
    Machine.ptr(0)
  end

  # Whether two Strings have the same bytes and the same encoding.
  #: (value, value) -> bool
  def zr_fstring_text_p(a, b)
    zr_bytes_eq(RString[a].ptr, RString[a].len, RString[b].ptr, RString[b].len) && zr_str_encoding_index(a) == zr_str_encoding_index(b)
  end

  # Freezes `s` and puts it in the table. The caller knows that the table
  # does not have its text.
  #: (value, word, word) -> value
  def zr_fstring_add(s, code, pin)
    # CRuby scans the coderange of each String that it interns.
    zr_str_valid_p(s)
    RBasic[s].flags = RBasic[s].flags | FL_FREEZE | FL_FSTR
    t = zr_fstrings()
    if FStrings[t].len == FStrings[t].cap
      zr_fstrings_rebuild()
    end
    n = FStrings[t].len
    Machine.store64(FStrings[t].rows + (n * 8), 0, Machine.word(s) | pin)
    FStrings[t].len = n + 1
    FStrings[t].live = FStrings[t].live + 1
    zr_fstring_bin(FStrings[t].bins, FStrings[t].mask, n, code & FSTRING_TAG)
    s
  end

  # Puts row `n`, whose code has the low half `tag`, in the first free bin.
  #: (ptr, word, word, word) -> void
  def zr_fstring_bin(bins, mask, n, tag)
    i = tag & mask
    while Machine.load64(bins + (i * 8), 0) != 0
      i = (i + 1) & mask
    end
    Machine.store64(bins + (i * 8), 0, ((n + 1) << 32) | tag)
  end

  # Makes the arrays again without the dead rows, with room for a third
  # more rows than are live.
  #: () -> void
  def zr_fstrings_rebuild
    t = zr_fstrings()
    live = FStrings[t].live
    size = FSTRING_BINS
    while size * 9 < live * 16
      size *= 2
    end
    cap = size * 3 / 4
    rows = zr_xmalloc(cap * 8)
    bins = zr_xmalloc(size * 8)
    Libc.memset(bins, Machine.i32(0), size * 8)
    # Each old row gets the number of its new one, counted from 1.
    old = FStrings[t].rows
    len = FStrings[t].len
    young = 0
    n = 0
    i = 0
    while i < len
      if i == FStrings[t].young
        young = n
      end
      word = Machine.load64(old + (i * 8), 0)
      if word != 0
        Machine.store64(rows + (n * 8), 0, word)
        n += 1
        Machine.store64(old + (i * 8), 0, n)
      end
      i += 1
    end
    if FStrings[t].young == len
      young = n
    end
    # The codes are in the old bins, so no text is hashed again.
    from = FStrings[t].bins
    if from != 0
      i = 0
      while i <= FStrings[t].mask
        bin = Machine.load64(from + (i * 8), 0)
        if bin != 0
          to = Machine.load64(old + (((bin >> 32) - 1) * 8), 0)
          if to != 0
            zr_fstring_bin(bins, size - 1, to - 1, bin & FSTRING_TAG)
          end
        end
        i += 1
      end
      zr_sized_xfree(old, FStrings[t].cap * 8)
      zr_sized_xfree(from, (FStrings[t].mask + 1) * 8)
    end
    FStrings[t].rows = rows
    FStrings[t].cap = cap
    FStrings[t].len = n
    FStrings[t].young = young
    FStrings[t].bins = bins
    FStrings[t].mask = size - 1
  end

  # The fstring with the text of `s`: the one in the table, else a new
  # copy. `code` is the hash code of `s`.
  #: (value, word) -> value
  def zr_fstring_copy(s, code)
    row = zr_fstring_row(s, code)
    if row != 0
      return Machine.value(Machine.load64(row, 0) & -2)
    end
    zr_fstring_add(zr_str_exact_copy(zr_str_new(RString[s].ptr, RString[s].len), s), code, 0)
  end

  # The fstring with the text of `s`: the one in the table, else `s`
  # itself, which it freezes.
  #: (value) -> value
  def zr_str_intern(s)
    code = zr_value_code(s)
    row = zr_fstring_row(s, code)
    row == 0 ? zr_fstring_add(s, code, 0) : Machine.value(Machine.load64(row, 0) & -2)
  end

  # A String on the stack, at `at`, of the `len` bytes at `bytes` in the
  # encoding `index`, as CRuby's fake String (rb_setup_fake_str). It is
  # only for a lookup, so a text that the table has costs no allocation.
  #: (ptr, ptr, word, word) -> value
  def zr_str_image(at, bytes, len, index)
    image = Machine.value(at)
    RBasic[image].flags = T_STRING | FL_STACK | FL_STR_NOEMBED
    RBasic[image].klass = zr_global(G_STRING)
    RString[image].len = len
    RString[image].capa = len
    RString[image].ptr = bytes
    zr_str_set_index(image, index)
  end

  # The fstring of the `len` bytes at `bytes` in the encoding `index`.
  #: (ptr, word, word) -> value
  def zr_str_fstring(bytes, len, index)
    image = zr_str_image(Machine.slot(RString.size), bytes, len, index)
    zr_fstring_copy(image, zr_value_code(image))
  end

  # The same, for a caller that keeps it where the collector does not
  # look: it lives as long as the program.
  #: (ptr, word, word) -> value
  def zr_str_pinned(bytes, len, index)
    image = zr_str_image(Machine.slot(RString.size), bytes, len, index)
    code = zr_value_code(image)
    row = zr_fstring_row(image, code)
    if row == 0
      return zr_fstring_add(zr_str_exact_copy(zr_str_new(bytes, len), image), code, FSTRING_PIN)
    end
    word = Machine.load64(row, 0)
    Machine.store64(row, 0, word | FSTRING_PIN)
    Machine.value(word & -2)
  end

  # The first row that `zr_mark_roots` reads. A minor collection starts
  # with the marks of the Strings before `young`. A major one starts with
  # no marks, and so does the check of a minor one (`zr_verify_minor`).
  #: () -> word
  def zr_fstrings_unmarked
    h = zr_heap()
    Heap[h].minors == 0 || Heap[h].verifying != 0 ? 0 : FStrings[zr_fstrings()].young
  end

  # Marks the pinned Strings from row `i` on.
  #: (word) -> void
  def zr_mark_fstrings(i)
    t = zr_fstrings()
    rows = FStrings[t].rows
    while i < FStrings[t].len
      word = Machine.load64(rows + (i * 8), 0)
      if (word & FSTRING_PIN) != 0
        zr_mark(Machine.value(word & -2))
      end
      i += 1
    end
  end

  # Runs after marking: takes out the Strings that this collection frees.
  # `young` then goes to the first String that a later minor collection
  # can free.
  #: (bool) -> void
  def zr_fstrings_prune(major)
    t = zr_fstrings()
    rows = FStrings[t].rows
    len = FStrings[t].len
    i = major ? 0 : FStrings[t].young
    while i < len
      word = Machine.load64(rows + (i * 8), 0)
      if word != 0 && !zr_marked_p(Machine.value(word & -2))
        Machine.store64(rows + (i * 8), 0, 0)
        FStrings[t].live = FStrings[t].live - 1
      end
      i += 1
    end
    i = FStrings[t].young
    while i < len
      word = Machine.load64(rows + (i * 8), 0)
      if word != 0 && !zr_aged_p(Machine.value(word & -2))
        break
      end
      i += 1
    end
    FStrings[t].young = i
    if major && len > FSTRING_BINS && FStrings[t].live * 4 < FStrings[t].cap
      zr_fstrings_rebuild()
    end
  end
end
