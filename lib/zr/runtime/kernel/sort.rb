module Zr::Kern
  # Sorting: the merge sort of ruby's `Array#sort` (rb_ary_merge_sort), on
  # records of `stride` bytes whose first word is the Value to compare.
  #
  # The comparator runs Ruby. After a comparison raises, every later
  # comparison returns 0 and runs no Ruby. The sort finishes on its copy,
  # and the pending unwind continues after the sort.
  # `plain` means that Integer and String had the core's own `<=>` when the
  # sort started. Then two fixnums or two Strings compare with no send
  # (zr_sort_plain).
  class Sort < Layout
    attr_accessor :base #: ptr
    attr_accessor :stride #: word
    attr_accessor :blk #: value
    # 0, or how a comparison ended the sort: SORT_RAISED or SORT_REENTERED.
    attr_accessor :failed #: word
    attr_accessor :plain #: word
    # The Array that the sort's records are in, frozen while it runs.
    attr_accessor :owner #: value
    # The Array of Array#sort!, which a comparison must not freeze, or nil.
    attr_accessor :receiver #: value
  end

  SORT_RAISED = 1
  SORT_REENTERED = 2

  # Converts the result of `x <=> y` to -1, 0 or 1, as CRuby does. For an
  # Integer, it uses the sign. For other values, it tries `> 0`, then
  # `< 0`. nil fails.
  #: (value, value, value) -> value
  def zr_cmpint(r, x, y)
    if zr_fixnum_p(r)
      n = zr_fix2long(r)
      if n > 0
        return zr_fix(1)
      end
      if n < 0
        return zr_fix(0 - 1)
      end
      return zr_fix(0)
    end
    if r == QNIL
      return zr_cmperr(x, y)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, zr_fix(0))
    t = zr_send(r, Machine.id(:>), 1, slot)
    return t if t == QUNDEF
    if t != QNIL && t != QFALSE
      return zr_fix(1)
    end
    t = zr_send(r, Machine.id(:<), 1, slot)
    return t if t == QUNDEF
    if t != QNIL && t != QFALSE
      return zr_fix(0 - 1)
    end
    zr_fix(0)
  end

  # Raises `comparison of X with Y failed: comparator returned nil`, as
  # CRuby's rb_cmpint and ensure_cmp do when `<=>` or an operator gives nil.
  #: (value, value) -> value
  def zr_cmperr(x, y)
    zr_cmperr_reason(x, y, Machine.bytes("comparator returned nil"), 23)
  end

  # The same failure for rb_num_coerce_relop when the operand has no
  # coerce, or its coerce gives nil.
  #: (value, value) -> value
  def zr_cmperr_coerce(x, y)
    zr_cmperr_reason(x, y, Machine.bytes("coercion was not possible"), 25)
  end

  # The same failure for rb_num_compare_with_zero when `x` has no such
  # operator.
  #: (value, value) -> value
  def zr_cmperr_zero(x, y)
    zr_cmperr_reason(x, y, Machine.bytes("unable to compare with zero"), 27)
  end

  # Raises CRuby's rb_cmperr_reason: `comparison of X with Y failed: why`.
  # The message shows Y with inspect when it is a special constant or a
  # Float, and by its class if not.
  #: (value, value, ptr, word) -> value
  def zr_cmperr_reason(x, y, why, len)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("comparison of "), 14)
    zr_buf_class_of(b, x)
    zr_buf_push(b, Machine.bytes(" with "), 6)
    if zr_special_p(y) || zr_float_p(y)
      s = zr_inspect(y)
      return s if s == QUNDEF
      zr_buf_str(b, s)
    else
      zr_buf_class_of(b, y)
    end
    zr_buf_push(b, Machine.bytes(" failed: "), 9)
    zr_buf_push(b, why, len)
    zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
  end

  # Copies a record: one word, or a key and its element.
  #: (ptr, ptr, word) -> void
  def zr_sort_copy(to, from, stride)
    Machine.store64(to, 0, Machine.load64(from, 0))
    if stride > 8
      Machine.store64(to, 8, Machine.load64(from, 8))
    end
  end

  inline :zr_sort_copy

  #: (ptr, ptr, word) -> void
  def zr_sort_swap(a, b, stride)
    off = 0
    while off < stride
      t = Machine.load64(a + off, 0)
      Machine.store64(a + off, 0, Machine.load64(b + off, 0))
      Machine.store64(b + off, 0, t)
      off += 8
    end
  end

  # Whether `klass` finds the core's own `<=>`: a method entry that the
  # core wrote (MEntry.core). The sort checks this when it starts.
  #: (word) -> bool
  def zr_core_cmp_p(klass)
    e = zr_find_method(zr_global(klass), Machine.id(:<=>))
    e != 0 && MEntry[e].core != 0
  end

  # `a <=> b` with no send, when both are Strings and `a` finds the core's
  # String#<=>, as CRuby's OPTIMIZED_CMP does in Comparable. Returns false
  # for any other pair, and then the caller sends `<=>`.
  #: (value, value) -> value
  def zr_cmp_plain(a, b)
    if zr_special_p(a) || zr_special_p(b) || zr_type(a) != T_STRING || zr_type(b) != T_STRING
      return Machine.value(QFALSE)
    end
    e = zr_find_method(zr_class_of(a), Machine.id(:<=>))
    if e == 0 || MEntry[e].core == 0 || e != zr_find_method(zr_global(G_STRING), Machine.id(:<=>))
      return Machine.value(QFALSE)
    end
    other = Machine.slot(8)
    Machine.store64(other, 0, Machine.word(b))
    zr_str_cmp(a, 1, other, Machine.value(QNIL), Machine.value(QNIL))
  end

  # Whether two fixnums or two Strings compare with no send.
  #: () -> word
  def zr_sort_plain
    zr_core_cmp_p(G_INTEGER) && zr_core_cmp_p(G_STRING) ? 1 : 0
  end

  # Compares the records at `a` and `b` with the block, or with `<=>`.
  # Two fixnums compare here, with no call, while `zr_sort_cmp_values`
  # would compare them the same way.
  #: (ptr, ptr, ptr) -> word
  def zr_sort_cmp(st, a, b)
    x = Machine.value(Machine.load64(a, 0))
    y = Machine.value(Machine.load64(b, 0))
    if zr_fixnum_p(x) && zr_fixnum_p(y) && Sort[st].plain != 0 && Sort[st].blk == QNIL && Sort[st].failed == 0
      return x < y ? 0 - 1 : (x > y ? 1 : 0)
    end
    zr_sort_cmp_values(st, x, y)
  end

  inline :zr_sort_cmp

  # Compares two Values as zr_sort_cmp does: after a failure, 0 and no
  # Ruby.
  #: (ptr, value, value) -> word
  def zr_sort_cmp_values(st, x, y)
    if Sort[st].failed != 0
      return 0
    end
    if zr_sort_reentered_p(st)
      return 0
    end
    if Sort[st].blk == QNIL
      if Sort[st].plain != 0
        if zr_fixnum_p(x) && zr_fixnum_p(y)
          return x < y ? 0 - 1 : (x > y ? 1 : 0)
        end
        if !zr_special_p(x) && !zr_special_p(y) && RBasic[x].klass == zr_global(G_STRING) && RBasic[y].klass == zr_global(G_STRING)
          slot = Machine.slot(8)
          Machine.store64(slot, 0, Machine.word(y))
          return zr_fix2long(zr_str_cmp(x, 1, slot, Machine.value(QNIL), Machine.value(QNIL)))
        end
      end
      slot = Machine.slot(8)
      Machine.store64(slot, 0, Machine.word(y))
      r = zr_send(x, Machine.id(:<=>), 1, slot)
    else
      r = zr_yield2(Sort[st].blk, x, y)
    end
    if r != QUNDEF
      r = zr_cmpint(r, x, y)
    end
    # sort_cmpint: a comparison that froze the receiver ends the sort.
    if r != QUNDEF && Sort[st].receiver != QNIL && zr_modify_frozen_p(Sort[st].receiver)
      r = zr_raise_msg(zr_global(G_FROZEN_ERROR), Machine.bytes("array frozen during sort"), 24)
    end
    if r == QUNDEF
      # A comparison of a sort that already ended raises too: its buffer is
      # free already.
      Sort[st].failed = (RBasic[Sort[st].owner].flags & FL_FREEZE) != 0 ? SORT_RAISED : SORT_REENTERED
      return 0
    end
    if zr_sort_reentered_p(st)
      return 0
    end
    zr_fix2long(r)
  end

  # sort_reentered and sort_by_reentered: a comparison after the sort
  # returned raises.
  #: (ptr) -> bool
  def zr_sort_reentered_p(st)
    if (RBasic[Sort[st].owner].flags & FL_FREEZE) != 0
      return false
    end
    if Sort[st].stride == Pair.size
      zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("sort_by reentered"), 17)
    else
      zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("sort reentered"), 14)
    end
    Sort[st].failed = SORT_REENTERED
    true
  end

  # The elements that ary_merge_sort sorts by insertion
  # (ARY_SORT_INSERTION_MAX).
  SORT_INSERTION_MAX = 4

  # rb_ary_merge_sort: sorts the `n` records of the sort `st`. ruby sorts
  # with this stable merge sort on every system, so equal elements keep
  # their order, and the comparisons come in ruby's order. While a merge
  # compares, every record is still in its place, and the ones written to
  # the buffer are copies. Thus the collector does not have to see them.
  #
  # The Array that holds the records is frozen while the sort runs, as
  # CRuby hides its sort's temporary Array. A continuation that a
  # comparison took can enter a comparison again after the sort returned;
  # the Array is not frozen then, and the comparison raises. The sort that
  # returned freed the buffer.
  #: (ptr, word) -> void
  def zr_sort_records(st, n)
    owner = Sort[st].owner
    RBasic[owner].flags = RBasic[owner].flags | FL_FREEZE
    if n <= SORT_INSERTION_MAX
      zr_sort_merge(st, Sort[st].base, n, Machine.ptr(0))
    else
      bytes = n * Sort[st].stride
      if zr_memory_made_p(bytes)
        buffer = zr_xmalloc(bytes)
        zr_sort_merge(st, Sort[st].base, n, buffer)
        if Sort[st].failed != SORT_REENTERED
          zr_xfree(buffer)
        end
      else
        zr_no_memory()
        Sort[st].failed = SORT_RAISED
      end
    end
    RBasic[owner].flags = RBasic[owner].flags & (0 - FL_FREEZE - 1)
  end

  # ary_merge_sort: the `n` records at `ptr`, with a buffer for as many.
  # It stops where a comparison ends the sort.
  #: (ptr, ptr, word, ptr) -> void
  def zr_sort_merge(st, ptr, n, buffer)
    stride = Sort[st].stride
    if n <= SORT_INSERTION_MAX
      i = 1
      while i < n
        at = ptr + (i * stride)
        while at > ptr && zr_sort_cmp(st, at - stride, at) > 0
          zr_sort_swap(at - stride, at, stride)
          at -= stride
        end
        i += 1
      end
      return
    end
    half = n / 2
    left = ptr
    right = ptr + (half * stride)
    left_end = right
    right_end = ptr + (n * stride)
    zr_sort_merge(st, left, half, buffer)
    zr_sort_merge(st, right, n - half, buffer)
    # Already in order.
    if zr_sort_cmp(st, right - stride, right) <= 0
      return
    end
    out = buffer
    while left < left_end && right < right_end
      if zr_sort_cmp(st, left, right) <= 0
        if Sort[st].failed != 0
          return
        end
        zr_sort_copy(out, left, stride)
        left += stride
      else
        zr_sort_copy(out, right, stride)
        right += stride
      end
      out += stride
    end
    # The rest of the right side is already in place, but the rest of the
    # left side has to move to the end.
    rest = left_end - left
    zr_memmove(right - rest, left, rest)
    zr_memcpy(ptr, buffer, out - buffer)
  end

  # Sorts `ary` in place. `ary` is a copy that the caller made. Thus a
  # comparison that raises does not change the original, and the copy
  # keeps every element reachable while the block runs.
  # `receiver` is the Array of Array#sort!, or nil.
  #: (value, value, value) -> value
  def zr_ary_sort_into(ary, blk, receiver)
    n = RArray[ary].len
    if n < 2
      return ary
    end
    st = Machine.slot(Sort.size)
    Sort[st].base = RArray[ary].ptr
    Sort[st].stride = 8
    Sort[st].blk = blk
    Sort[st].failed = 0
    Sort[st].plain = blk == QNIL ? zr_sort_plain() : 0
    Sort[st].owner = ary
    Sort[st].receiver = receiver
    zr_sort_records(st, n)
    if Sort[st].failed != 0
      return Machine.value(QUNDEF)
    end
    ary
  end

  #: (value, value) -> value
  def zr_ary_sort_copy(ary, blk)
    zr_ary_sort_into(ary, blk, Machine.value(QNIL))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_sort(recv, argc, argv, cref, blk)
    ary = zr_ary_copy(recv)
    return ary if ary == QUNDEF
    zr_ary_sort_copy(ary, blk)
  end

  # Copies the elements and the length of the sorted copy back to the
  # receiver. As in CRuby, changes that a block made to the receiver
  # during the sort are lost.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_sort_bang(recv, argc, argv, cref, blk)
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    tmp = zr_ary_copy(recv)
    return tmp if tmp == QUNDEF
    tmp = zr_ary_sort_into(tmp, blk, recv)
    return tmp if tmp == QUNDEF
    # rb_ary_modify: only an Integer or String comparison, which freezes
    # nothing, can come after a check.
    n = RArray[tmp].len
    if !zr_ary_room_p(recv, n)
      return zr_no_memory()
    end
    zr_memcpy(RArray[recv].ptr, RArray[tmp].ptr, n * 8)
    zr_write_barrier_all(recv)
    RArray[recv].len = n
    recv
  end

  # The records of `sort_by`: a key and its element, in an Array of
  # pairs. When every key is a fixnum or a Float, CRuby sorts with its own
  # introsort in place of the merge sort, and the order of equal keys comes from
  # that routine.
  class Pair < Layout
    attr_accessor :key #: value
    attr_accessor :elem #: value
  end

  # The first two keys that a uniform sort cannot compare (a NaN). The
  # sort keeps them until it has put every record back, because the error
  # message allocates, and a record that is moving is only in a scratch
  # slot that the collector does not see. Until then, every comparison
  # returns that neither key is less.
  #: () -> ptr
  def zr_uniform_failed
    Machine.static(:uniform_failed, 24)
  end

  # `x <=> y` for a Float `x` and a fixnum or Float `y`, as in
  # rb_float_cmp. A NaN is recorded as the failure and returns 0.
  #: (value, value) -> word
  def zr_uniform_float_cmp(x, y)
    st = zr_uniform_failed()
    if Machine.load64(st, 0) != 0
      return 0
    end
    c = zr_float_cmp_value(x, y)
    if c == 2
      Machine.store64(st, 0, 1)
      Machine.store64(st, 8, Machine.word(x))
      Machine.store64(st, 16, Machine.word(y))
      return 0
    end
    c
  end

  # rb_uniform_is_less: compares two fixnums by their words. If not, it
  # compares with the Float operand first, as CRuby does.
  #: (value, value) -> bool
  def zr_uniform_key_less(a, b)
    if zr_fixnum_p(a) && zr_fixnum_p(b)
      return Machine.sword(a) < Machine.sword(b)
    end
    zr_uniform_float_less(a, b)
  end
  # In each loop of the sort, so two fixnums compare with no call.
  inline :zr_uniform_key_less

  # rb_uniform_is_less when a key is a Float.
  #: (value, value) -> bool
  def zr_uniform_float_less(a, b)
    if zr_fixnum_p(a)
      return zr_uniform_float_cmp(b, a) > 0
    end
    zr_uniform_float_cmp(a, b) < 0
  end

  # rb_uniform_is_larger, for the check for an input that is already in
  # order.
  #: (value, value) -> bool
  def zr_uniform_key_larger(a, b)
    if zr_fixnum_p(a) && zr_fixnum_p(b)
      return Machine.sword(a) > Machine.sword(b)
    end
    if zr_fixnum_p(a)
      return zr_uniform_float_cmp(b, a) < 0
    end
    zr_uniform_float_cmp(a, b) > 0
  end

  #: (ptr, word, word) -> bool
  def zr_uniform_less(base, i, j)
    zr_uniform_key_less(Pair[base + (i * Pair.size)].key, Pair[base + (j * Pair.size)].key)
  end

  inline :zr_uniform_less

  #: (ptr, word, word) -> void
  def zr_uniform_swap(base, i, j)
    a = base + (i * Pair.size)
    b = base + (j * Pair.size)
    k = Pair[a].key
    e = Pair[a].elem
    Pair[a].key = Pair[b].key
    Pair[a].elem = Pair[b].elem
    Pair[b].key = k
    Pair[b].elem = e
  end

  # Moves the record at `i` to `pos`, and shifts the records between them
  # up by one.
  #: (ptr, word, word) -> void
  def zr_uniform_move(base, i, pos)
    k = Pair[base + (i * Pair.size)].key
    e = Pair[base + (i * Pair.size)].elem
    while i > pos
      Pair[base + (i * Pair.size)].key = Pair[base + ((i - 1) * Pair.size)].key
      Pair[base + (i * Pair.size)].elem = Pair[base + ((i - 1) * Pair.size)].elem
      i -= 1
    end
    Pair[base + (pos * Pair.size)].key = k
    Pair[base + (pos * Pair.size)].elem = e
  end

  #: (ptr, word, word) -> void
  def zr_uniform_insertion(base, a, stop)
    index = a + 1
    while index < stop
      if zr_uniform_less(base, index, a)
        zr_uniform_move(base, index, a)
      else
        k = index
        while zr_uniform_less(base, index, k - 1)
          k -= 1
        end
        zr_uniform_move(base, index, k)
      end
      index += 1
    end
  end

  # Sifts `offset` down in the heap at `a`. The heap ends at `a + len`.
  #: (ptr, word, word, word) -> void
  def zr_uniform_heap_down(base, a, offset, len)
    scratch = Machine.slot(Pair.size)
    Pair[scratch].key = Pair[base + ((a + offset) * Pair.size)].key
    Pair[scratch].elem = Pair[base + ((a + offset) * Pair.size)].elem
    while true
      c = (offset * 2) + 1
      break if c > len
      if c < len && zr_uniform_less(base, a + c, a + c + 1)
        c += 1
      end
      if !zr_uniform_key_less(Pair[scratch].key, Pair[base + ((a + c) * Pair.size)].key)
        break
      end
      Pair[base + ((a + offset) * Pair.size)].key = Pair[base + ((a + c) * Pair.size)].key
      Pair[base + ((a + offset) * Pair.size)].elem = Pair[base + ((a + c) * Pair.size)].elem
      offset = c
    end
    Pair[base + ((a + offset) * Pair.size)].key = Pair[scratch].key
    Pair[base + ((a + offset) * Pair.size)].elem = Pair[scratch].elem
  end

  #: (ptr, word, word) -> void
  def zr_uniform_heapsort(base, a, stop)
    n = stop - a
    if n < 2
      return
    end
    offset = n / 2
    while offset > 0
      offset -= 1
      zr_uniform_heap_down(base, a, offset, n - 1)
    end
    offset = n - 1
    while offset > 0
      zr_uniform_swap(base, a, a + offset)
      offset -= 1
      zr_uniform_heap_down(base, a, 0, offset)
    end
  end

  # Returns the pivot key: the median of three records.
  #: (ptr, word, word, word) -> value
  def zr_uniform_med3(base, a, b, c)
    if zr_uniform_less(base, a, b)
      if zr_uniform_less(base, b, c)
        return Pair[base + (b * Pair.size)].key
      end
      if zr_uniform_less(base, c, a)
        return Pair[base + (a * Pair.size)].key
      end
      return Pair[base + (c * Pair.size)].key
    end
    if zr_uniform_less(base, c, b)
      return Pair[base + (b * Pair.size)].key
    end
    if zr_uniform_less(base, a, c)
      return Pair[base + (a * Pair.size)].key
    end
    Pair[base + (c * Pair.size)].key
  end

  #: (ptr, word, word, word) -> void
  def zr_uniform_quicksort(base, a, stop, d)
    if stop - a <= 16
      zr_uniform_insertion(base, a, stop)
      return
    end
    if d == 0
      zr_uniform_heapsort(base, a, stop)
      return
    end
    x = zr_uniform_med3(base, a, a + ((stop - a) / 2), stop - 1)
    i = a
    j = stop - 1
    while true
      while zr_uniform_key_less(Pair[base + (i * Pair.size)].key, x)
        i += 1
      end
      while zr_uniform_key_less(x, Pair[base + (j * Pair.size)].key)
        j -= 1
      end
      if i <= j
        zr_uniform_swap(base, i, j)
        i += 1
        j -= 1
      end
      break if i > j
    end
    j += 1
    if stop - j > 1
      zr_uniform_quicksort(base, j, stop, d - 1)
    end
    if i - a > 1
      zr_uniform_quicksort(base, a, i, d - 1)
    end
  end

  # Records that are already in order stay as they are. If not, it runs
  # an introsort with a depth limit of twice the bit length of `n`.
  #: (ptr, word) -> void
  def zr_uniform_sort(base, n)
    i = 1
    sorted = 1
    while i < n
      if zr_uniform_key_larger(Pair[base + ((i - 1) * Pair.size)].key, Pair[base + (i * Pair.size)].key)
        sorted = 0
        break
      end
      i += 1
    end
    if sorted != 0
      return
    end
    d = 0
    m = n
    while m > 1
      m = m / 2
      d += 1
    end
    zr_uniform_quicksort(base, 0, n, d * 2)
  end

  # `pairs` contains a key, then its element, for each pair. Returns the
  # elements in key order, or `undef` when a comparison raised.
  #: (value) -> value
  def zr_sort_by(pairs)
    n = RArray[pairs].len / 2
    base = RArray[pairs].ptr
    # enum.c sorts the keys natively only while Integer and Float have the
    # core's own `<=>`.
    uniform = zr_core_cmp_p(G_INTEGER) && zr_core_cmp_p(G_FLOAT) ? 1 : 0
    i = 0
    while i < n
      k = Pair[base + (i * Pair.size)].key
      if !zr_fixnum_p(k) && !zr_float_p(k)
        uniform = 0
      end
      i += 1
    end
    if uniform != 0
      st = zr_uniform_failed()
      Machine.store64(st, 0, 0)
      zr_uniform_sort(base, n)
      if Machine.load64(st, 0) != 0
        Machine.store64(st, 0, 0)
        return zr_cmperr(Machine.value(Machine.load64(st, 8)), Machine.value(Machine.load64(st, 16)))
      end
    else
      st = Machine.slot(Sort.size)
      Sort[st].base = base
      Sort[st].stride = Pair.size
      Sort[st].blk = Machine.value(QNIL)
      Sort[st].failed = 0
      Sort[st].plain = zr_sort_plain()
      Sort[st].owner = pairs
      Sort[st].receiver = Machine.value(QNIL)
      zr_sort_records(st, n)
      if Sort[st].failed != 0
        return Machine.value(QUNDEF)
      end
    end
    out = zr_ary_made(n)
    return out if out == QUNDEF
    i = 0
    while i < n
      zr_ary_push(out, Pair[RArray[pairs].ptr + (i * Pair.size)].elem)
      i += 1
    end
    out
  end
end
