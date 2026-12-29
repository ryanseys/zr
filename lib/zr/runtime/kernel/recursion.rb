module Zr::Kern
  # A guard that stops a method from entering itself again on the same
  # object, as `inspect` does on an Array that contains itself. This is
  # CRuby's rb_exec_recursive. A paired guard (rb_exec_recursive_paired)
  # is for a comparison: it finds a recursion only when the same two
  # objects come together again. The task keeps the active guards in one
  # flat Array. Each guard record is GUARD_ROW words: the object, the
  # method, and the paired object (undef for an unpaired guard).
  GUARD_ROW = 3
  # Once the Array has this many words, a Hash keeps the number of guards
  # on each object, and a new guard reads the records back to the first one
  # on its object only: data can be a hundred thousand levels deep.
  GUARDS_COUNTED = GUARD_ROW * 64

  # Whether `mid` on `obj` is already active, paired or not. If it is not,
  # this adds a guard record, which stays until `zr_guard_leave`.
  #: (value, word) -> bool
  def zr_guard_enter(obj, mid)
    zr_guard_enter_paired(obj, Machine.value(QUNDEF), mid)
  end

  # Whether `mid` on `obj` and `other` is already active. An unpaired
  # query (`other` undef) matches each guard on `obj`.
  #: (value, value, word) -> bool
  def zr_guard_enter_paired(obj, other, mid)
    t = zr_task()
    list = Task[t].guards
    if list == QNIL
      list = zr_ary_new(GUARD_ROW * 4)
      # Its rows hold undef for a guard with no pair, which no program can
      # read, so ObjectSpace does not give it out (a hidden object).
      RBasic[list].flags = RBasic[list].flags | FL_CONCEALED
      Task[t].guards = list
    end
    name = zr_sym(mid)
    counts = Task[t].guard_counts
    i = RArray[list].len
    left = counts == QNIL ? i : zr_guards_on(counts, obj)
    while left > 0 && i > 0
      i -= GUARD_ROW
      if zr_ary_at(list, i) == obj
        if zr_ary_at(list, i + 1) == name && (other == QUNDEF || zr_ary_at(list, i + 2) == other)
          return true
        end
        left -= 1
      end
    end
    if other == QUNDEF && zr_guard_listed(Task[t].recursive, name, obj)
      return true
    end
    zr_ary_push(list, obj)
    zr_ary_push(list, name)
    zr_ary_push(list, other)
    if counts == QNIL
      Task[t].guard_counts = zr_guard_counts(list)
    else
      zr_guard_count(counts, obj, 1)
    end
    false
  end

  # The Hash with the number of guards on each object of `list`, or nil
  # when these are few.
  #: (value) -> value
  def zr_guard_counts(list)
    if list == QNIL || RArray[list].len < GUARDS_COUNTED
      return Machine.value(QNIL)
    end
    counts = zr_hash_new()
    RBasic[counts].flags = RBasic[counts].flags | FL_IDENTITY | FL_CONCEALED
    i = 0
    while i < RArray[list].len
      zr_guard_count(counts, zr_ary_at(list, i), 1)
      i += GUARD_ROW
    end
    counts
  end

  # The number of guards on `obj`.
  #: (value, value) -> word
  def zr_guards_on(counts, obj)
    count = zr_hash_lookup(counts, obj)
    count == QUNDEF ? 0 : zr_fix2long(count)
  end

  # Adds `n` to the number of guards on `obj`.
  #: (value, value, word) -> void
  def zr_guard_count(counts, obj, n)
    count = zr_guards_on(counts, obj) + n
    if count == 0
      zr_hash_delete_m(counts, obj)
    else
      zr_hash_store(counts, obj, zr_fix(count))
    end
  end

  # Whether the program listed `obj` under the method `name` in the
  # fiber's `:__recursive_key__` Hash, as pp's push_inspect_key does:
  # `hash[name][obj]`, which CRuby's recursive_check reads. Only an
  # identity Hash counts, so the lookup runs no Ruby code.
  #: (value, value, value) -> bool
  def zr_guard_listed(hash, name, obj)
    if !zr_cell_p(hash, T_HASH) || (RBasic[hash].flags & FL_IDENTITY) == 0
      return false
    end
    list = zr_hash_lookup(hash, name)
    if !zr_cell_p(list, T_HASH) || (RBasic[list].flags & FL_IDENTITY) == 0
      return false
    end
    zr_hash_lookup(list, obj) != QUNDEF
  end

  # Removes the last guard record. Guards nest.
  #: (value, word) -> void
  def zr_guard_leave(obj, mid)
    t = zr_task()
    list = Task[t].guards
    n = RArray[list].len - GUARD_ROW
    if Task[t].guard_counts != QNIL
      zr_guard_uncount(t, zr_ary_at(list, n), n)
    end
    RArray[list].len = n
  end

  # The last guard, on `obj`, ends. `n` words of others stay.
  #: (ptr, value, word) -> void
  def zr_guard_uncount(t, obj, n)
    if n == 0
      Task[t].guard_counts = Machine.value(QNIL)
    else
      zr_guard_count(Task[t].guard_counts, obj, -1)
    end
  end

  # The guards as core primitives. `Primitive.zr_recursive_enter(self,
  # :inspect)` returns true inside a recursion.
  # `zr_recursive_enter_paired(self, other, :eql?)` returns true inside a
  # recursion on the same pair.
  #: (value, value) -> value
  def zr_recursive_enter(obj, name)
    zr_bool(zr_guard_enter(obj, zr_sym2id(name)))
  end

  #: (value, value, value) -> value
  def zr_recursive_enter_paired(obj, other, name)
    zr_bool(zr_guard_enter_paired(obj, other, zr_sym2id(name)))
  end

  #: (value, value) -> value
  def zr_recursive_leave(obj, name)
    zr_guard_leave(obj, zr_sym2id(name))
    Machine.value(QNIL)
  end

  # The fiber's `:__recursive_key__`, and its writer (threadptr_local_aset).
  #: () -> value
  def zr_recursive_hash
    Task[zr_task()].recursive
  end

  #: (value) -> value
  def zr_recursive_hash_set(hash)
    Task[zr_task()].recursive = hash
    hash
  end
end
