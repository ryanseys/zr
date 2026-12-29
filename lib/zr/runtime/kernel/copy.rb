# `dup` and `clone`: a new cell with the same contents, its own copies
# of the memory that the cell owns outside the arena, then
# `initialize_copy`. A clone keeps the frozen bit and the singleton
# class. A dup keeps neither.

module Zr::Kern
  # Copies the ivar entries of one table into a new table. The object id,
  # and the mark that a core class puts on a cell it built, stay with the
  # original.
  #: (ptr, ptr) -> void
  def zr_ivtab_copy(to, from)
    IvTab[to].len = 0
    IvTab[to].names = 0
    i = 0
    while i < IvTab[from].len
      e = IvTab[from].rows + (i * IvEntry.size)
      if IvEntry[e].id != Machine.id(:__object_id__) && IvEntry[e].id != Machine.id(:__built__)
        zr_ivtab_set(to, IvEntry[e].id, IvEntry[e].value)
      end
      i += 1
    end
  end

  # Makes the memory that the copy owns. A String, an Array or a Hash
  # starts empty, as with CRuby's allocator. Its `initialize_copy` fills
  # it. Thus a subclass whose `initialize_copy` does not call `super`
  # copies nothing, as in ruby.
  #: (value, value) -> value
  def zr_copy_payload(copy, orig)
    t = zr_type(orig)
    if t == T_STRING
      RBasic[copy].flags = RBasic[copy].flags | FL_STR_NEW
      zr_str_buf_new(copy, 0)
      Machine.store8(RString[copy].ptr, 0, Machine.i8(0))
      RString[copy].len = 0
    elsif t == T_ARRAY
      zr_ary_buf_new(copy, 0)
    elsif t == T_HASH
      RHash[copy].entries = 0
      RHash[copy].len = 0
      RHash[copy].live = 0
      RHash[copy].cap = 0
      RHash[copy].default = Machine.value(QNIL)
      RHash[copy].default_proc = Machine.value(QNIL)
      RHash[copy].bins = 0
      RHash[copy].nbins = 0
      RHash[copy].iter = 0
      RHash[copy].gen = 0
      RHash[copy].first = 0
    elsif t == T_EXCEPTION
      RException[copy].frames = RException[orig].frames
      zr_write_barrier(copy, RException[orig].frames)
    elsif t == T_FIBER
      # CRuby copies a Fiber's fields but not its machine stack. Thus the
      # copy is a fiber that was never set up: it has no context, no stack
      # and no task, and it refuses to run.
      RFiber[copy].task = 0
      RFiber[copy].ctx = 0
      RFiber[copy].stack = 0
      RFiber[copy].kroots = 0
      RFiber[copy].pooled = 0
      RFiber[copy].blk = Machine.value(QNIL)
      RFiber[copy].status = FIBER_CREATED
      RFiber[copy].prev = Machine.value(QNIL)
      RFiber[copy].resuming = Machine.value(QNIL)
      RFiber[copy].value = Machine.value(QNIL)
      RFiber[copy].yielding = 0
      RFiber[copy].transferred = 0
    elsif t == T_REGEXP
      RRegexp[copy].variants = 0
      RRegexp[copy].source = Machine.value(QNIL)
      RRegexp[copy].names = Machine.value(QNIL)
      RRegexp[copy].options = 0
      RRegexp[copy].program = Machine.value(QNIL)
      RRegexp[copy].alt = Machine.value(QNIL)
    elsif t == T_PROC
      # rb_proc_dup_0: a copy of a shareable Proc is shareable too.
      RBasic[copy].flags = RBasic[copy].flags | (RBasic[orig].flags & (FL_SHAREABLE | FL_PROC_SVARS))
    elsif t != T_METHOD
      # The cell already contains the original's words. Clear them, or the
      # collector frees the original's memory when the copy dies.
      Libc.memset(Machine.ptr(copy) + RBasic.size, Machine.i32(0), zr_cell_bytes(copy) - RBasic.size)
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("can't copy this kind of object"), 30)
    end
    if (RBasic[orig].flags & FL_EXIVAR) != 0
      zr_ivtab_copy(zr_exivar_tab_for_write(copy), zr_exivar_tab(orig))
      zr_write_barrier_all(copy)
    end
    copy
  end

  # Copies the cell, with its own payload and with the real class. The
  # caller decides to keep or drop the frozen bit and the singleton class.
  #: (value) -> value
  def zr_copy_cell(orig)
    if zr_type(orig) == T_DATA
      return zr_copy_data(orig)
    end
    if RBasic[orig].flags < 0
      klass = zr_real_class(orig)
      # The copy of a struct has nil for each member, as a new one has, until
      # `initialize_copy` sets them.
      copy = zr_type(orig) == T_STRUCT ? zr_struct_made(klass, 0, Machine.ptr(0), 0) : zr_obj_alloc_as(zr_type(orig), klass)
      zr_obj_ivars_copy(copy, orig)
      return copy
    end
    bytes = zr_cell_bytes(orig)
    t = zr_type(orig)
    copy = zr_alloc(t, zr_real_class(orig), bytes)
    if ((OWNERS >> t) & 1) != 0
      zr_own(copy)
    end
    zr_memcpy(Machine.ptr(copy) + RBasic.size, Machine.ptr(orig) + RBasic.size, bytes - RBasic.size)
    zr_copy_payload(copy, orig)
  end

  # A T_DATA's struct is the extension's, and only it can copy one: the
  # copy is what the class's allocation function makes, with the ivars,
  # and its `initialize_copy` fills it, as CRuby's rb_obj_dup does.
  #: (value) -> value
  def zr_copy_data(orig)
    klass = zr_real_class(orig)
    copy = zr_alloc_shape(klass, zr_alloc_kind(klass))
    return copy if copy == QUNDEF
    if (RBasic[orig].flags & FL_EXIVAR) != 0
      zr_ivtab_copy(zr_exivar_tab_for_write(copy), zr_exivar_tab(orig))
      zr_write_barrier_all(copy)
    end
    copy
  end

  # A copy starts as `allocate` would make it, so a class with no
  # allocator cannot be copied: a Thread, an Encoding. A Proc, a Method
  # and a Binding use their own copy rules.
  #: (value) -> value
  def zr_copy_allocatable(recv)
    klass = zr_real_class(recv)
    t = zr_type(recv)
    if t != T_PROC && t != T_METHOD && zr_alloc_undefined_p(zr_alloc_kind(klass))
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("allocator undefined for "), 24)
      zr_buf_class(b, klass)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    Machine.value(QNIL)
  end

  # `Array#initialize_copy`, which fills a `dup` or a `clone`. It puts the
  # other Array's elements in place of the receiver's, as `replace` does.
  # A non-Array goes through `replace` itself, which converts it.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_initialize_copy(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if !zr_cell_p(other, T_ARRAY)
      return zr_core_send(recv, Machine.id(:replace), 1, argv)
    end
    if other == recv
      return zr_frozen_p(recv) ? zr_frozen_error(recv) : recv
    end
    r = zr_ary_splice(recv, zr_fix(0), zr_fix(RArray[recv].len), other)
    return r if r == QUNDEF
    recv
  end

  # `String#initialize_copy`: copies the other String's bytes and encoding.
  #: (value, word, ptr, value, value) -> value
  def zr_str_initialize_copy(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if !zr_cell_p(other, T_STRING)
      return zr_core_send(recv, Machine.id(:replace), 1, argv)
    end
    r = zr_str_replace(recv, other)
    return r if r == QUNDEF
    recv
  end

  # `Hash#initialize_copy`: copies the other Hash's pairs, default and
  # compare_by_identity. It copies the tables as they are: a Hash is its
  # entries and its bins, and their hash codes use the same identity rule.
  # `replace` would store the pairs one at a time.
  #: (value, word, ptr, value, value) -> value
  def zr_hash_initialize_copy(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if !zr_cell_p(other, T_HASH) || other == recv || RHash[recv].iter != 0 || zr_frozen_p(recv)
      return zr_core_send(recv, Machine.id(:replace), 1, argv)
    end
    zr_hash_copy_from(recv, other)
  end

  # Puts the tables, default, default proc and compare_by_identity of
  # `other` in place of the receiver's, and calls no method on either.
  # This is what rb_hash_replace and hash_copy do after their checks.
  # It gives undef, and changes nothing, when memory has no room for the
  # tables.
  #: (value, value) -> value
  def zr_hash_copy_from(recv, other)
    if !zr_memory_made_p((RHash[other].cap * HEntry.size) + (RHash[other].nbins * 8))
      return zr_no_memory()
    end
    zr_hash_tables_copy(recv, other)
  end

  #: (value, value) -> value
  def zr_hash_tables_copy(recv, other)
    zr_sized_xfree(RHash[recv].entries, RHash[recv].cap * HEntry.size)
    zr_sized_xfree(RHash[recv].bins, RHash[recv].nbins * 8)
    RHash[recv].entries = 0
    RHash[recv].bins = 0
    if RHash[other].entries != 0
      entries = zr_xmalloc(RHash[other].cap * HEntry.size)
      zr_memcpy(entries, RHash[other].entries, RHash[other].cap * HEntry.size)
      RHash[recv].entries = entries
      zr_own(recv)
      if RHash[other].nbins != 0
        bins = zr_xmalloc(RHash[other].nbins * 8)
        zr_memcpy(bins, RHash[other].bins, RHash[other].nbins * 8)
        RHash[recv].bins = bins
      end
    end
    RHash[recv].len = RHash[other].len
    RHash[recv].first = 0
    RHash[recv].live = RHash[other].live
    RHash[recv].cap = RHash[other].cap
    RHash[recv].nbins = RHash[other].nbins
    RHash[recv].default = RHash[other].default
    RHash[recv].default_proc = RHash[other].default_proc
    RHash[recv].gen = RHash[recv].gen + 1
    zr_write_barrier_all(recv)
    if (RBasic[other].flags & FL_IDENTITY) != 0
      RBasic[recv].flags = RBasic[recv].flags | FL_IDENTITY
    else
      RBasic[recv].flags = RBasic[recv].flags & (0 - FL_IDENTITY - 1)
    end
    recv
  end

  # rb_hash_dup: a copy of the receiver's class with its pairs, default,
  # compare_by_identity and instance variables. It does not call
  # `initialize_copy`. merge and compact start from such a copy.
  #: (value) -> value
  def zr_hash_dup_m(h)
    copy = zr_copy_cell(h)
    return copy if copy == QUNDEF
    zr_hash_copy_from(copy, h)
  end

  # Copies a class or module. The copy is anonymous, with the same
  # ancestors, its own method and constant tables with the same entries,
  # the same class-level instance and class variables, and the original's
  # singleton methods. `clone` is true for a clone, which reads the
  # singleton class's variables before it asks who owns the class.
  #: (value, value) -> value
  def zr_class_copy(orig, clone)
    # class_init_copy_check: BasicObject has no copy.
    if orig == zr_global(G_BASIC_OBJECT)
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("can't copy the root class"), 25)
    end
    if zr_singleton_p(orig)
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("can't copy singleton class"), 26)
    end
    # init_copy_owner_check
    if !zr_class_owned_p(orig) || (zr_singleton_p(RBasic[orig].klass) && !zr_class_owned_p(RBasic[orig].klass))
      return zr_ractor_refuse(Machine.id(:foreign_copy!), orig, clone, Machine.value(QNIL))
    end
    # The copy is of the original's own class, a subclass of Module too.
    klass = zr_real_class(orig)
    copy = zr_class_alloc(zr_type(orig), RClass[orig].superclass, klass)
    from = RClass[orig].ext
    ext = RClass[copy].ext
    if ClassExt[from].mlen > 0
      tab = zr_xmalloc(ClassExt[from].mlen * MEntry.size)
      zr_memcpy(tab, ClassExt[from].mtab, ClassExt[from].mlen * MEntry.size)
      ClassExt[ext].mtab = tab
      ClassExt[ext].mlen = ClassExt[from].mlen
      zr_methods_changed()
      ClassExt[ext].mcap = ClassExt[from].mlen
    end
    if ClassExt[from].clen > 0
      tab = zr_xmalloc(ClassExt[from].clen * CEntry.size)
      zr_memcpy(tab, ClassExt[from].ctab, ClassExt[from].clen * CEntry.size)
      ClassExt[ext].ctab = tab
      ClassExt[ext].clen = ClassExt[from].clen
      ClassExt[ext].ccap = ClassExt[from].clen
      i = 0
      while i < ClassExt[ext].clen
        CEntry[tab + (i * CEntry.size)].owner = copy
        i += 1
      end
      zr_autoload_copy(orig, copy)
    end
    zr_ivtab_copy(Machine.ptr(ClassExt[ext].iv), Machine.ptr(ClassExt[from].iv))
    zr_ivtab_copy(Machine.ptr(ClassExt[ext].cv), Machine.ptr(ClassExt[from].cv))
    zr_class_expect_as(ext, from)
    if RClass[orig].origin != QNIL
      zr_class_copy_prepends(copy, orig)
    end
    zr_write_barrier_all(copy)
    if zr_type(orig) == T_CLASS
      zr_make_metaclass(copy)
      # rb_class_init_copy: the copy allocates as the original does, so a
      # copy of String makes Strings.
      ClassExt[ext].alloc = zr_alloc_kind(orig)
    end
    if zr_singleton_p(RBasic[orig].klass)
      zr_include_singleton(copy, RBasic[orig].klass)
    end
    copy
  end

  # rb_mod_init_copy for a class or module with prepends: the copy gets
  # an origin of its own with the original origin's methods, and a proxy
  # of its own for each module between the original and its origin. A
  # proxy of a module that has an origin gets the copy of that origin.
  #: (value, value) -> void
  def zr_class_copy_prepends(copy, orig)
    oo = RClass[orig].origin
    RClass[copy].superclass = RClass[oo].superclass
    zr_ensure_origin(copy)
    co = RClass[copy].origin
    from = RClass[oo].ext
    ext = RClass[co].ext
    if ClassExt[from].mlen > 0
      tab = zr_xmalloc(ClassExt[from].mlen * MEntry.size)
      zr_memcpy(tab, ClassExt[from].mtab, ClassExt[from].mlen * MEntry.size)
      ClassExt[ext].mtab = tab
      ClassExt[ext].mlen = ClassExt[from].mlen
      ClassExt[ext].mcap = ClassExt[from].mlen
    end
    zr_class_copy_proxies(copy, orig)
  end

  # The proxies between `orig` and its origin, copied for `copy`, which
  # has an origin already.
  #: (value, value) -> void
  def zr_class_copy_proxies(copy, orig)
    oo = RClass[orig].origin
    co = RClass[copy].origin
    # Pairs of [the copy of a proxy, the original origin of that proxy].
    waiting = zr_ary_new(2)
    prev = copy
    p = RClass[orig].superclass
    while p != oo && p != QNIL
      ic = zr_iclass_new(p, Machine.value(QNIL))
      RClass[prev].superclass = ic
      if RClass[p].origin != QNIL && RClass[p].origin != p
        zr_ary_push(waiting, ic)
        zr_ary_push(waiting, RClass[p].origin)
      end
      i = 0
      while i < RArray[waiting].len
        if zr_ary_at(waiting, i + 1) == p
          RClass[zr_ary_at(waiting, i)].origin = ic
        end
        i += 2
      end
      prev = ic
      p = RClass[p].superclass
    end
    RClass[prev].superclass = co
    zr_methods_changed()
  end

  # `clone` for a class that has its own `clone` method entry and takes no
  # `freeze:`, as proc_clone and method_clone take none.
  #: (value, word, ptr, value, value) -> value
  def zr_obj_clone_m(recv, argc, argv, cref, blk)
    zr_obj_clone(recv, Machine.value(QNIL))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_obj_dup(recv, argc, argv, cref, blk)
    if zr_special_p(recv)
      return recv
    end
    if zr_type(recv) == T_CLASS || zr_type(recv) == T_MODULE
      # The copy is whole before initialize_dup runs, so the hook sees its
      # ancestors (Bug #21538).
      copy = zr_class_copy(recv, Machine.value(QFALSE))
      return copy if copy == QUNDEF
      slot = Machine.slot(8)
      Machine.store64(slot, 0, Machine.word(recv))
      r = zr_send(copy, Machine.id(:initialize_dup), 1, slot)
      return r if r == QUNDEF
      return copy
    end
    r = zr_copy_allocatable(recv)
    return r if r == QUNDEF
    copy = zr_copy_cell(recv)
    return copy if copy == QUNDEF
    zr_copy_finalizers(copy, recv)
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(recv))
    r = zr_send(copy, Machine.id(:initialize_dup), 1, slot)
    return r if r == QUNDEF
    copy
  end

  # rb_obj_clone2, called by kernel.rb's `clone(freeze: nil)`. The clone
  # gets the singleton class's methods. It gets the frozen bit unless
  # `freeze: false`, and always with `freeze: true`.
  #: (value, value) -> value
  def zr_obj_clone(recv, freeze)
    if freeze != QNIL && freeze != QTRUE && freeze != QFALSE
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("unexpected value for freeze: "), 29)
      shown = zr_buf_class_shown(b, freeze)
      if shown == QUNDEF
        zr_buf_free(b)
        return shown
      end
      return zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
    end
    if zr_special_p(recv)
      if freeze == QFALSE
        b = Machine.slot(Buf.size)
        zr_buf_init(b)
        zr_buf_push(b, Machine.bytes("can't unfreeze "), 15)
        zr_buf_class_of(b, recv)
        return zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
      end
      return recv
    end
    if zr_type(recv) == T_CLASS || zr_type(recv) == T_MODULE
      copy = zr_class_copy(recv, Machine.value(QTRUE))
      return copy if copy == QUNDEF
    else
      r = zr_copy_allocatable(recv)
      return r if r == QUNDEF
      copy = zr_copy_cell(recv)
      return copy if copy == QUNDEF
      zr_copy_finalizers(copy, recv)
      if zr_singleton_p(RBasic[recv].klass)
        zr_include_singleton(copy, RBasic[recv].klass)
      end
    end
    slot = Machine.slot(16)
    Machine.store64(slot, 0, Machine.word(recv))
    # rb_obj_clone_setup: a freeze: given to clone goes on to
    # initialize_clone as a keyword.
    if freeze == QNIL
      r = zr_send(copy, Machine.id(:initialize_clone), 1, slot)
    else
      h = zr_hash_new()
      zr_hash_store(h, zr_sym(Machine.id(:freeze)), freeze)
      Machine.store64(slot, 8, Machine.word(h))
      zr_kw_pass()
      r = zr_send(copy, Machine.id(:initialize_clone), 2, slot)
    end
    return r if r == QUNDEF
    if freeze == QTRUE || (freeze == QNIL && zr_frozen_p(recv))
      RBasic[copy].flags = RBasic[copy].flags | FL_FREEZE
      # rb_obj_freeze_inline: the singleton class that the clone took
      # freezes with it, as zr_obj_freeze freezes one.
      k = RBasic[copy].klass
      if zr_singleton_p(k) && RClass[k].attached == copy
        RBasic[k].flags = RBasic[k].flags | FL_FREEZE
      end
    elsif freeze == QNIL && zr_str_chilled_p(recv)
      # A clone keeps the chilled flag, as rb_obj_clone_setup copies it.
      RBasic[copy].flags = RBasic[copy].flags | (RBasic[recv].flags & FL_CHILLED)
    end
    copy
  end

  # The clone's own singleton class, with the original's methods and
  # extended modules.
  #: (value, value) -> void
  def zr_include_singleton(copy, meta)
    own = zr_singleton_class(copy)
    # Its methods are in its origin when modules are prepended to it.
    origin = zr_origin(meta)
    ext = RClass[origin].ext
    i = 0
    while i < ClassExt[ext].mlen
      e = ClassExt[ext].mtab + (i * MEntry.size)
      zr_method_copy(own, MEntry[e].mid, e, zr_meta_owned_by(MEntry[e].meta, own), MEntry[e].vis, false)
      i += 1
    end
    # rb_singleton_class_clone copies the constants too.
    ext = RClass[meta].ext
    i = 0
    while i < ClassExt[ext].clen
      c = ClassExt[ext].ctab + (i * CEntry.size)
      zr_const_write(own, CEntry[c].id, CEntry[c].value)
      i += 1
    end
    k = RClass[origin].superclass
    mods = zr_ary_new(4)
    while k != QNIL && zr_type(k) == T_ICLASS
      zr_ary_push(mods, RClass[k].attached)
      k = RClass[k].superclass
    end
    i = RArray[mods].len - 1
    while i >= 0
      zr_include_module(own, zr_ary_at(mods, i))
      i -= 1
    end
    # The modules prepended to it, each on a proxy of the clone's own.
    if RClass[meta].origin != QNIL
      zr_ensure_origin(own)
      zr_class_copy_proxies(own, meta)
    end
    # rb_singleton_class_clone clones the singleton class's own singleton
    # class too, with its methods.
    outer = RBasic[meta].klass
    if zr_singleton_p(outer) && RClass[outer].attached == meta
      zr_include_singleton(own, outer)
    end
  end
end
