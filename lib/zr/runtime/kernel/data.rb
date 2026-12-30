module Zr::Kern
  # The constructors of `Data`. Each class that `Data.define` makes gets
  # `new` and `[]` as singleton builtins of its own. Thus a backtrace shows
  # `Point.new`, as in CRuby. Positional values become keywords in member
  # order, and then `initialize` receives the keywords.
  #
  # While the class's `initialize` is the core's (zr_data_initialize), the
  # keywords are not made: the values come directly from the arguments,
  # which is what `initialize` would do with them.
  #: (value, word, ptr, value, value) -> value
  def zr_data_new(recv, argc, argv, cref, blk)
    kwargs = Machine.value(QNIL)
    if zr_kw_take() != 0
      kwargs = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
      argc -= 1
    end
    n = ClassExt[RClass[recv].ext].nmembers
    if argc > 0
      if kwargs != QNIL
        return zr_wrong_arity(argc + 1, 0)
      end
      if argc > n
        return zr_wrong_arity_range(argc, 0, n)
      end
    end
    if zr_data_core_init_p(recv)
      # A Data with no members still checks the keywords it is given.
      if argc == n && kwargs == QNIL
        return zr_struct_made(recv, argc, argv, FL_FREEZE)
      end
      if argc == 0 && kwargs != QNIL
        o = zr_struct_made(recv, 0, Machine.ptr(0), 0)
        done = zr_data_fill(o, kwargs)
        if done != QFALSE
          return done == QUNDEF ? done : o
        end
      end
    end
    if argc > 0
      members = zr_struct_members(recv)
      kwargs = zr_hash_new_for(argc)
      i = 0
      while i < argc
        zr_hash_store(kwargs, zr_ary_at(members, i), Machine.value(Machine.load64(argv + (i * 8), 0)))
        i += 1
      end
    end
    if kwargs == QNIL
      kwargs = zr_hash_new()
    end
    # Each member is nil until `initialize` sets it. This is what a read
    # returns when a subclass's initialize does not call super.
    o = zr_class_allocate(recv)
    return o if o == QUNDEF
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(kwargs))
    Task[zr_task()].kw = 1
    r = zr_send_blk(o, Machine.id(:initialize), 1, slot, blk)
    return r if r == QUNDEF
    o
  end

  # Whether `new` can make the instances of `klass` itself: they run the
  # core's `Data#initialize`, and `klass` is not a singleton class, nor used
  # inside a box.
  #: (value) -> bool
  def zr_data_core_init_p(klass)
    if (RBasic[klass].flags & FL_SINGLETON) != 0 || zr_box_current() != QNIL
      return false
    end
    e = zr_find_method(klass, Machine.id(:initialize))
    e != 0 && MEntry[e].kind == KIND_BUILTIN && MEntry[e].fn == Machine.addr(:zr_data_initialize)
  end

  # Gives `o`, a Data value that a program can still write, the members that
  # the keywords Hash `h` names, and freezes it, as rb_data_initialize_m
  # does. Returns true. Returns false when `h` does not name each member
  # once and nothing else, and undef when a key's own `eql?` raised.
  #: (value, value) -> value
  def zr_data_fill(o, h)
    if RHash[h].live != zr_struct_size(o)
      return Machine.value(QFALSE)
    end
    done = zr_struct_fill_named(o, zr_struct_members(zr_real_class(o)), h)
    if done == QTRUE
      RBasic[o].flags = RBasic[o].flags | FL_FREEZE
    end
    done
  end

  # `Data#with` while `initialize` is the core's: a copy of `data` with the
  # values of the Hash `given`. Returns nil for any other call, and when
  # `given` has a key that is no member.
  #: (value, value) -> value
  def zr_data_with(data, given)
    klass = zr_real_class(data)
    if !zr_data_core_init_p(klass)
      return Machine.value(QNIL)
    end
    members = zr_struct_members(klass)
    copy = zr_struct_take(zr_struct_made(klass, 0, Machine.ptr(0), FL_FREEZE), data)
    found = 0
    i = 0
    while i < RArray[members].len
      e = zr_hash_entry(given, zr_ary_at(members, i))
      if e != 0
        zr_struct_put(copy, i, HEntry[e].value)
        found += 1
      end
      i += 1
    end
    found == RHash[given].live ? copy : Machine.value(QNIL)
  end

  # `Data#initialize`, as rb_data_initialize_m: one Hash, which can be the
  # keywords or an argument (`super(hash)`), names each member once. That
  # call fills the members here. One with a missing or an unknown name goes
  # to the core's `initialize_members` (lib/zr/runtime/core/data.rb), which
  # raises. A frozen object raises before its arguments are read.
  #: (value, word, ptr, value, value) -> value
  def zr_data_initialize(recv, argc, argv, cref, blk)
    zr_kw_take()
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if argc == 0 && zr_struct_size(recv) == 0
      RBasic[recv].flags = RBasic[recv].flags | FL_FREEZE
      return Machine.value(QNIL)
    end
    if argc > 0
      given = Machine.value(Machine.load64(argv, 0))
      if argc > 1 || !zr_cell_p(given, T_HASH)
        return zr_wrong_arity(argc, 0)
      end
      done = zr_data_fill(recv, given)
      if done != QFALSE
        return done == QUNDEF ? done : Machine.value(QNIL)
      end
    end
    Task[zr_task()].kw = argc
    zr_core_send(recv, Machine.id(:initialize_members), argc, argv)
  end

  # Defines the two constructors on the singleton class of `klass`.
  #: (value) -> value
  def zr_data_constructors(klass)
    zr_builtin(zr_singleton_class(klass), Machine.id(:new), Machine.addr(:zr_data_new), 0 - 1)
    zr_builtin(zr_singleton_class(klass), Machine.id(:[]), Machine.addr(:zr_data_new), 0 - 1)
    klass
  end

  # Defines the kernel's entries of Data on `klass`, which is Data.
  #: (value) -> value
  def zr_data_builtins(klass)
    zr_builtin(klass, Machine.id(:initialize), Machine.addr(:zr_data_initialize), 0 - 1)
    zr_struct_equalities(klass)
  end
end
