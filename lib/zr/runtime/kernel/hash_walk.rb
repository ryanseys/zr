module Zr::Kern
  # The methods of Hash that go over all pairs. They read the table in its
  # place. A method that takes a block calls the block of its frame itself
  # (zr_given_block), with no block of the core's own between the two.
  #
  # Such a block can change the table. So a walk finds its entry again by its
  # number after each call, and it counts as an iteration of the Hash, which
  # takes no new key meanwhile but from `tally` (zr_hash_walk_end).

  # What zr_hash_walk does with the value that the block gives for a pair.
  WALK_KEEP = 0
  WALK_DROP = 1
  WALK_REPLACE = 2

  # What the hash of a Hash starts from, so an empty one does not hash to 0
  # (rb_hash_start).
  HASH_START = 10491490850532573

  # --- walks with no block ---------------------------------------------------

  # The table can be a weak one, which loses pairs when the new Array makes
  # the collector run. So `live` is read after that.
  #: (value, word, ptr, value, value) -> value
  def zr_hash_keys(recv, argc, argv, cref, blk)
    out = zr_ary_made(RHash[recv].live)
    return out if out == QUNDEF
    n = RHash[recv].live
    to = RArray[out].ptr
    e = RHash[recv].entries
    stop = to + (n * 8)
    while to < stop
      if zr_hash_live_p(e)
        Machine.store64(to, 0, Machine.word(HEntry[e].key))
        to += 8
      end
      e += HEntry.size
    end
    RArray[out].len = n
    out
  end

  #: (value, word, ptr, value, value) -> value
  def zr_hash_values(recv, argc, argv, cref, blk)
    out = zr_ary_made(RHash[recv].live)
    return out if out == QUNDEF
    n = RHash[recv].live
    to = RArray[out].ptr
    e = RHash[recv].entries
    stop = to + (n * 8)
    while to < stop
      if zr_hash_live_p(e)
        Machine.store64(to, 0, Machine.word(HEntry[e].value))
        to += 8
      end
      e += HEntry.size
    end
    RArray[out].len = n
    out
  end

  # Returns the `[key, value]` Array of an entry, as iteration yields it.
  #: (ptr) -> value
  def zr_hash_assoc(e)
    zr_assoc_new(HEntry[e].key, HEntry[e].value)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_hash_to_a(recv, argc, argv, cref, blk)
    out = zr_ary_made(RHash[recv].live)
    return out if out == QUNDEF
    i = 0
    while i < RHash[recv].len
      e = zr_hash_at(recv, i)
      if zr_hash_live_p(e)
        zr_ary_push(out, zr_hash_assoc(e))
        return Machine.value(QUNDEF) if zr_memory_due() == QUNDEF
      end
      i += 1
    end
    out
  end

  # `flatten` by one level: each key, and its value after it.
  #: (value) -> value
  def zr_hash_flat_m(h)
    out = zr_ary_made(RHash[h].live * 2)
    return out if out == QUNDEF
    i = 0
    while i < RHash[h].len
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        zr_ary_push(out, HEntry[e].key)
        zr_ary_push(out, HEntry[e].value)
      end
      i += 1
    end
    out
  end

  # Takes each pair out of `h` whose value is nil. `h` is not frozen, and
  # nothing else of `h` changes.
  #: (value) -> value
  def zr_hash_compact_m(h)
    i = zr_hash_first(h)
    while i < RHash[h].len
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e) && HEntry[e].value == QNIL
        zr_hash_remove(h, e)
      end
      i += 1
    end
    h
  end

  # rb_hash_update without a block: `h` takes each pair of the Hash `other`,
  # as `h[key] = value` would.
  #: (value, value) -> value
  def zr_hash_merge_m(h, other)
    zr_hash_merge(h, other, Machine.value(QNIL))
  end

  # The same with the block of the method, which gives the value of a key
  # that both have.
  #: (value, value) -> value
  def zr_hash_merge_block_m(h, other)
    zr_hash_merge(h, other, zr_given_block())
  end

  #: (value, value, value) -> value
  def zr_hash_merge(h, other, blk)
    if RHash[h].iter == 0 && RHash[h].live < RHash[other].live && !zr_frozen_p(h)
      zr_hash_reserve(h, RHash[other].live)
    end
    zr_hash_iter_enter(other)
    i = zr_hash_first(other)
    r = h
    while r != QUNDEF && i < RHash[other].len
      e = zr_hash_at(other, i)
      if zr_hash_live_p(e)
        if blk != QNIL
          r = zr_hash_merge_pair(h, HEntry[e].key, HEntry[e].value, blk)
        elsif zr_cell_p(HEntry[e].key, T_STRING) && zr_hash_same_codes_p(h, other)
          r = zr_hash_merge_text(h, HEntry[e].key, HEntry[e].hash, HEntry[e].value)
        else
          r = zr_hash_set(h, HEntry[e].key, HEntry[e].value)
        end
      end
      i += 1
    end
    left = zr_hash_iter_leave(other)
    r == QUNDEF || left == QUNDEF ? Machine.value(QUNDEF) : h
  end

  # rb_hash_update_block_i: one lookup finds the pair that `h` has. The block
  # gets the key of that pair, and runs inside an iteration of `h`, so it can
  # add no key. A value that is the old one is no change of a frozen Hash.
  #: (value, value, value, value) -> value
  def zr_hash_merge_pair(h, key, value, blk)
    slot = Machine.slot(8)
    unless zr_key_hash(h, key, slot)
      return Machine.value(QUNDEF)
    end
    code = Machine.load64(slot, 0)
    e = zr_hash_find(h, key, code)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if e == 0
      return zr_hash_merge_new(h, key, code, value)
    end
    argv = Machine.roots(3)
    Machine.store64(argv, 0, Machine.word(HEntry[e].key))
    Machine.store64(argv, 8, Machine.word(HEntry[e].value))
    Machine.store64(argv, 16, Machine.word(value))
    old = HEntry[e].value
    n = zr_hash_number(h, e)
    zr_hash_iter_enter(h)
    r = zr_yield(blk, 3, argv)
    left = zr_hash_iter_leave(h)
    if r == QUNDEF || left == QUNDEF || r == old
      return r
    end
    if zr_frozen_p(h)
      return zr_frozen_error(h)
    end
    e = zr_hash_at(h, n)
    n < RHash[h].len && zr_hash_live_p(e) ? zr_hash_change(h, e, r) : r
  end

  # A pair with a key that `h` does not have.
  #: (value, value, word, value) -> value
  def zr_hash_merge_new(h, key, code, value)
    if RHash[h].iter != 0
      return zr_hash_iterated(h)
    end
    if zr_frozen_p(h)
      return zr_frozen_error(h)
    end
    zr_hash_append(h, zr_hash_own_key(h, key, code), code, value)
  end

  # Whether `h`, which can take a new key now, has the same codes for its
  # keys as `other`.
  #: (value, value) -> bool
  def zr_hash_same_codes_p(h, other)
    RHash[h].iter == 0 && (RBasic[h].flags & FL_IDENTITY) == (RBasic[other].flags & FL_IDENTITY)
  end

  # `h[key] = value` for a String `key` with the code `code`.
  #: (value, value, word, value) -> value
  def zr_hash_merge_text(h, key, code, value)
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    e = zr_hash_find(h, key, code)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if e == 0
      return zr_hash_append(h, zr_hash_own_key(h, key, code), code, value)
    end
    zr_hash_change(h, e, value)
  end

  # What Hash#hash gives (lib/zr/runtime/core/hash.rb) when each key and
  # each value hashes with no call (zr_leaf_code_p), or nil. The order of the
  # pairs does not count.
  #: (value) -> value
  def zr_hash_leaf_hash(h)
    total = zr_hash_hash_start(h)
    e = RHash[h].entries
    stop = e + (RHash[h].len * HEntry.size)
    while e < stop
      if zr_hash_live_p(e)
        if !zr_leaf_code_p(HEntry[e].key) || !zr_leaf_code_p(HEntry[e].value)
          return Machine.value(QNIL)
        end
        total = zr_hash_add_pair(total, zr_value_code(HEntry[e].key), zr_value_code(HEntry[e].value))
      end
      e += HEntry.size
    end
    zr_hash_of_code(total)
  end

  # The code that the pairs of `h` add to.
  #: (value) -> word
  def zr_hash_hash_start(h)
    RHash[h].live + HASH_START
  end

  # `total` with a pair more, whose key and value have these codes.
  #: (word, word, word) -> word
  def zr_hash_add_pair(total, key, value)
    Machine.add_wrap(total, zr_hash_join(zr_hash_join(7, key), value)) & HASH_CODE_MASK
  end

  # The same for the core's Hash#hash: `total` and the two hashes are what
  # `hash` methods return.
  #: (value, value, value) -> value
  def zr_hash_add_pair_m(total, key, value)
    zr_hash_of_code(zr_hash_add_pair(zr_code_of_hash(total), zr_code_of_hash(key), zr_code_of_hash(value)))
  end

  #: (value) -> value
  def zr_hash_hash_start_m(h)
    zr_hash_of_code(zr_hash_hash_start(h))
  end

  # The key of the first pair whose value is `==` to `v`, or NO_ANSWER
  # (rb_hash_key).
  #: (value, value) -> value
  def zr_hash_key_of(h, v)
    zr_hash_iter_enter(h)
    i = zr_hash_first(h)
    while i < RHash[h].len
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        key = HEntry[e].key
        same = zr_rb_equal(HEntry[e].value, v)
        if same != QFALSE
          zr_hash_iter_leave(h)
          return same == QUNDEF ? same : key
        end
      end
      i += 1
    end
    return Machine.value(QUNDEF) if zr_hash_iter_leave(h) == QUNDEF
    Machine.value(NO_ANSWER)
  end

  # Hash#key and Hash#value?.
  #: (value, value) -> value
  def zr_hash_key_m(h, v)
    key = zr_hash_key_of(h, v)
    key == NO_ANSWER ? Machine.value(QNIL) : key
  end

  #: (value, value) -> value
  def zr_hash_value_p_m(h, v)
    key = zr_hash_key_of(h, v)
    key == QUNDEF ? key : zr_bool(key != NO_ANSWER)
  end

  # Hash#assoc. Where ruby has an st_table, it looks the key up by its hash
  # with `==`, and answers with the key that it was given. That misses a key
  # that is `==` with another hash, as 1 and 1.0 are, so the pairs are walked
  # then, and always in a small Hash.
  #: (value, value) -> value
  def zr_hash_assoc_m(h, key)
    if (RBasic[h].flags & (FL_HASH_ST | FL_IDENTITY)) == FL_HASH_ST && RHash[h].live != 0
      zr_hash_iter_enter(h)
      pair = zr_hash_assoc_by_hash(h, key)
      if zr_hash_iter_leave(h) == QUNDEF
        return Machine.value(QUNDEF)
      end
      if pair != QNIL
        return pair
      end
    end
    zr_hash_pair_with(h, key, 0)
  end

  #: (value, value) -> value
  def zr_hash_rassoc_m(h, value)
    zr_hash_pair_with(h, value, 1)
  end

  # The lookup of `assoc`. A `==` that takes a pair out of `h` makes its
  # answer worth nothing.
  #: (value, value) -> value
  def zr_hash_assoc_by_hash(h, key)
    slot = Machine.slot(8)
    unless zr_key_hash(h, key, slot)
      return Machine.value(QUNDEF)
    end
    code = Machine.load64(slot, 0)
    live = RHash[h].live
    at = Machine.slot(8)
    Machine.store64(at, 0, 0)
    while true
      e = zr_hash_next(h, code, at)
      if e == 0
        return Machine.value(QNIL)
      end
      n = zr_hash_number(h, e)
      same = zr_rb_equal(key, HEntry[e].key)
      if same == QUNDEF
        return same
      end
      if same != QFALSE
        return RHash[h].live == live && n < RHash[h].len ? zr_assoc_new(key, HEntry[zr_hash_at(h, n)].value) : Machine.value(QNIL)
      end
    end
    Machine.value(QNIL)
  end

  # The first pair of `h` to whose key, or to whose value when `by_value` is
  # not 0, `v` is `==`, as an Array, else nil.
  #: (value, value, word) -> value
  def zr_hash_pair_with(h, v, by_value)
    zr_hash_iter_enter(h)
    last = zr_hash_walk_end(h)
    i = zr_hash_first(h)
    while i < RHash[h].len && i < last
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        key = HEntry[e].key
        value = HEntry[e].value
        same = zr_rb_equal(v, by_value == 0 ? key : value)
        if same != QFALSE
          left = zr_hash_iter_leave(h)
          return same == QUNDEF || left == QUNDEF ? Machine.value(QUNDEF) : zr_assoc_new(key, value)
        end
      end
      i += 1
    end
    zr_hash_iter_leave(h) == QUNDEF ? Machine.value(QUNDEF) : Machine.value(QNIL)
  end

  # --- walks that call the block of the method ---------------------------------

  # Whether a call of `blk` with one `[key, value]` Array and a call with
  # the two values bind the same, so the walks need no Array for each
  # pair. A lambda takes the pair as one argument or as two, which its
  # count tells apart (rb_block_pair_yield_optimizable). `spread` is not 0
  # when a lone Array spreads over the parameters.
  #: (value) -> bool
  def zr_block_takes_pair(blk)
    RProc[blk].spread != 0 && RProc[blk].lambda == 0
  end

  # Where a walk that runs the program's code ends. Only `tally` adds a pair
  # to a Hash that is walked. In ruby such a pair is a part of the walk of an
  # st_table, but a small Hash is walked to where it ended at the start.
  #: (value) -> word
  def zr_hash_walk_end(h)
    (RBasic[h].flags & FL_HASH_ST) == 0 ? RHash[h].len : HASH_MOST
  end

  # `each`: yields one `[key, value]` for each entry. It reads the table
  # again after each yield, because the block can change it.
  #: (value, word, ptr, value, value) -> value
  def zr_hash_each(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:each), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    pairless = zr_block_takes_pair(blk)
    zr_hash_iter_enter(recv)
    last = zr_hash_walk_end(recv)
    i = zr_hash_first(recv)
    while i < RHash[recv].len && i < last
      e = zr_hash_at(recv, i)
      if zr_hash_live_p(e)
        r = pairless ? zr_yield2(blk, HEntry[e].key, HEntry[e].value) : zr_yield1(blk, zr_hash_assoc(e))
        if r == QUNDEF
          zr_hash_iter_leave(recv)
          return r
        end
      end
      i += 1
    end
    zr_hash_iter_leave(recv)
  end

  # rb_hash_foreach: yields each pair of `h`'s own table to `blk`, as
  # `each` does, also when a subclass redefines `each`.
  #: (value, value) -> value
  def zr_hash_foreach(h, blk)
    zr_hash_each(h, 0, 0, Machine.value(QNIL), blk)
  end

  # Hash#each_key and Hash#each_value.
  #: (value) -> value
  def zr_hash_each_key_m(h)
    zr_hash_each_part(h, zr_given_block(), true)
  end

  #: (value) -> value
  def zr_hash_each_value_m(h)
    zr_hash_each_part(h, zr_given_block(), false)
  end

  #: (value, value, bool) -> value
  def zr_hash_each_part(h, blk, keys)
    zr_hash_iter_enter(h)
    last = zr_hash_walk_end(h)
    i = zr_hash_first(h)
    while i < RHash[h].len && i < last
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        r = zr_yield1(blk, keys ? HEntry[e].key : HEntry[e].value)
        if r == QUNDEF
          zr_hash_iter_leave(h)
          return r
        end
      end
      i += 1
    end
    zr_hash_iter_leave(h)
  end

  # Hash#any? with a block, which takes the pair as `each` gives it.
  #: (value) -> value
  def zr_hash_any_m(h)
    blk = zr_given_block()
    pairless = zr_block_takes_pair(blk)
    zr_hash_iter_enter(h)
    last = zr_hash_walk_end(h)
    i = zr_hash_first(h)
    while i < RHash[h].len && i < last
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        r = pairless ? zr_yield2(blk, HEntry[e].key, HEntry[e].value) : zr_yield1(blk, zr_hash_assoc(e))
        if r != QFALSE && r != QNIL
          zr_hash_iter_leave(h)
          return r == QUNDEF ? r : Machine.value(QTRUE)
        end
      end
      i += 1
    end
    return Machine.value(QUNDEF) if zr_hash_iter_leave(h) == QUNDEF
    Machine.value(QFALSE)
  end

  # Takes each pair out of `h` for which the block's value is not true
  # (select!), or is true (reject!). Returns `h`.
  #: (value) -> value
  def zr_hash_keep_if_m(h)
    zr_hash_walk(h, zr_given_block(), WALK_KEEP)
  end

  #: (value) -> value
  def zr_hash_delete_if_m(h)
    zr_hash_walk(h, zr_given_block(), WALK_DROP)
  end

  # transform_values_foreach_replace: gives the block the value of each
  # pair, and puts the block's value in its place.
  #: (value) -> value
  def zr_hash_transform_values_m(h)
    zr_hash_walk(h, zr_given_block(), WALK_REPLACE)
  end

  # rb_hash_transform_keys: a new Hash with each value of `h` under the new
  # key of its pair. `mapping` is a Hash, or nil when none was given.
  #: (value, value) -> value
  def zr_hash_transform_keys_m(h, mapping)
    blk = zr_given_block()
    out = zr_hash_new_for(RHash[h].live)
    zr_hash_iter_enter(h)
    r = out
    last = zr_hash_walk_end(h)
    i = zr_hash_first(h)
    while r != QUNDEF && i < RHash[h].len && i < last
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        value = HEntry[e].value
        r = zr_hash_new_key(HEntry[e].key, mapping, blk)
        if r != QUNDEF
          r = zr_hash_set(out, r, value)
        end
      end
      i += 1
    end
    left = zr_hash_iter_leave(h)
    r == QUNDEF || left == QUNDEF ? Machine.value(QUNDEF) : out
  end

  # The new key of a pair with the key `key`: what `mapping` has for it, else
  # what the block gives, else `key`.
  #: (value, value, value) -> value
  def zr_hash_new_key(key, mapping, blk)
    if mapping != QNIL
      e = zr_hash_entry(mapping, key)
      if e == HASH_RAISED
        return Machine.value(QUNDEF)
      end
      if e != 0
        return HEntry[e].value
      end
    end
    blk == QNIL ? key : zr_yield1(blk, key)
  end

  # rb_hash_transform_keys_bang: each pair leaves `h` and comes back under its
  # new key, in the order of the pairs. A key that a pair before it has
  # moved to stays.
  #: (value, value) -> value
  def zr_hash_transform_keys_bang_m(h, mapping)
    blk = zr_given_block()
    pairs = zr_hash_flat_m(h)
    return pairs if pairs == QUNDEF
    moved = zr_hash_new_for(RHash[h].live)
    i = 0
    while i < RArray[pairs].len
      key = zr_ary_at(pairs, i)
      to = zr_hash_new_key(key, mapping, blk)
      return to if to == QUNDEF
      e = zr_hash_entry(moved, key)
      if e == HASH_RAISED || (e == 0 && zr_hash_delete_m(h, key) == QUNDEF)
        return Machine.value(QUNDEF)
      end
      if zr_hash_set(h, to, zr_ary_at(pairs, i + 1)) == QUNDEF || zr_hash_set(moved, to, Machine.value(QNIL)) == QUNDEF
        return Machine.value(QUNDEF)
      end
      i += 2
    end
    h
  end

  # hash_le: whether each pair of `h` is a pair of `other`.
  #: (value, value) -> value
  def zr_hash_within_m(h, other)
    if RHash[h].live > RHash[other].live
      return Machine.value(QFALSE)
    end
    zr_hash_iter_enter(h)
    r = zr_hash_equal_entries(h, other, Machine.id(:==))
    zr_hash_iter_leave(h) == QUNDEF ? Machine.value(QUNDEF) : r
  end

  # These change the entry in its place, with no lookup: a key's own `hash`
  # and `eql?` do not run, and a key that changed after it was stored is
  # found too.
  #: (value, value, word) -> value
  def zr_hash_walk(h, blk, how)
    zr_hash_iter_enter(h)
    r = h
    last = how == WALK_REPLACE ? HASH_MOST : zr_hash_walk_end(h)
    i = zr_hash_first(h)
    while r != QUNDEF && i < RHash[h].len && i < last
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        if how == WALK_REPLACE
          r = zr_yield1(blk, HEntry[e].value)
        else
          r = zr_yield2(blk, HEntry[e].key, HEntry[e].value)
        end
        if r != QUNDEF && (how == WALK_REPLACE || (r != QFALSE && r != QNIL) == (how == WALK_DROP))
          r = zr_hash_walk_change(h, i, r, how == WALK_REPLACE)
        end
      end
      i += 1
    end
    left = zr_hash_iter_leave(h)
    if RHash[h].live == 0 && RHash[h].iter == 0
      zr_hash_release(h)
    end
    r == QUNDEF ? r : left
  end

  # Changes the entry `i` of `h` after the block gave `v` for it. The block
  # may have frozen `h`, or changed its table.
  #: (value, word, value, bool) -> value
  def zr_hash_walk_change(h, i, v, replace)
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    e = zr_hash_at(h, i)
    if i < RHash[h].len && zr_hash_live_p(e)
      if replace
        zr_hash_change(h, e, v)
      else
        zr_hash_remove(h, e)
      end
    end
    h
  end

  # rb_hash_to_h_block: a new Hash of the pair that the block gives for each
  # pair of `h`.
  #: (value) -> value
  def zr_hash_to_h_m(h)
    zr_hash_mapped(h, zr_given_block())
  end

  # The same with the block `blk`, for ENV.
  #: (value, value) -> value
  def zr_hash_mapped(h, blk)
    out = zr_hash_new_for(RHash[h].live)
    zr_hash_iter_enter(h)
    r = out
    last = zr_hash_walk_end(h)
    i = zr_hash_first(h)
    while r != QUNDEF && i < RHash[h].len && i < last
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        r = zr_yield2(blk, HEntry[e].key, HEntry[e].value)
        if r != QUNDEF
          r = zr_hash_set_pair(out, r)
        end
      end
      i += 1
    end
    left = zr_hash_iter_leave(h)
    r == QUNDEF || left == QUNDEF ? Machine.value(QUNDEF) : out
  end

  # Adds the elements of the Array `ary` to `h` up to the first one that is no
  # plain pair, and returns how many there are.
  #: (value, value) -> value
  def zr_hash_set_pairs_m(h, ary)
    i = 0
    while i < RArray[ary].len
      pair = zr_ary_at(ary, i)
      if !zr_cell_p(pair, T_ARRAY) || RArray[pair].len != 2
        break
      end
      r = zr_hash_set(h, zr_ary_at(pair, 0), zr_ary_at(pair, 1))
      return r if r == QUNDEF
      i += 1
    end
    zr_fix(i)
  end

  # rb_hash_set_pair: adds the pair `given`, an Array of two elements or
  # what converts to one, to `h`.
  #: (value, value) -> value
  def zr_hash_set_pair(h, given)
    pair = zr_check_ary(given)
    return pair if pair == QUNDEF
    if pair == QNIL || RArray[pair].len != 2
      return zr_hash_no_pair(given, pair)
    end
    zr_hash_set(h, zr_ary_at(pair, 0), zr_ary_at(pair, 1))
  end

  # The error for a `given` that is no pair. `pair` is the Array that it
  # converts to, or nil.
  #: (value, value) -> value
  def zr_hash_no_pair(given, pair)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if pair == QNIL
      zr_buf_push(b, Machine.bytes("wrong element type "), 19)
      zr_buf_cname(b, given)
      zr_buf_push(b, Machine.bytes(" (expected array)"), 17)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    zr_buf_push(b, Machine.bytes("element has wrong array length (expected 2, was "), 48)
    zr_buf_long(b, RArray[pair].len)
    zr_buf_byte(b, 41)
    zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
  end
  slow :zr_hash_no_pair

  # --- walks over keys that the call gives ---------------------------------------

  #: (value, word, ptr, value, value) -> value
  def zr_hash_values_at(recv, argc, argv, cref, blk)
    out = zr_ary_new(argc)
    i = 0
    while i < argc
      v = zr_hash_get(recv, Machine.value(Machine.load64(argv + (i * 8), 0)))
      return v if v == QUNDEF
      zr_ary_push(out, v)
      i += 1
    end
    out
  end

  #: (value, word, ptr, value, value) -> value
  def zr_hash_fetch_values(recv, argc, argv, cref, blk)
    out = zr_ary_new(argc)
    i = 0
    while i < argc
      v = zr_hash_fetch(recv, 1, argv + (i * 8), cref, blk)
      return v if v == QUNDEF
      zr_ary_push(out, v)
      i += 1
    end
    out
  end

  # rb_hash_slice: a plain Hash with the pairs of those keys.
  #: (value, word, ptr, value, value) -> value
  def zr_hash_slice(recv, argc, argv, cref, blk)
    out = zr_hash_new_for(argc < RHash[recv].live ? argc : RHash[recv].live)
    zr_hash_set_ar_bound(out, RHash[recv].live == 0 ? 0 : argc)
    if (RBasic[recv].flags & FL_IDENTITY) != 0
      zr_hash_compare_by_identity(out)
    end
    i = 0
    while i < argc
      key = Machine.value(Machine.load64(argv + (i * 8), 0))
      e = zr_hash_entry(recv, key)
      if e == HASH_RAISED || (e != 0 && zr_hash_set(out, key, HEntry[e].value) == QUNDEF)
        return Machine.value(QUNDEF)
      end
      i += 1
    end
    out
  end

  # rb_hash_except: a plain Hash with all pairs but those of the keys.
  #: (value, word, ptr, value, value) -> value
  def zr_hash_except(recv, argc, argv, cref, blk)
    out = zr_hash_table_copy_m(recv)
    return out if out == QUNDEF
    i = 0
    while i < argc
      e = zr_hash_entry_asked(out, Machine.value(Machine.load64(argv + (i * 8), 0)))
      if e == HASH_RAISED
        return Machine.value(QUNDEF)
      end
      if e != 0
        zr_hash_remove(out, e)
      end
      i += 1
    end
    out
  end

  # hash_dup_with_compare_by_id: a plain Hash with a copy of the table and
  # compare_by_identity, and no default. The keys are not hashed again.
  #: (value) -> value
  def zr_hash_table_copy_m(h)
    out = zr_hash_new_copy(h)
    return out if out == QUNDEF
    RBasic[out].flags = RBasic[out].flags | (RBasic[h].flags & (FL_IDENTITY | FL_HASH_ST))
    out
  end

  # `Hash[h]` for an `h` that does not compare by identity: a Hash of the
  # class `klass` with the pairs of `h`, and nothing else of it.
  #: (value, value) -> value
  def zr_hash_made_from_m(klass, h)
    out = zr_hash_new_copy(h)
    return out if out == QUNDEF
    RBasic[out].klass = klass
    out
  end

  # hash_dup into the class Hash: the pairs, default and compare_by_identity
  # of `h`, which is of a subclass.
  #: (value) -> value
  def zr_hash_plain_m(h)
    out = zr_hash_new_copy(h)
    return out if out == QUNDEF
    zr_hash_copy_ifnone(out, h)
    RBasic[out].flags = RBasic[out].flags | (RBasic[h].flags & FL_IDENTITY)
    out
  end

  # rb_hash_invert: a Hash with the values as keys, each with its key.
  #: (value) -> value
  def zr_hash_invert_m(h)
    out = zr_hash_new_for(RHash[h].live)
    zr_hash_iter_enter(h)
    r = out
    i = zr_hash_first(h)
    while r != QUNDEF && i < RHash[h].len
      e = zr_hash_at(h, i)
      if zr_hash_live_p(e)
        r = zr_hash_set(out, HEntry[e].value, HEntry[e].key)
      end
      i += 1
    end
    zr_hash_iter_leave(h) == QUNDEF || r == QUNDEF ? Machine.value(QUNDEF) : out
  end
end
