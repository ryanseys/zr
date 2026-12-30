module Zr::Kern
  # Call-site caches. Each compiled site that sends a message, reads a
  # constant, or reads or writes an instance variable has a cache entry in
  # `.bss`. The entry starts as zero and keeps the last result of its site.
  # The kernel fills and trusts every cache entry, so this file is the one
  # place that defines when a cached result is stale:
  #
  # - A send's cache entry is keyed on the receiver's class, and is never
  #   stale: each change to a method table or an ancestor list empties
  #   every entry that the kernel filled since the last one
  #   (`zr_methods_changed`, `zr_cells_clear`). The kernel fills the entry
  #   only when the class alone decides the result: no refinement is in
  #   use, the class has no box shadow, and the caller's self cannot change
  #   the visibility. The site checks the class, then calls the entry's
  #   `fn` directly (`Zr::Lower::Function::Sends#cached_send`). While
  #   caches are verified, an entry has a class that no site finds
  #   (`zr_cell_key`), so every send goes through `zr_send_cached`.
  # - A constant's cache entry is keyed on the cref (or the scope of `A::B`)
  #   and on the constant stamp. The stamp changes on each constant write,
  #   removal and flag change, each ancestor list change, and each cref that
  #   the collector frees (its address can come back as another cref). The
  #   entry never contains an autoload or a read made inside a box. All
  #   reads of one path in a scope share one entry, as they share one inline
  #   cache in CRuby, so a deprecated constant warns only at the read that
  #   fills the entry.
  # - A `case` on class arms has a table from the subject's class to the
  #   arm that the `when` chain selected. It is keyed on the cref and on
  #   both stamps, which it reads before the chain runs. The kernel adds a
  #   row only when the class alone decides the result: each arm that the
  #   chain tested read its constant from its cache entry and has
  #   Module#===, and the class has no box shadow (`zr_case_fill`).
  # - An instance variable's cache entry contains the last shape that the
  #   site saw and the place of the value in an object of that shape
  #   (shape.rb). A shape never changes, so the entry is never stale. For a
  #   class, it contains the index of the entry where the name was last
  #   time. Each use checks the name at that index, so the entry is never
  #   stale, only wrong. A wrong index costs one scan.
  #
  # The method stamp is a word that `zr_methods_changed` increments. The
  # other caches of lookups keep the stamp of their time: the global method
  # cache, a `super` site's entry and a `case`. The site stamp follows it
  # while caches are on, and is -1 while they are off or verified.
  #
  # `ZR_MCACHE=0` fills no cache entry. `ZR_MCACHE=verify` checks each hit
  # of a send or constant cache entry against a fresh lookup.
  #
  # The cache entry for one instance variable: of an accessor's site, and
  # of a place in the kernel that reads a field of a core object. For a
  # plain object, `shape` is the upper half of its header, and `offset` its
  # value's place (zr_ivar_place). For any other, `shape` is 0, which no
  # header has there, and `offset` is an index into the ivar table.
  class IvarCache < Layout
    attr_accessor :shape #: i32
    attr_accessor :offset #: i32
  end
  # The cache entry of a compiled function for the instance variables of
  # its self: a def, a block or a body has one for all its reads and
  # writes of `@name`, so its code compares the shape of self one time.
  # A row for each name comes after it (SelfIvar). `used` is the number of
  # rows up to the last one that the code ran.
  class SelfCache < Layout
    attr_accessor :shape #: i32
    attr_accessor :used #: i32
  end
  # `offset` is the place of the value in an object of the entry's shape
  # (zr_ivar_place), or an index as in IvarCache. `id` is the name, set
  # when the code first runs: 0 before. The compiled code reads only the
  # offset.
  class SelfIvar < Layout
    attr_accessor :offset #: i32
    attr_accessor :id #: i32
  end
  # The cache entry of the writes of one or more instance variables in an
  # `initialize`, one after the other. `flags` is the header of the last
  # object before the writes, but with the first slot that has room for the
  # values (zr_slot_for). `delta` is what the writes add to the header: 0
  # when the object already had the names. The first value goes to `offset`
  # bytes after the object, and each other one to the word after it.
  class IvarStore < Layout
    attr_accessor :flags #: word
    attr_accessor :delta #: word
    attr_accessor :offset #: word
  end
  # `found` is the ancestor list node that contains the method entry. A call
  # gives it to the frame, as a lookup does. `fn` is the function that a hit
  # calls, with the method signature for all entry kinds (`zr_entry_fn`).
  # A site has one cache entry, which it checks itself. Most sites only
  # ever see one class, so the other CALL_WAYS - 1 entries of a site are
  # not in `.bss`: the kernel makes them, one after the other at `more`,
  # when a second class comes to the site. It checks them when the first
  # entry misses, so a site with receivers from a few classes gets a hit
  # for each.
  # `form` tells what a site can do in place of the call. FORM_READER and
  # FORM_WRITER: the site reads or writes the ivar of an accessor or the
  # member of a struct itself (`Zr::Lower::Function::Sends#accessor_in_place`).
  # The other forms: the site does one of the core's type checks itself
  # (`#in_place`). FORM_NONE is for all other kinds: the site calls. Each
  # site has one form that it tests first (SEND_FIRST): the common one, as
  # far as the compiler can tell. For that one, `form` is the class's key in
  # place of the number, so one compare of the class tells both that the
  # entry is for it, and that it has the form.
  # `place` belongs to the form: for FORM_READER and FORM_WRITER the cache
  # entry of the instance variable, for FORM_MADE the address of the maker,
  # and for any other the function that a site with a fixed number of
  # arguments calls (zr_entry_call).
  # `klass` is 0 while the entry is empty. `link` is the next entry in the
  # list of the filled ones (zr_cells_clear), and 0 for an entry that is
  # not in it.
  class CallCache < Layout
    attr_accessor :klass #: value
    attr_accessor :entry #: ptr
    attr_accessor :found #: value
    attr_accessor :fn #: ptr
    attr_accessor :form #: word
    attr_reader :place #: IvarCache
    attr_accessor :more #: ptr
    attr_accessor :link #: ptr
  end

  CALL_WAYS = 4
  FORM_NONE = 0
  FORM_READER = 1
  FORM_WRITER = 2
  FORM_IS_A = 3
  FORM_INSTANCE_OF = 4
  FORM_NIL_P = 5
  FORM_FROZEN_P = 6
  FORM_ARY_LENGTH = 7
  FORM_MOD_EQQ = 8
  # BasicObject's `==` (and `equal?`), and its `!=` when the class also
  # uses BasicObject's `==`. The site compares identity itself.
  FORM_EQ = 9
  FORM_NE = 10
  # Object's `===` when the class uses BasicObject's `==`. This is an
  # identity check, as in a `case` branch for a symbol, nil, true or false.
  FORM_EQQ = 11
  # Kernel#block_given?. The site's own code has the block at hand.
  FORM_GIVEN = 12
  # The builtin Class#new. A `new` site allocates the object and sends
  # `initialize` itself (`Zr::Lower::Function::Sends#new_send`).
  FORM_NEW = 13
  # A `new` that has only to make the object: the class's `initialize` is
  # the core's. The site calls the class's maker (zr_maker).
  FORM_MADE = 14
  class ConstCache < Layout
    attr_accessor :key #: value
    attr_accessor :stamp #: word
    attr_accessor :value #: value
  end
  # The cache entry of a `super` site. The ancestor list node that the
  # method runs from and the name together decide the next method. The
  # entry keeps them and the lookup result for the method stamp
  # (lib/zr/runtime/kernel/send.rb, zr_super).
  class SuperCache < Layout
    attr_accessor :node #: value
    attr_accessor :mid #: word
    attr_accessor :stamp #: word
    attr_accessor :entry #: ptr
    attr_accessor :found #: value
    attr_accessor :fn #: ptr
  end
  # The cache entry of a `case` with class arms
  # (`Zr::Lower::Function::Control#class_case`). `table` has rows of
  # CaseRow, one for each class that hashes to it, and `mask` gives a row
  # from a hash (zr_case_at). The kernel allocates the table on the first
  # reset, with CASE_ROWS rows, and doubles it when two classes hash to one
  # row, up to CASE_ROWS_MAX. `mstamp`, `cstamp` and `cref` tell
  # for which state the rows are valid. `proven` is the count of leading
  # `when` values that the kernel checked for that state: each read its
  # constant from its cache entry, and has Module#===. `due` is the index
  # of the value that the site gives to `zr_case_prove`, or -1 when a
  # value failed the check (a Range, or a class with its own `===`), so
  # the site stops calling the kernel for it.
  class CaseCache < Layout
    attr_accessor :mstamp #: word
    attr_accessor :cstamp #: word
    attr_accessor :cref #: value
    attr_accessor :table #: ptr
    attr_accessor :mask #: word
    attr_accessor :proven #: word
    attr_accessor :due #: word
  end
  # A row: the class of a subject, and the index of the arm (the count of
  # `when` clauses for `else`). A row with class 0 is empty.
  class CaseRow < Layout
    attr_accessor :klass #: value
    attr_accessor :arm #: word
  end

  CASE_ROWS = 32
  CASE_ROWS_MAX = 512

  # Records a change that a constant lookup can see.
  #: () -> void
  def zr_consts_changed
    s = Machine.static(:const_stamp, 8)
    Machine.store64(s, 0, Machine.load64(s, 0) + 1)
  end

  # The end of the list of the filled call caches: an entry in it has a
  # `link` that is not 0.
  CELLS_END = 1

  # The first call cache that is filled.
  #: () -> ptr
  def zr_cells
    Machine.static(:cells, 8)
  end

  # Empties each call cache that a send filled since the last time. Most
  # changes to methods come in a row, as a file's defs do, with few sends
  # between them, and find few entries here.
  #: () -> void
  def zr_cells_clear
    cc = Machine.load64(zr_cells(), 0)
    Machine.store64(zr_cells(), 0, 0)
    while cc > CELLS_END
      onward = Machine.word(CallCache[Machine.ptr(cc)].link)
      CallCache[Machine.ptr(cc)].klass = Machine.value(0)
      CallCache[Machine.ptr(cc)].form = FORM_NONE
      CallCache[Machine.ptr(cc)].link = 0
      cc = onward
    end
  end

  # What a call cache keeps for the class `klass`: the class itself, or the
  # word after it while caches are verified. No receiver's class is that
  # word, so a site's own check never hits.
  #: (value) -> value
  def zr_cell_key(klass)
    Machine.value(Machine.word(klass) + (Machine.load64(Machine.static(:mcache_mode, 8), 0) >> 1))
  end
  inline :zr_cell_key

  # Returns the method entry that `cc` contains for a send of `mid` to
  # `recv`, or 0 when it has no valid one. A heap receiver's class comes
  # from its header, as in `zr_class_of`. A special constant's class comes
  # from `zr_class_of`. The task comes directly from its static word,
  # because every send goes through here.
  #: (ptr, value, word, word) -> ptr
  def zr_call_cache_hit(cc, recv, mid, mode)
    w = Machine.word(recv)
    if (w & 7) == 0 && w != QFALSE && w != QNIL
      klass = RBasic[recv].klass
    else
      klass = zr_class_of(recv)
    end
    if CallCache[cc].klass != zr_cell_key(klass)
      return 0
    end
    if Task[Machine.ptr(Machine.load64(Machine.static(:current_task, 16), 0))].refine != QNIL && (mode & SEND_USING) == 0
      return 0
    end
    e = CallCache[cc].entry
    if Machine.load64(Machine.static(:mcache_mode, 8), 0) == MCACHE_VERIFY && e != zr_fresh_method(klass, mid)
      zr_bug(Machine.bytes("a call cache answered what the chain does not\n"), 46)
    end
    e
  end

  # Writes the method entry that `zr_dispatch` found for `klass` into the
  # cache entry, when the class and the stamp alone decided the result.
  # `argc` is below 0 for a `new` site (zr_new_cached).
  #: (ptr, value, ptr, word, word, word) -> void
  def zr_call_cache_fill(cc, klass, e, mid, mode, argc)
    if Machine.load64(Machine.static(:mcache_mode, 8), 0) == MCACHE_OFF
      return
    end
    t = zr_task()
    if (Task[t].refine != QNIL && (mode & SEND_USING) == 0) || ClassExt[RClass[klass].ext].boxed != QNIL
      return
    end
    # A copy of Refinement#import_methods runs through zr_imported_invoke.
    if zr_imports_running_p() || MEntry[e].imported != 0
      return
    end
    # For a private or protected method with an explicit receiver, the
    # caller decides the result, not the class.
    if (mode & SEND_MODE) >= 2 && MEntry[e].vis != VIS_PUBLIC
      return
    end
    # When the program redefines or undefines a method, a core send's entry
    # is different from the ancestor list's entry (SEND_CORE, and a question
    # with SEND_INTERNAL). The verifier reads the ancestor list, so it leaves
    # such a cache entry empty and does not report it as wrong.
    if Machine.load64(Machine.static(:mcache_mode, 8), 0) == MCACHE_VERIFY && (mode & (SEND_CORE | SEND_INTERNAL)) != 0 && e != zr_fresh_method(klass, mid)
      return
    end
    CallCache[cc].klass = zr_cell_key(klass)
    if CallCache[cc].link == 0
      first = Machine.load64(zr_cells(), 0)
      CallCache[cc].link = Machine.ptr(first == 0 ? CELLS_END : first)
      Machine.store64(zr_cells(), 0, Machine.word(cc))
    end
    CallCache[cc].entry = e
    CallCache[cc].found = zr_entry_found(e)
    CallCache[cc].fn = zr_entry_fn(e)
    # The first access finds the place of an accessor's variable
    # (zr_site_reader).
    place = 0
    form = zr_entry_form(klass, e)
    if argc < 0
      if form == FORM_NEW || MEntry[e].fn == Machine.addr(:zr_data_new)
        place = Machine.word(zr_maker(klass, e))
        if place != 0
          form = FORM_MADE
        end
      end
    elsif (mode & SEND_PLACE) == 0 || form != (argc == 0 ? FORM_READER : FORM_WRITER)
      # The call, also of an accessor that this number of arguments is wrong
      # for (an alias can give a writer any name).
      if (mode & SEND_COUNTED) != 0
        place = Machine.word(zr_entry_call(e, argc))
      end
      if form <= FORM_WRITER || form == FORM_NEW
        form = FORM_NONE
      end
    end
    CallCache[cc].form = form == mode >> SEND_FIRST ? Machine.word(zr_cell_key(klass)) : form
    Machine.store64(Machine.ptr(CallCache[cc].place), 0, place)
  end

  # The function that a site with `argc` arguments, four at most, calls for
  # the method entry `e` with the arguments in registers (Direct0 to
  # Direct4): the def's direct entry when it takes that many, a function
  # that gives it undef for the optional ones, one that makes the frame of
  # a builtin, or one that puts the arguments in memory for any other
  # method. The last is also for a wrong count, which the method itself
  # raises for.
  #: (ptr, word) -> ptr
  def zr_entry_call(e, argc)
    kind = MEntry[e].kind
    arity = MEntry[e].arity
    if kind == KIND_DEF && MEntry[e].direct != 0
      most = zr_takes_most(MEntry[e].takes)
      if argc == most
        return MEntry[e].direct
      end
      if argc < most && argc >= zr_takes_least(MEntry[e].takes)
        return zr_fill_call(argc, most)
      end
    end
    builtin = kind == KIND_BUILTIN && (arity < 0 || arity == argc)
    if argc == 0
      return builtin ? Machine.addr(:zr_builtin_call0) : Machine.addr(:zr_method_call0)
    end
    if argc == 1
      return builtin ? Machine.addr(:zr_builtin_call1) : Machine.addr(:zr_method_call1)
    end
    if argc == 2
      return builtin ? Machine.addr(:zr_builtin_call2) : Machine.addr(:zr_method_call2)
    end
    if argc == 3
      return builtin ? Machine.addr(:zr_builtin_call3) : Machine.addr(:zr_method_call3)
    end
    builtin ? Machine.addr(:zr_builtin_call4) : Machine.addr(:zr_method_call4)
  end

  # The function that calls the direct entry of the def in a cache entry,
  # which takes `most` arguments, with `argc` of them.
  #: (word, word) -> ptr
  def zr_fill_call(argc, most)
    if most == 1
      return Machine.addr(:zr_fill0_1)
    end
    if most == 2
      return argc == 0 ? Machine.addr(:zr_fill0_2) : Machine.addr(:zr_fill1_2)
    end
    if most == 3
      if argc == 0
        return Machine.addr(:zr_fill0_3)
      end
      return argc == 1 ? Machine.addr(:zr_fill1_3) : Machine.addr(:zr_fill2_3)
    end
    if argc == 0
      return Machine.addr(:zr_fill0_4)
    end
    if argc == 1
      return Machine.addr(:zr_fill1_4)
    end
    argc == 2 ? Machine.addr(:zr_fill2_4) : Machine.addr(:zr_fill3_4)
  end

  #: (value, ptr, value) -> value
  def zr_fill0_1(recv, cc, blk)
    Direct1.call(zr_cell_direct(cc), recv, cc, blk, Machine.value(QUNDEF))
  end

  #: (value, ptr, value) -> value
  def zr_fill0_2(recv, cc, blk)
    Direct2.call(zr_cell_direct(cc), recv, cc, blk, Machine.value(QUNDEF), Machine.value(QUNDEF))
  end

  #: (value, ptr, value, value) -> value
  def zr_fill1_2(recv, cc, blk, a)
    Direct2.call(zr_cell_direct(cc), recv, cc, blk, a, Machine.value(QUNDEF))
  end

  #: (value, ptr, value) -> value
  def zr_fill0_3(recv, cc, blk)
    Direct3.call(zr_cell_direct(cc), recv, cc, blk, Machine.value(QUNDEF), Machine.value(QUNDEF), Machine.value(QUNDEF))
  end

  #: (value, ptr, value, value) -> value
  def zr_fill1_3(recv, cc, blk, a)
    Direct3.call(zr_cell_direct(cc), recv, cc, blk, a, Machine.value(QUNDEF), Machine.value(QUNDEF))
  end

  #: (value, ptr, value, value, value) -> value
  def zr_fill2_3(recv, cc, blk, a, b)
    Direct3.call(zr_cell_direct(cc), recv, cc, blk, a, b, Machine.value(QUNDEF))
  end

  #: (value, ptr, value) -> value
  def zr_fill0_4(recv, cc, blk)
    Direct4.call(zr_cell_direct(cc), recv, cc, blk, Machine.value(QUNDEF), Machine.value(QUNDEF), Machine.value(QUNDEF), Machine.value(QUNDEF))
  end

  #: (value, ptr, value, value) -> value
  def zr_fill1_4(recv, cc, blk, a)
    Direct4.call(zr_cell_direct(cc), recv, cc, blk, a, Machine.value(QUNDEF), Machine.value(QUNDEF), Machine.value(QUNDEF))
  end

  #: (value, ptr, value, value, value) -> value
  def zr_fill2_4(recv, cc, blk, a, b)
    Direct4.call(zr_cell_direct(cc), recv, cc, blk, a, b, Machine.value(QUNDEF), Machine.value(QUNDEF))
  end

  #: (value, ptr, value, value, value, value) -> value
  def zr_fill3_4(recv, cc, blk, a, b, c)
    Direct4.call(zr_cell_direct(cc), recv, cc, blk, a, b, c, Machine.value(QUNDEF))
  end

  # The direct entry of the def in the cache entry `cc`.
  #: (ptr) -> ptr
  def zr_cell_direct(cc)
    MEntry[CallCache[cc].entry].direct
  end
  inline :zr_cell_direct

  # Links the frame `rec` of a builtin that a site calls with its arguments
  # in registers, as zr_builtin_fn does for arguments in memory. The `n`
  # arguments are already in the frame's slots. The site gives no
  # keywords, and its cache entry `cc` has a builtin that takes `n`.
  #: (ptr, ptr, value, ptr, value, word) -> void
  def zr_builtin_enter(t, rec, recv, cc, blk, n)
    e = CallCache[cc].entry
    Task[t].found = CallCache[cc].found
    Frame[rec].prev = Task[t].top
    Frame[rec].meta = MEntry[e].meta
    Frame[rec].line = 0
    Frame[rec].serial = 0
    Frame[rec].self = recv
    Frame[rec].cref = Machine.value(QNIL)
    Frame[rec].blk = blk
    # The mask of the first `n` slots (`IR::Passes::Records`).
    Frame[rec].live = (2 << n) - 1
    Frame[rec].entry = e
    Frame[rec].svars = Machine.value(QNIL)
    Frame[rec].defined = Machine.value(QNIL)
    Task[t].top = rec
  end
  inline :zr_builtin_enter

  # Unlinks it, after the builtin returned `r`.
  #: (ptr, ptr, value) -> value
  def zr_builtin_leave(t, rec, r)
    Task[t].kw = 0
    Task[t].top = Frame[rec].prev
    r
  end
  inline :zr_builtin_leave

  # Calls the builtin in the cache entry `cc`, with no argument to four.
  #: (value, ptr, value) -> value
  def zr_builtin_call0(recv, cc, blk)
    t = zr_task()
    rec = Machine.slot(Frame.size)
    if Machine.word(rec) < Machine.word(Task[t].stack_limit)
      return zr_stack_overflow()
    end
    zr_builtin_enter(t, rec, recv, cc, blk, 0)
    zr_builtin_leave(t, rec, Builtin.call(MEntry[CallCache[cc].entry].fn, recv, 0, rec + Frame.size, Machine.value(QNIL), blk))
  end

  #: (value, ptr, value, value) -> value
  def zr_builtin_call1(recv, cc, blk, a)
    t = zr_task()
    rec = Machine.slot(Frame.size + 8)
    if Machine.word(rec) < Machine.word(Task[t].stack_limit)
      return zr_stack_overflow()
    end
    Machine.store64(rec, Frame.size, Machine.word(a))
    zr_builtin_enter(t, rec, recv, cc, blk, 1)
    zr_builtin_leave(t, rec, Builtin.call(MEntry[CallCache[cc].entry].fn, recv, 1, rec + Frame.size, Machine.value(QNIL), blk))
  end

  #: (value, ptr, value, value, value) -> value
  def zr_builtin_call2(recv, cc, blk, a, b)
    t = zr_task()
    rec = Machine.slot(Frame.size + 16)
    if Machine.word(rec) < Machine.word(Task[t].stack_limit)
      return zr_stack_overflow()
    end
    Machine.store64(rec, Frame.size, Machine.word(a))
    Machine.store64(rec, Frame.size + 8, Machine.word(b))
    zr_builtin_enter(t, rec, recv, cc, blk, 2)
    zr_builtin_leave(t, rec, Builtin.call(MEntry[CallCache[cc].entry].fn, recv, 2, rec + Frame.size, Machine.value(QNIL), blk))
  end

  #: (value, ptr, value, value, value, value) -> value
  def zr_builtin_call3(recv, cc, blk, a, b, c)
    t = zr_task()
    rec = Machine.slot(Frame.size + 24)
    if Machine.word(rec) < Machine.word(Task[t].stack_limit)
      return zr_stack_overflow()
    end
    Machine.store64(rec, Frame.size, Machine.word(a))
    Machine.store64(rec, Frame.size + 8, Machine.word(b))
    Machine.store64(rec, Frame.size + 16, Machine.word(c))
    zr_builtin_enter(t, rec, recv, cc, blk, 3)
    zr_builtin_leave(t, rec, Builtin.call(MEntry[CallCache[cc].entry].fn, recv, 3, rec + Frame.size, Machine.value(QNIL), blk))
  end

  #: (value, ptr, value, value, value, value, value) -> value
  def zr_builtin_call4(recv, cc, blk, a, b, c, d)
    t = zr_task()
    rec = Machine.slot(Frame.size + 32)
    if Machine.word(rec) < Machine.word(Task[t].stack_limit)
      return zr_stack_overflow()
    end
    Machine.store64(rec, Frame.size, Machine.word(a))
    Machine.store64(rec, Frame.size + 8, Machine.word(b))
    Machine.store64(rec, Frame.size + 16, Machine.word(c))
    Machine.store64(rec, Frame.size + 24, Machine.word(d))
    zr_builtin_enter(t, rec, recv, cc, blk, 4)
    zr_builtin_leave(t, rec, Builtin.call(MEntry[CallCache[cc].entry].fn, recv, 4, rec + Frame.size, Machine.value(QNIL), blk))
  end

  # The builtin's frame has all that these hold.
  framed :zr_builtin_call0
  framed :zr_builtin_call1
  framed :zr_builtin_call2
  framed :zr_builtin_call3
  framed :zr_builtin_call4

  # Calls the method in the cache entry `cc`, of any kind, with no argument
  # to four, which it takes in memory.
  #: (value, ptr, value) -> value
  def zr_method_call0(recv, cc, blk)
    Method.call(CallCache[cc].fn, recv, 0, Machine.roots(1), CallCache[cc].entry, blk, CallCache[cc].found)
  end

  #: (value, ptr, value, value) -> value
  def zr_method_call1(recv, cc, blk, a)
    argv = Machine.roots(1)
    Machine.store64(argv, 0, Machine.word(a))
    Method.call(CallCache[cc].fn, recv, 1, argv, CallCache[cc].entry, blk, CallCache[cc].found)
  end

  #: (value, ptr, value, value, value) -> value
  def zr_method_call2(recv, cc, blk, a, b)
    argv = Machine.roots(2)
    Machine.store64(argv, 0, Machine.word(a))
    Machine.store64(argv, 8, Machine.word(b))
    Method.call(CallCache[cc].fn, recv, 2, argv, CallCache[cc].entry, blk, CallCache[cc].found)
  end

  #: (value, ptr, value, value, value, value) -> value
  def zr_method_call3(recv, cc, blk, a, b, c)
    argv = Machine.roots(3)
    Machine.store64(argv, 0, Machine.word(a))
    Machine.store64(argv, 8, Machine.word(b))
    Machine.store64(argv, 16, Machine.word(c))
    Method.call(CallCache[cc].fn, recv, 3, argv, CallCache[cc].entry, blk, CallCache[cc].found)
  end

  #: (value, ptr, value, value, value, value, value) -> value
  def zr_method_call4(recv, cc, blk, a, b, c, d)
    argv = Machine.roots(4)
    Machine.store64(argv, 0, Machine.word(a))
    Machine.store64(argv, 8, Machine.word(b))
    Machine.store64(argv, 16, Machine.word(c))
    Machine.store64(argv, 24, Machine.word(d))
    Method.call(CallCache[cc].fn, recv, 4, argv, CallCache[cc].entry, blk, CallCache[cc].found)
  end

  # The generic entry of a def that has a direct entry. It checks the
  # keyword word and the argument count, as the prologue of another def
  # does, then calls the body with the arguments in registers. A wrong
  # count raises under a frame of the def, as that check does, so the
  # backtrace shows the def.
  #: (value, word, ptr, ptr, value, value) -> value
  def zr_direct_fn(recv, argc, argv, e, blk, found)
    if Task[zr_task()].kw != 0
      argc = zr_direct_keywords(argc, argv)
    end
    takes = MEntry[e].takes
    most = zr_takes_most(takes)
    if argc < zr_takes_least(takes) || argc > most
      return zr_direct_refuse(recv, argc, argv, e, blk, found)
    end
    # The def reads its entry and its node from a cache entry.
    cc = Machine.slot(CallCache.size)
    CallCache[cc].entry = e
    CallCache[cc].found = found
    if argc == most
      zr_call_with(MEntry[e].direct, recv, cc, blk, argc, argv)
    else
      zr_call_filled(MEntry[e].direct, recv, cc, blk, argc, argv, most)
    end
  end

  # The keywords of a call of a def that declares none: they are one more
  # argument, if there are any. Returns the count of arguments.
  #: (word, ptr) -> word
  def zr_direct_keywords(argc, argv)
    t = zr_task()
    kw = zr_kw_own(Task[t].kw)
    Task[t].kw = 0
    zr_kw_undeclared(kw, argc, argv, 0)
  end

  # Calls `fn`, which takes `most` arguments in registers, with the `argc`
  # ones at `argv`, fewer than that, and undef for the others.
  #: (ptr, value, ptr, value, word, ptr, word) -> value
  def zr_call_filled(fn, recv, cc, blk, argc, argv, most)
    a = argc > 0 ? zr_arg_at(argv, 0) : Machine.value(QUNDEF)
    b = argc > 1 ? zr_arg_at(argv, 1) : Machine.value(QUNDEF)
    c = argc > 2 ? zr_arg_at(argv, 2) : Machine.value(QUNDEF)
    if most == 1
      Direct1.call(fn, recv, cc, blk, a)
    elsif most == 2
      Direct2.call(fn, recv, cc, blk, a, b)
    elsif most == 3
      Direct3.call(fn, recv, cc, blk, a, b, c)
    else
      Direct4.call(fn, recv, cc, blk, a, b, c, Machine.value(QUNDEF))
    end
  end
  inline :zr_call_filled

  # The argument `i` of the ones at `argv`.
  #: (ptr, word) -> value
  def zr_arg_at(argv, i)
    Machine.value(Machine.load64(argv + (i * 8), 0))
  end

  # Calls `fn`, which takes `argc` arguments in registers, with the ones at
  # `argv`.
  #: (ptr, value, ptr, value, word, ptr) -> value
  def zr_call_with(fn, recv, cc, blk, argc, argv)
    if argc == 0
      Direct0.call(fn, recv, cc, blk)
    elsif argc == 1
      Direct1.call(fn, recv, cc, blk, zr_arg_at(argv, 0))
    elsif argc == 2
      Direct2.call(fn, recv, cc, blk, zr_arg_at(argv, 0), zr_arg_at(argv, 1))
    elsif argc == 3
      Direct3.call(fn, recv, cc, blk, zr_arg_at(argv, 0), zr_arg_at(argv, 1), zr_arg_at(argv, 2))
    else
      Direct4.call(fn, recv, cc, blk, zr_arg_at(argv, 0), zr_arg_at(argv, 1), zr_arg_at(argv, 2), zr_arg_at(argv, 3))
    end
  end
  inline :zr_call_with

  # A call of a def with a direct entry with a count that it does not take.
  # It raises, or gives the arguments to `more_args` (TAKES_MORE), under a
  # frame of the def: its meta, its line, its self and its block.
  #: (value, word, ptr, ptr, value, value) -> value
  def zr_direct_refuse(recv, argc, argv, e, blk, found)
    t = zr_task()
    rec = Machine.slot(Frame.size)
    if Machine.word(rec) < Machine.word(Task[t].stack_limit)
      return zr_stack_overflow()
    end
    meta = MEntry[e].meta
    Frame[rec].prev = Task[t].top
    Frame[rec].meta = meta
    Frame[rec].line = (FrameMeta[meta].line & 4294967295) | (FrameMeta[meta].node << 32)
    Frame[rec].serial = 0
    Frame[rec].self = recv
    Frame[rec].cref = MEntry[e].cref
    Frame[rec].blk = blk
    Frame[rec].live = 0
    Frame[rec].entry = e
    Frame[rec].svars = Machine.value(QNIL)
    Frame[rec].defined = found
    Task[t].top = rec
    takes = MEntry[e].takes
    if argc > zr_takes_most(takes) && (takes & TAKES_MORE) != 0
      r = zr_more_args(recv, zr_sym(FrameMeta[meta].name), argc, argv, blk)
    else
      r = zr_wrong_arity_range(argc, zr_takes_least(takes), zr_takes_most(takes))
    end
    Task[t].top = Frame[rec].prev
    r
  end

  # Returns what a site can do in place of the call to `e`. For an
  # accessor, and for a struct's member, the site does the full body: one
  # read or write at the cached place, which is all that `zr_attr_reader_fn`
  # and `zr_attr_writer_fn` do. For some core type checks, the builtin function
  # identifies the form. The check is on the builtin, not the name: a
  # class that defines its own `is_a?` finds a different entry, and gets
  # FORM_NONE. `!=` is an identity check only when `klass` also uses
  # identity for `==`, because BasicObject's `!=` calls `==`. An accessor of
  # Integer, Symbol or another class with instances that are not cells has
  # no form: the site would read through a receiver that is not an address.
  #: (value, ptr) -> word
  def zr_entry_form(klass, e)
    kind = MEntry[e].kind
    if kind == KIND_ATTR_READER
      return zr_immediates_p(klass) ? FORM_NONE : FORM_READER
    end
    if kind == KIND_ATTR_WRITER
      return zr_immediates_p(klass) ? FORM_NONE : FORM_WRITER
    end
    if kind == KIND_STRUCT_AREF || kind == KIND_STRUCT_ASET
      # A member past the last place of a cell is in the object's table.
      if zr_alloc_kind(klass) != ALLOC_STRUCT || Machine.word(MEntry[e].fn) >= zr_shape_len(ClassExt[RClass[klass].ext].obj_flags)
        return FORM_NONE
      end
      return kind == KIND_STRUCT_AREF ? FORM_READER : FORM_WRITER
    end
    if kind != KIND_BUILTIN
      return FORM_NONE
    end
    fn = MEntry[e].fn
    if fn == Machine.addr(:zr_obj_is_a)
      return FORM_IS_A
    end
    if fn == Machine.addr(:zr_obj_instance_of)
      return FORM_INSTANCE_OF
    end
    if fn == Machine.addr(:zr_obj_nil_p)
      return FORM_NIL_P
    end
    if fn == Machine.addr(:zr_obj_frozen_p)
      return FORM_FROZEN_P
    end
    if fn == Machine.addr(:zr_ary_length)
      return FORM_ARY_LENGTH
    end
    if fn == Machine.addr(:zr_mod_eqq)
      return FORM_MOD_EQQ
    end
    if fn == Machine.addr(:zr_obj_eq)
      return FORM_EQ
    end
    if fn == Machine.addr(:zr_block_given_p)
      return FORM_GIVEN
    end
    # A refined Class#new is a send at every site (zr_class_new_refined_p).
    if (fn == Machine.addr(:zr_class_new_instance) && !zr_class_new_refined_p()) || zr_class_new_estimate_p(fn)
      return FORM_NEW
    end
    if fn == Machine.addr(:zr_obj_ne) || fn == Machine.addr(:zr_obj_eqq)
      eq = zr_search_method(klass, Machine.id(:==))
      if eq != 0 && MEntry[eq].kind == KIND_BUILTIN && MEntry[eq].fn == Machine.addr(:zr_obj_eq)
        return fn == Machine.addr(:zr_obj_ne) ? FORM_NE : FORM_EQQ
      end
    end
    FORM_NONE
  end

  # Whether an instance of `klass` can be a word that is not an address.
  #: (value) -> bool
  def zr_immediates_p(klass)
    klass == zr_global(G_INTEGER) || klass == zr_global(G_FLOAT) || klass == zr_global(G_SYMBOL) ||
      klass == zr_global(G_NIL) || klass == zr_global(G_TRUE) || klass == zr_global(G_FALSE)
  end

  # The function that does all of `new`, the entry `e`, for the class with
  # the singleton class `meta`, or 0. It takes the class and the arguments,
  # raises nothing, and returns false for a call that it leaves to `new`.
  # The class's `initialize` is the core's: BasicObject's, Struct's or
  # Data's, so `new` runs no code of the program. A class in a box can have
  # another `initialize` there.
  #: (value, ptr) -> ptr
  def zr_maker(meta, e)
    klass = RClass[meta].attached
    if (RBasic[meta].flags & FL_SINGLETON) == 0 || !zr_cell_p(klass, T_CLASS)
      return 0
    end
    if (RBasic[klass].flags & FL_SINGLETON) != 0 || ClassExt[RClass[klass].ext].boxed != QNIL || zr_box_origin(klass) != QNIL
      return 0
    end
    kind = zr_alloc_kind(klass)
    if kind != ALLOC_OBJECT && kind != ALLOC_STRUCT
      return 0
    end
    found = Task[zr_task()].found
    init = zr_search_method(klass, Machine.id(:initialize))
    Task[zr_task()].found = found
    if init == 0 || MEntry[init].kind != KIND_BUILTIN
      return 0
    end
    fn = MEntry[init].fn
    if MEntry[e].fn == Machine.addr(:zr_data_new)
      return fn == Machine.addr(:zr_data_initialize) ? Machine.addr(:zr_data_make) : Machine.ptr(0)
    end
    if fn == Machine.addr(:zr_obj_initialize) && kind == ALLOC_OBJECT
      return Machine.addr(:zr_obj_make)
    end
    if fn != Machine.addr(:zr_struct_initialize) || kind != ALLOC_STRUCT
      return 0
    end
    by_name = zr_struct_keyword_init(klass)
    if by_name == QFALSE
      return 0
    end
    by_name == QTRUE ? Machine.addr(:zr_struct_make_named) : Machine.addr(:zr_struct_make)
  end

  # `is_a?` at a site whose cache entry contains Kernel#is_a?, for a
  # receiver of class `klass`. When both are ranked classes (FL_RANKED),
  # one load of the rank gives the result, as in `zr_class_inherits`. In
  # all other cases this returns nil and the site calls the builtin. The
  # builtin builds the tables, walks a module's ancestor list, reads a
  # box's view, and raises for a value that is not a class or module. A
  # box shadow is in place of the shared class (`zr_is_a`), so a target
  # with a shadow also goes to the builtin. A site does the same checks
  # inline (`Sends#is_a_in_place`).
  #
  # Each check is on its own line with its own return. The lowering turns
  # an `||` expression into booleans, but these checks need one branch each.
  #: (value, value) -> value
  def zr_is_a_fast(klass, mod)
    w = Machine.word(mod)
    if (w & 7) != 0
      return Machine.value(QNIL)
    end
    if w <= QNIL
      return Machine.value(QNIL)
    end
    if (RBasic[mod].flags & FL_RANKED) == 0
      return Machine.value(QNIL)
    end
    if (RBasic[klass].flags & FL_RANKED) == 0
      return Machine.value(QNIL)
    end
    ext = RClass[klass].ext
    r = ClassExt[RClass[mod].ext].rank
    if r > ClassExt[ext].rank
      return Machine.value(QFALSE)
    end
    zr_bool(Machine.value(Machine.load64(ClassExt[ext].supers + ((r - 1) * 8), 0)) == mod)
  end

  # `mod === obj` at a site whose cache entry contains Module#===, which is
  # what `case obj when mod` calls. It returns `obj.is_a?(mod)` as the
  # builtin does (`zr_mod_eqq`), and never calls a method that `obj`
  # defines. A heap cell's class comes from its header. The class of any
  # other value comes from `zr_class_of`.
  #: (value, value) -> value
  def zr_mod_eqq_fast(mod, obj)
    w = Machine.word(obj)
    if (w & 7) == 0 && w > QUNDEF
      return zr_is_a_fast(RBasic[obj].klass, mod)
    end
    zr_is_a_fast(zr_class_of(obj), mod)
  end

  # Whether the cache entry of a `case` is valid for `cref` and for the
  # stamps `ms` and `cs`, which the site read before its `when` chain. If
  # the stamps are still current but the entry is for a different state,
  # this clears the entry for this state and returns true. If a stamp
  # changed during the chain (a definition, a collection, a constant
  # write), it returns false, and the chain's result is not for the
  # current state. A site stamp of -1 (caches off or verified) also gives
  # false, so no row goes into the table.
  #: (ptr, value, word, word) -> bool
  def zr_case_current(cc, cref, ms, cs)
    if ms == 0 - 1
      return false
    end
    if ms != Machine.load64(Machine.static(:site_stamp, 8), 0) || cs != Machine.load64(Machine.static(:const_stamp, 8), 0)
      return false
    end
    if CaseCache[cc].mstamp == ms && CaseCache[cc].cstamp == cs && CaseCache[cc].cref == cref
      return true
    end
    if CaseCache[cc].table == 0
      zr_case_table(cc, CASE_ROWS)
    else
      Libc.memset(CaseCache[cc].table, Machine.i32(0), CaseCache[cc].mask + CaseRow.size)
    end
    CaseCache[cc].mstamp = ms
    CaseCache[cc].cstamp = cs
    CaseCache[cc].cref = cref
    CaseCache[cc].proven = 0
    CaseCache[cc].due = 0
    true
  end

  # Gives the entry a new table of `rows` empty rows.
  #: (ptr, word) -> void
  def zr_case_table(cc, rows)
    bytes = rows * CaseRow.size
    t = zr_xmalloc(bytes)
    Libc.memset(t, Machine.i32(0), bytes)
    CaseCache[cc].table = t
    CaseCache[cc].mask = bytes - CaseRow.size
  end

  # The row of the class `klass` in the entry's table: the address of the
  # class, without the bits that are the same for each cell. The site has
  # the same code (`Control#case_row`). `mask` has a clear bit for each bit
  # of a row's own size.
  #: (ptr, value) -> ptr
  def zr_case_at(cc, klass)
    w = Machine.word(klass)
    CaseCache[cc].table + (((w >> CASE_SHIFT) ^ (w >> CASE_SHIFT_HIGH)) & CaseCache[cc].mask)
  end

  # A row has 16 bytes, and a cell 32 at least.
  CASE_SHIFT = 1
  CASE_SHIFT_HIGH = 6

  # Doubles the entry's table.
  #: (ptr) -> void
  def zr_case_grow(cc)
    old = CaseCache[cc].table
    bytes = CaseCache[cc].mask + CaseRow.size
    zr_case_table(cc, (bytes / CaseRow.size) * 2)
    i = 0
    while i < bytes
      if Machine.word(CaseRow[old + i].klass) != 0
        row = zr_case_at(cc, CaseRow[old + i].klass)
        CaseRow[row].klass = CaseRow[old + i].klass
        CaseRow[row].arm = CaseRow[old + i].arm
      end
      i += CaseRow.size
    end
    zr_xfree(old)
  end

  # Checks `v`, the `when` value at index `j`, which the site read from its
  # constant's cache entry. The site calls this only when `j` is the
  # entry's `due` index, so the values are checked in order. A value that
  # passes is a module or class with no box shadow, and its `===` is
  # Module#===. Thus `v === subject` is `subject.is_a?(v)`, which only the
  # subject's class decides, and which calls no method of the program.
  # A value that fails stops the checks until the state changes.
  #: (ptr, value, value, word, word, word) -> void
  def zr_case_prove(cc, cref, v, j, ms, cs)
    if !zr_case_current(cc, cref, ms, cs) || j != CaseCache[cc].due
      return
    end
    if zr_case_plain_arm(v)
      CaseCache[cc].proven = j + 1
      CaseCache[cc].due = j + 1
    else
      CaseCache[cc].due = 0 - 1
    end
  end

  # Whether `mod === obj` is `obj.is_a?(mod)` for each `obj`: `mod` is a
  # module or class that is not a box shadow, its own class has no box
  # shadow, and the lookup of `===` finds the builtin Module#===. A class
  # that defines `self.===` (SystemCallError, or a program's class), a
  # prepended `===`, or a redefined Module#=== fails. Under a refinement,
  # the lookup can differ from site to site, so that also fails.
  #: (value) -> bool
  def zr_case_plain_arm(mod)
    if !zr_module_p(mod) || zr_box_origin(mod) != QNIL
      return false
    end
    if Task[zr_task()].refine != QNIL
      return false
    end
    k = zr_class_of(mod)
    if ClassExt[RClass[k].ext].boxed != QNIL
      return false
    end
    e = zr_search_method(k, Machine.id(:===))
    e != 0 && MEntry[e].kind == KIND_BUILTIN && MEntry[e].fn == Machine.addr(:zr_mod_eqq)
  end

  # Adds the row `klass` => `arm` after the `when` chain selected `arm`
  # for a subject of class `klass`. `count` is how many `when` values the
  # chain tested. Each of them must be proven (`zr_case_prove`), because
  # then each one's result depends only on `klass`. A class with a box
  # shadow, a read in a box, a ractor and a refinement in use each give no
  # row, because the chain's result can differ for them.
  #: (ptr, value, value, word, word, word, word) -> void
  def zr_case_fill(cc, cref, klass, arm, count, ms, cs)
    if !zr_case_current(cc, cref, ms, cs) || count > CaseCache[cc].proven
      return
    end
    if ClassExt[RClass[klass].ext].boxed != QNIL || zr_box_current() != QNIL
      return
    end
    t = zr_task()
    if Task[t].ractor != 0 || Task[t].refine != QNIL
      return
    end
    row = zr_case_at(cc, klass)
    # Two classes with one row would take it from each other for each
    # subject.
    if Machine.word(CaseRow[row].klass) != 0 && CaseRow[row].klass != klass && CaseCache[cc].mask < (CASE_ROWS_MAX - 1) * CaseRow.size
      zr_case_grow(cc)
      row = zr_case_at(cc, klass)
    end
    CaseRow[row].klass = klass
    CaseRow[row].arm = arm
  end

  # `instance_of?` at a site whose cache entry contains
  # Kernel#instance_of?, for a receiver of class `klass`. It checks whether
  # the real class is `c`. The real class skips a singleton class and the
  # proxies of extended modules (`zr_real_class`). It returns nil when `c`
  # is not a class or module, because the builtin raises for that.
  #: (value, value) -> value
  def zr_instance_of_fast(klass, c)
    if !zr_module_p(c) || !zr_class_inherits(klass, zr_global(G_OBJECT))
      return Machine.value(QNIL)
    end
    k = klass
    while zr_singleton_p(k) || zr_type(k) == T_ICLASS
      k = RClass[k].superclass
    end
    zr_bool(k == c)
  end

  # Returns the function that a hit on entry `e` calls with the method
  # signature. For a compiled def, it is the def. For an accessor, it is
  # the accessor's function. For all other kinds, it runs the dispatch
  # steps, which push the frame and check the arity.
  #: (ptr) -> ptr
  def zr_entry_fn(e)
    kind = MEntry[e].kind
    if kind == KIND_DEF
      return MEntry[e].fn
    end
    if kind == KIND_BUILTIN
      return Machine.addr(:zr_builtin_fn)
    end
    if kind == KIND_ATTR_READER
      return Machine.addr(:zr_attr_reader_fn)
    end
    if kind == KIND_ATTR_WRITER
      return Machine.addr(:zr_attr_writer_fn)
    end
    if kind == KIND_BMETHOD
      # The twin of the body block, if it has one (FrameMeta).
      if MEntry[e].fn != 0
        return MEntry[e].fn
      end
      return Machine.addr(:zr_bmethod_fn)
    end
    if kind == KIND_STRUCT_AREF
      return Machine.addr(:zr_struct_aref_fn)
    end
    if kind == KIND_STRUCT_ASET
      return Machine.addr(:zr_struct_aset_fn)
    end
    Machine.addr(:zr_invoke_fn)
  end

  # Runs a hit on an entry that is not a compiled def, as a dispatch does.
  # It takes a keywords Hash that the site flagged, as the dispatch does.
  #: (value, word, ptr, ptr, value, value) -> value
  def zr_invoke_fn(recv, argc, argv, e, blk, found)
    Task[zr_task()].found = found
    # zr_invoke makes a lent Hash the callee's own where it must.
    zr_invoke(e, recv, argc, argv, blk, zr_kw_take_lent())
  end

  # Runs a hit on a builtin entry. It does only the dispatch steps for a
  # builtin (lib/zr/runtime/kernel/send.rb, zr_invoke), with no kind check. First,
  # a keyword table becomes one Hash argument. The frame that it pushes
  # shows the builtin in a backtrace and does the stack check of a compiled
  # prologue. The arity check runs under that frame.
  #: (value, word, ptr, ptr, value, value) -> value
  def zr_builtin_fn(recv, argc, argv, e, blk, found)
    t = zr_task()
    Task[t].found = found
    kw = Task[t].kw
    if kw != 0 && !zr_kw_forwards_p(e)
      kw = zr_kw_own(kw)
    end
    if kw > KW_LENT && !zr_kw_forwards_p(e)
      argc = zr_kw_tab_in(kw, argc, argv)
      kw = zr_kw_hashed(kw)
    end
    rec = Machine.slot(Frame.size)
    if Machine.word(rec) < Machine.word(Task[t].stack_limit)
      return zr_stack_overflow()
    end
    Frame[rec].prev = Task[t].top
    Frame[rec].meta = MEntry[e].meta
    Frame[rec].line = 0
    Frame[rec].serial = 0
    Frame[rec].self = recv
    Frame[rec].cref = Machine.value(QNIL)
    Frame[rec].blk = blk
    Frame[rec].live = 0
    Frame[rec].entry = e
    Frame[rec].svars = Machine.value(QNIL)
    Frame[rec].defined = Machine.value(QNIL)
    Task[t].top = rec
    Task[t].kw = kw
    arity = MEntry[e].arity
    if arity >= 0 && argc != arity
      r = zr_wrong_arity(argc, arity)
    else
      r = Builtin.call(MEntry[e].fn, recv, argc, argv, Machine.value(QNIL), blk)
    end
    Task[t].kw = 0
    Task[t].top = Frame[rec].prev
    r
  end

  # An accessor has no frame, so its arity error comes from the caller.
  # The entry's `fn` contains the ivar's id, and the entry has its own
  # cache entry. A compiled site does all this itself, with a cache entry of
  # its own (`Zr::Lower::Function::Sends#accessor_in_place`).
  #: (value, word, ptr, ptr, value, value) -> value
  def zr_attr_reader_fn(recv, argc, argv, e, blk, found)
    if argc != 0
      return zr_wrong_arity(argc, 0)
    end
    Task[zr_task()].kw = 0
    zr_field_get(recv, Machine.word(MEntry[e].fn), Machine.ptr(MEntry[e].ivar))
  end

  #: (value, word, ptr, ptr, value, value) -> value
  def zr_attr_writer_fn(recv, argc, argv, e, blk, found)
    if argc != 1
      return zr_wrong_arity(argc, 1)
    end
    Task[zr_task()].kw = 0
    zr_ivar_set_cached(recv, Machine.word(MEntry[e].fn), Machine.value(Machine.load64(argv, 0)), Machine.ptr(MEntry[e].ivar))
  end

  # A send through the site's cache entries, when the site's own check
  # did not hit (a special constant, a stale cache entry, a refinement in
  # use, caches off or verified). A hit calls the entry's `fn`. A miss does
  # a dispatch, which fills a cache entry.
  #: (ptr, value, word, word, ptr, value, word) -> value
  def zr_send_cached(cc, recv, mid, argc, argv, blk, mode)
    using = (mode & SEND_USING) != 0
    if Task[zr_task()].refine == QNIL || using
      # Read the class one time, then check each way. The
      # site already checked its own entry for all receivers, so this
      # checks the other ways. Under ZR_MCACHE=verify, no site check hits,
      # so this checks the first way too, and verifies each hit against
      # the ancestor list. A site under `using` checks no way itself. Its
      # cache entries contain the lookup results under its refinements.
      w = Machine.word(recv)
      verify = Machine.load64(Machine.static(:mcache_mode, 8), 0) == MCACHE_VERIFY
      if (w & 7) == 0 && w > QUNDEF
        klass = RBasic[recv].klass
      elsif (w & 1) != 0
        klass = zr_global(G_INTEGER)
      else
        klass = zr_class_of(recv)
      end
      key = zr_cell_key(klass)
      way = verify || using ? cc : CallCache[cc].more
      while way != 0
        if CallCache[way].klass == key
          e = CallCache[way].entry
          if verify && e != zr_fresh_method(klass, mid)
            zr_bug(Machine.bytes("a call cache answered what the chain does not\n"), 46)
          end
          r = zr_way_call(way, recv, argc, argv, blk, mode)
          # The site activated the refinements for this send only, so clear
          # them, as zr_dispatch does.
          if using
            Task[zr_task()].refine = Machine.value(QNIL)
          end
          return r
        end
        way = zr_call_cache_next(cc, way)
      end
    end
    zr_dispatch(zr_call_cache_slot(cc), recv, mid, argc, argv, mode, blk)
  end

  # Does a send with the method in the way `way` of the site, as the site
  # does when its own entry has it.
  #: (ptr, value, word, ptr, value, word) -> value
  def zr_way_call(way, recv, argc, argv, blk, mode)
    if (mode & SEND_COUNTED) == 0
      return Method.call(CallCache[way].fn, recv, argc, argv, CallCache[way].entry, blk, CallCache[way].found)
    end
    form = CallCache[way].form
    # The key of the class is for the form that the site tests first.
    if form > FORM_MADE
      form = mode >> SEND_FIRST
    end
    if form == FORM_READER
      return zr_site_reader(way, recv)
    end
    if form == FORM_WRITER
      return zr_site_writer(way, recv, Machine.value(Machine.load64(argv, 0)))
    end
    zr_call_with(Machine.ptr(Machine.load64(Machine.ptr(CallCache[way].place), 0)), recv, way, blk, argc, argv)
  end

  # The way of the site `cc` after `way`, or 0 after the last.
  #: (ptr, ptr) -> ptr
  def zr_call_cache_next(cc, way)
    more = CallCache[cc].more
    if way == cc
      return more
    end
    way += CallCache.size
    way == more + ((CALL_WAYS - 1) * CallCache.size) ? Machine.ptr(0) : way
  end
  inline :zr_call_cache_next

  # Returns the method entry from the ancestor list, with no cache. It
  # uses the active refinements, or a plain lookup when there are none.
  #: (value, word) -> ptr
  def zr_fresh_method(klass, mid)
    if Task[zr_task()].refine != QNIL
      return zr_refined_search(klass, mid)
    end
    zr_search_method(klass, mid)
  end

  # Returns the cache entry that a dispatch fills: the first empty one,
  # else the last. Thus the class that the site checks itself keeps the
  # site's own entry.
  #: (ptr) -> ptr
  def zr_call_cache_slot(cc)
    if CallCache[cc].klass == 0
      return cc
    end
    bytes = (CALL_WAYS - 1) * CallCache.size
    if CallCache[cc].more == 0
      more = zr_xmalloc(bytes)
      Libc.memset(more, Machine.i32(0), bytes)
      CallCache[cc].more = more
    end
    way = CallCache[cc].more
    last = way + (bytes - CallCache.size)
    while way != last && CallCache[way].klass != 0
      way += CallCache.size
    end
    way
  end

  # A `new` call, as CRuby's `opt_new` (and a `new` with a block, which
  # `Class#new` gives to `initialize`). It has a cache entry for each of
  # its two lookups: `new` on the receiver's class, then `initialize` on
  # the new object. When the lookup finds the public builtin `Class#new`,
  # it runs with no frame, so a backtrace goes from `initialize` directly
  # to the caller. Any other `new` is a send through the cache entry that
  # the lookup filled. `cc` is 0 for a `new` with no cache entries (the
  # eval walker's).
  #: (ptr, value, word, ptr, value, word) -> value
  def zr_new_cached(cc, recv, argc, argv, blk, mode)
    core = (mode & SEND_CORE) != 0
    e = cc == 0 ? Machine.ptr(0) : zr_call_cache_hit(cc, recv, Machine.id(:new), mode)
    if e == 0
      klass = zr_box_view(zr_class_of(recv))
      e = zr_find_method(klass, Machine.id(:new))
      # C makes an object with no send, so what the program did to `new` of
      # a core class, as Class, has no part in it.
      if core && (e == 0 || (MEntry[e].core == 0 && zr_core_class_p(Task[zr_task()].found)))
        e = zr_find_core_method(klass, Machine.id(:new))
      end
      if e != 0 && cc != 0
        zr_call_cache_fill(cc, klass, e, Machine.id(:new), mode, 0 - 2)
      end
    end
    # `Array.new` has a method entry of its own (zr_class_s_new), so a
    # program's backtrace includes it. `String.new` and `Hash.new` have
    # theirs too, and opt_new runs them in place as it does `Class#new`
    # (zr_class_new_estimate_p). A `new`
    # with a block is a call of `Class#new` with a frame, because opt_new
    # applies only without a block. A `new` from the core library is like
    # C's rb_ary_new or rb_class_new_instance, with no frame, so it always
    # takes the fast path below.
    # A refinement of Class#new, in use or not, makes the program's `new`
    # a send, as in CRuby (zr_class_new_refined_p).
    plain = e != 0 && (blk == QNIL || core) &&
            ((MEntry[e].fn == Machine.addr(:zr_class_new_instance) && (core || !zr_class_new_refined_p())) ||
             zr_class_new_estimate_p(MEntry[e].fn) || (core && MEntry[e].fn == Machine.addr(:zr_class_s_new)))
    if !plain || MEntry[e].vis != VIS_PUBLIC
      # A dispatch fires the events of the call (zr_trace_send_invoke), and
      # a call through a cache entry does not.
      if cc == 0 || zr_trace_sends_p()
        return zr_dispatch(0, recv, Machine.id(:new), argc, argv, mode, blk)
      end
      # A class with a `new` of its own has its method in the site's entry
      # now, which zr_send_cached leaves to the site to check.
      if (mode & SEND_USING) == 0
        e = zr_call_cache_hit(cc, recv, Machine.id(:new), mode)
        if e != 0
          return Method.call(CallCache[cc].fn, recv, argc, argv, e, blk, CallCache[cc].found)
        end
      end
      return zr_send_cached(cc, recv, Machine.id(:new), argc, argv, blk, mode)
    end
    o = zr_class_new_object(recv)
    return o if o == QUNDEF
    # `initialize` is private, so this is an implicit send. A `new` from
    # the core library keeps SEND_CORE for a core class, so it finds the
    # core's own method entry when the program redefines it (`Array.new` in
    # the core is rb_ary_new, which runs no program's initialize). The
    # refinements in use at the site do not apply to it
    # (VM_CALL_IGNORE_REFINEMENTS).
    Task[zr_task()].refine = Machine.value(QNIL)
    # `initialize` is asked for by name, as C's rb_obj_call_init does.
    way = core ? SEND_CORE | SEND_REOPENED : 0
    if cc == 0
      r = zr_dispatch(0, o, Machine.id(:initialize), argc, argv, way, blk)
    else
      r = zr_send_cached(cc + CallCache.size, o, Machine.id(:initialize), argc, argv, blk, way)
    end
    return r if r == QUNDEF
    o
  end

  # Whether a cache entry can contain the value of constant entry `e`. The
  # value must be set (not an autoload still to run), and read outside a box (a box sees its own constant
  # entries and classes). While a task reads the name's autoload file, a
  # value that the file set is that task's own, and other tasks wait for
  # the file, so no site keeps it yet.
  #: (ptr) -> bool
  def zr_const_cacheable(e)
    CEntry[e].value != QUNDEF && zr_box_current() == QNIL && !zr_autoload_running(CEntry[e].owner, CEntry[e].id)
  end

  # `stamp` is the value read before the lookup. Thus, a change that the
  # lookup causes makes the cache entry stale immediately.
  #: (ptr, value, word, value) -> void
  def zr_const_cache_fill(cc, key, stamp, v)
    if Machine.load64(Machine.static(:mcache_mode, 8), 0) == MCACHE_OFF
      return
    end
    ConstCache[cc].key = key
    ConstCache[cc].stamp = stamp
    ConstCache[cc].value = v
  end

  # `ZR_MCACHE=verify`: checks that the constant entry from a fresh lookup
  # contains the value that the cache entry returned.
  #: (ptr, ptr) -> void
  def zr_const_cache_verify(cc, e)
    if e == 0 || !zr_const_cacheable(e) || CEntry[e].value != ConstCache[cc].value
      zr_bug(Machine.bytes("a constant cache answered what the lookup does not\n"), 51)
    end
  end

  # The value of constant entry `e`, which the cache entry then has. A
  # deprecated constant warns first, unless the cache entry got this value
  # since the deprecation and some other constant changed: CRuby drops an inline cache only
  # when a constant of the same name changes.
  #: (ptr, value, word, ptr, word) -> value
  def zr_const_cache_read(cc, key, stamp, e, id)
    v = CEntry[e].value
    if CEntry[e].deprecated != 0 && (ConstCache[cc].key != key || ConstCache[cc].value != v || ConstCache[cc].stamp < CEntry[e].deprecated)
      r = zr_const_deprecated(e, id)
      return r if r == QUNDEF
    end
    zr_const_cache_fill(cc, key, stamp, v)
    v
  end

  # Reads a bare constant under `cref` at a site of the core library or of
  # eval support, which see the core's own constants (G_CORE_CONSTS).
  #: (ptr, value, word) -> value
  def zr_const_get_cached(cc, cref, id)
    if !zr_special_p(zr_global(G_CORE_CONSTS))
      v = zr_core_const_under(cref, id)
      return v if v != QUNDEF
    end
    zr_const_under_cached(cc, cref, id)
  end

  # Reads a bare constant under `cref` at a site. Returns the same value as
  # `zr_const_get`.
  #: (ptr, value, word) -> value
  def zr_const_under_cached(cc, cref, id)
    stamp = Machine.load64(Machine.static(:const_stamp, 8), 0)
    if ConstCache[cc].key == cref && ConstCache[cc].stamp == stamp
      if Machine.load64(Machine.static(:mcache_mode, 8), 0) == MCACHE_VERIFY
        zr_const_cache_verify(cc, zr_const_row_under(cref, id))
      end
      return ConstCache[cc].value
    end
    e = zr_const_row_under(cref, id)
    if e != 0 && zr_const_cacheable(e)
      return zr_const_cache_read(cc, cref, stamp, e, id)
    end
    zr_const_get(cref, id)
  end

  # Reads a program's bare constant. Once a ractor started, a ractor
  # reads an unshareable value only from a class of its own. The cache
  # entry then holds a value that passed this check, for the ractor that
  # filled it: a switch to a task of another ractor changes the stamp.
  #: (ptr, value, word) -> value
  def zr_const_read_cached(cc, cref, id)
    if zr_core_consts_for_library()
      return zr_const_get_cached(cc, cref, id)
    end
    if (Machine.gates & GATE_RACTOR) == 0
      return zr_const_under_cached(cc, cref, id)
    end
    v = zr_const_get(cref, id)
    return v if v == QUNDEF
    e = zr_const_row_under(cref, id)
    if e != 0 && zr_ractor_const(CEntry[e].owner, id, v) == QUNDEF
      return Machine.value(QUNDEF)
    end
    zr_const_under_cached(cc, cref, id)
  end

  # Reads a program's `scope::Name` in the same way.
  #: (ptr, value, word) -> value
  def zr_const_read_at_cached(cc, scope, id)
    if zr_core_consts_for_library()
      return zr_const_get_at_cached(cc, scope, id)
    end
    if (Machine.gates & GATE_RACTOR) == 0
      return zr_const_scoped_cached(cc, scope, id, false)
    end
    v = zr_const_get_at(scope, id)
    return v if v == QUNDEF
    if zr_special_p(scope) || (zr_type(scope) != T_CLASS && zr_type(scope) != T_MODULE)
      return v
    end
    e = zr_const_row_in(scope, id, scope != zr_global(G_OBJECT))
    if e != 0 && zr_ractor_const(CEntry[e].owner, id, v) == QUNDEF
      return Machine.value(QUNDEF)
    end
    zr_const_scoped_cached(cc, scope, id, false)
  end

  # Reads a program's `A::Name`, where the scope is a path of constants.
  #: (ptr, value, word) -> value
  def zr_const_read_path_cached(cc, scope, id)
    if (Machine.gates & GATE_RACTOR) == 0 && !zr_core_consts_for_library()
      return zr_const_scoped_cached(cc, scope, id, true)
    end
    zr_const_read_at_cached(cc, scope, id)
  end

  # Whether the code that runs is a file of ruby's library that eval
  # support loaded for itself (digest.rb), in a program that changed a
  # constant of the core: such a file reads the core's own constants too.
  #: () -> bool
  def zr_core_consts_for_library
    !zr_special_p(zr_global(G_CORE_CONSTS)) && zr_hidden_now()
  end

  # Checks `v`, a constant of `owner`: a ractor that did not create
  # `owner` reads it only if it is shareable. Returns `v` or undef.
  #: (value, word, value) -> value
  def zr_ractor_const(owner, id, v)
    if zr_special_p(v) || zr_class_owned_p(owner)
      return v
    end
    zr_ractor_refuse(Machine.id(:const_read), owner, zr_sym(id), v)
  end

  # Reads `scope::Name` at a site of the core library or of eval support
  # (zr_const_get_cached).
  #: (ptr, value, word) -> value
  def zr_const_get_at_cached(cc, scope, id)
    if !zr_special_p(zr_global(G_CORE_CONSTS)) && !zr_special_p(scope) && (zr_type(scope) == T_CLASS || zr_type(scope) == T_MODULE)
      v = zr_core_const_in(scope, id)
      return v if v != QUNDEF
    end
    zr_const_scoped_cached(cc, scope, id, false)
  end

  # Reads `scope::Name` at a site. Returns the same value as
  # `zr_const_get_at`. A private constant raises each time, so its constant
  # entry never goes into the cache entry. Neither does a deprecated one,
  # which warns each time where the scope is not a path of constants: CRuby
  # has no inline cache for that read.
  #: (ptr, value, word, bool) -> value
  def zr_const_scoped_cached(cc, scope, id, path)
    stamp = Machine.load64(Machine.static(:const_stamp, 8), 0)
    if ConstCache[cc].key == scope && ConstCache[cc].stamp == stamp
      if Machine.load64(Machine.static(:mcache_mode, 8), 0) == MCACHE_VERIFY
        zr_const_cache_verify(cc, zr_const_row_in(scope, id, scope != zr_global(G_OBJECT)))
      end
      return ConstCache[cc].value
    end
    if !zr_special_p(scope) && (zr_type(scope) == T_CLASS || zr_type(scope) == T_MODULE)
      e = zr_const_row_in(scope, id, scope != zr_global(G_OBJECT))
      if e != 0 && CEntry[e].private == 0 && zr_const_cacheable(e) && (path || CEntry[e].deprecated == 0)
        return zr_const_cache_read(cc, scope, stamp, e, id)
      end
    end
    zr_const_get_at(scope, id)
  end

  # Reads the instance variable `id` of `obj` with the cache entry `ic`.
  # Returns the same value as `zr_ivar_get`. A place in the kernel calls
  # this when its entry does not have the shape of `obj`. The entry gets
  # only a name that `obj` has.
  #: (value, word, ptr) -> value
  def zr_ivar_get_cached(obj, id, ic)
    if zr_special_p(obj)
      return Machine.value(QNIL)
    end
    flags = RBasic[obj].flags
    if flags < 0
      i = zr_shape_index(flags, id)
      if i >= 0
        IvarCache[ic].shape = Machine.i32(flags >> SHAPE_ROW_SHIFT)
        IvarCache[ic].offset = Machine.i32(RObject.size + (i * 8))
        return Machine.value(Machine.load64(zr_obj_field(obj, i), 0))
      end
    end
    t = zr_ivtab(obj)
    if t == 0
      return Machine.value(QNIL)
    end
    IvarCache[ic].shape = Machine.i32(0)
    zr_ivtab_read(obj, t, id, ic + 4)
  end

  # Writes `v` to the instance variable `id` of `obj` with the cache entry
  # `ic`. Does the same as `zr_ivar_set`.
  #: (value, word, value, ptr) -> value
  def zr_ivar_set_cached(obj, id, v, ic)
    if !zr_special_p(obj) && RBasic[obj].flags < 0 && (RBasic[obj].flags & (FL_FREEZE | FL_SHAREABLE)) == 0
      flags = RBasic[obj].flags
      i = zr_shape_index(flags, id)
      if i < 0
        zr_ivar_put(obj, id, v)
        return v
      end
      IvarCache[ic].shape = Machine.i32(flags >> SHAPE_ROW_SHIFT)
      IvarCache[ic].offset = Machine.i32(RObject.size + (i * 8))
      Machine.store64(zr_obj_field(obj, i), 0, Machine.word(v))
      zr_write_barrier(obj, v)
      return v
    end
    IvarCache[ic].shape = Machine.i32(0)
    zr_ivtab_write(obj, id, v, ic + 4)
  end

  # Reads `@name` of the self `obj` of a compiled function, whose cache
  # entry `sc` does not have the place of the name `id`, its row `i`. The
  # entry gets the shape of `obj`, and the place of each name that the
  # function used until now.
  #: (value, word, ptr, word) -> value
  def zr_self_ivar_get(obj, id, sc, i)
    if zr_special_p(obj)
      return Machine.value(QNIL)
    end
    flags = RBasic[obj].flags
    if flags >= 0
      t = zr_ivtab(obj)
      return t == 0 ? Machine.value(QNIL) : zr_ivtab_read(obj, t, id, zr_self_table_row(id, sc, i))
    end
    zr_self_learn(flags, id, sc, i)
    offset = Machine.u32(SelfIvar[zr_self_row(sc, i)].offset)
    if offset > IVAR_UNSET
      return Machine.value(Machine.load64(Machine.ptr(obj) + offset, 0))
    end
    # Not in the cell. It is unset, or in the table.
    offset == IVAR_UNSET ? Machine.value(QNIL) : zr_ivar_get(obj, id)
  end

  # Whether the self `obj` of a compiled function has `@name`, as
  # `zr_self_ivar_get` reads it.
  #: (value, word, ptr, word) -> value
  def zr_self_ivar_defined(obj, id, sc, i)
    if !zr_special_p(obj) && RBasic[obj].flags < 0
      zr_self_learn(RBasic[obj].flags, id, sc, i)
    end
    zr_ivar_defined(obj, id)
  end

  # Writes `v` to `@name` of the self `obj` of a compiled function, as
  # `zr_self_ivar_get` reads it. A new name changes the shape of `obj`, so
  # the entry gets nothing.
  #: (value, word, value, ptr, word) -> value
  def zr_self_ivar_set(obj, id, v, sc, i)
    if zr_special_p(obj) || RBasic[obj].flags >= 0
      return zr_ivtab_write(obj, id, v, zr_self_table_row(id, sc, i))
    end
    flags = RBasic[obj].flags
    if (flags & (FL_FREEZE | FL_SHAREABLE)) != 0
      return zr_ivar_set(obj, id, v)
    end
    if zr_shape_index(flags, id) < 0
      zr_ivar_put(obj, id, v)
      return v
    end
    zr_self_learn(flags, id, sc, i)
    Machine.store64(Machine.ptr(obj) + Machine.u32(SelfIvar[zr_self_row(sc, i)].offset), 0, Machine.word(v))
    zr_write_barrier(obj, v)
    v
  end

  # The row `i` of the entry `sc`.
  #: (ptr, word) -> ptr
  def zr_self_row(sc, i)
    sc + SelfCache.size + (i * SelfIvar.size)
  end
  inline :zr_self_row

  # Gives the row `i` of the entry `sc` the name `id`. Returns the row.
  #: (word, ptr, word) -> ptr
  def zr_self_name(id, sc, i)
    row = zr_self_row(sc, i)
    SelfIvar[row].id = Machine.i32(id + 1)
    if Machine.u32(SelfCache[sc].used) <= i
      SelfCache[sc].used = Machine.i32(i + 1)
    end
    row
  end

  # The same for a self that has its instance variables in a table. The row
  # then has an index into the table, not a place in a cell, so the entry
  # has no shape until the next plain object.
  #: (word, ptr, word) -> ptr
  def zr_self_table_row(id, sc, i)
    SelfCache[sc].shape = Machine.i32(0)
    zr_self_name(id, sc, i)
  end

  # Gives the row `i` of the entry `sc` the name `id`, and the entry the
  # shape in the header `flags`, with the place of each of its names.
  #: (word, word, ptr, word) -> void
  def zr_self_learn(flags, id, sc, i)
    row = zr_self_name(id, sc, i)
    if Machine.sword(SelfCache[sc].shape) == flags >> SHAPE_ROW_SHIFT
      SelfIvar[row].offset = Machine.i32(zr_ivar_place(flags, id))
      return
    end
    SelfCache[sc].shape = Machine.i32(flags >> SHAPE_ROW_SHIFT)
    n = Machine.u32(SelfCache[sc].used)
    i = 0
    while i < n
      row = zr_self_row(sc, i)
      name = Machine.u32(SelfIvar[row].id)
      SelfIvar[row].offset = Machine.i32(name == 0 ? 0 : zr_ivar_place(flags, name - 1))
      i += 1
    end
  end

  # Reads an accessor's instance variable of `recv`, or a struct's member,
  # at a site that does it itself (FORM_READER). The site's entry `cc` has
  # the method, but not the shape of `recv`.
  #: (ptr, value) -> value
  def zr_site_reader(cc, recv)
    e = CallCache[cc].entry
    if MEntry[e].kind == KIND_STRUCT_AREF
      zr_site_member(cc, recv, Machine.word(MEntry[e].fn))
      return zr_struct_get(recv, Machine.word(MEntry[e].fn))
    end
    zr_ivar_get_placed(recv, Machine.word(MEntry[e].fn), Machine.ptr(CallCache[cc].place))
  end

  # The same for a write (FORM_WRITER). The site leaves a frozen object to
  # this too, which raises.
  #: (ptr, value, value) -> value
  def zr_site_writer(cc, recv, v)
    e = CallCache[cc].entry
    if MEntry[e].kind == KIND_STRUCT_ASET
      zr_site_member(cc, recv, Machine.word(MEntry[e].fn))
      return zr_struct_set(recv, Machine.word(MEntry[e].fn), v)
    end
    zr_ivar_set_cached(recv, Machine.word(MEntry[e].fn), v, Machine.ptr(CallCache[cc].place))
  end

  # Gives the site's entry the place of the member `i` in an object with the
  # shape of the struct `s`. Each instance of the class has it in its cell
  # (zr_entry_form).
  #: (ptr, value, word) -> void
  def zr_site_member(cc, s, i)
    ic = Machine.ptr(CallCache[cc].place)
    IvarCache[ic].shape = Machine.i32(RBasic[s].flags >> SHAPE_ROW_SHIFT)
    IvarCache[ic].offset = Machine.i32(RObject.size + (i * 8))
  end

  # The same as `zr_ivar_get_cached` for a site in compiled code. The site's
  # entry gets the place of `id` in objects of the shape of `obj`, also when
  # they do not have it.
  #: (value, word, ptr) -> value
  def zr_ivar_get_placed(obj, id, ic)
    if !zr_special_p(obj) && RBasic[obj].flags < 0 && zr_ivar_place(RBasic[obj].flags, id) == IVAR_UNSET
      IvarCache[ic].shape = Machine.i32(RBasic[obj].flags >> SHAPE_ROW_SHIFT)
      IvarCache[ic].offset = Machine.i32(IVAR_UNSET)
      return Machine.value(QNIL)
    end
    zr_ivar_get_cached(obj, id, ic)
  end

  # Writes the instance variables `ids`, a count and then the names, of
  # `obj` in an `initialize`, one after the other, with the cache entry
  # `store`. `argv` has their values. Most such writes give a new object
  # more names, which changes its header in the same way each time.
  #: (value, ptr, ptr, ptr) -> value
  def zr_ivars_init(obj, argv, ids, store)
    n = Machine.load64(ids, 0)
    flags = zr_special_p(obj) ? 0 : RBasic[obj].flags
    i = 0
    while i < n
      r = zr_ivar_set(obj, Machine.load64(ids + (i * 8), 8), Machine.value(Machine.load64(argv + (i * 8), 0)))
      return r if r == QUNDEF
      i += 1
    end
    if flags < 0 && (flags & FL_OLD) == 0
      zr_ivar_store_learn(obj, flags, ids, store)
    end
    Machine.value(QNIL)
  end

  # Gives the entry `store` what the writes of `ids` changed in the header
  # of `obj`, which was `flags` before them. They must all have given `obj` a
  # new name, in its cell, or none, with the values side by side. Else the
  # entry stays as it is.
  #: (value, word, ptr, ptr) -> void
  def zr_ivar_store_learn(obj, flags, ids, store)
    n = Machine.load64(ids, 0)
    after = RBasic[obj].flags
    len = zr_shape_len(flags)
    if after == flags
      first = zr_shape_index(flags, Machine.load64(ids, 8))
      i = 0
      while i < n
        if first < 0 || zr_shape_index(flags, Machine.load64(ids + (i * 8), 8)) != first + i
          return
        end
        i += 1
      end
      IvarStore[store].flags = flags & (0 - 1 - OBJ_SLOT_MASK)
      IvarStore[store].delta = 0
      IvarStore[store].offset = RObject.size + (first * 8)
    elsif zr_shape_len(after) == len + n && (after & FL_EXIVAR) == 0
      IvarStore[store].flags = (flags & (0 - 1 - OBJ_SLOT_MASK)) | (zr_slot_for(len + n, zr_obj_shown(obj)) << OBJ_SLOT_SHIFT)
      IvarStore[store].delta = after - flags
      IvarStore[store].offset = RObject.size + (len * 8)
    end
  end

  # Reads the instance variable `id` of `obj` from its table `t`. The word
  # at `guess` has the index of its entry the last time.
  #: (value, ptr, word, ptr) -> value
  def zr_ivtab_read(obj, t, id, guess)
    e = zr_ivtab_guess(t, id, guess)
    if e == 0
      return Machine.value(QNIL)
    end
    zr_class_ivar_read(obj, id, IvEntry[e].value)
  end

  # Writes `v` to the instance variable `id` of `obj`, with each check of
  # `zr_ivar_set`. The word at `guess` is as for `zr_ivtab_read`.
  #: (value, word, value, ptr) -> value
  def zr_ivtab_write(obj, id, v, guess)
    if zr_modify_frozen_p(obj)
      return zr_frozen_error(obj)
    end
    if zr_shareable_ivar_p(obj, id)
      return zr_shareable_ivar_error(obj)
    end
    owned = zr_class_ivar_write_check(obj, id)
    return owned if owned == QUNDEF
    t = zr_ivtab(obj)
    if t == 0 || RBasic[obj].flags < 0
      zr_ivar_put(obj, id, v)
      return v
    end
    e = zr_ivtab_guess(t, id, guess)
    if e == 0
      # A new entry goes at the end, where the next guess finds it.
      SelfIvar[guess].offset = Machine.i32(IvTab[t].len)
      zr_ivtab_append(t, id, v)
    else
      IvEntry[e].value = v
    end
    zr_write_barrier(obj, v)
    v
  end

  # Returns the ivar entry for `id` in the table `t`, or 0. It first tries
  # the index at `guess`. Otherwise a scan finds the entry, and its index
  # becomes the new guess.
  #: (ptr, word, ptr) -> ptr
  def zr_ivtab_guess(t, id, guess)
    i = Machine.u32(SelfIvar[guess].offset)
    if i < IvTab[t].len
      e = IvTab[t].rows + (i * IvEntry.size)
      if IvEntry[e].id == id
        return e
      end
    end
    e = zr_ivtab_row(t, id)
    if e != 0
      SelfIvar[guess].offset = Machine.i32((Machine.word(e) - Machine.word(IvTab[t].rows)) / IvEntry.size)
    end
    e
  end
end
