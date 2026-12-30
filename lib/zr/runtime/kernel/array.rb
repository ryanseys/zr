module Zr::Kern
  # Arrays: a length, a capacity and a buffer of Values outside the arena.
  # `base` is the block from malloc. `ptr` is the first element, after the
  # gap that a shift from the front leaves. `capa` counts from `ptr`.
  class RArray < Layout
    attr_reader :basic #: RBasic
    attr_accessor :len #: word
    attr_accessor :capa #: word
    attr_accessor :ptr #: ptr
    attr_accessor :base #: ptr
  end

  G_ARRAY = 25
  G_INDEX_ERROR = 26
  # CRuby's ARY_MAX_SIZE: the maximum number of elements in an Array,
  # LONG_MAX divided by the size of a Value.
  ARY_MAX_SIZE = 1152921504606846975

  # Returns the limit, for the core code that checks `*` and `fill`
  # against it.
  #: () -> value
  def zr_ary_max_size
    zr_fix(ARY_MAX_SIZE)
  end

  # An embedded Array (FL_EMBED, which String also uses) keeps its
  # elements in its own cell, after the header, as many as the cell has
  # space for. A longer Array keeps them in a malloc'd block, `base`.
  # After a shift, `ptr` can point inside that block. In both cases `ptr`
  # points to the elements and `capa` counts the space from there, so a
  # reader does not need to check which case applies.
  #: (value) -> bool
  def zr_ary_embedded_p(a)
    (RBasic[a].flags & FL_EMBED) != 0
  end

  # The number of elements that the cell of `a` can contain: 2 in a
  # 64-byte cell, 10 in 128, 26 in 256.
  #: (value) -> word
  def zr_ary_embed_capa(a)
    (zr_cell_bytes(a) - RArray.size) / 8
  end

  # The cell size for an Array of `capa` elements: a cell that contains
  # them all, else the smallest cell, with the elements in a malloc'd block.
  #: (word) -> word
  def zr_ary_cell_bytes(capa)
    bytes = RArray.size + (capa * 8)
    bytes <= CELL_MAX ? bytes : RArray.size
  end

  # An Array of the spread stack that a continuation goes back to. The
  # frames that it saved can have the address of the elements, so they
  # stay as they are (zr_cont_spread_save). A bit of the Array type only.
  FL_ARY_KEPT = 1 << 17

  # Makes space for `capa` elements in `a`, which has no old elements:
  # the tail of its own cell when they fit, else a malloc'd block.
  #: (value, word) -> void
  def zr_ary_buf_new(a, capa)
    if capa <= zr_ary_embed_capa(a)
      buf = Machine.ptr(a) + RArray.size
      capa = zr_ary_embed_capa(a)
      RBasic[a].flags = RBasic[a].flags | FL_EMBED
    else
      buf = zr_xmalloc(capa * 8)
      RBasic[a].flags = RBasic[a].flags & FL_EMBED_CLEAR
      zr_own(a)
    end
    RArray[a].ptr = buf
    RArray[a].base = buf
    RArray[a].len = 0
    RArray[a].capa = capa
  end

  # Frees the buffer when it is a malloc'd block. An embedded buffer is
  # part of the cell and goes with it.
  #: (value) -> void
  def zr_ary_buf_free(a)
    if !zr_ary_embedded_p(a)
      zr_sized_xfree(RArray[a].base, zr_ary_buf_bytes(a))
    end
  end

  # The byte size of the buffer of `a`, which starts at `base`: its
  # capacity in words, plus the front gap that shifts left before `ptr`.
  # A shift moves `ptr` up and subtracts the same count from `capa`, so
  # the sum is always the size that was allocated.
  #: (value) -> word
  def zr_ary_buf_bytes(a)
    (RArray[a].capa * 8) + (RArray[a].ptr - RArray[a].base)
  end

  #: (word) -> value
  def zr_ary_new(capa)
    a = zr_alloc(T_ARRAY, zr_global(G_ARRAY), zr_ary_cell_bytes(capa))
    zr_ary_buf_new(a, capa)
    a
  end

  # An Array of the runtime's own, which no program sees
  # (rb_ary_hidden_new).
  #: (word) -> value
  def zr_ary_hidden_new(capa)
    zr_conceal(zr_ary_new(capa))
  end

  # zr_ary_new for as many elements as the program has: undef when memory
  # has no room for them.
  #: (word) -> value
  def zr_ary_made(n)
    zr_memory_made_p(n * 8) ? zr_ary_new(n) : zr_no_memory()
  end

  # rb_ary_new_capa for the core library: an empty Array with room for
  # `n` elements, a count that the core checked against zr_ary_max_size.
  #: (value) -> value
  def zr_ary_new_m(n)
    zr_ary_made(zr_fix2long(n))
  end

  # Returns the length as a fixnum, for core code that must not dispatch.
  #: (value) -> value
  def zr_ary_len_m(a)
    zr_fix(RArray[a].len)
  end

  # Returns the element at `i`, for the same reason.
  #: (value, value) -> value
  def zr_ary_at_m(a, i)
    zr_ary_at(a, zr_fix2long(i))
  end

  #: (value) -> void
  def zr_mark_ary(a)
    n = RArray[a].len
    i = 0
    while i < n
      zr_mark(Machine.value(Machine.load64(RArray[a].ptr + (i * 8), 0)))
      i += 1
    end
  end

  # The element at `i`, which each call site reads itself when `i` is in
  # range (`Passes::Inline`).
  #: (value, word) -> value
  def zr_ary_at(a, i)
    if Machine.ptr(i) < Machine.ptr(RArray[a].len)
      return Machine.value(Machine.load64(RArray[a].ptr + (i * 8), 0))
    end
    zr_ary_from_end(a, i)
  end

  # The element at an index that is not from 0 to the length: one from the
  # end, or nil.
  #: (value, word) -> value
  def zr_ary_from_end(a, i)
    if i < 0
      i += RArray[a].len
      if i >= 0
        return Machine.value(Machine.load64(RArray[a].ptr + (i * 8), 0))
      end
    end
    Machine.value(QNIL)
  end

  #: (value, word) -> void
  def zr_ary_reserve(a, n)
    if n > RArray[a].capa
      zr_ary_grow(a, n)
    end
  end
  # Most pushes fit, so the test is in the writer's code.
  inline :zr_ary_reserve

  # The capacity that a buffer of `a` gets when it grows for `n` elements:
  # double, up to CRuby's limit, so the byte count cannot overflow.
  #: (value, word) -> word
  def zr_ary_grown_capa(a, n)
    capa = RArray[a].capa * 2
    capa < n || capa > ARY_MAX_SIZE ? n : capa
  end

  # zr_ary_reserve for a caller that can raise. When memory has no room
  # for the larger buffer, it changes nothing and returns false, and the
  # caller returns zr_no_memory().
  #: (value, word) -> bool
  def zr_ary_room_p(a, n)
    n <= RArray[a].capa || zr_ary_grow_p(a, n)
  end
  inline :zr_ary_room_p

  #: (value, word) -> bool
  def zr_ary_grow_p(a, n)
    if !zr_memory_p(zr_ary_grown_capa(a, n) * 8)
      return false
    end
    zr_ary_grow(a, n)
    true
  end
  slow :zr_ary_grow_p

  #: (value, word) -> void
  def zr_ary_grow(a, n)
    len = RArray[a].len
    gap = (RArray[a].ptr - RArray[a].base) / 8
    # If the front gap is at least as long as the array and closing it
    # gives enough space, move the elements back to the start of the
    # block. The copy costs no more than the shifts that made the gap,
    # so a queue stays linear.
    if gap >= len && n <= RArray[a].capa + gap
      zr_memmove(RArray[a].base, RArray[a].ptr, len * 8)
      RArray[a].ptr = RArray[a].base
      RArray[a].capa = RArray[a].capa + gap
      return
    end
    capa = zr_ary_grown_capa(a, n)
    if gap != 0 || (RBasic[a].flags & (FL_EMBED | FL_ARY_KEPT)) != 0
      p = zr_xmalloc(capa * 8)
      zr_memcpy(p, RArray[a].ptr, len * 8)
      if (RBasic[a].flags & FL_ARY_KEPT) == 0
        zr_ary_buf_free(a)
      end
    else
      p = zr_sized_xrealloc(RArray[a].base, zr_ary_buf_bytes(a), capa * 8)
    end
    RArray[a].ptr = p
    RArray[a].base = p
    RArray[a].capa = capa
    RBasic[a].flags = RBasic[a].flags & FL_EMBED_CLEAR
    zr_own(a)
  end
  slow :zr_ary_grow

  # Writes `v` after the `n` elements of `a`, whose buffer has room.
  #: (value, word, value) -> void
  def zr_ary_put(a, n, v)
    Machine.store64(RArray[a].ptr + (n * 8), 0, Machine.word(v))
    RArray[a].len = n + 1
    zr_write_barrier(a, v)
  end
  inline :zr_ary_put

  #: (value, value) -> void
  def zr_ary_push(a, v)
    n = RArray[a].len
    zr_ary_reserve(a, n + 1)
    zr_ary_put(a, n, v)
  end

  # zr_ary_push for code that can raise: nil, or undef when memory has no
  # room for one element more.
  #: (value, value) -> value
  def zr_ary_pushed(a, v)
    n = RArray[a].len
    if n >= RArray[a].capa
      return zr_ary_push_full_p(a, v) ? Machine.value(QNIL) : zr_no_memory()
    end
    zr_ary_put(a, n, v)
    Machine.value(QNIL)
  end

  # Pushes `v` onto `a`, whose buffer is full. False, and nothing pushed,
  # when memory has no room for a larger one.
  #: (value, value) -> bool
  def zr_ary_push_full_p(a, v)
    n = RArray[a].len
    if !zr_memory_p(zr_ary_grown_capa(a, n + 1) * 8)
      return false
    end
    zr_ary_grow(a, n + 1)
    zr_ary_put(a, n, v)
    true
  end
  slow :zr_ary_push_full_p

  #: (value, value) -> void
  def zr_ary_unshift(a, v)
    n = RArray[a].len
    zr_ary_reserve(a, n + 1)
    zr_memmove(RArray[a].ptr + 8, RArray[a].ptr, n * 8)
    Machine.store64(RArray[a].ptr, 0, Machine.word(v))
    RArray[a].len = n + 1
    zr_write_barrier(a, v)
  end

  # `a[i] = v`, filling with nil past the end.
  #: (value, word, value) -> value
  def zr_ary_store(a, i, v)
    n = RArray[a].len
    if i < 0
      i += n
      if i < 0
        b = Machine.slot(Buf.size)
        zr_buf_init(b)
        zr_buf_push(b, Machine.bytes("index "), 6)
        zr_buf_long(b, i - n)
        zr_buf_push(b, Machine.bytes(" too small for array; minimum: "), 31)
        zr_buf_long(b, 0 - n)
        return zr_raise_buf(zr_global(G_INDEX_ERROR), b)
      end
    elsif i >= ARY_MAX_SIZE
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("index "), 6)
      zr_buf_long(b, i)
      zr_buf_push(b, Machine.bytes(" too big"), 8)
      return zr_raise_buf(zr_global(G_INDEX_ERROR), b)
    end
    if i >= n
      if !zr_ary_room_p(a, i + 1)
        return zr_no_memory()
      end
      j = n
      while j < i
        Machine.store64(RArray[a].ptr + (j * 8), 0, QNIL)
        j += 1
      end
      RArray[a].len = i + 1
    end
    Machine.store64(RArray[a].ptr + (i * 8), 0, Machine.word(v))
    zr_write_barrier(a, v)
    v
  end

  # An Array of the `argc` Values at `argv`, or undef when memory has no
  # room for them.
  #: (word, ptr) -> value
  def zr_ary_of(argc, argv)
    if !zr_memory_made_p(argc * 8)
      return zr_no_memory()
    end
    a = zr_ary_new(argc)
    zr_copy_words(RArray[a].ptr, argv, argc)
    RArray[a].len = argc
    zr_write_barrier_all(a)
    a
  end

  # rb_assoc_new: `[a, b]`.
  #: (value, value) -> value
  def zr_assoc_new(a, b)
    pair = zr_ary_new(2)
    to = RArray[pair].ptr
    Machine.store64(to, 0, Machine.word(a))
    Machine.store64(to, 8, Machine.word(b))
    RArray[pair].len = 2
    pair
  end

  G_EMPTY_REST = 76

  # A def's `*rest` that its body only spreads (`Hir::Escape.spread_only?`):
  # with no argument, the one frozen empty Array, which the def never
  # shows; else a new Array of the `argc` Values at `argv`.
  #: (word, ptr) -> value
  def zr_rest_of(argc, argv)
    if argc == 0
      return zr_global(G_EMPTY_REST)
    end
    zr_ary_of(argc, argv)
  end

  # `(a..b).to_a` for two fixnums. It fills the Array here, not with one
  # yield for each element through Enumerable.
  #: (value, value, value) -> value
  def zr_fixnum_range_ary(low, high, excl)
    a = zr_fix2long(low)
    b = zr_fix2long(high)
    if excl != QFALSE && excl != QNIL
      b -= 1
    end
    n = b >= a ? b - a + 1 : 0
    if n > ARY_MAX_SIZE
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("array size too big"), 18)
    end
    if !zr_memory_made_p(n * 8)
      return zr_no_memory()
    end
    out = zr_ary_new(n)
    p = RArray[out].ptr
    i = 0
    while i < n
      Machine.store64(p + (i * 8), 0, Machine.word(zr_fix(a + i)))
      i += 1
    end
    RArray[out].len = n
    out
  end

  # Returns the Array for a splat: nil gives no elements, an Array gives
  # itself, an object with `to_a` gives its result, and all other values
  # give one element. A `to_a` that returns nil converts nothing, so the
  # object is the one element (rb_check_to_array).
  #: (value) -> value
  def zr_splat_to_a(v)
    if v == QNIL
      return zr_ary_new(0)
    end
    if zr_cell_p(v, T_ARRAY)
      return v
    end
    r = zr_check_call(v, zr_sym(Machine.id(:to_a)))
    return r if r == QUNDEF
    if r == QNIL
      a = zr_ary_new(1)
      zr_ary_push(a, v)
      return a
    end
    if !zr_cell_p(r, T_ARRAY)
      return zr_raise_gives(v, Machine.bytes("Array"), 5, Machine.bytes("#to_a gives "), 12, r)
    end
    r
  end

  # Adds the elements of the splat `*v` to the Array `a`. `*nil` adds
  # nothing and makes no Array (splatarray).
  #: (value, value) -> value
  def zr_ary_splat(a, v)
    if v == QNIL
      return a
    end
    v = zr_splat_to_a(v)
    return v if v == QUNDEF
    if !zr_ary_room_p(a, RArray[a].len + RArray[v].len)
      return zr_no_memory()
    end
    zr_ary_push_words(a, RArray[v].ptr, RArray[v].len)
    a
  end

  # Pushes the `n` Values at `p` onto `a`. They are not in `a`. None when
  # `n` is below zero, as for a forwarding def that got too few arguments.
  #: (value, ptr, word) -> void
  def zr_ary_push_words(a, p, n)
    return if n <= 0
    m = RArray[a].len
    zr_ary_reserve(a, m + n)
    zr_copy_words(RArray[a].ptr + (m * 8), p, n)
    RArray[a].len = m + n
    zr_write_barrier_all(a)
  end

  # ary_append: pushes the elements of `b`, which can be `a` itself, onto
  # `a`. An empty `b` changes nothing, so then `a` can be frozen.
  #: (value, value) -> value
  def zr_ary_append(a, b)
    n = RArray[b].len
    if n == 0
      return a
    end
    if (RBasic[a].flags & FL_FREEZE) != 0
      return zr_frozen_error(a)
    end
    if !zr_ary_room_p(a, RArray[a].len + n)
      return zr_no_memory()
    end
    zr_ary_push_words(a, RArray[b].ptr, n)
    a
  end

  # `a + b`.
  #: (value, value) -> value
  def zr_ary_plus(a, b)
    n = RArray[a].len
    m = RArray[b].len
    if !zr_memory_made_p((n + m) * 8)
      return zr_no_memory()
    end
    sum = zr_ary_new(n + m)
    zr_copy_words(RArray[sum].ptr, RArray[a].ptr, n)
    zr_copy_words(RArray[sum].ptr + (n * 8), RArray[b].ptr, m)
    RArray[sum].len = n + m
    zr_write_barrier_all(sum)
    sum
  end

  # A new Array of the elements of `a`, whatever class `a` has.
  #: (value) -> value
  def zr_ary_copy(a)
    zr_ary_of(RArray[a].len, RArray[a].ptr)
  end

  # The row `i` of `a.zip(*columns)`: the element of `a` and that of each
  # Array in `columns`, or nil where one is too short. undef when the rows
  # filled the memory: zip has no safe point.
  #: (value, value, value) -> value
  def zr_ary_zip_row(a, columns, index)
    return Machine.value(QUNDEF) if zr_memory_due() == QUNDEF
    i = zr_fix2long(index)
    n = RArray[columns].len
    row = zr_ary_new(n + 1)
    to = RArray[row].ptr
    Machine.store64(to, 0, Machine.word(zr_ary_at(a, i)))
    j = 0
    while j < n
      to += 8
      Machine.store64(to, 0, Machine.word(zr_ary_at(zr_ary_at(columns, j), i)))
      j += 1
    end
    RArray[row].len = n + 1
    zr_write_barrier_all(row)
    row
  end

  # The task's spread stack: Arrays that a call with a splat stages its
  # arguments in, so that the call makes no Array of its own, as CRuby's
  # VM spreads them on its stack. A call takes the Array at the top and
  # gives back all from its mark when it returns; a rescue or a catch
  # gives back what the calls that its unwind left took. The callee
  # reads the arguments in place and copies what it keeps (a rest).
  # The marks are Fixnums, so that a record slot can keep one.
  #: () -> value
  def zr_spread_mark
    zr_fix(Task[zr_task()].spread_top)
  end

  #: () -> value
  def zr_spread_take
    t = zr_task()
    list = Task[t].spread
    if list == QNIL
      list = zr_ary_hidden_new(4)
      Task[t].spread = list
    end
    i = Task[t].spread_top
    a = zr_ary_at(list, i)
    if a == QNIL
      a = zr_ary_hidden_new(8)
      zr_ary_store(list, i, a)
    end
    RArray[a].len = 0
    Task[t].spread_top = i + 1
    a
  end

  # Gives back the Arrays from `mark` up. One that a large splat grew
  # gives back its buffer, so the task keeps no large one. It does so in
  # place: the call's result is in no record slot yet (Sends#call), so
  # this must not allocate a cell, which could run the collector.
  #: (value) -> void
  def zr_spread_give(mark)
    t = zr_task()
    i = zr_fix2long(mark)
    while i < Task[t].spread_top
      list = Task[t].spread
      a = zr_ary_at(list, i)
      if (RBasic[a].flags & FL_ARY_KEPT) != 0
        Machine.store64(RArray[list].ptr + (i * 8), 0, QNIL)
      else
        RArray[a].len = 0
        if RArray[a].capa > 64
          zr_ary_buf_free(a)
          zr_ary_buf_new(a, 8)
        end
      end
      i += 1
    end
    if zr_fix2long(mark) < Task[t].spread_top
      Task[t].spread_top = zr_fix2long(mark)
    end
  end

  # An Array of the spread stack with the word `first` and the `argc`
  # Values at `argv`, for a call that has one argument more.
  #: (value, word, ptr) -> value
  def zr_spread_take_with(first, argc, argv)
    a = zr_spread_take()
    zr_ary_push(a, first)
    zr_ary_reserve(a, argc + 1)
    zr_copy_words(RArray[a].ptr + 8, argv, argc)
    RArray[a].len = argc + 1
    zr_write_barrier_all(a)
    a
  end

  # `Array#initialize`: nothing, `(size, fill = nil)`, `(size) { |i| }`
  # or `(array)`.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_initialize(recv, argc, argv, cref, blk)
    if argc > 2
      return zr_wrong_arity_range(argc, 0, 2)
    end
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    first = argc == 0 ? Machine.value(QNIL) : Machine.value(Machine.load64(argv, 0))
    # One argument that is an Array, or has to_ary, is copied, as
    # rb_check_array_type finds it. A size converts as NUM2LONG does.
    if argc == 1 && !zr_fixnum_p(first)
      given = zr_check_ary(first)
      return given if given == QUNDEF
      if given != QNIL
        return zr_ary_splice(recv, zr_fix(0), zr_fix(RArray[recv].len), given)
      end
    end
    RArray[recv].len = 0
    if argc == 0
      # rb_warning: under $VERBOSE, a block with no size is not used.
      if blk != QNIL && zr_gvar_get(Machine.id(:$VERBOSE)) == QTRUE
        r = zr_warn_here(Machine.bytes("given block not used"), 20)
        return r if r == QUNDEF
      end
      return recv
    end
    size = Machine.slot(8)
    r = zr_index_operand(first, size)
    return r if r == QUNDEF
    n = Machine.load64(size, 0)
    if n < 0
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("negative array size"), 19)
    end
    if n > ARY_MAX_SIZE
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("array size too big"), 18)
    end
    fill = argc == 2 ? Machine.value(Machine.load64(argv, 8)) : Machine.value(QNIL)
    if blk != QNIL && argc == 2
      r = zr_warn_here(Machine.bytes("block supersedes default value argument"), 39)
      return r if r == QUNDEF
    end
    # As in CRuby, the whole buffer comes first, before the block's first
    # call too.
    if !zr_memory_made_p(n * 8)
      return zr_no_memory()
    end
    zr_ary_reserve(recv, n)
    if blk == QNIL
      if n > 0
        zr_ary_push(recv, fill)
        zr_ary_repeat(recv, 0, n)
      end
      return recv
    end
    i = 0
    while i < n
      v = zr_yield1(blk, zr_fix(i))
      return v if v == QUNDEF
      zr_ary_push(recv, v)
      i += 1
    end
    recv
  end

  # Repeats the elements of `a` from `from` to its end until it has `n`
  # elements, which its buffer has room for: the words that are there,
  # then all of them again, so the copies number the log of `n`. The
  # write barrier of the elements covers each copy.
  #: (value, word, word) -> void
  def zr_ary_repeat(a, from, n)
    at = RArray[a].ptr + (from * 8)
    while RArray[a].len < n
      len = RArray[a].len - from
      left = n - RArray[a].len
      chunk = len <= left ? len : left
      zr_memcpy(at + (len * 8), at, chunk * 8)
      RArray[a].len = RArray[a].len + chunk
    end
  end

  # `ary * n` for `n` of at least 0, whose product with the length the
  # caller checked (rb_ary_times).
  #: (value, value) -> value
  def zr_ary_times(a, n)
    total = RArray[a].len * zr_fix2long(n)
    if !zr_memory_made_p(total * 8)
      return zr_no_memory()
    end
    out = zr_ary_new(total)
    if total > 0
      zr_memcpy(RArray[out].ptr, RArray[a].ptr, RArray[a].len * 8)
      RArray[out].len = RArray[a].len
      zr_ary_repeat(out, 0, total)
      zr_write_barrier_all(out)
    end
    out
  end

  # `ary.fill(v)` over `n` elements from `from`, of at least 0: the end
  # of the Array when they go past it.
  #: (value, value, value, value) -> value
  def zr_ary_fill_run(a, from, n, v)
    at = zr_fix2long(from)
    stop = at + zr_fix2long(n)
    if stop > RArray[a].len
      r = zr_ary_store(a, stop - 1, v)
      return r if r == QUNDEF
    end
    p = RArray[a].ptr
    while at < stop
      Machine.store64(p + (at * 8), 0, Machine.word(v))
      at += 1
    end
    zr_write_barrier(a, v)
    a
  end

  # Returns the index of `v` in `a`, compared by identity, or -1.
  #: (value, value) -> word
  def zr_ary_index_of(a, v)
    i = 0
    while i < RArray[a].len
      if zr_ary_at(a, i) == v
        return i
      end
      i += 1
    end
    0 - 1
  end

  #: (value, ptr) -> value
  def zr_index_operand(v, out)
    unless zr_fixnum_p(v)
      if zr_float_p(v)
        d = zr_float_value(v)
        t = Machine.trunc(d)
        if zr_nan_p(d) || zr_inf_p(d) || Machine.fabs(t) >= Machine.f64(4890909195324358656)
          return zr_core_send(v, Machine.id(:index_range_error), 0, 0)
        end
        Machine.store64(out, 0, Machine.to_int(t))
        return Machine.value(QNIL)
      end
      if zr_big_p(v)
        if zr_big_to_long(v, out)
          return Machine.value(QNIL)
        end
        return zr_raise_msg(zr_core_class(Machine.id(:RangeError)), Machine.bytes("bignum too big to convert into 'long'"), 37)
      end
      r = zr_to_int(v)
      return r if r == QUNDEF
      if zr_fixnum_p(r)
        Machine.store64(out, 0, zr_fix2long(r))
        return Machine.value(QNIL)
      end
      if zr_big_to_long(r, out)
        return Machine.value(QNIL)
      end
      return zr_raise_msg(zr_core_class(Machine.id(:RangeError)), Machine.bytes("bignum too big to convert into 'long'"), 37)
    end
    Machine.store64(out, 0, zr_fix2long(v))
    Machine.value(QNIL)
  end

  # CRuby's rb_to_int for a value that is not an Integer or a Float: the
  # Integer that its to_int returns, else CRuby's TypeError.
  #: (value) -> value
  def zr_to_int(v)
    out = Machine.slot(8)
    converted = zr_special_p(v) ? Machine.value(QFALSE) : zr_convert_call(v, Machine.id(:to_int), out)
    return converted if converted == QUNDEF
    if converted == QTRUE
      r = Machine.value(Machine.load64(out, 0))
      return r if zr_integer_p(r)
      return zr_raise_gives(v, Machine.bytes("Integer"), 7, Machine.bytes("#to_int gives "), 14, r)
    end
    zr_raise_no_conversion(v, Machine.bytes("Integer"), 7)
  end

  # `a[beg, len]`: a new Array of the elements from `beg`, or nil after
  # the end. A start at the end returns an empty Array.
  #: (value, word, word) -> value
  def zr_ary_subseq(a, beg, len)
    n = RArray[a].len
    if beg > n || beg < 0 || len < 0
      return Machine.value(QNIL)
    end
    if len > n - beg
      len = n - beg
    end
    zr_ary_of(len, RArray[a].ptr + (beg * 8))
  end

  # Converts a Range to a start and a length for `n` elements, into `out`.
  # Returns false when the start is out of range.
  #: (value, word, ptr) -> value
  def zr_range_beg_len(range, n, out)
    r = zr_range_ends(range, n, out)
    r == QTRUE && Machine.load64(out, 0) > n ? Machine.value(QFALSE) : r
  end

  # The same when both ends are fixnums that count from the start, for which
  # no length matters. Returns false for any other Range.
  #: (value, ptr) -> bool
  def zr_range_up_p(range, out)
    low = Machine.word(zr_range_begin(range))
    high = Machine.word(zr_range_end(range))
    if (low & high & 1) == 0 || (low | high) < 0
      return false
    end
    count = (high >> 1) - (low >> 1)
    if zr_range_excl(range) != QTRUE
      count += 1
    end
    Machine.store64(out, 0, low >> 1)
    Machine.store64(out, 8, count > 0 ? count : 0)
    true
  end

  # zr_range_beg_len for a Range that can begin after the last element. False
  # is only a start before the first one.
  #: (value, word, ptr) -> value
  def zr_range_ends(range, n, out)
    if zr_range_up_p(range, out)
      return Machine.value(QTRUE)
    end
    low = zr_range_begin(range)
    high = zr_range_end(range)
    slot = Machine.slot(8)
    if low == QNIL
      beg = 0
    else
      r = zr_index_operand(low, slot)
      return r if r == QUNDEF
      beg = Machine.load64(slot, 0)
    end
    if high == QNIL
      stop = n
    else
      r = zr_index_operand(high, slot)
      return r if r == QUNDEF
      stop = Machine.load64(slot, 0)
    end
    if beg < 0
      beg += n
      if beg < 0
        return Machine.value(QFALSE)
      end
    end
    if stop < 0
      stop += n
    end
    # The largest end has no next one, so it stays as it is.
    if high != QNIL && zr_range_excl(range) != QTRUE && stop != 0x7fff_ffff_ffff_ffff
      stop += 1
    end
    Machine.store64(out, 0, beg)
    Machine.store64(out, 8, stop > beg ? stop - beg : 0)
    Machine.value(QTRUE)
  end

  # `a.values_at(*indexes)` (rb_ary_values_at).
  #: (value, value) -> value
  def zr_ary_values_at_m(a, indexes)
    n = RArray[a].len
    out = zr_ary_new(RArray[indexes].len)
    slot = Machine.slot(8)
    i = 0
    while i < RArray[indexes].len
      index = zr_ary_at(indexes, i)
      if zr_fixnum_p(index)
        zr_ary_push(out, zr_ary_at(a, zr_fix2long(index)))
      else
        r = zr_ary_put_range(out, a, index, n)
        if r == QNIL
          r = zr_index_operand(index, slot)
          zr_ary_push(out, zr_ary_at(a, Machine.load64(slot, 0))) unless r == QUNDEF
        end
        return r if r == QUNDEF
      end
      i += 1
    end
    out
  end

  # Appends the elements of `a` that a Range names among `n` of them to `out`,
  # and nil for each place past the end (append_values_at_single). Returns
  # true, nil for an `index` that is no Range, or undef after an error.
  #: (value, value, value, word) -> value
  def zr_ary_put_range(out, a, index, n)
    range = zr_range_operand(index)
    if range == QUNDEF || range == QNIL
      return range
    end
    span = Machine.slot(16)
    r = zr_range_ends(range, n, span)
    return r if r == QUNDEF
    if r == QFALSE
      return zr_out_of_range(index)
    end
    beg = Machine.load64(span, 0)
    count = Machine.load64(span, 8)
    # A to_int can change `a`.
    rest = RArray[a].len - beg
    size = RArray[out].len
    if count > 0 && rest > 0
      there = count < rest ? count : rest
      if !zr_ary_room_p(out, size + there)
        return zr_no_memory()
      end
      zr_ary_push_words(out, RArray[a].ptr + (beg * 8), there)
    end
    if count > 0 && count > rest
      r = zr_ary_store(out, Machine.add_wrap(size, count - 1), Machine.value(QNIL))
      return r if r == QUNDEF
    end
    Machine.value(QTRUE)
  end

  #: (value, value, value) -> value
  def zr_ary_put_range_m(out, a, index)
    zr_ary_put_range(out, a, index, RArray[a].len)
  end

  # zr_range_beg_len for the core: the start and the length, or nil when
  # the start is out of range.
  #: (value, value) -> value
  def zr_range_beg_len_m(range, n)
    out = Machine.slot(16)
    r = zr_range_beg_len(range, zr_fix2long(n), out)
    return r if r == QUNDEF
    return Machine.value(QNIL) if r == QFALSE
    a = zr_ary_new(2)
    zr_ary_push(a, zr_int_from_word(Machine.load64(out, 0)))
    zr_ary_push(a, zr_int_from_word(Machine.load64(out, 8)))
    a
  end

  # `a[i]`, `a[beg, len]` and `a[range]`.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_aref(recv, argc, argv, cref, blk)
    if argc == 0
      return zr_wrong_arity_range(0, 1, 2)
    end
    first = Machine.value(Machine.load64(argv, 0))
    if argc == 1 && zr_fixnum_p(first)
      return zr_ary_at(recv, zr_fix2long(first))
    end
    out = Machine.slot(16)
    if argc == 2
      r = zr_index_operand(first, out)
      return r if r == QUNDEF
      r = zr_index_operand(Machine.value(Machine.load64(argv, 8)), out + 8)
      return r if r == QUNDEF
      beg = Machine.load64(out, 0)
      if beg < 0
        beg += RArray[recv].len
      end
      return zr_ary_subseq(recv, beg, Machine.load64(out, 8))
    end
    if argc != 1
      return zr_wrong_arity_range(argc, 1, 2)
    end
    # A Range subclass slices as a Range, as rb_range_beg_len reads it.
    if !zr_special_p(first) && zr_is_a(first, zr_global(G_RANGE))
      r = zr_range_beg_len(first, RArray[recv].len, out)
      return r if r == QUNDEF
      if r == QFALSE
        return Machine.value(QNIL)
      end
      # The ends' to_int can shrink the Array: a start past its new end is
      # an empty slice (rb_ary_aref1, [Bug #22325]).
      if Machine.load64(out, 0) > RArray[recv].len
        return zr_ary_new(0)
      end
      return zr_ary_subseq(recv, Machine.load64(out, 0), Machine.load64(out, 8))
    end
    # An ArithmeticSequence slices with its stride.
    if !zr_special_p(first) && !zr_float_p(first)
      if zr_is_a(first, zr_core_const(zr_core_class(Machine.id(:Enumerator)), Machine.id(:ArithmeticSequence)))
        return zr_core_send(recv, Machine.id(:stride_slice), 1, argv)
      end
    end
    # Any object that answers begin, end and exclude_end? slices as a
    # Range of them.
    if !zr_special_p(first) && !zr_float_p(first)
      duck = zr_range_duck(first)
      return duck if duck == QUNDEF
      if duck != QNIL
        Machine.store64(argv, 0, Machine.word(duck))
        return zr_ary_aref(recv, 1, argv, cref, blk)
      end
    end
    r = zr_index_operand(first, out)
    return r if r == QUNDEF
    zr_ary_at(recv, Machine.load64(out, 0))
  end

  # `a[x]` and `a[beg, len]` for the core: the result of Array#[], never
  # through a `[]` that a subclass defines, as the C calls rb_ary_aref1
  # and rb_ary_subseq do.
  #: (value, value) -> value
  def zr_ary_aref1_m(a, x)
    if zr_fixnum_p(x)
      return zr_ary_at(a, zr_fix2long(x))
    end
    zr_ary_aref_by(a, x)
  end

  # `a[x]` for an `x` that is no Fixnum: a Range, or what `to_int` takes.
  #: (value, value) -> value
  def zr_ary_aref_by(a, x)
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(x))
    zr_ary_aref(a, 1, slot, Machine.value(QNIL), Machine.value(QNIL))
  end

  #: (value, value, value) -> value
  def zr_ary_aref2_m(a, beg, len)
    slot = Machine.slot(16)
    Machine.store64(slot, 0, Machine.word(beg))
    Machine.store64(slot, 8, Machine.word(len))
    zr_ary_aref(a, 2, slot, Machine.value(QNIL), Machine.value(QNIL))
  end

  # `a[i] = v` for one index.
  #: (value, value, value) -> value
  def zr_ary_aset_at(recv, index, v)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    out = Machine.slot(8)
    r = zr_index_operand(index, out)
    return r if r == QUNDEF
    zr_ary_store(recv, Machine.load64(out, 0), v)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_push_m(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if !zr_ary_room_p(recv, RArray[recv].len + argc)
      return zr_no_memory()
    end
    zr_ary_push_words(recv, argv, argc)
    recv
  end

  # The stack operations of Array: `pop`, `shift` and `unshift` (`first`
  # and `last` are Ruby, in lib/zr/runtime/core/array.rb). This code reads the
  # count of `pop(n)` and `shift(n)` (zr_ary_count), so a call with no
  # count is only a few loads. A shift does not move the elements. It
  # moves `ptr` past the first element. An unshift uses that gap again,
  # and zr_ary_reserve closes it.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_pop(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if argc == 0
      n = RArray[recv].len
      if n == 0
        return Machine.value(QNIL)
      end
      RArray[recv].len = n - 1
      return Machine.value(Machine.load64(RArray[recv].ptr + ((n - 1) * 8), 0))
    end
    out = Machine.slot(8)
    r = zr_ary_count(recv, argc, argv, out)
    return r if r == QUNDEF
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    k = Machine.load64(out, 0)
    left = RArray[recv].len - k
    taken = zr_ary_of(k, RArray[recv].ptr + (left * 8))
    return taken if taken == QUNDEF
    RArray[recv].len = left
    taken
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_shift(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if argc == 0
      if RArray[recv].len == 0
        return Machine.value(QNIL)
      end
      v = Machine.value(Machine.load64(RArray[recv].ptr, 0))
      zr_ary_drop_front(recv, 1)
      return v
    end
    out = Machine.slot(8)
    r = zr_ary_count(recv, argc, argv, out)
    return r if r == QUNDEF
    k = Machine.load64(out, 0)
    if k > 0 && zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    taken = zr_ary_of(k, RArray[recv].ptr)
    return taken if taken == QUNDEF
    zr_ary_drop_front(recv, k)
    taken
  end

  # `reverse!` in place, and the reversed copy that `reverse` and
  # `reverse_each` use.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_reverse_bang(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    p = RArray[recv].ptr
    i = 0
    j = RArray[recv].len - 1
    while i < j
      v = Machine.load64(p + (i * 8), 0)
      Machine.store64(p + (i * 8), 0, Machine.load64(p + (j * 8), 0))
      Machine.store64(p + (j * 8), 0, v)
      i += 1
      j -= 1
    end
    recv
  end

  #: (value) -> value
  def zr_ary_reversed(a)
    n = RArray[a].len
    out = zr_ary_made(n)
    return out if out == QUNDEF
    p = RArray[a].ptr
    q = RArray[out].ptr
    i = 0
    while i < n
      Machine.store64(q + (i * 8), 0, Machine.load64(p + ((n - 1 - i) * 8), 0))
      i += 1
    end
    RArray[out].len = n
    out
  end

  #: (value, word) -> void
  def zr_ary_drop_front(a, k)
    RArray[a].ptr = RArray[a].ptr + (k * 8)
    RArray[a].capa = RArray[a].capa - k
    RArray[a].len = RArray[a].len - k
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_unshift_m(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if argc == 0
      return recv
    end
    n = RArray[recv].len
    if argc <= (RArray[recv].ptr - RArray[recv].base) / 8
      RArray[recv].ptr = RArray[recv].ptr - (argc * 8)
      RArray[recv].capa = RArray[recv].capa + argc
    else
      if !zr_ary_room_p(recv, n + argc)
        return zr_no_memory()
      end
      zr_memmove(RArray[recv].ptr + (argc * 8), RArray[recv].ptr, n * 8)
    end
    zr_memcpy(RArray[recv].ptr, argv, argc * 8)
    zr_write_barrier_all(recv)
    RArray[recv].len = n + argc
    recv
  end

  # Writes the count for `pop(n)` and `shift(n)` into `out`, limited to the
  # elements that `recv` has after the conversion of `n`, whose `to_int` can
  # take some away.
  #: (value, word, ptr, ptr) -> value
  def zr_ary_count(recv, argc, argv, out)
    if argc != 1
      return zr_wrong_arity_range(argc, 0, 1)
    end
    r = zr_index_operand(Machine.value(Machine.load64(argv, 0)), out)
    return r if r == QUNDEF
    k = Machine.load64(out, 0)
    if k < 0
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("negative array size"), 19)
    end
    if k > RArray[recv].len
      Machine.store64(out, 0, RArray[recv].len)
    end
    Machine.value(QNIL)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_length(recv, argc, argv, cref, blk)
    zr_fix(RArray[recv].len)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_empty_p(recv, argc, argv, cref, blk)
    zr_bool(RArray[recv].len == 0)
  end

  # `[1, 2]`: the inspect of each element can run Ruby, so the code reads
  # the buffer again by index. The text gets the encoding of the first
  # element, and each later element is appended to it, as inspect_ary
  # does. The results of rb_inspect are always compatible, so no pair
  # causes an error.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_inspect(recv, argc, argv, cref, blk)
    if RArray[recv].len == 0
      return zr_usascii_str_new(Machine.bytes("[]"), 2)
    end
    if zr_guard_enter(recv, Machine.id(:inspect))
      return zr_usascii_str_new(Machine.bytes("[...]"), 5)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_byte(b, 91)
    index = ENC_USASCII
    ascii = true
    i = 0
    while i < RArray[recv].len
      if i > 0
        zr_buf_push(b, Machine.bytes(", "), 2)
      end
      s = zr_inspect(zr_ary_at(recv, i))
      if s == QUNDEF
        zr_buf_free(b)
        zr_guard_leave(recv, Machine.id(:inspect))
        return s
      end
      index = i == 0 ? zr_str_encoding_index(s) : zr_enc_append_str(index, ascii, Buf[b].len, s)
      ascii = ascii && zr_str_ascii_bytes_p(s)
      zr_buf_str(b, s)
      i += 1
    end
    zr_buf_byte(b, 93)
    zr_guard_leave(recv, Machine.id(:inspect))
    zr_str_set_index(zr_buf_take(b), index)
  end

  # `recv == other` for an `other` of another type: when `other` responds
  # to the conversion `conv` (to_ary for Array#==, to_hash for Hash#==),
  # `other == recv` decides, as rb_ary_equal and rb_hash_equal do. Else
  # false. rb_respond_to asks a respond_to? that the program defines, and
  # finds the method itself on any other object, a BasicObject too. `by` is
  # the method that compares: `==`, or `eql?` for Hash#eql?.
  #: (value, value, word, word) -> value
  def zr_eq_by_conversion(recv, other, conv, by)
    responds = zr_check_funcall(other, conv)
    return responds if responds == QUNDEF
    if responds == QFALSE
      return Machine.value(QFALSE)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(recv))
    r = zr_send(other, by, 1, slot)
    return r if r == QUNDEF
    zr_bool(r != QNIL && r != QFALSE)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_eq(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_special_p(other)
      return Machine.value(QFALSE)
    end
    if zr_type(other) != T_ARRAY
      return zr_eq_by_conversion(recv, other, Machine.id(:to_ary), Machine.id(:==))
    end
    if RArray[recv].len != RArray[other].len
      return Machine.value(QFALSE)
    end
    if recv == other
      return Machine.value(QTRUE)
    end
    # A comparison of the same two Arrays inside their own comparison is a
    # recursion, and it returns equal (rb_exec_recursive_paired). Only an
    # element that needs a call of its `==` can lead there, so the guard
    # starts at the first one.
    guarded = false
    r = Machine.value(QTRUE)
    i = 0
    while r == QTRUE && i < RArray[recv].len
      a = zr_ary_at(recv, i)
      b = zr_ary_at(other, i)
      r = zr_equal_leaf(a, b, Machine.id(:==))
      if r == QUNDEF
        if !guarded && zr_guard_enter_paired(recv, other, Machine.id(:==))
          return Machine.value(QTRUE)
        end
        guarded = true
        r = zr_equal_send(a, b, Machine.id(:==))
        # recursive_equal: the call can change either length.
        if r == QTRUE && RArray[recv].len != RArray[other].len
          r = Machine.value(QFALSE)
        end
      end
      i += 1
    end
    if guarded
      zr_guard_leave(recv, Machine.id(:==))
    end
    r
  end

  # `recv[i]` as CRuby's opt_aref instruction runs it. An Array or a Hash
  # with its original `[]` is read directly, with no frame for a backtrace.
  #: (value, word, word, ptr, word) -> value
  def zr_opt_aref(recv, mid, argc, argv, mode)
    if !zr_special_p(recv)
      k = RBasic[recv].klass
      if k == zr_global(G_ARRAY) && (Machine.gates & GATE_AREF) == 0
        return zr_ary_aref(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
      end
      if argc == 1 && k == zr_global(G_HASH) && (Machine.gates & GATE_HASH_AREF) == 0
        return zr_hash_aref(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
      end
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  # `recv.push(v)`, `recv.pop`, `recv.shift` and `recv.empty?` on an Array
  # with its original methods. These run the builtin body directly, with
  # no frame, as `<<` does. The builtin path (zr_builtin_fn) was a third
  # of the time of `bm_so_lists`, which uses these four on two lists.
  #: (value, word, word, ptr, word) -> value
  def zr_opt_push(recv, mid, argc, argv, mode)
    if argc == 1 && !zr_special_p(recv) && RBasic[recv].klass == zr_global(G_ARRAY) && (Machine.gates & GATE_PUSH) == 0
      return zr_ary_push_m(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  #: (value, word, word, ptr, word) -> value
  def zr_opt_pop(recv, mid, argc, argv, mode)
    if argc == 0 && !zr_special_p(recv) && RBasic[recv].klass == zr_global(G_ARRAY) && (Machine.gates & GATE_POP) == 0
      return zr_ary_pop(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  #: (value, word, word, ptr, word) -> value
  def zr_opt_shift(recv, mid, argc, argv, mode)
    if argc == 0 && !zr_special_p(recv) && RBasic[recv].klass == zr_global(G_ARRAY) && (Machine.gates & GATE_SHIFT) == 0
      return zr_ary_shift(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  #: (value, word, word, ptr, word) -> value
  def zr_opt_empty_p(recv, mid, argc, argv, mode)
    if argc == 0 && !zr_special_p(recv) && RBasic[recv].klass == zr_global(G_ARRAY) && (Machine.gates & GATE_EMPTY_P) == 0
      return zr_bool(RArray[recv].len == 0)
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  # `recv[k] = v`, the same way: an Array for an Integer index, a Hash for
  # all keys.
  #: (value, word, word, ptr, word) -> value
  def zr_opt_aset(recv, mid, argc, argv, mode)
    if argc == 2 && !zr_special_p(recv)
      k = RBasic[recv].klass
      if k == zr_global(G_ARRAY) && (Machine.gates & GATE_ASET) == 0 && zr_fixnum_p(Machine.value(Machine.load64(argv, 0)))
        return zr_ary_aset_at(recv, Machine.value(Machine.load64(argv, 0)), Machine.value(Machine.load64(argv, 8)))
      end
      if k == zr_global(G_HASH) && (Machine.gates & GATE_HASH_ASET) == 0
        return zr_hash_aset(recv, argc, argv, Machine.value(QNIL), Machine.value(QNIL))
      end
    end
    zr_dispatch(0, recv, mid, argc, argv, mode, Machine.value(QNIL))
  end

  # rb_check_array_type: `v` if it is an Array, else its `to_ary`, or nil
  # when it has none.
  #: (value) -> value
  def zr_check_ary(v)
    if zr_cell_p(v, T_ARRAY)
      return v
    end
    responds = zr_special_p(v) ? Machine.value(QFALSE) : zr_check_funcall(v, Machine.id(:to_ary))
    return responds if responds == QUNDEF
    if responds != QTRUE
      return Machine.value(QNIL)
    end
    a = zr_send(v, Machine.id(:to_ary), 0, 0)
    if a == QUNDEF || a == QNIL || (zr_cell_p(a, T_ARRAY))
      return a
    end
    zr_raise_gives(v, Machine.bytes("Array"), 5, Machine.bytes("#to_ary gives "), 14, a)
  end

  # Returns the Array for a multiple assignment: the value if it is an
  # Array, its `to_ary` if it has one, else an Array of the value.
  #: (value) -> value
  def zr_masgn_ary(v)
    given = zr_check_ary(v)
    if given != QNIL
      return given
    end
    a = zr_ary_new(1)
    zr_ary_push(a, v)
    a
  end

  # `a, *rest, b = ary`: the elements between the first `nlefts` and the
  # last `nrights`, or an empty Array.
  #: (value, word, word) -> value
  def zr_masgn_rest(ary, nlefts, nrights)
    n = RArray[ary].len - nlefts - nrights
    zr_ary_of(n < 0 ? 0 : n, RArray[ary].ptr + (nlefts * 8))
  end

  # The value of the `i`th of the `nrights` targets after a rest: from
  # the end when the Array is long enough, else immediately after the
  # `nlefts`.
  #: (value, word, word, word) -> value
  def zr_masgn_right(ary, nlefts, nrights, i)
    start = RArray[ary].len - nrights
    if start < nlefts
      start = nlefts
    end
    zr_ary_at(ary, start + i)
  end

  # `a[beg, len] = vals`, the one edit that all mutations use. It removes
  # the `len` elements from `beg` and puts the elements of `vals` in their
  # place. A start after the end first fills with nil.
  #: (value, value, value, value) -> value
  def zr_ary_splice(a, beg_v, len_v, vals)
    if zr_modify_frozen_p(a)
      return zr_frozen_error(a)
    end
    beg = zr_fix2long(beg_v)
    len = zr_fix2long(len_v)
    n = RArray[a].len
    if len < 0
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("negative length ("), 17)
      zr_buf_long(b, len)
      zr_buf_byte(b, 41)
      return zr_raise_buf(zr_global(G_INDEX_ERROR), b)
    end
    if beg < 0
      beg += n
      if beg < 0
        b = Machine.slot(Buf.size)
        zr_buf_init(b)
        zr_buf_push(b, Machine.bytes("index "), 6)
        zr_buf_long(b, beg - n)
        zr_buf_push(b, Machine.bytes(" too small for array; minimum: "), 31)
        zr_buf_long(b, 0 - n)
        return zr_raise_buf(zr_global(G_INDEX_ERROR), b)
      end
    end
    # The length of `vals` before the fill, which grows `vals` too when it
    # is `a` itself.
    m = RArray[vals].len
    if beg > n
      r = zr_ary_store(a, beg - 1, Machine.value(QNIL))
      return r if r == QUNDEF
      n = beg
    end
    if beg + len > n
      len = n - beg
    end
    # At the front, the elements do not move and `ptr` moves: a shift
    # leaves a gap, and an unshift that fits uses the gap again.
    if beg == 0 && m <= len
      RArray[a].ptr = RArray[a].ptr + ((len - m) * 8)
      RArray[a].capa = RArray[a].capa - (len - m)
      zr_memcpy(RArray[a].ptr, RArray[vals].ptr, m * 8)
      RArray[a].len = n - len + m
      zr_write_barrier_all(a)
      return a
    end
    if beg == 0 && (m - len) <= (RArray[a].ptr - RArray[a].base) / 8
      # `vals` can be `a` itself, so this reads its place before `ptr` moves.
      from = RArray[vals].ptr
      RArray[a].ptr = RArray[a].ptr - ((m - len) * 8)
      RArray[a].capa = RArray[a].capa + (m - len)
      zr_memmove(RArray[a].ptr, from, m * 8)
      RArray[a].len = n - len + m
      zr_write_barrier_all(a)
      return a
    end
    tail = n - beg - len
    if !zr_ary_room_p(a, n - len + m)
      return zr_no_memory()
    end
    p = RArray[a].ptr
    if m != len
      zr_memmove(p + ((beg + m) * 8), p + ((beg + len) * 8), tail * 8)
    end
    zr_memmove(p + (beg * 8), RArray[vals].ptr, m * 8)
    RArray[a].len = n - len + m
    zr_write_barrier_all(a)
    a
  end

  # Moves bytes between overlapping ranges, in the order that keeps them
  # correct.
  #: (ptr, ptr, word) -> void
  def zr_memmove(to, from, n)
    Libc.memmove(to, from, n)
  end

  #: (value, value) -> value
  def zr_ary_clear(a, unused)
    if zr_modify_frozen_p(a)
      return zr_frozen_error(a)
    end
    RArray[a].len = 0
    a
  end

  # Converts to an Integer index for the core, as NUM2LONG does: the
  # Integer, or its `to_int`, in the range of a signed 64-bit word. A
  # value past the fixnum range comes back as a bignum. Other values get
  # CRuby's TypeError or RangeError.
  #: (value) -> value
  def zr_index_operand_m(v)
    if zr_fixnum_p(v)
      return v
    end
    zr_index_converted(v)
  end

  # The same in the range of a C int, as NUM2INT converts. An undef result
  # comes with the error.
  #: (value) -> value
  def zr_int_operand_m(v)
    n = Machine.word(v) >> 1
    if zr_fixnum_p(v) && Machine.sword(Machine.i32(n)) == n
      return v
    end
    zr_int_converted(v)
  end

  # Any other operand of zr_int_operand_m: the core library converts it or
  # raises.
  #: (value) -> value
  def zr_int_converted(v)
    argv = Machine.slot(8)
    Machine.store64(argv, 0, Machine.word(v))
    zr_dispatch(0, zr_core_class(Machine.id(:Integer)), Machine.id(:int_operand), 1, argv, SEND_CORE, Machine.value(QNIL))
  end
  slow :zr_int_converted

  #: (value) -> value
  def zr_index_converted(v)
    out = Machine.slot(8)
    r = zr_index_operand(v, out)
    return r if r == QUNDEF
    zr_int_from_word(Machine.load64(out, 0))
  end
end
