module Zr::Kern
  # The work of Set (lib/zr/runtime/core/set.rb) on its table: a Hash whose
  # keys are the members, each with the value true. While a table counts as
  # iterated, its Set takes no new member.

  # Set#add on the table of `set`. Returns nil when the core must answer: for
  # a frozen Set, one with no table yet, and one that an iteration walks.
  #: (value, value, value) -> value
  def zr_set_add_m(set, table, item)
    if table == QNIL || (RBasic[set].flags & FL_FREEZE) != 0 || RHash[table].iter != 0
      return Machine.value(QNIL)
    end
    zr_hash_store(table, item, Machine.value(QTRUE)) == QUNDEF ? Machine.value(QUNDEF) : set
  end

  # Adds `item` to the table of a Set, and returns whether it is new there.
  #: (value, value) -> value
  def zr_set_add_p_m(table, item)
    slot = Machine.slot(8)
    unless zr_key_hash(table, item, slot)
      return Machine.value(QUNDEF)
    end
    code = Machine.load64(slot, 0)
    e = zr_hash_find(table, item, code)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if e != 0
      return Machine.value(QFALSE)
    end
    zr_hash_append(table, zr_hash_own_key(table, item, code), code, Machine.value(QTRUE))
  end

  # Adds each element of the Array `items`. An element's own `hash` can change
  # the Array, so its length is read again each time.
  #: (value, value) -> value
  def zr_set_fill_m(table, items)
    i = 0
    while i < RArray[items].len
      if zr_hash_set(table, zr_ary_at(items, i), Machine.value(QTRUE)) == QUNDEF
        return Machine.value(QUNDEF)
      end
      i += 1
    end
    table
  end

  # What zr_set_compare does with each member of a table.
  SET_ALL = 0
  SET_COMMON = 1
  SET_TAKE = 2

  # set_le: whether each member of `table` is one of `other`.
  #: (value, value) -> value
  def zr_set_within_m(table, other)
    zr_set_compare(table, other, table, SET_ALL)
  end

  # Adds each member that both have to `into`, a table that no program sees.
  #: (value, value, value) -> value
  def zr_set_common_m(table, other, into)
    zr_set_compare(table, other, into, SET_COMMON)
  end

  # Takes each member of `table` out of `other`.
  #: (value, value) -> value
  def zr_set_take_m(table, other)
    zr_set_compare(table, other, table, SET_TAKE)
  end

  # Looks up each member of `table` in `other`. Returns true, or false when
  # SET_ALL finds one that `other` has not.
  #: (value, value, value, word) -> value
  def zr_set_compare(table, other, into, how)
    zr_hash_iter_enter(table)
    r = Machine.value(QTRUE)
    i = zr_hash_first(table)
    while r == QTRUE && i < RHash[table].len
      e = zr_hash_at(table, i)
      if zr_hash_live_p(e)
        # The member's `eql?` can take it out of `table`.
        item = HEntry[e].key
        found = zr_hash_entry_like(other, table, e)
        if found == HASH_RAISED
          r = Machine.value(QUNDEF)
        elsif found == 0
          r = zr_bool(how != SET_ALL)
        elsif how == SET_COMMON
          r = zr_hash_set(into, item, r)
        elsif how == SET_TAKE
          zr_hash_remove(other, found)
        end
      end
      i += 1
    end
    left = zr_hash_iter_leave(table)
    left == QUNDEF ? left : r
  end

  # The entry of `h` for the key of `e`, an entry of `from`. It does not hash
  # a String again.
  #: (value, value, ptr) -> ptr
  def zr_hash_entry_like(h, from, e)
    if zr_cell_p(HEntry[e].key, T_STRING) && ((RBasic[h].flags ^ RBasic[from].flags) & FL_IDENTITY) == 0
      return zr_hash_find(h, HEntry[e].key, HEntry[e].hash)
    end
    zr_hash_entry_asked(h, HEntry[e].key)
  end
end
