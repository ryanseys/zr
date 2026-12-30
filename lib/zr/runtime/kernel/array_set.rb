module Zr::Kern
  # The set operations of Array: `uniq`, `|`, `&`, `-`, `intersect?` and
  # their relatives. As in CRuby, short Arrays are compared element by
  # element with `eql?` alone, and longer ones go through a table, a hidden
  # Hash where CRuby has a hidden Set.
  #
  # An element's own `hash` or `eql?` can change each of the Arrays. So the
  # loops read the lengths and the elements again after each such call.

  # The most elements that are compared one by one (SMALL_ARRAY_LEN).
  ARY_SET_SHORT = 16

  # rb_ary_uniq. The block of the method gives what stands for an element.
  #: (value) -> value
  def zr_ary_uniq_m(ary)
    n = RArray[ary].len
    if n <= 1
      return zr_ary_copy(ary)
    end
    blk = zr_given_block()
    if blk != QNIL
      return zr_ary_uniq_by(ary, blk)
    end
    if zr_ary_short_words_p(ary)
      return zr_ary_uniq_words(ary)
    end
    table = zr_ary_table(n)
    zr_ary_table_add(table, ary) ? zr_ary_table_end(table) : Machine.value(QUNDEF)
  end

  #: (value, value) -> value
  def zr_ary_uniq_by(ary, blk)
    out = zr_ary_made(RArray[ary].len)
    return out if out == QUNDEF
    table = zr_ary_table(RArray[ary].len)
    i = 0
    while i < RArray[ary].len
      item = zr_ary_at(ary, i)
      by = zr_yield1(blk, item)
      return by if by == QUNDEF
      added = zr_hash_add_new_m(table, by, Machine.value(QTRUE))
      if added == QTRUE
        added = zr_ary_pushed(out, item)
      end
      return added if added == QUNDEF
      i += 1
    end
    out
  end

  # Whether `ary` is short and has no cell in it. A key that is no cell is
  # found by its word, with no call of a method.
  #: (value) -> bool
  def zr_ary_short_words_p(ary)
    n = RArray[ary].len
    if n > ARY_SET_SHORT
      return false
    end
    i = 0
    while i < n && zr_special_p(zr_ary_at(ary, i))
      i += 1
    end
    i == n
  end

  #: (value) -> value
  def zr_ary_uniq_words(ary)
    n = RArray[ary].len
    out = zr_ary_new(n)
    from = RArray[ary].ptr
    first = RArray[out].ptr
    to = first
    stop = from + (n * 8)
    while from < stop
      word = Machine.load64(from, 0)
      at = first
      while at < to && Machine.load64(at, 0) != word
        at += 8
      end
      if at == to
        Machine.store64(to, 0, word)
        to += 8
      end
      from += 8
    end
    RArray[out].len = Machine.word(to - first) / 8
    out
  end

  # `a | b` (rb_ary_or).
  #: (value, value) -> value
  def zr_ary_or_m(a, other)
    b = zr_ary_operand(other)
    return b if b == QUNDEF
    n = RArray[a].len + RArray[b].len
    if n <= ARY_SET_SHORT
      out = zr_ary_new(n)
      return zr_ary_add_short(out, a) && zr_ary_add_short(out, b) ? out : Machine.value(QUNDEF)
    end
    table = zr_ary_table(n)
    zr_ary_table_add(table, a) && zr_ary_table_add(table, b) ? zr_ary_table_end(table) : Machine.value(QUNDEF)
  end

  # `union` (rb_ary_union_multi). `others` is the Array of the method's
  # arguments, and takes the converted ones.
  #: (value, value) -> value
  def zr_ary_union_m(ary, others)
    sum = RArray[ary].len
    i = 0
    while i < RArray[others].len
      b = zr_ary_operand(zr_ary_at(others, i))
      return b if b == QUNDEF
      zr_ary_store(others, i, b)
      sum += RArray[b].len
      i += 1
    end
    short = sum <= ARY_SET_SHORT
    out = short ? zr_ary_new(sum) : zr_ary_table(sum)
    ok = short ? zr_ary_add_short(out, ary) : zr_ary_table_add(out, ary)
    i = 0
    while ok && i < RArray[others].len
      b = zr_ary_at(others, i)
      ok = short ? zr_ary_add_short(out, b) : zr_ary_table_add(out, b)
      i += 1
    end
    if !ok
      return Machine.value(QUNDEF)
    end
    short ? out : zr_ary_table_end(out)
  end

  # `a & b` (rb_ary_and). A long Array takes each element that it finds out
  # of the table, so it has each one once.
  #: (value, value) -> value
  def zr_ary_and_m(a, other)
    b = zr_ary_operand(other)
    return b if b == QUNDEF
    out = zr_ary_new(0)
    if RArray[a].len == 0 || RArray[b].len == 0
      return out
    end
    short = RArray[a].len <= ARY_SET_SHORT && RArray[b].len <= ARY_SET_SHORT
    table = short ? b : zr_ary_table_of(b)
    return table if table == QUNDEF
    i = 0
    while i < RArray[a].len
      item = zr_ary_at(a, i)
      if short
        r = zr_ary_has_eql(b, item)
        if r == QTRUE
          seen = zr_ary_has_eql(out, item)
          r = seen == QUNDEF ? seen : zr_bool(seen == QFALSE)
        end
      else
        r = zr_hash_set_delete_m(table, item)
      end
      if r == QTRUE
        r = zr_ary_pushed(out, item)
      end
      return r if r == QUNDEF
      i += 1
    end
    out
  end

  # `a - b` (rb_ary_diff).
  #: (value, value) -> value
  def zr_ary_minus_m(a, other)
    b = zr_ary_operand(other)
    return b if b == QUNDEF
    if RArray[b].len == 0
      return zr_ary_copy(a)
    end
    short = RArray[a].len <= ARY_SET_SHORT || RArray[b].len <= ARY_SET_SHORT
    found_in = short ? b : zr_ary_table_of(b)
    return found_in if found_in == QUNDEF
    out = zr_ary_new(0)
    i = 0
    while i < RArray[a].len
      item = zr_ary_at(a, i)
      r = short ? zr_ary_has_eql(found_in, item) : zr_hash_set_lookup_m(found_in, item)
      if r == QFALSE
        r = zr_ary_pushed(out, item)
      end
      return r if r == QUNDEF
      i += 1
    end
    out
  end

  # `difference` (rb_ary_difference_multi). `others` is the Array of the
  # method's arguments, and takes the tables.
  #: (value, value) -> value
  def zr_ary_difference_m(ary, others)
    long = RArray[ary].len > ARY_SET_SHORT
    i = 0
    while i < RArray[others].len
      b = zr_ary_operand(zr_ary_at(others, i))
      if b != QUNDEF && long && RArray[b].len > ARY_SET_SHORT
        b = zr_ary_table_of(b)
      end
      return b if b == QUNDEF
      zr_ary_store(others, i, b)
      i += 1
    end
    out = zr_ary_new(0)
    i = 0
    while i < RArray[ary].len
      item = zr_ary_at(ary, i)
      r = Machine.value(QFALSE)
      j = 0
      while r == QFALSE && j < RArray[others].len
        b = zr_ary_at(others, j)
        r = zr_type(b) == T_HASH ? zr_hash_set_lookup_m(b, item) : zr_ary_has_eql(b, item)
        j += 1
      end
      if r == QFALSE
        r = zr_ary_pushed(out, item)
      end
      return r if r == QUNDEF
      i += 1
    end
    out
  end

  # `a.intersect?(b)` (rb_ary_intersect_p). Of two long Arrays the table
  # takes the shorter one.
  #: (value, value) -> value
  def zr_ary_intersect_m(a, other)
    b = zr_ary_operand(other)
    return b if b == QUNDEF
    if RArray[a].len == 0 || RArray[b].len == 0
      return Machine.value(QFALSE)
    end
    short = RArray[a].len <= ARY_SET_SHORT && RArray[b].len <= ARY_SET_SHORT
    walked = a
    found_in = b
    if !short
      if RArray[a].len <= RArray[b].len
        walked = b
        found_in = a
      end
      found_in = zr_ary_table_of(found_in)
      return found_in if found_in == QUNDEF
    end
    i = 0
    while i < RArray[walked].len
      item = zr_ary_at(walked, i)
      r = short ? zr_ary_has_eql(found_in, item) : zr_hash_set_lookup_m(found_in, item)
      return r if r != QFALSE
      i += 1
    end
    Machine.value(QFALSE)
  end

  # The operand of a set operation: an Array, or what `to_ary` gives.
  #: (value) -> value
  def zr_ary_operand(v)
    zr_cell_p(v, T_ARRAY) ? v : zr_convert_type(v, zr_global(G_ARRAY), zr_sym(Machine.id(:to_ary)))
  end

  # Whether `item` is eql? to an element of `ary` (rb_ary_includes_by_eql).
  # The same object is, with no call of `eql?`.
  #: (value, value) -> value
  def zr_ary_has_eql(ary, item)
    i = 0
    if zr_fixnum_p(item) && (Machine.gates & GATE_EQ) == 0
      # Two small Integers compare with no call.
      while i < RArray[ary].len && zr_fixnum_p(zr_ary_at(ary, i))
        if zr_ary_at(ary, i) == item
          return Machine.value(QTRUE)
        end
        i += 1
      end
    elsif zr_key_builtin_p(item, Machine.id(:eql?), Machine.addr(:zr_obj_eql_p))
      # A Symbol, or an object that is eql? to itself alone.
      while i < RArray[ary].len
        if zr_ary_at(ary, i) == item
          return Machine.value(QTRUE)
        end
        i += 1
      end
    end
    while i < RArray[ary].len
      r = zr_rb_eql(item, zr_ary_at(ary, i))
      return r if r != QFALSE
      i += 1
    end
    Machine.value(QFALSE)
  end

  # Pushes each element of `ary` that the short `out` does not have
  # (rb_ary_union). False when an `eql?` raised.
  #: (value, value) -> bool
  def zr_ary_add_short(out, ary)
    i = 0
    while i < RArray[ary].len
      item = zr_ary_at(ary, i)
      r = zr_ary_has_eql(out, item)
      if r == QUNDEF
        return false
      end
      if r == QFALSE
        zr_ary_push(out, item)
      end
      i += 1
    end
    true
  end

  # A new table with room for `n` elements, which no walk of ObjectSpace
  # finds.
  #: (word) -> value
  def zr_ary_table(n)
    table = zr_hash_new_for(n)
    RBasic[table].flags = RBasic[table].flags | FL_CONCEALED
    table
  end

  # Adds the elements of `ary` to `table` (rb_ary_union_set). False when an
  # element's `hash` or `eql?` raised, or memory has no room for one more.
  #: (value, value) -> bool
  def zr_ary_table_add(table, ary)
    i = 0
    while i < RArray[ary].len
      if zr_hash_add_new_m(table, zr_ary_at(ary, i), Machine.value(QTRUE)) == QUNDEF
        return false
      end
      i += 1
    end
    true
  end

  # A table of the elements of `ary`, or undef.
  #: (value) -> value
  def zr_ary_table_of(ary)
    table = zr_ary_table(RArray[ary].len)
    zr_ary_table_add(table, ary) ? table : Machine.value(QUNDEF)
  end

  # The elements of `table` in the order in which they came. Its memory is
  # free again at once.
  #: (value) -> value
  def zr_ary_table_end(table)
    out = zr_hash_keys(table, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL))
    zr_hash_release(table)
    out
  end
end
