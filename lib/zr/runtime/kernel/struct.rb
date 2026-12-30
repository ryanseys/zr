module Zr::Kern
  # Struct and Data (lib/zr/runtime/core/struct.rb, lib/zr/runtime/core/data.rb).
  #
  # An instance has the type T_STRUCT and the layout of a plain object
  # (shape.rb). Its first values are its members, in the order of its class.
  # It has all of them from the start: nil until something sets one. The
  # name of each is its position (zr_member_id), so all struct classes share
  # the same shapes, and no program can name one. The instance variables of
  # a program come after them.
  #
  # A class has the names of the members in its hidden instance variable
  # `__members__`, and their number in `ClassExt.nmembers`. The header that
  # its instances get (`ClassExt.obj_flags`) has the shape of the members.
  # Thus a member has the same place in all instances of a class, and a site
  # that knows the class finds it where the last one was (FORM_READER).
  #
  # A cell has room for 30 values. The other members of a larger struct are
  # in the table of the object, the first ones there (zr_struct_at).
  #
  # Each member reader and writer is a method entry of its own, as for
  # attr_accessor. `fn` contains the member's index. An accessor has no
  # frame, so its arity error comes from the caller, and a trace sees a C
  # call.
  KIND_STRUCT_AREF = 10
  KIND_STRUCT_ASET = 11

  # The name of the value of the member `i`.
  #: (word) -> word
  def zr_member_id(i)
    digits = Machine.slot(24)
    zr_intern(digits, zr_long_digits(i, digits))
  end

  # Makes `klass`, a new class under Struct or Data, a class whose
  # instances have the Array `members`. Its members are the first instance
  # variable that it gets (zr_struct_row).
  #: (value, value) -> value
  def zr_struct_define(klass, members)
    zr_state_set(klass, zr_sym(Machine.id(:__members__)), members)
    n = RArray[members].len
    row = 0
    len = 0
    while len < n && len < zr_slot_room(SLOT_LAST)
      child = zr_shape_child(row, zr_member_id(len))
      if child == 0
        break
      end
      row = child
      len += 1
    end
    ext = RClass[klass].ext
    ClassExt[ext].alloc = ALLOC_STRUCT
    ClassExt[ext].nmembers = n
    ClassExt[ext].fields = ClassExt[ext].fields + n
    ClassExt[ext].obj_flags = T_STRUCT | FL_ALLOCATED | SHAPED | (row << SHAPE_ROW_SHIFT) | (len << SHAPE_LEN_SHIFT)
    zr_class_expect(ext)
    Machine.value(QNIL)
  end

  # Makes an instance of `klass`: the first members are the `argc` Values at
  # `argv`, and the others nil. Its header also gets the flags `more`.
  #: (value, word, ptr, word) -> value
  def zr_struct_made(klass, argc, argv, more)
    ext = RClass[klass].ext
    flags = ClassExt[ext].obj_flags | more
    beside = ClassExt[ext].nmembers - zr_shape_len(flags)
    s = zr_alloc_in(flags, klass, zr_slot_class(zr_obj_slot(flags)))
    n = zr_shape_len(flags)
    i = 0
    while i < n && i < argc
      Machine.store64(zr_obj_field(s, i), 0, Machine.load64(argv + (i * 8), 0))
      i += 1
    end
    while i < n
      Machine.store64(zr_obj_field(s, i), 0, Machine.word(QNIL))
      i += 1
    end
    beside == 0 ? s : zr_struct_beside(s, n + beside, argc, argv)
  end

  # Gives the new struct `s` its members from the first one that has no
  # place in the cell up to `size`, in its table.
  #: (value, word, word, ptr) -> value
  def zr_struct_beside(s, size, argc, argv)
    i = zr_shape_len(RBasic[s].flags)
    while i < size
      zr_ivtab_append(zr_exivar_tab_for_write(s), zr_member_id(i), i < argc ? Machine.value(Machine.load64(argv + (i * 8), 0)) : Machine.value(QNIL))
      i += 1
    end
    zr_write_barrier_all(s)
    s
  end

  # The makers of a site whose `new` has only this to do (zr_maker). Each
  # returns false for a call that is not a usual one, and Class#new, or
  # Data's `new`, then does it all.
  #
  # `Struct.new(...).new`: values by position, or only keywords.
  #: (value, word, ptr) -> value
  def zr_struct_make(klass, argc, argv)
    kw = Task[zr_task()].kw
    if kw != 0
      return zr_struct_make_named(klass, argc, argv)
    end
    argc > ClassExt[RClass[klass].ext].nmembers ? Machine.value(QFALSE) : zr_struct_made(klass, argc, argv, 0)
  end

  # The same with keywords or no argument, for a class made with
  # `keyword_init: true` too.
  #: (value, word, ptr) -> value
  def zr_struct_make_named(klass, argc, argv)
    kw = Task[zr_task()].kw
    if kw == 0
      return argc == 0 ? zr_struct_made(klass, 0, Machine.ptr(0), 0) : Machine.value(QFALSE)
    end
    if kw <= KW_LENT || argc != Machine.load64(kw, 0)
      return Machine.value(QFALSE)
    end
    zr_struct_made_named(klass, argc, argv, 0)
  end

  # `new` of a Data class: one value for each member, by position or by
  # name.
  #: (value, word, ptr) -> value
  def zr_data_make(klass, argc, argv)
    # While allocations are traced, the object is one that `new` made.
    if argc != ClassExt[RClass[klass].ext].nmembers || AllocTrace[zr_alloc_trace()].on != 0
      return Machine.value(QFALSE)
    end
    kw = Task[zr_task()].kw
    if kw == 0
      return zr_struct_made(klass, argc, argv, FL_FREEZE)
    end
    if kw <= KW_LENT || argc != Machine.load64(kw, 0)
      return Machine.value(QFALSE)
    end
    zr_struct_made_named(klass, argc, argv, FL_FREEZE)
  end

  # Makes an instance of `klass` from a table of `argc` keywords
  # (Task.kw), whose values are at `argv`. Returns false when one of them is
  # not a member, or names the same member as another.
  #: (value, word, ptr, word) -> value
  def zr_struct_made_named(klass, argc, argv, more)
    names = Task[zr_task()].kw + 8
    members = zr_struct_members(klass)
    n = RArray[members].len
    if n > 62
      return Machine.value(QFALSE)
    end
    s = zr_struct_made(klass, 0, Machine.ptr(0), more)
    seen = 0
    i = 0
    while i < argc
      name = zr_sym(Machine.load64(names + (i * 8), 0))
      # The names of most calls are in the order of the members.
      at = i
      if at >= n || zr_ary_at(members, at) != name
        at = 0
        while at < n && zr_ary_at(members, at) != name
          at += 1
        end
      end
      if at == n || ((seen >> at) & 1) != 0
        return Machine.value(QFALSE)
      end
      seen = seen | (1 << at)
      zr_struct_put(s, at, Machine.value(Machine.load64(argv + (i * 8), 0)))
      i += 1
    end
    Task[zr_task()].kw = 0
    s
  end

  # The number of members of the struct `s`.
  #: (value) -> word
  def zr_struct_size(s)
    ClassExt[RClass[zr_real_class(s)].ext].nmembers
  end

  # The address of the member `i` of the struct `s`. A struct with members in
  # its table gets no more values in its cell (zr_obj_field_add), so the
  # number of these tells where the member is.
  #: (value, word) -> ptr
  def zr_struct_at(s, i)
    n = zr_shape_len(RBasic[s].flags)
    if i < n
      zr_obj_field(s, i)
    else
      IvTab[zr_exivar_tab(s)].rows + ((i - n) * IvEntry.size) + 8
    end
  end

  # The member `i` of the struct `s`.
  #: (value, word) -> value
  def zr_struct_get(s, i)
    Machine.value(Machine.load64(zr_struct_at(s, i), 0))
  end

  # Sets the member `i` of the struct `s`, frozen or not.
  #: (value, word, value) -> void
  def zr_struct_put(s, i, v)
    Machine.store64(zr_struct_at(s, i), 0, Machine.word(v))
    zr_write_barrier(s, v)
  end

  # Sets the member `i` of the struct `s` for a program.
  #: (value, word, value) -> value
  def zr_struct_set(s, i, v)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    zr_struct_put(s, i, v)
    v
  end

  inline :zr_struct_get
  inline :zr_struct_put

  # Defines a public reader on `klass` for each member of `members`, with
  # no source location, as ruby does.
  #: (value, value) -> value
  def zr_struct_readers(klass, members)
    i = 0
    while i < RArray[members].len
      mid = zr_sym2id(zr_ary_at(members, i))
      r = zr_define_method_as(klass, mid, Machine.ptr(i), 0, KIND_STRUCT_AREF, 0, Machine.value(QNIL), VIS_PUBLIC)
      return r if r == QUNDEF
      i += 1
    end
    Machine.value(QNIL)
  end

  # Defines a public writer `member=` on `klass` for each member of `members`.
  #: (value, value) -> value
  def zr_struct_writers(klass, members)
    i = 0
    while i < RArray[members].len
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      id = zr_sym2id(zr_ary_at(members, i))
      zr_buf_sym(b, id)
      zr_buf_byte(b, 61)
      # The writer is named in the encoding of the member.
      setter = zr_intern_tagged(Buf[b].ptr, Buf[b].len, zr_symbol_tag(id))
      zr_buf_free(b)
      r = zr_define_method_as(klass, setter, Machine.ptr(i), 1, KIND_STRUCT_ASET, 0, Machine.value(QNIL), VIS_PUBLIC)
      return r if r == QUNDEF
      i += 1
    end
    Machine.value(QNIL)
  end

  # Runs a reader entry that a site finds and does not read in place
  # (FORM_READER).
  #: (value, word, ptr, ptr, value, value) -> value
  def zr_struct_aref_fn(recv, argc, argv, e, blk, found)
    if argc != 0
      return zr_wrong_arity(argc, 0)
    end
    Task[zr_task()].kw = 0
    zr_struct_get(recv, Machine.word(MEntry[e].fn))
  end

  # The same for a writer entry.
  #: (value, word, ptr, ptr, value, value) -> value
  def zr_struct_aset_fn(recv, argc, argv, e, blk, found)
    if argc != 1
      return zr_wrong_arity(argc, 1)
    end
    Task[zr_task()].kw = 0
    zr_struct_set(recv, Machine.word(MEntry[e].fn), Machine.value(Machine.load64(argv, 0)))
  end

  # The values of the members of `s` in a new Array.
  #: (value) -> value
  def zr_struct_values(s)
    n = zr_struct_size(s)
    values = zr_ary_new(n)
    i = 0
    while i < n
      Machine.store64(RArray[values].ptr + (i * 8), 0, Machine.word(zr_struct_get(s, i)))
      i += 1
    end
    RArray[values].len = n
    values
  end

  # `to_h` without a block: the members of `s` under their names, which are
  # all different, so no key is looked up.
  #: (value) -> value
  def zr_struct_to_h_m(s)
    n = zr_struct_size(s)
    names = zr_struct_members(zr_real_class(s))
    h = zr_hash_new_filled(n)
    e = RHash[h].entries
    i = 0
    # The new Hash is a young cell, so its entries need no write barrier.
    while i < n
      name = zr_ary_at(names, i)
      HEntry[e].key = name
      HEntry[e].value = zr_struct_get(s, i)
      HEntry[e].hash = zr_word_code(name)
      e += HEntry.size
      i += 1
    end
    zr_hash_filled(h, n)
  end

  # `deconstruct_keys` for the Symbols that `keys` begins with, up to the
  # first that names no member: stores those members of `s` in `h`, and
  # returns how many there are.
  #: (value, value, value) -> value
  def zr_struct_part_m(s, keys, h)
    names = zr_struct_members(zr_real_class(s))
    n = zr_struct_size(s)
    i = 0
    while i < RArray[keys].len
      key = zr_ary_at(keys, i)
      at = 0
      while at < n && zr_ary_at(names, at) != key
        at += 1
      end
      if at == n
        break
      end
      zr_hash_store(h, key, zr_struct_get(s, at))
      i += 1
    end
    zr_fix(i)
  end

  # Gives the struct `s` the members of `other`, which has as many.
  #: (value, value) -> value
  def zr_struct_take(s, other)
    n = zr_struct_size(s)
    i = 0
    while i < n
      zr_struct_put(s, i, zr_struct_get(other, i))
      i += 1
    end
    s
  end

  # Sets each member of `s` to nil. Raises when `s` is frozen.
  #: (value) -> value
  def zr_struct_clear(s)
    if zr_modify_frozen_p(s)
      return zr_frozen_error(s)
    end
    n = zr_struct_size(s)
    i = 0
    while i < n
      zr_struct_put(s, i, Machine.value(QNIL))
      i += 1
    end
    Machine.value(QNIL)
  end

  # For the core library: the number of members, and one member.
  #: (value) -> value
  def zr_struct_size_m(s)
    zr_fix(zr_struct_size(s))
  end

  #: (value, value) -> value
  def zr_struct_get_m(s, i)
    zr_struct_get(s, zr_fix2long(i))
  end

  #: (value, value, value) -> value
  def zr_struct_put_m(s, i, v)
    zr_struct_put(s, zr_fix2long(i), v)
    v
  end

  # Returns the members of a struct or Data class: the `__members__` of the
  # nearest class that has them, as rb_struct_members reads them. Returns
  # nil for a class with none (Struct and Data themselves).
  #: (value) -> value
  def zr_struct_members(klass)
    e = zr_struct_row(klass)
    e == 0 ? Machine.value(QNIL) : IvEntry[e].value
  end

  # Returns the ivar entry of `__members__` in the nearest class that has
  # one, or 0. `Struct.new` and `Data.define` set it first, so the first
  # entry is the guess, and a scan finds it in all other cases. A `new`
  # reads the members, and a hash lookup for each class on the way cost a
  # quarter of the time of `Struct.new(...).new(...)`.
  #: (value) -> ptr
  def zr_struct_row(klass)
    while klass != QNIL
      t = Machine.ptr(ClassExt[RClass[klass].ext].iv)
      if IvTab[t].len > 0
        if IvEntry[IvTab[t].rows].id == Machine.id(:__members__)
          return IvTab[t].rows
        end
        e = zr_ivtab_row(t, Machine.id(:__members__))
        return e if e != 0
      end
      klass = RClass[klass].superclass
    end
    Machine.ptr(0)
  end

  # Gives the struct `s`, whose class has the Array `members`, the values
  # that keywords name: the Hash `h`. Each other member is nil. Returns false
  # when the Hash has something else than members, true, or undef when a
  # key's own `eql?` raised.
  #: (value, value, value) -> value
  def zr_struct_fill_named(s, members, h)
    found = 0
    i = 0
    while i < RArray[members].len
      e = zr_hash_entry(h, zr_ary_at(members, i))
      if e == HASH_RAISED
        return Machine.value(QUNDEF)
      end
      if e == 0
        zr_struct_put(s, i, Machine.value(QNIL))
      else
        zr_struct_put(s, i, HEntry[e].value)
        found += 1
      end
      i += 1
    end
    zr_bool(found == RHash[h].live)
  end

  # `Struct#initialize`, as rb_struct_initialize_m. This does the two usual
  # calls: values by position, and only keywords that name members, where
  # the class takes them. All other calls (a frozen struct, a keyword that
  # is not a member, values by position to a class made with
  # `keyword_init: true`, too many values) go to the core's
  # `initialize_members` (lib/zr/runtime/core/struct.rb), which binds them
  # or raises.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_initialize(recv, argc, argv, cref, blk)
    kw = zr_kw_take()
    klass = zr_real_class(recv)
    if !zr_modify_frozen_p(recv)
      n = ClassExt[RClass[klass].ext].nmembers
      if kw == 0 && argc <= n && (argc == 0 || zr_struct_keyword_init(klass) != QTRUE)
        i = 0
        while i < n
          zr_struct_put(recv, i, i < argc ? Machine.value(Machine.load64(argv + (i * 8), 0)) : Machine.value(QNIL))
          i += 1
        end
        return Machine.value(QNIL)
      end
      if kw != 0 && argc == 1 && zr_struct_keyword_init(klass) != QFALSE
        done = zr_struct_fill_named(recv, zr_struct_members(klass), Machine.value(Machine.load64(argv, 0)))
        if done != QFALSE
          return done == QUNDEF ? done : Machine.value(QNIL)
        end
      end
    end
    Task[zr_task()].kw = kw
    zr_core_send(recv, Machine.id(:initialize_members), argc, argv)
  end

  # The `keyword_init:` of a struct class: the `__keyword_init__` of the
  # class that has the members, as rb_struct_s_keyword_init reads it.
  # `Struct.new` sets it second, so the second entry is the guess.
  #: (value) -> value
  def zr_struct_keyword_init(klass)
    while klass != QNIL
      t = Machine.ptr(ClassExt[RClass[klass].ext].iv)
      rows = IvTab[t].rows
      if IvTab[t].len > 1 && IvEntry[rows].id == Machine.id(:__members__) && IvEntry[rows + IvEntry.size].id == Machine.id(:__keyword_init__)
        return IvEntry[rows + IvEntry.size].value
      end
      if IvTab[t].len > 0 && zr_ivtab_row(t, Machine.id(:__members__)) != 0
        v = zr_ivtab_get(t, Machine.id(:__keyword_init__))
        return v == QUNDEF ? Machine.value(QNIL) : v
      end
      klass = RClass[klass].superclass
    end
    Machine.value(QNIL)
  end

  # `Struct#to_a`, `deconstruct` and `values`: a new Array of the values.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_to_a(recv, argc, argv, cref, blk)
    zr_struct_values(recv)
  end

  # `Struct#initialize_copy`, which fills a `dup` or a `clone`: the copy has
  # nil for each member. A copy from anything but a struct of the same class
  # goes to the core's `initialize_copy_members`, which checks it as
  # Kernel#initialize_copy does, and so does a frozen copy.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_initialize_copy(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_special_p(other) || zr_real_class(other) != zr_real_class(recv) || zr_modify_frozen_p(recv)
      return zr_core_send(recv, Machine.id(:initialize_copy_members), 1, argv)
    end
    zr_struct_take(recv, other)
  end

  # `Struct#size` and `length`.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_length(recv, argc, argv, cref, blk)
    zr_fix(zr_struct_size(recv))
  end

  # The index of the member that `key` names, a Symbol or an index inside
  # the struct, or -1 for any other key.
  #: (value, value) -> word
  def zr_struct_pos(s, key)
    if zr_symbol_p(key)
      members = zr_struct_members(zr_real_class(s))
      i = 0
      while i < RArray[members].len
        if zr_ary_at(members, i) == key
          return i
        end
        i += 1
      end
    elsif zr_fixnum_p(key)
      n = zr_struct_size(s)
      i = zr_fix2long(key)
      if i < 0
        i += n
      end
      if i >= 0 && i < n
        return i
      end
    end
    0 - 1
  end

  # `Struct#[]`. The core's `member_at` converts the other keys, or raises.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_aref(recv, argc, argv, cref, blk)
    i = zr_struct_pos(recv, Machine.value(Machine.load64(argv, 0)))
    i < 0 ? zr_core_send(recv, Machine.id(:member_at), 1, argv) : zr_struct_get(recv, i)
  end

  # `Struct#[]=`, with the core's `member_at_set`.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_aset(recv, argc, argv, cref, blk)
    i = zr_struct_pos(recv, Machine.value(Machine.load64(argv, 0)))
    if i < 0
      return zr_core_send(recv, Machine.id(:member_at_set), 2, argv)
    end
    zr_struct_set(recv, i, Machine.value(Machine.load64(argv, 8)))
  end

  # `Struct#==`, and Data's (rb_struct_equal): the same class, and `==` for
  # each pair of members.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_eq(recv, argc, argv, cref, blk)
    zr_struct_same(recv, Machine.value(Machine.load64(argv, 0)), Machine.id(:==))
  end

  # The same with `eql?` (rb_struct_eql).
  #: (value, word, ptr, value, value) -> value
  def zr_struct_eql(recv, argc, argv, cref, blk)
    zr_struct_same(recv, Machine.value(Machine.load64(argv, 0)), Machine.id(:eql?))
  end

  # Whether the struct `a` and `b` have the same class, and the method `mid`
  # is true for each pair of members. The same pair of structs inside its
  # own comparison is a recursion, and equal (rb_exec_recursive_paired).
  # Only a member that needs a call of its method can lead there, so the
  # guard starts at the first one.
  #: (value, value, word) -> value
  def zr_struct_same(a, b, mid)
    if a == b
      return Machine.value(QTRUE)
    end
    if !zr_cell_p(b, T_STRUCT) || zr_real_class(a) != zr_real_class(b)
      return Machine.value(QFALSE)
    end
    guarded = false
    r = Machine.value(QTRUE)
    n = zr_struct_size(a)
    i = 0
    while r == QTRUE && i < n
      x = zr_struct_get(a, i)
      y = zr_struct_get(b, i)
      r = zr_equal_leaf(x, y, mid)
      if r == QUNDEF
        if !guarded && zr_guard_enter_paired(a, b, mid)
          return Machine.value(QTRUE)
        end
        guarded = true
        r = zr_equal_send(x, y, mid)
      end
      i += 1
    end
    if guarded
      zr_guard_leave(a, mid)
    end
    r
  end

  # `Struct#hash`, and Data's (rb_struct_hash): the class's hash, then each
  # value's, as Array#hash joins them. The core's `Struct.hash_members` does
  # it when a value hashes with a call, because it has the guard against a
  # recursion.
  #: (value, word, ptr, value, value) -> value
  def zr_struct_hash(recv, argc, argv, cref, blk)
    seed = zr_rb_hash(zr_real_class(recv))
    return seed if seed == QUNDEF
    h = zr_fix2long(seed) & HASH_JOINED
    n = zr_struct_size(recv)
    i = 0
    while i < n
      v = zr_struct_get(recv, i)
      if !zr_special_p(v) && !zr_float_p(v) && zr_type(v) != T_STRING
        args = Machine.slot(16)
        Machine.store64(args, 0, Machine.word(recv))
        Machine.store64(args, 8, Machine.word(zr_fix(zr_fix2long(seed) & HASH_JOINED)))
        return zr_core_send(zr_core_class(Machine.id(:Struct)), Machine.id(:hash_members), 2, args)
      end
      h = zr_hash_join(h, zr_value_code(v))
      i += 1
    end
    zr_fix(h)
  end

  # Defines the two constructors on the singleton class of `klass`. Each is
  # `Class#new` as the core has it, whatever a program did to that name.
  #: (value) -> value
  def zr_struct_constructors(klass)
    zr_builtin(zr_singleton_class(klass), Machine.id(:new), Machine.addr(:zr_class_new_instance), 0 - 1)
    zr_builtin(zr_singleton_class(klass), Machine.id(:[]), Machine.addr(:zr_class_new_instance), 0 - 1)
    klass
  end

  # Defines the kernel's entries of Struct on `klass`, which is Struct.
  #: (value) -> value
  def zr_struct_builtins(klass)
    zr_builtin(klass, Machine.id(:initialize), Machine.addr(:zr_struct_initialize), 0 - 1)
    zr_builtin_private(klass, Machine.id(:initialize_copy), Machine.addr(:zr_struct_initialize_copy), 1)
    zr_builtin(klass, Machine.id(:to_a), Machine.addr(:zr_struct_to_a), 0)
    zr_builtin(klass, Machine.id(:deconstruct), Machine.addr(:zr_struct_to_a), 0)
    zr_builtin(klass, Machine.id(:values), Machine.addr(:zr_struct_to_a), 0)
    zr_builtin(klass, Machine.id(:size), Machine.addr(:zr_struct_length), 0)
    zr_builtin(klass, Machine.id(:length), Machine.addr(:zr_struct_length), 0)
    zr_builtin(klass, Machine.id(:[]), Machine.addr(:zr_struct_aref), 1)
    zr_builtin(klass, Machine.id(:[]=), Machine.addr(:zr_struct_aset), 2)
    zr_struct_equalities(klass)
  end

  # The entries that Struct and Data have both.
  #: (value) -> value
  def zr_struct_equalities(klass)
    zr_builtin(klass, Machine.id(:==), Machine.addr(:zr_struct_eq), 1)
    zr_builtin(klass, Machine.id(:eql?), Machine.addr(:zr_struct_eql), 1)
    zr_builtin(klass, Machine.id(:hash), Machine.addr(:zr_struct_hash), 0)
    klass
  end

  # Whether method entries of `kind` keep a data word in `fn` (an
  # accessor's ivar id, a struct member's index) in place of a function.
  #: (word) -> bool
  def zr_word_entry_p(kind)
    kind == KIND_ATTR_READER || kind == KIND_ATTR_WRITER || kind == KIND_STRUCT_AREF || kind == KIND_STRUCT_ASET
  end
end
