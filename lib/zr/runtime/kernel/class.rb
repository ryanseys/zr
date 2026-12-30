module Zr::Kern
  # Classes and modules: a name, a superclass, and an extension outside
  # the arena. The extension contains the method table (id, code, arity,
  # kind, meta and cref entries, searched in order) and the constant table
  # (id and value entries). An included module is in the ancestor list as
  # a proxy (T_ICLASS) that shares the module's extension and refers to it
  # as `attached`. Method code takes `(recv, argc, argv, cref)` and returns
  # a Value; the cref is the lexical scope list where the method was
  # defined. `origin` is the proxy that contains a prepended class's own
  # methods, below the prepended modules, or nil.
  class RClass < Layout
    attr_reader :basic #: RBasic
    attr_accessor :name #: value
    attr_accessor :superclass #: value
    attr_accessor :ext #: ptr
    attr_accessor :attached #: value
    attr_accessor :origin #: value
    # On an include proxy, the class serial when it was made: the time of
    # the include, which orders Module#descendants (zr_mod_own_modules_m).
    attr_accessor :seq #: word
  end
  # `serial` counts classes in creation order, which `subclasses` reads.
  # `refined` is the class that a refinement holder refines, and `active`
  # is the one-item activation list that only that holder makes. Both are
  # nil on a usual class or module.
  # `boxed` is the shadow class that each box sees in place of this one,
  # indexed by box slot, and `shadow` is the shared class that a shadow is
  # in place of. Both are nil outside a box.
  # `alloc` is the kind of object the class allocates (ALLOC_*), found
  # from its builtin ancestor on first use; 0 until then.
  # `saved` contains `slen` method entries: the core library's entries that
  # a program overwrote or removed. The core library's own sends still find
  # them (see zr_find_core_method).
  # `autoloads` is the autoload table of a module: an Array of records
  # (zr_autoload), or false for none. A copy shares its original's.
  class ClassExt < Layout
    attr_accessor :mtab #: ptr
    attr_accessor :mlen #: word
    attr_accessor :mcap #: word
    attr_accessor :ctab #: ptr
    attr_accessor :clen #: word
    attr_accessor :ccap #: word
    attr_reader :iv #: IvTab
    attr_reader :cv #: IvTab
    attr_accessor :serial #: word
    attr_accessor :refined #: value
    attr_accessor :active #: value
    attr_accessor :boxed #: value
    attr_accessor :shadow #: value
    attr_accessor :alloc #: word
    attr_accessor :cidx #: ptr
    attr_accessor :cbins #: word
    attr_accessor :saved #: ptr
    attr_accessor :slen #: word
    attr_accessor :supers #: ptr
    attr_accessor :rank #: word
    attr_accessor :midx #: ptr
    attr_accessor :mbins #: word
    # What the class expects of its next objects: the number of instance
    # variables, of those that a program can see, and the header that each
    # object gets (zr_class_expect).
    attr_accessor :fields #: word
    attr_accessor :shown #: word
    attr_accessor :obj_flags #: word
    # The number of members of a Struct or Data class (zr_struct_define),
    # which `fields` counts too. 0 for any other class.
    attr_accessor :nmembers #: word
    attr_accessor :autoloads #: value
    # The number of the ractor that created the class or module, 0 for
    # the main ractor (zr_class_owned_p).
    attr_accessor :owner #: word
    # The tables that a growth of mtab or saved replaced (zr_retire_table).
    attr_accessor :retired #: ptr
    # The CRuby type of the class's instances plus one, or 0 before
    # ObjectSpace first asks (zr_class_census).
    attr_accessor :census #: word
    # The FrameMeta copies that the class's own methods got, which go with
    # it (zr_meta_copy_owned), their count and the list's room.
    attr_accessor :copies #: ptr
    attr_accessor :ncopies #: word
    attr_accessor :copies_cap #: word
  end
  # `orig` is the name of the first definition of the method, which an
  # alias keeps. `from` is the ancestor list node where an alias or a
  # visibility change found the entry that it copied. `super` in the body
  # continues from there, as with CRuby's alias and zsuper entries. It is
  # nil for a definition. `core` is 1 for an entry that the core library
  # wrote before the program started.
  # `ivar` is the word that a kind keeps next to its function: the cache
  # entry of an accessor (cache.rb), or the cref of a `define_method` body,
  # made at the first call (eval.rb, `zr_bmethod_cref`).
  # `direct` is the second entry point of a compiled def with four
  # positional parameters at most and no other kind but a block
  # (Zr::Lower::Function). It is the same body, but takes its arguments in
  # registers with no count to check, and undef for each optional one that
  # the call does not give. A call site with a fixed number of arguments
  # calls it through its cache entry (CallCache.place). `takes` tells how
  # many it takes (zr_takes_least). The `fn` of such a def is
  # `zr_direct_fn`, which takes the generic arguments and checks what the
  # site proved.
  # The fields of four bytes hold small numbers and ids of names. A program
  # has thousands of entries, so an entry has no word more than it needs.
  class MEntry < Layout
    attr_accessor :mid #: u32
    attr_accessor :orig #: u32
    attr_accessor :fn #: ptr
    attr_accessor :arity #: word
    attr_accessor :kind #: u32
    attr_accessor :vis #: u32
    attr_accessor :meta #: ptr
    attr_accessor :cref #: value
    attr_accessor :from #: value
    attr_reader :ivar #: IvarCache
    attr_accessor :direct #: ptr
    attr_accessor :body #: ptr
    # The meta that a backtrace labels this method's frames with, or 0 for
    # the frame's own: a core alias's copy with its own name (zr_alias),
    # FileTest's copy of a File method (zr_method_share), or a module's
    # method that define_method put on the module's singleton class.
    attr_accessor :label #: ptr
    attr_accessor :takes #: u32
    attr_accessor :core #: u32
    attr_accessor :cover #: u32
    attr_accessor :concealed #: u32
    # 1 on a method that Refinement#import_methods copied (zr_imported_invoke).
    attr_accessor :imported #: u32
    # The `using` entry plus one of a def that a toplevel defined after an
    # eval's `using` there, else 0 (zr_using_toplevel_m).
    attr_accessor :using #: u32
  end

  class CEntry < Layout
    attr_accessor :id #: word
    attr_accessor :value #: value
    attr_accessor :file #: ptr
    attr_accessor :file_len #: word
    attr_accessor :line #: word
    attr_accessor :private #: word
    # 0, or the constant stamp after deprecate_constant.
    attr_accessor :deprecated #: word
    attr_accessor :owner #: value
    attr_accessor :concealed #: word
    # 1 for a constant that the core library or an extension's Ruby part
    # defines (G_CORE_CONSTS).
    attr_accessor :core #: word
  end
  # A compiled method takes `(recv, argc, argv, entry, blk, found)`: its
  # own entry, whose name and cref its frame records, and the ancestor list
  # node where the lookup found it. A builtin takes
  # `(recv, argc, argv, cref, blk)`. A direct entry takes its arguments in
  # registers (Direct0 to Direct4).
  module Method
    #: (ptr, value, word, ptr, ptr, value, value) -> value
    def self.call(fn, v1, n, p1, p2, v2, v3) = Machine.indirect
  end

  module Builtin
    #: (ptr, value, word, ptr, value, value) -> value
    def self.call(fn, v1, n, p, v2, v3) = Machine.indirect
  end

  # A function that takes its arguments in registers, one signature for
  # each count (`Zr::Lower::Function::DIRECT_ARGS`): the receiver, the
  # cache entry that has the method (CallCache; its `entry` and `found`
  # are the method's), the block, then the arguments.
  module Direct0
    #: (ptr, value, ptr, value) -> value
    def self.call(fn, v1, p, v2) = Machine.indirect
  end

  module Direct1
    #: (ptr, value, ptr, value, value) -> value
    def self.call(fn, v1, p, v2, v3) = Machine.indirect
  end

  module Direct2
    #: (ptr, value, ptr, value, value, value) -> value
    def self.call(fn, v1, p, v2, v3, v4) = Machine.indirect
  end

  module Direct3
    #: (ptr, value, ptr, value, value, value, value) -> value
    def self.call(fn, v1, p, v2, v3, v4, v5) = Machine.indirect
  end

  module Direct4
    #: (ptr, value, ptr, value, value, value, value, value) -> value
    def self.call(fn, v1, p, v2, v3, v4, v5, v6) = Machine.indirect
  end
  # Method kinds other than a compiled def and a builtin. Accessors keep
  # the ivar's id in `fn`.
  KIND_ATTR_READER = 3
  KIND_ATTR_WRITER = 4
  # A builtin that makes no frame of its own: `Proc#call` and `send`,
  # which CRuby does not show in a backtrace.
  KIND_FRAMELESS = 5
  # An `undef`: the name has no method from here down the ancestor list.
  KIND_UNDEF = 6
  # A Method for a name that `respond_to_missing?` claimed: a call goes to
  # `method_missing`.
  KIND_MISSING = 9

  # The word that a method entry's kind keeps in `ivar`.
  #: (ptr) -> word
  def zr_entry_word(e)
    Machine.load64(Machine.ptr(MEntry[e].ivar), 0)
  end

  #: (ptr, word) -> void
  def zr_entry_word_set(e, w)
    Machine.store64(Machine.ptr(MEntry[e].ivar), 0, w)
  end

  #: (word, value, value) -> value
  def zr_class_alloc(type, sup, klass)
    c = zr_alloc_owner(type, klass, RClass.size)
    RClass[c].name = Machine.value(QNIL)
    RClass[c].superclass = sup
    RClass[c].attached = Machine.value(QNIL)
    RClass[c].origin = Machine.value(QNIL)
    # Every field starts at zero, then the ones that do not.
    ext = zr_xmalloc(ClassExt.size)
    Libc.memset(ext, Machine.i32(0), ClassExt.size)
    zr_ivtab_init(Machine.ptr(ClassExt[ext].iv))
    zr_ivtab_init(Machine.ptr(ClassExt[ext].cv))
    ClassExt[ext].refined = Machine.value(QNIL)
    ClassExt[ext].active = Machine.value(QNIL)
    ClassExt[ext].boxed = Machine.value(QNIL)
    ClassExt[ext].shadow = Machine.value(QNIL)
    if sup == QNIL
      ClassExt[ext].obj_flags = T_OBJECT | FL_ALLOCATED | SHAPED
    else
      # A subclass expects what its superclass does (class_boot).
      zr_class_expect_as(ext, RClass[sup].ext)
    end
    ClassExt[ext].autoloads = Machine.value(QFALSE)
    ClassExt[ext].owner = (Machine.gates & GATE_RACTOR) == 0 ? 0 : Task[zr_task()].ractor
    counter = Machine.static(:class_serial, 8)
    Machine.store64(counter, 0, Machine.load64(counter, 0) + 1)
    ClassExt[ext].serial = Machine.load64(counter, 0)
    RClass[c].ext = ext
    zr_methods_changed()
    # Builds the rank table at creation, if Object exists. Then a site's
    # type check can use the table at its first call. A class from
    # `Class.allocate` has no ancestor list yet (its rank stays 0) and gets
    # its table when its superclass is set.
    if type == T_CLASS && sup != QNIL && zr_global(G_OBJECT) != QFALSE
      zr_class_rank(c)
    end
    if zr_program_started_p() && zr_hidden_now()
      zr_conceal(c)
    end
    c
  end

  # The three superclasses that ruby refuses, in `rb_check_inheritable`'s
  # order. Returns QUNDEF if it raised.
  #: (value) -> value
  def zr_check_inheritable(sup)
    if !zr_cell_p(sup, T_CLASS)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("superclass must be an instance of Class (given an instance of "), 62)
      zr_buf_class_of(b, sup)
      zr_buf_byte(b, 41)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    if zr_singleton_p(sup)
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("can't make subclass of singleton class"), 38)
    end
    if sup == zr_global(G_CLASS)
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("can't make subclass of Class"), 28)
    end
    Machine.value(QNIL)
  end

  # A class with no metaclass yet: a builtin class gets one on first use,
  # as `zr_singleton_class` makes any.
  #: (value) -> value
  def zr_class_boot(sup)
    zr_class_alloc(T_CLASS, sup, zr_global(G_CLASS))
  end

  # A class with its metaclass, as CRuby makes each class. The metaclass
  # inherits from the superclass's, so class methods are inherited too.
  #: (value) -> value
  def zr_class_new(sup)
    c = zr_class_boot(sup)
    zr_make_metaclass(c)
    c
  end

  T_ICLASS = 28

  # Whether `klass`'s ancestor list contains `mod`, directly or as a proxy.
  #: (value, value) -> bool
  def zr_chain_includes(klass, mod)
    k = klass
    while k != QNIL
      if k == mod || ((RBasic[k].flags & T_MASK) == T_ICLASS && RClass[k].attached == mod)
        return true
      end
      k = RClass[k].superclass
    end
    false
  end

  # Makes a proxy for the ancestor list node `node` (a module, or a proxy
  # of one) before `sup`, which shares the node's tables.
  #: (value, value) -> value
  def zr_iclass_new(node, sup)
    mod = zr_type(node) == T_ICLASS ? RClass[node].attached : node
    ic = zr_alloc_owner(T_ICLASS, mod, RClass.size)
    RClass[ic].name = Machine.value(QNIL)
    RClass[ic].superclass = sup
    RClass[ic].ext = RClass[node].ext
    RClass[ic].attached = mod
    RClass[ic].origin = Machine.value(QNIL)
    counter = Machine.static(:class_serial, 8)
    Machine.store64(counter, 0, Machine.load64(counter, 0) + 1)
    RClass[ic].seq = Machine.load64(counter, 0)
    zr_methods_changed()
    ic
  end

  # The location of a class's own methods: its origin proxy if something
  # is prepended, else the class.
  #: (value) -> value
  def zr_origin(klass)
    if RClass[klass].origin != QNIL
      return RClass[klass].origin
    end
    klass
  end

  # CRuby's include_modules_at: inserts a proxy for each node of `mod`'s
  # ancestor list after `at`, except for a node whose tables `klass`'s
  # ancestor list already contains. An include (`whole`) searches the full
  # list and moves the insertion point to the node that it finds, unless a
  # superclass contains it. A prepend searches only down to `klass`'s
  # origin. The proxy of a module's origin becomes the origin of the proxy
  # of its head, as in the module.
  #: (value, value, value, bool) -> void
  def zr_splice_modules(klass, at, mod, whole)
    klass_origin = zr_origin(klass)
    c = at
    heads = zr_ary_new(2)
    m = mod
    while m != QNIL
      found = false
      if klass_origin != c || whole
        c_seen = klass == c
        class_seen = false
        p = RClass[klass].superclass
        while p != QNIL && !found
          if klass_origin == p && !whole
            p = Machine.value(QNIL)
          else
            c_seen = true if c == p
            if zr_type(p) == T_ICLASS
              if RClass[p].ext == RClass[m].ext
                c = p if c_seen && !class_seen
                found = true
              end
            elsif zr_type(p) == T_CLASS
              class_seen = true
            end
            p = RClass[p].superclass unless found
          end
        end
      end
      unless found
        ic = zr_iclass_new(m, RClass[c].superclass)
        RClass[c].superclass = ic
        c = ic
        n = RArray[heads].len
        if RClass[m].origin != QNIL
          zr_ary_push(heads, ic)
          zr_ary_push(heads, RClass[m].origin)
        elsif n > 0 && zr_ary_at(heads, n - 1) == m
          RClass[zr_ary_at(heads, n - 2)].origin = ic
          RArray[heads].len = n - 2
        end
      end
      m = RClass[m].superclass
    end
    zr_core_class_touched(klass)
    zr_methods_changed()
    zr_vis_copies_resolve(0)
    zr_gates_recheck(0)
  end

  # The proxies of `mod` in other ancestor lists, newest first, in the
  # order of CRuby's subclass list of a module.
  #: (value) -> value
  def zr_proxies_of(mod)
    out = zr_ary_new(4)
    zr_runs_close()
    a = 0
    while a < Heap[zr_heap()].arenas
      base = zr_arena_at(a)
      first = zr_arena_first(base)
      bytes = ArenaHead[base].cell
      i = zr_arena_next_allocated(base, 0)
      while i < ARENA_CELLS
        cell = first + (i * bytes)
        if (Machine.load64(cell, 0) & T_MASK) == T_ICLASS
          ic = Machine.value(cell)
          if RClass[ic].attached == mod && RClass[mod].origin != ic
            zr_ary_unshift(out, ic)
          end
        end
        i = zr_arena_next_allocated(base, i + 1)
      end
      a += 1
    end
    out
  end

  # `include`: inserts `mod`'s ancestor list after `klass`'s origin, and
  # after each proxy of `klass` in other ancestor lists that do not have it.
  #: (value, value) -> void
  def zr_include_module(klass, mod)
    zr_splice_modules(klass, zr_origin(klass), mod, true)
    if zr_type(klass) != T_MODULE
      return
    end
    proxies = zr_proxies_of(klass)
    i = 0
    while i < RArray[proxies].len
      ic = zr_ary_at(proxies, i)
      unless zr_chain_includes(ic, mod)
        zr_splice_modules(ic, zr_origin(ic), mod, true)
      end
      i += 1
    end
  end

  # Moves the class's methods to an origin proxy directly below it, where
  # `super` from them starts. Does nothing if it has one.
  #: (value) -> bool
  def zr_ensure_origin(klass)
    if RClass[klass].origin != QNIL
      return false
    end
    o = zr_iclass_new(klass, RClass[klass].superclass)
    ext = zr_xmalloc(ClassExt.size)
    zr_memcpy(ext, RClass[klass].ext, ClassExt.size)
    ClassExt[ext].ctab = 0
    ClassExt[ext].clen = 0
    ClassExt[ext].ccap = 0
    ClassExt[ext].cidx = 0
    ClassExt[ext].cbins = 0
    zr_ivtab_init(Machine.ptr(ClassExt[ext].iv))
    zr_ivtab_init(Machine.ptr(ClassExt[ext].cv))
    ClassExt[ext].autoloads = Machine.value(QFALSE)
    RClass[o].ext = ext
    ClassExt[RClass[klass].ext].mtab = 0
    ClassExt[RClass[klass].ext].mlen = 0
    ClassExt[RClass[klass].ext].mcap = 0
    # The table's index moves with the table, to the origin's copy.
    ClassExt[RClass[klass].ext].midx = 0
    ClassExt[RClass[klass].ext].mbins = 0
    ClassExt[RClass[klass].ext].saved = 0
    ClassExt[RClass[klass].ext].slen = 0
    ClassExt[RClass[klass].ext].retired = 0
    ClassExt[RClass[klass].ext].copies = 0
    ClassExt[RClass[klass].ext].ncopies = 0
    ClassExt[RClass[klass].ext].copies_cap = 0
    i = 0
    while i < ClassExt[ext].mlen
      e = ClassExt[ext].mtab + (i * MEntry.size)
      if MEntry[e].meta != 0 && FrameMeta[MEntry[e].meta].owner == klass
        FrameMeta[MEntry[e].meta].owner = o
      end
      i += 1
    end
    RClass[klass].superclass = o
    RClass[klass].origin = o
    zr_methods_changed()
    true
  end

  # `prepend`: inserts `mod`'s ancestor list between `klass` and its
  # origin, and between each proxy of `klass` and that proxy's origin. A
  # proxy made before the module had an origin gets one here.
  #: (value, value) -> void
  def zr_prepend_module(klass, mod)
    fresh = zr_ensure_origin(klass)
    zr_splice_modules(klass, klass, mod, false)
    if zr_type(klass) != T_MODULE
      return
    end
    proxies = zr_proxies_of(klass)
    i = 0
    while i < RArray[proxies].len
      ic = zr_ary_at(proxies, i)
      if fresh && RClass[ic].origin == QNIL
        o = zr_iclass_new(RClass[klass].origin, RClass[ic].superclass)
        RClass[ic].superclass = o
        RClass[ic].origin = o
      end
      zr_splice_modules(ic, ic, mod, false)
      i += 1
    end
  end

  # `prepend_features(base)`: puts the module (self) before `base`'s own
  # methods. The core's `prepend` calls it for each module, then `prepended`.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_prepend_features(recv, argc, argv, cref, blk)
    r = zr_module_recv_check(recv)
    return r if r == QUNDEF
    base = Machine.value(Machine.load64(argv, 0))
    if zr_special_p(base) || (zr_type(base) != T_CLASS && zr_type(base) != T_MODULE)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
      zr_buf_class_of(b, base)
      zr_buf_push(b, Machine.bytes(" (expected Module)"), 18)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    owned = zr_class_modify_check(base)
    return owned if owned == QUNDEF
    if recv == base || zr_chain_includes(recv, base)
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("cyclic prepend detected"), 23)
    end
    zr_prepend_module(base, recv)
    recv
  end

  # Calls a hook such as `included` or `inherited`: `recv.mid(arg)`,
  # private or not.
  #: (value, word, value) -> value
  def zr_hook(recv, mid, arg)
    if zr_hidden_now() && zr_program_hook_p(recv, mid)
      return Machine.value(QNIL)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(arg))
    zr_send_for_caller(recv, mid, 1, slot, Machine.value(QNIL))
  end

  # Whether the method that answers hook `mid` on `recv` is the program's
  # own. What eval support defines never reaches one, as ruby's compiler
  # defines nothing; its own hooks and the core library's still run.
  #: (value, word) -> bool
  def zr_program_hook_p(recv, mid)
    e = zr_find_method(zr_class_of(recv), mid)
    if e == 0 || MEntry[e].core != 0
      return false
    end
    meta = MEntry[e].meta
    meta == 0 || FrameMeta[meta].hidden == 0
  end

  #: (value) -> value
  def zr_check_module(m)
    if !zr_cell_p(m, T_MODULE)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
      zr_buf_class_of(b, m)
      zr_buf_push(b, Machine.bytes(" (expected Module)"), 18)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    Machine.value(QNIL)
  end

  # `append_features(base)`: inserts the module (self) into `base`. The
  # core's `include` calls it for each module, then `included`.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_append_features(recv, argc, argv, cref, blk)
    r = zr_module_recv_check(recv)
    return r if r == QUNDEF
    base = Machine.value(Machine.load64(argv, 0))
    if zr_special_p(base) || (zr_type(base) != T_CLASS && zr_type(base) != T_MODULE)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
      zr_buf_class_of(b, base)
      zr_buf_push(b, Machine.bytes(" (expected Module)"), 18)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    owned = zr_class_modify_check(base)
    return owned if owned == QUNDEF
    if recv == base || zr_chain_includes(recv, base)
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("cyclic include detected"), 23)
    end
    zr_include_module(base, recv)
    recv
  end

  # `extend`: adds each module to the singleton class, then calls its
  # `extended` hook.
  #: (value, word, ptr, value, value) -> value
  def zr_obj_extend(recv, argc, argv, cref, blk)
    if argc == 0
      return zr_wrong_arity_min(0, 1)
    end
    i = argc - 1
    while i >= 0
      m = Machine.value(Machine.load64(argv + (i * 8), 0))
      r = zr_check_module(m)
      return r if r == QUNDEF
      # rb_extend_object refuses a refinement.
      if zr_type(m) == T_MODULE && ClassExt[RClass[m].ext].refined != QNIL
        return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("Cannot extend object with refinement"), 36)
      end
      slot = Machine.slot(8)
      Machine.store64(slot, 0, Machine.word(recv))
      r = zr_send_for_caller(m, Machine.id(:extend_object), 1, slot, Machine.value(QNIL))
      return r if r == QUNDEF
      r = zr_hook(m, Machine.id(:extended), recv)
      return r if r == QUNDEF
      i -= 1
    end
    recv
  end

  # `Module#extend_object`: adds the module to the object's singleton
  # class. A module can override it to see each object that it extends.
  # Check_Type(module, T_MODULE): a method of Module that only a module
  # runs refuses a Class that it was bound to. Returns undef after the
  # raise, or nil.
  #: (value) -> value
  def zr_module_recv_check(recv)
    if zr_type(recv) == T_MODULE
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
    zr_buf_class_of(b, recv)
    zr_buf_push(b, Machine.bytes(" (expected Module)"), 18)
    zr_raise_buf(zr_global(G_TYPE_ERROR), b)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_extend_object(recv, argc, argv, cref, blk)
    r = zr_module_recv_check(recv)
    return r if r == QUNDEF
    obj = Machine.value(Machine.load64(argv, 0))
    s = zr_singleton_class(obj)
    return s if s == QUNDEF
    if !zr_special_p(obj) && zr_frozen_p(obj)
      return zr_frozen_error(obj)
    end
    r = zr_class_modify_check(s)
    return r if r == QUNDEF
    zr_include_module(s, recv)
    obj
  end

  # `alias :"#{a}" :"#{b}"`: the names come as values.
  #: (value, value, value) -> value
  def zr_alias_value(klass, new_name, old_name)
    made = Machine.slot(8)
    had = Machine.slot(8)
    r = zr_name_id(new_name, made)
    return r if r == QUNDEF
    r = zr_name_id(old_name, had)
    return r if r == QUNDEF
    zr_alias(klass, Machine.load64(made, 0), Machine.load64(had, 0))
  end

  # `alias` for eval support's forms, which load after the runtime: the
  # copy's frames show its own name, as a core alias's do, so module_eval
  # shows 'Module#module_eval' where CRuby defines it apart.
  #: (value, value, value) -> value
  def zr_alias_named_m(klass, new_name, old_name)
    r = zr_alias_value(klass, new_name, old_name)
    return r if r == QUNDEF
    made = Machine.slot(8)
    zr_name_id(new_name, made)
    copy = zr_find_method_at(zr_origin(klass), Machine.load64(made, 0))
    # A `method_added` hook of the program can have removed it.
    return Machine.value(QNIL) if copy == 0
    meta = MEntry[copy].meta
    label = zr_xmalloc(FrameMeta.size)
    zr_memcpy(label, meta, FrameMeta.size)
    FrameMeta[label].name = Machine.load64(made, 0)
    MEntry[copy].label = label
    Machine.value(QNIL)
  end

  # `alias new old` and `alias_method`: the old entry again under the new
  # name. It keeps its meta, so a backtrace shows the original name.
  #: (value, word, word) -> value
  def zr_alias(klass, new_id, old_id)
    owned = zr_class_modify_check(klass)
    return owned if owned == QUNDEF
    e = zr_find_named(klass, old_id)
    # A refinement aliases a method of the class it refines.
    if e == 0 && zr_type(klass) == T_MODULE && ClassExt[RClass[klass].ext].refined != QNIL
      e = zr_find_named(ClassExt[RClass[klass].ext].refined, old_id)
    end
    # A module's ancestor list is only the module, so the lookup then
    # tries Object's methods (and Kernel's), as rb_alias does. That
    # fallback is deprecated (#22276).
    fallback = false
    if e == 0 && zr_type(klass) == T_MODULE
      e = zr_find_named(zr_global(G_OBJECT), old_id)
      fallback = true
    end
    if e == 0
      # With the name and the receiver, which did_you_mean reads.
      return zr_undefined_method(klass, old_id, VIS_PUBLIC)
    end
    # A copy of the entry for the time after a warning: the program's
    # `Warning.warn` can move the table that holds the entry, or remove
    # the method.
    kept = Machine.slot(MEntry.size)
    if fallback
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("the fallback to Object for alias of '"), 37)
      zr_buf_sym(b, old_id)
      zr_buf_push(b, Machine.bytes("' in module '"), 13)
      zr_buf_str(b, zr_class_path(klass))
      zr_buf_push(b, Machine.bytes("'"), 1)
      zr_memcpy(kept, e, MEntry.size)
      e = kept
      r = zr_alias_deprecated(b)
      return r if r == QUNDEF
    end
    vis = MEntry[e].vis
    # A copy that `private :m` made of an ancestor's method (CRuby's
    # ZSUPER entry) is not the method: the search goes on above the class
    # that holds it, with the copy's visibility. A module has nothing
    # above it, so its alias of such a copy finds nothing.
    holder = Task[zr_task()].found
    # An include node of a module stands for the module.
    owner = zr_cell_p(holder, T_ICLASS) ? RClass[holder].attached : holder
    if MEntry[e].from != QNIL && !zr_special_p(holder) && zr_vis_copy_p(owner, old_id)
      above = RClass[holder].superclass
      e = zr_special_p(above) ? Machine.ptr(0) : zr_find_named(above, old_id)
      if e == 0
        return zr_undefined_method(klass, old_id, VIS_PUBLIC)
      end
    end
    # An original that a module prepended to the class holds is deprecated
    # (#22273): the lookup will start at the class's origin.
    if !fallback && !zr_special_p(holder) && zr_origin(klass) != klass
      node = RClass[klass].superclass
      while !zr_special_p(node) && node != zr_origin(klass) && node != holder
        node = RClass[node].superclass
      end
      if node == holder && node != zr_origin(klass)
        b = Machine.slot(Buf.size)
        zr_buf_init(b)
        zr_buf_push(b, Machine.bytes("aliasing "), 9)
        zr_buf_str(b, zr_class_path(klass))
        zr_buf_push(b, Machine.bytes("#"), 1)
        zr_buf_sym(b, old_id)
        zr_buf_push(b, Machine.bytes(" defined in a prepended module "), 31)
        zr_buf_str(b, zr_class_path(owner))
        zr_memcpy(kept, e, MEntry.size)
        e = kept
        r = zr_alias_deprecated(b)
        return r if r == QUNDEF
      end
    end
    # An alias named initialize, initialize_copy and the like is private,
    # whatever the original's visibility, as rb_method_entry_make makes it.
    if zr_definition_vis(new_id, Machine.value(QNIL)) == VIS_PRIVATE
      vis = VIS_PRIVATE
    end
    # `alias m m` of the class's own entry changes nothing but marks it
    # aliased, so neither it nor a later def of m warns of a redefinition
    # (CRuby counts the aliases of a def). The hook still runs.
    if new_id == old_id && vis == MEntry[e].vis && zr_find_method_at(zr_origin(klass), new_id) == e
      if MEntry[e].from == QNIL
        MEntry[e].from = holder
        zr_write_barrier(klass, holder)
      end
      return zr_method_added(klass, new_id)
    end
    # ruby labels the alias's frames with the module where the method was
    # defined (#22197), so the alias keeps the source's label.
    label = MEntry[e].label
    # A core alias is the method that CRuby defines apart with the same C
    # function, and its frames show its own name ('Array#detect'). The
    # aliases that CRuby makes with rb_define_alias or in its Ruby files
    # show the original's; core/aliases.rb lists them.
    meta = MEntry[e].meta
    if label == 0 && new_id != old_id && meta != 0 && !zr_program_started_p() && FrameMeta[meta].kind == KIND_BUILTIN && FrameMeta[meta].ruby == 0
      label = zr_xmalloc(FrameMeta.size)
      zr_memcpy(label, meta, FrameMeta.size)
      FrameMeta[label].name = new_id
    end
    told = Machine.roots(TOLD)
    r = zr_method_copy_put(klass, new_id, e, MEntry[e].meta, vis, true, told)
    return r if r == QUNDEF
    copy = zr_find_method_at(zr_origin(klass), new_id)
    MEntry[copy].label = label
    # An alias of a module's method finds the module's node when it runs,
    # from the class that holds the alias (aliased_callable_method_entry),
    # as the module can be in the ancestor list more than once.
    from = MEntry[copy].from
    if zr_cell_p(from, T_ICLASS) && zr_type(RClass[from].attached) == T_MODULE
      MEntry[copy].from = RClass[from].attached
    end
    r = zr_method_told(klass, new_id, told)
    return r if r == QUNDEF
    zr_method_added(klass, new_id)
  end

  # Sends a deprecation of alias to `Warning`, with the version that
  # removes it, as rb_warn_scheduled_deprecation words it. QUNDEF when
  # the warning raises. The send runs Ruby, so the task's `found`, which
  # the alias's copy reads (zr_method_copy), is kept around it.
  #: (ptr) -> value
  def zr_alias_deprecated(b)
    zr_buf_push(b, Machine.bytes(" is deprecated and will be removed in Ruby 4.3"), 46)
    slot = Machine.roots(1)
    Machine.store64(slot, 0, Machine.word(zr_buf_take(b)))
    found = Task[zr_task()].found
    r = zr_core_send(zr_core_class(Machine.id(:Warning)), Machine.id(:deprecated), 1, slot)
    Task[zr_task()].found = found
    r
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_alias_method(recv, argc, argv, cref, blk)
    # rb_mod_alias_method reads the old name first.
    slot = Machine.slot(16)
    r = zr_name_id(Machine.value(Machine.load64(argv, 8)), slot + 8)
    return r if r == QUNDEF
    r = zr_name_id(Machine.value(Machine.load64(argv, 0)), slot)
    return r if r == QUNDEF
    new_id = Machine.load64(slot, 0)
    r = zr_alias(recv, new_id, Machine.load64(slot, 8))
    return r if r == QUNDEF
    zr_sym(new_id)
  end

  # `undef name`: an entry that stops the search. Thus the name is removed
  # from this class and its subclasses, even where an ancestor has it.
  # `undef :"#{a}"`: the name comes as a value.
  #: (value, value) -> value
  def zr_undef_value(klass, name)
    slot = Machine.slot(8)
    r = zr_name_id(name, slot)
    return r if r == QUNDEF
    zr_undef(klass, Machine.load64(slot, 0))
  end

  #: (value, word) -> value
  def zr_undef(klass, id)
    owned = zr_class_modify_check(klass)
    return owned if owned == QUNDEF
    if zr_find_named(klass, id) == 0 && !zr_refined_has_method_p(klass, id)
      # With the name and the receiver, which did_you_mean reads. The
      # message of a metaclass names its class, as rb_method_name_error
      # names it.
      shown = klass
      if zr_singleton_p(klass)
        attached = RClass[klass].attached
        if !zr_special_p(attached) && (zr_type(attached) == T_CLASS || zr_type(attached) == T_MODULE)
          shown = attached
        end
      end
      return zr_undefined_method_in(klass, shown, id, VIS_PUBLIC)
    end
    r = zr_method_add(klass, id, 0, 0, KIND_UNDEF, 0, Machine.value(QNIL))
    return r if r == QUNDEF
    # An undef in `refine C` closes the gate of the name on C, as a def
    # there does (zr_define_method_as).
    if zr_type(klass) == T_MODULE && ClassExt[RClass[klass].ext].refined != QNIL
      Machine.gates_set(Machine.gates | zr_gate_bit(ClassExt[RClass[klass].ext].refined, id))
      zr_refinement_defined(ClassExt[RClass[klass].ext].refined, id)
    end
    zr_method_undefined(klass, id)
  end

  # Whether `klass` is a refinement whose refined class has `id`: ruby's
  # search goes on from a refinement into the class it refines, so a
  # refinement can undef that class's method.
  #: (value, word) -> bool
  def zr_refined_has_method_p(klass, id)
    if zr_type(klass) != T_MODULE || ClassExt[RClass[klass].ext].refined == QNIL
      return false
    end
    e = zr_search_method(ClassExt[RClass[klass].ext].refined, id)
    e != 0 && MEntry[e].kind != KIND_UNDEF
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_undef_method(recv, argc, argv, cref, blk)
    slot = Machine.slot(8)
    i = 0
    while i < argc
      r = zr_name_id(Machine.value(Machine.load64(argv + (i * 8), 0)), slot)
      return r if r == QUNDEF
      r = zr_undef(recv, Machine.load64(slot, 0))
      return r if r == QUNDEF
      i += 1
    end
    recv
  end

  # `Module#===`: whether the object is an instance of the module.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_eqq(recv, argc, argv, cref, blk)
    zr_bool(zr_is_a(Machine.value(Machine.load64(argv, 0)), recv))
  end

  # The class that a class variable belongs to under `cref`: the innermost
  # class, or for a singleton class, the object it is attached to. The top
  # level has none, but a `class Object` body has one.
  #: (value) -> value
  def zr_cvar_base(cref)
    # As vm_get_cvar_base: a singleton class's scope (`class << obj`, an
    # instance_eval string) and an eval's are passed over.
    cref = zr_cref_lexical(cref)
    while RCref[cref].next != QNIL && (RCref[cref].eval != 0 || RCref[cref].lazy != QNIL || zr_singleton_p(zr_cref_klass(cref)))
      cref = RCref[cref].next
    end
    # The toplevel's cref, or an eval's copy of it (zr_cref_dup).
    if RCref[cref].next == QNIL
      return Machine.value(QNIL)
    end
    zr_cref_klass(cref)
  end

  # The class in `klass`'s ancestor list whose table contains `id`, or nil.
  #: (value, word) -> value
  def zr_cvar_owner(klass, id)
    k = klass
    while k != QNIL
      if zr_ivtab_row(Machine.ptr(ClassExt[RClass[k].ext].cv), id) != 0
        return k
      end
      k = k == klass ? zr_cvar_front(klass) : RClass[k].superclass
    end
    Machine.value(QNIL)
  end

  # cvar_front_klass: what comes after `klass` in a class variable lookup.
  # After the singleton class of a class or module comes that class or
  # module, and not the singleton class's own ancestors.
  #: (value) -> value
  def zr_cvar_front(klass)
    if zr_type(klass) == T_CLASS && zr_singleton_p(klass)
      attached = RClass[klass].attached
      if !zr_special_p(attached) && (zr_type(attached) == T_CLASS || zr_type(attached) == T_MODULE)
        return attached
      end
    end
    RClass[klass].superclass
  end

  # The module whose class variable table holds a class variable: an
  # included module's proxy writes to the module, which must not be
  # frozen.
  #: (value) -> value
  def zr_cvar_holder(owner)
    zr_type(owner) == T_ICLASS ? RClass[owner].attached : owner
  end

  # Whether Refinement#import_methods can copy `name` from `mod`: true for
  # a program's `def`, false for an attr, a define_method, an alias or a
  # builtin, and nil for a core method written in Ruby, which the caller
  # looks up among CRuby's own Ruby methods.
  #: (value, value) -> value
  def zr_mod_import_ok_p(mod, name)
    id = zr_sym2id(name)
    e = zr_find_method(mod, id)
    if e == 0 || MEntry[e].kind != KIND_DEF || MEntry[e].orig != id
      return Machine.value(QFALSE)
    end
    if MEntry[e].core != 0
      return Machine.value(QNIL)
    end
    Machine.value(QTRUE)
  end

  # Marks the method `name` that Refinement#import_methods copied into
  # `refinement` (zr_imported_invoke).
  #: (value, value) -> value
  def zr_mod_import_mark(refinement, name)
    e = zr_find_method_at(zr_origin(refinement), zr_sym2id(name))
    if e != 0
      MEntry[e].imported = 1
      zr_methods_changed()
    end
    Machine.value(QNIL)
  end

  # rb_cvar_get's lookup: the value belongs to the farthest ancestor that
  # has the name. A nearer class that also has it is "overtaken" and
  # raises; a nearer copy in the same module is removed (cvar_overtaken).
  # Returns nil when no ancestor has the name.
  #: (value, word) -> value
  def zr_cvar_target(klass, id)
    front = Machine.value(QNIL)
    target = Machine.value(QNIL)
    k = klass
    while k != QNIL
      if zr_ivtab_row(Machine.ptr(ClassExt[RClass[k].ext].cv), id) != 0
        if front == QNIL
          front = k
        end
        target = k
      end
      k = k == klass ? zr_cvar_front(klass) : RClass[k].superclass
    end
    if front == QNIL || target == front
      return target
    end
    near = zr_type(front) == T_ICLASS ? RClass[front].attached : front
    far = zr_type(target) == T_ICLASS ? RClass[target].attached : target
    if near != far
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("class variable "), 15)
      zr_buf_sym(b, id)
      zr_buf_push(b, Machine.bytes(" of "), 4)
      zr_buf_str(b, zr_real_class_path(near))
      zr_buf_push(b, Machine.bytes(" is overtaken by "), 17)
      zr_buf_str(b, zr_real_class_path(far))
      return zr_raise_buf(zr_global(G_RUNTIME_ERROR), b)
    end
    if zr_type(front) == T_CLASS
      t = Machine.ptr(ClassExt[RClass[front].ext].cv)
      e = zr_ivtab_row(t, id)
      last = IvTab[t].rows + ((IvTab[t].len - 1) * IvEntry.size)
      if e != last
        zr_memmove(e, e + IvEntry.size, last - e)
      end
      IvTab[t].len = IvTab[t].len - 1
    end
    target
  end

  #: (value, word) -> value
  def zr_cvar_get(cref, id)
    base = zr_cvar_base(cref)
    if base == QNIL
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("class variable access from toplevel"), 35)
    end
    owner = zr_cvar_target(base, id)
    return owner if owner == QUNDEF
    if owner == QNIL
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("uninitialized class variable "), 29)
      zr_buf_sym(b, id)
      zr_buf_push(b, Machine.bytes(" in "), 4)
      zr_buf_str(b, zr_error_name(base))
      exc = zr_exc_new(zr_global(G_NAME_ERROR), zr_buf_take_at(b, ENC_USASCII))
      zr_exc_detail(exc, Machine.id(:name), zr_sym(id))
      zr_exc_detail(exc, Machine.id(:receiver), base)
      return zr_exc_raise(exc)
    end
    zr_cvar_read_check(owner, id, zr_ivtab_get(Machine.ptr(ClassExt[RClass[owner].ext].cv), id))
  end

  # A class variable is the class's that holds it (cvar_read_ractor_check):
  # another ractor reads only a shareable value of it. Returns `v` or undef.
  #: (value, word, value) -> value
  def zr_cvar_read_check(owner, id, v)
    if zr_special_p(v) || zr_class_owned_p(owner)
      return v
    end
    zr_ractor_refuse(Machine.id(:cvar_read), owner, zr_sym(id), v)
  end

  # cvar_set_ractor_check: only the holder's ractor writes or removes it.
  #: (value, word) -> value
  def zr_cvar_write_check(owner, id)
    if zr_class_owned_p(owner)
      return Machine.value(QNIL)
    end
    zr_ractor_refuse(Machine.id(:cvar_write!), owner, zr_sym(id), Machine.value(QNIL))
  end

  # Whether `@@id` is set under `cref`. The toplevel, where a read raises,
  # asks Object (vm_defined).
  #: (value, word) -> value
  def zr_cvar_defined(cref, id)
    base = zr_cvar_base(cref)
    zr_bool(zr_cvar_owner(base == QNIL ? zr_global(G_OBJECT) : base, id) != QNIL)
  end

  #: (value, word, value) -> value
  def zr_cvar_set(cref, id, v)
    base = zr_cvar_base(cref)
    if base == QNIL
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("class variable access from toplevel"), 35)
    end
    owner = zr_cvar_target(base, id)
    return owner if owner == QUNDEF
    if owner == QNIL
      owner = base
    end
    r = zr_cvar_write_check(owner, id)
    return r if r == QUNDEF
    frozen = zr_class_modify_check(zr_cvar_holder(owner))
    return frozen if frozen == QUNDEF
    zr_ivtab_set(Machine.ptr(ClassExt[RClass[owner].ext].cv), id, v)
    zr_write_barrier(owner, v)
    v
  end

  # `Module#ancestors`: the ancestor list, with each proxy as its module.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_ancestors(recv, argc, argv, cref, blk)
    out = zr_ary_new(8)
    k = recv
    while k != QNIL
      if RClass[k].origin == QNIL
        zr_ary_push(out, zr_type(k) == T_ICLASS ? RClass[k].attached : k)
      end
      k = RClass[k].superclass
    end
    out
  end

  # `Module#include?`: whether `mod` is in the ancestor list, other than as
  # itself.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_include_p(recv, argc, argv, cref, blk)
    m = Machine.value(Machine.load64(argv, 0))
    if !zr_cell_p(m, T_MODULE)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
      zr_buf_class_of(b, m)
      zr_buf_push(b, Machine.bytes(" (expected Module)"), 18)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    zr_bool(m != recv && zr_chain_includes(recv, m))
  end

  #: (value) -> bool
  def zr_singleton_p(klass)
    (RBasic[klass].flags & FL_SINGLETON) != 0
  end

  # Makes the singleton class of the class `klass`. Its superclass is the
  # superclass's singleton class, or Class for a root. From now on it is
  # `klass`'s class. Its own class is the singleton class of `klass`'s
  # class before, as in CRuby's make_metaclass: `#<Class:Class>` for the
  # singleton class of a plain class. Class's own chain is its own class.
  #: (value) -> value
  def zr_make_metaclass(klass)
    old = RBasic[klass].klass
    sup = RClass[klass].superclass
    while sup != QNIL && zr_type(sup) == T_ICLASS
      sup = RClass[sup].superclass
    end
    if sup == QNIL
      msup = zr_global(G_CLASS)
    else
      msup = zr_singleton_class(sup)
    end
    # The superclass's metaclass sets the class of its own metaclass to the
    # singleton class of its class. In Class's chain that is `klass`, which
    # then got its metaclass on the way.
    made = RBasic[klass].klass
    if made != old && zr_singleton_p(made) && RClass[made].attached == klass
      return made
    end
    meta = zr_class_alloc(T_CLASS, msup, zr_global(G_CLASS))
    # It is its class's, whichever ractor made it.
    ClassExt[RClass[meta].ext].owner = ClassExt[RClass[klass].ext].owner
    # A singleton class is frozen when its object is frozen.
    RBasic[meta].flags = RBasic[meta].flags | FL_SINGLETON | (RBasic[klass].flags & FL_FREEZE)
    RClass[meta].attached = klass
    RBasic[klass].klass = meta
    if old == klass
      RBasic[meta].klass = meta
    elsif !zr_special_p(old)
      zr_meta_class_later(meta, old)
    end
    meta
  end

  # The metaclasses whose class is still to be set, with the class whose
  # singleton class it is, in pairs. A metaclass of Class's own chain is
  # made on the way, so the outermost call sets them all after the
  # superclass chain is complete.
  G_META_CLASSES = 66

  #: (value, value) -> void
  def zr_meta_class_later(meta, old)
    list = zr_global_list(G_META_CLASSES)
    zr_ary_push(list, meta)
    zr_ary_push(list, old)
    busy = Machine.static(:meta_classes_busy, 8)
    if Machine.load64(busy, 0) != 0
      return
    end
    Machine.store64(busy, 0, 1)
    i = 0
    while i < RArray[list].len
      zr_meta_class_set(zr_ary_at(list, i), zr_ary_at(list, i + 1))
      i += 2
    end
    RArray[list].len = 0
    Machine.store64(busy, 0, 0)
  end

  #: (value, value) -> void
  def zr_meta_class_set(meta, old)
    c = zr_singleton_class(old)
    RBasic[meta].klass = c
    zr_write_barrier(meta, c)
  end

  # Whether `v` can have no singleton class: an Integer, a Float, a
  # Symbol, or a String in the fstring table, which CRuby's
  # rb_singleton_class refuses. nil, true and false use their own class.
  #: (value) -> bool
  def zr_singleton_refused_p(v)
    if zr_special_p(v)
      return v != QNIL && v != QTRUE && v != QFALSE
    end
    zr_big_p(v) || zr_type(v) == T_FLOAT || zr_type(v) == T_SYMBOL || (zr_type(v) == T_STRING && (RBasic[v].flags & FL_FSTR) != 0)
  end

  # The singleton class of `v`, made on first use.
  #: (value) -> value
  def zr_singleton_class(v)
    if zr_singleton_refused_p(v)
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("can't define singleton"), 22)
    end
    if zr_special_p(v)
      return zr_class_of(v)
    end
    # singleton_class_of: a chilled String warns, as its first change does.
    if zr_type(v) == T_STRING && (RBasic[v].flags & FL_CHILLED) != 0
      zr_str_unchill(v)
    end
    k = RBasic[v].klass
    if zr_singleton_p(k) && RClass[k].attached == v
      return k
    end
    if zr_type(v) == T_CLASS
      return zr_make_metaclass(v)
    end
    # Its class is the singleton class of the object's class, as in
    # CRuby's make_singleton_class, so it answers that class's methods.
    c = zr_singleton_class(zr_real_class(v))
    s = zr_class_alloc(T_CLASS, k, c)
    RBasic[s].flags = RBasic[s].flags | FL_SINGLETON | (RBasic[v].flags & FL_FREEZE)
    # A module's singleton class is the module's. A shareable object is
    # no ractor's own, so its singleton class is the main ractor's.
    if zr_type(v) == T_MODULE
      ClassExt[RClass[s].ext].owner = ClassExt[RClass[v].ext].owner
    elsif (RBasic[v].flags & FL_SHAREABLE) != 0
      ClassExt[RClass[s].ext].owner = 0
    end
    RClass[s].attached = v
    RBasic[v].klass = s
    s
  end

  # rb_singleton_class: the singleton class of a class that the program
  # sees gets its own singleton class too (ENSURE_EIGENCLASS). So it
  # answers the methods of its superclass's singleton class.
  #: (value) -> value
  def zr_singleton_class_shown(v)
    s = zr_singleton_class(v)
    if s != QUNDEF && zr_cell_p(v, T_CLASS)
      zr_singleton_class(s)
    end
    s
  end

  # Checks before a change to a class's own tables: its own frozen flag,
  # never its origin's. The error for a frozen singleton class shows the
  # object it belongs to, as CRuby's rb_class_modify_check does.
  #: (value) -> value
  def zr_class_modify_check(klass)
    if zr_frozen_p(klass)
      return zr_frozen_error(zr_singleton_p(klass) ? RClass[klass].attached : klass)
    end
    zr_class_owner_check(klass)
  end

  # Class ownership (rb_class_owned_p): only the ractor that created a
  # class or module changes it. Another ractor reads it, but no
  # unshareable value in it. Until a ractor starts, every class is the
  # main ractor's.
  #: (value) -> bool
  def zr_class_owned_p(klass)
    (Machine.gates & GATE_RACTOR) == 0 || ClassExt[RClass[klass].ext].owner == Task[zr_task()].ractor
  end

  # The core's view of zr_class_owned_p.
  #: (value) -> value
  def zr_class_owned_m(klass)
    zr_bool(zr_class_owned_p(klass))
  end

  # Whether the main ractor created `klass`.
  #: (value) -> value
  def zr_class_owned_by_main_m(klass)
    zr_bool(ClassExt[RClass[klass].ext].owner == 0)
  end

  # rb_class_owner_check: raises unless the current ractor owns `klass`.
  #: (value) -> value
  def zr_class_owner_check(klass)
    if zr_class_owned_p(klass)
      return Machine.value(QNIL)
    end
    zr_ractor_refuse(Machine.id(:foreign_class!), klass, Machine.value(QNIL), Machine.value(QNIL))
  end

  # The singleton class of `klass` itself (class_own_metaclass), or nil.
  #: (value) -> value
  def zr_own_metaclass(klass)
    meta = RBasic[klass].klass
    if zr_singleton_p(meta) && RClass[meta].attached == klass
      return meta
    end
    Machine.value(QNIL)
  end

  # Calls the Ractor class's refusal `mid` with three values: the class
  # keeps the words of each refusal, and decides some by the value.
  #: (word, value, value, value) -> value
  def zr_ractor_refuse(mid, a, b, c)
    args = Machine.slot(24)
    Machine.store64(args, 0, Machine.word(a))
    Machine.store64(args, 8, Machine.word(b))
    Machine.store64(args, 16, Machine.word(c))
    zr_core_send(zr_core_class(Machine.id(:Ractor)), mid, 3, args)
  end

  # A class's own instance variable read by a ractor that did not create
  # the class: an unshareable value raises. Returns `v` or undef.
  #: (value, word, value) -> value
  def zr_class_ivar_read(obj, id, v)
    if (Machine.gates & GATE_RACTOR) == 0 || zr_special_p(v) || !zr_class_ivar_p(obj, id) || zr_class_owned_p(obj)
      return v
    end
    zr_ractor_refuse(Machine.id(:class_ivar_read), obj, zr_sym(id), v)
  end

  # A class's own instance variable written by a ractor that did not
  # create the class raises.
  #: (value, word) -> value
  def zr_class_ivar_write_check(obj, id)
    if (Machine.gates & GATE_RACTOR) == 0 || !zr_class_ivar_p(obj, id) || zr_class_owned_p(obj)
      return Machine.value(QNIL)
    end
    zr_ractor_refuse(Machine.id(:class_ivar_write!), obj, zr_sym(id), Machine.value(QNIL))
  end

  # Whether `id` names a program's instance variable of a class or module.
  #: (value, word) -> bool
  def zr_class_ivar_p(obj, id)
    if zr_special_p(obj) || !zr_ivar_id_visible_p(id)
      return false
    end
    t = RBasic[obj].flags & T_MASK
    t == T_CLASS || t == T_MODULE
  end

  # The class that `v.class` returns: it skips a singleton class and the
  # proxies of the modules that the object extends.
  #: (value) -> value
  def zr_real_class(v)
    k = zr_class_of(v)
    while zr_singleton_p(k) || zr_type(k) == T_ICLASS
      k = RClass[k].superclass
    end
    k
  end

  # Whether `v`'s class is `klass` with no singleton class of `v` in
  # between, as CRuby's `CLASS_OF(v) == klass` tests.
  #: (value, value) -> value
  def zr_class_of_is(v, klass)
    zr_bool(zr_class_of(v) == klass)
  end

  # The path of `v`'s class (zr_class_path), always as a String, for a
  # message.
  #: (value) -> value
  def zr_class_name_of(v)
    zr_class_path(zr_real_class(v))
  end

  #: () -> value
  def zr_module_new
    zr_class_alloc(T_MODULE, Machine.value(QNIL), zr_global(G_MODULE))
  end

  # The gate bit that a redefinition of an operator sets, or 0.
  #: (value, word) -> word
  def zr_gate_bit(klass, mid)
    if klass == zr_global(G_INTEGER)
      if mid == Machine.id(:+)
        GATE_PLUS
      elsif mid == Machine.id(:-)
        GATE_MINUS
      elsif mid == Machine.id(:*)
        GATE_MUL
      elsif mid == Machine.id(:/)
        GATE_DIV
      elsif mid == Machine.id(:%)
        GATE_MOD
      elsif mid == Machine.id(:<)
        GATE_LT
      elsif mid == Machine.id(:<=)
        GATE_LE
      elsif mid == Machine.id(:>)
        GATE_GT
      elsif mid == Machine.id(:>=)
        GATE_GE
      elsif mid == Machine.id(:==)
        GATE_EQ
      elsif mid == Machine.id(:!=)
        GATE_NE
      elsif mid == Machine.id(:&)
        GATE_AND
      elsif mid == Machine.id(:|)
        GATE_OR
      elsif mid == Machine.id(:^)
        GATE_XOR
      elsif mid == Machine.id(:>>)
        GATE_SHR
      elsif mid == Machine.id(:succ)
        GATE_SUCC
      elsif mid == Machine.id(:times)
        GATE_TIMES
      elsif mid == Machine.id(:upto)
        GATE_UPTO
      elsif mid == Machine.id(:-@)
        GATE_UMINUS
      elsif mid == Machine.id(:<=>)
        GATE_CMP
      else
        0
      end
    elsif klass == zr_global(G_FLOAT)
      if mid == Machine.id(:+)
        GATE_FLO_PLUS
      elsif mid == Machine.id(:-)
        GATE_FLO_MINUS
      elsif mid == Machine.id(:*)
        GATE_FLO_MUL
      elsif mid == Machine.id(:/)
        GATE_FLO_DIV
      elsif mid == Machine.id(:<)
        GATE_FLO_LT
      elsif mid == Machine.id(:<=)
        GATE_FLO_LE
      elsif mid == Machine.id(:>)
        GATE_FLO_GT
      elsif mid == Machine.id(:>=)
        GATE_FLO_GE
      elsif mid == Machine.id(:==)
        GATE_FLO_EQ
      elsif mid == Machine.id(:-@)
        GATE_FLO_UMINUS
      elsif mid == Machine.id(:<=>)
        GATE_FLO_CMP
      else
        0
      end
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:[])
      GATE_AREF
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:[]=)
      GATE_ASET
    elsif klass == zr_global(G_HASH) && mid == Machine.id(:[])
      GATE_HASH_AREF
    elsif klass == zr_global(G_HASH) && mid == Machine.id(:[]=)
      GATE_HASH_ASET
    elsif klass == zr_global(G_HASH) && mid == Machine.id(:default)
      GATE_HASH_DEFAULT
    elsif (klass == zr_global(G_ARRAY) || klass == zr_global(G_STRING)) && mid == Machine.id(:<<)
      GATE_LTLT
    elsif klass == zr_global(G_STRING) && mid == Machine.id(:freeze)
      GATE_FREEZE
    elsif klass == zr_global(G_STRING) && mid == Machine.id(:-@)
      GATE_STR_UMINUS
    elsif klass == zr_global(G_STRING) && mid == Machine.id(:==)
      GATE_STR_EQ
    elsif klass == zr_global(G_STRING) && mid == Machine.id(:<=>)
      GATE_STR_CMP
    elsif klass == zr_global(G_STRING) && mid == Machine.id(:getbyte)
      GATE_GETBYTE
    elsif klass == zr_global(G_STRING) && mid == Machine.id(:setbyte)
      GATE_SETBYTE
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:push)
      GATE_PUSH
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:pop)
      GATE_POP
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:shift)
      GATE_SHIFT
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:empty?)
      GATE_EMPTY_P
    elsif klass == zr_global(G_PROC) && (mid == Machine.id(:call) || mid == Machine.id(:[]) || mid == Machine.id(:yield) || mid == Machine.id(:===))
      GATE_PROC_CALL
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:each)
      GATE_EACH
    elsif klass == zr_global(G_MATH_META) && zr_math_inline_p(mid)
      GATE_MATH
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:map)
      GATE_MAP
    elsif klass == zr_global(G_ARRAY) && mid == Machine.id(:select)
      GATE_SELECT
    elsif klass == zr_global(G_ARRAY) && (mid == Machine.id(:max) || mid == Machine.id(:min) || mid == Machine.id(:hash) || mid == Machine.id(:include?))
      GATE_LITERAL_SEND
    elsif klass == zr_global(G_RANGE) && mid == Machine.id(:each)
      GATE_RANGE_EACH
    elsif klass == zr_global(G_SYMBOL) && mid == Machine.id(:===)
      GATE_SYM_EQQ
    elsif klass == zr_global(G_SYMBOL) && mid == Machine.id(:==)
      GATE_SYM_EQ
    elsif mid == Machine.id(:!) && zr_not_gated_p(klass)
      GATE_NOT
    else
      0
    end
  end

  # The classes whose `!` an inline `not` replaces: nil, true and false
  # run inline while none of their ancestors redefines `!`.
  #: (value) -> bool
  def zr_not_gated_p(klass)
    klass == zr_global(G_NIL) || klass == zr_global(G_TRUE) || klass == zr_global(G_FALSE) ||
      klass == zr_global(G_OBJECT) || klass == zr_global(G_KERNEL) || klass == zr_global(G_BASIC_OBJECT)
  end

  # The operators that compiled code inlines, as they were at program
  # start: the class the gate guards (a global's index), the name, the
  # gate bit, and the body and visibility that the class found then.
  class GateRow < Layout
    attr_accessor :klass #: word
    attr_accessor :mid #: word
    attr_accessor :bit #: word
    attr_accessor :fn #: ptr
    attr_accessor :vis #: word
  end

  GATE_ROWS = 70

  #: (word, word, word, word) -> word
  def zr_gate_row(i, klass, mid, bit)
    row = Machine.static(:gate_rows, GATE_ROWS * GateRow.size) + (i * GateRow.size)
    GateRow[row].klass = klass
    GateRow[row].mid = mid
    GateRow[row].bit = bit
    e = zr_search_method(zr_global(klass), mid)
    if e != 0
      GateRow[row].fn = zr_entry_body(e)
      GateRow[row].vis = MEntry[e].vis
    end
    i + 1
  end

  # Whether the runtime's own definitions are complete (zr_gates_snapshot).
  #: () -> bool
  def zr_gates_taken_p
    Machine.load64(Machine.static(:gates_taken, 8), 0) != 0
  end

  # Runs at program start, after the runtime's own definitions. From now
  # on, a change to what an entry's class finds closes that entry's gate.
  #: () -> void
  def zr_gates_snapshot
    zr_set_global(G_MATH_META, zr_singleton_class(zr_core_class(Machine.id(:Math))))
    i = zr_gate_row(0, G_INTEGER, Machine.id(:+), GATE_PLUS)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:-), GATE_MINUS)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:*), GATE_MUL)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:/), GATE_DIV)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:%), GATE_MOD)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:<), GATE_LT)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:<=), GATE_LE)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:>), GATE_GT)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:>=), GATE_GE)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:==), GATE_EQ)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:!=), GATE_NE)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:&), GATE_AND)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:|), GATE_OR)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:^), GATE_XOR)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:>>), GATE_SHR)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:[]), GATE_AREF)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:[]=), GATE_ASET)
    i = zr_gate_row(i, G_HASH, Machine.id(:[]), GATE_HASH_AREF)
    i = zr_gate_row(i, G_HASH, Machine.id(:[]=), GATE_HASH_ASET)
    i = zr_gate_row(i, G_HASH, Machine.id(:default), GATE_HASH_DEFAULT)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:<<), GATE_LTLT)
    i = zr_gate_row(i, G_STRING, Machine.id(:<<), GATE_LTLT)
    i = zr_gate_row(i, G_STRING, Machine.id(:freeze), GATE_FREEZE)
    i = zr_gate_row(i, G_STRING, Machine.id(:-@), GATE_STR_UMINUS)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:+), GATE_FLO_PLUS)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:-), GATE_FLO_MINUS)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:*), GATE_FLO_MUL)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:/), GATE_FLO_DIV)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:<), GATE_FLO_LT)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:<=), GATE_FLO_LE)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:>), GATE_FLO_GT)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:>=), GATE_FLO_GE)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:==), GATE_FLO_EQ)
    i = zr_gate_row(i, G_STRING, Machine.id(:getbyte), GATE_GETBYTE)
    i = zr_gate_row(i, G_STRING, Machine.id(:setbyte), GATE_SETBYTE)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:succ), GATE_SUCC)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:push), GATE_PUSH)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:pop), GATE_POP)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:shift), GATE_SHIFT)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:empty?), GATE_EMPTY_P)
    i = zr_gate_row(i, G_PROC, Machine.id(:call), GATE_PROC_CALL)
    i = zr_gate_row(i, G_PROC, Machine.id(:[]), GATE_PROC_CALL)
    i = zr_gate_row(i, G_PROC, Machine.id(:yield), GATE_PROC_CALL)
    i = zr_gate_row(i, G_PROC, Machine.id(:===), GATE_PROC_CALL)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:each), GATE_EACH)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:map), GATE_MAP)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:select), GATE_SELECT)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:max), GATE_LITERAL_SEND)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:min), GATE_LITERAL_SEND)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:hash), GATE_LITERAL_SEND)
    i = zr_gate_row(i, G_ARRAY, Machine.id(:include?), GATE_LITERAL_SEND)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:times), GATE_TIMES)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:upto), GATE_UPTO)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:sqrt), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:cbrt), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:sin), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:cos), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:tan), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:atan), GATE_MATH)
    i = zr_gate_row(i, G_MATH_META, Machine.id(:exp), GATE_MATH)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:-@), GATE_UMINUS)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:-@), GATE_FLO_UMINUS)
    i = zr_gate_row(i, G_INTEGER, Machine.id(:<=>), GATE_CMP)
    i = zr_gate_row(i, G_FLOAT, Machine.id(:<=>), GATE_FLO_CMP)
    i = zr_gate_row(i, G_STRING, Machine.id(:<=>), GATE_STR_CMP)
    i = zr_gate_row(i, G_STRING, Machine.id(:==), GATE_STR_EQ)
    i = zr_gate_row(i, G_SYMBOL, Machine.id(:==), GATE_SYM_EQ)
    i = zr_gate_row(i, G_SYMBOL, Machine.id(:===), GATE_SYM_EQQ)
    i = zr_gate_row(i, G_RANGE, Machine.id(:each), GATE_RANGE_EACH)
    zr_gate_row(i, G_INTEGER, Machine.id(:to_f), GATE_INT_TO_F)
    Machine.store64(Machine.static(:gates_taken, 8), 0, 1)
  end

  # Runs after a definition, a visibility change, a removal, or a module
  # inserted into an ancestor list. The gate of each entry whose class now
  # finds a different body or visibility for the name closes, and each
  # site of that operator then makes the call. `mid` 0 checks all entries.
  # A gate never opens again. The walk leaves `Task.found` as the send
  # that called it left it.
  #: (word) -> void
  def zr_gates_recheck(mid)
    if !zr_gates_taken_p()
      return
    end
    found = Task[zr_task()].found
    rows = Machine.static(:gate_rows, GATE_ROWS * GateRow.size)
    i = 0
    while i < GATE_ROWS
      row = rows + (i * GateRow.size)
      if (mid == 0 || GateRow[row].mid == mid) && (Machine.gates & GateRow[row].bit) == 0
        e = zr_search_method(zr_global(GateRow[row].klass), GateRow[row].mid)
        if e == 0 || zr_entry_body(e) != GateRow[row].fn || MEntry[e].vis != GateRow[row].vis
          Machine.gates_set(Machine.gates | GateRow[row].bit)
        end
      end
      i += 1
    end
    Task[zr_task()].found = found
  end

  # A definition. The first one of each builtin operator is the runtime's
  # own and leaves the gate clear; a later one sets it. `meta` is the
  # compiled def's own FrameMeta, or 0 for a builtin, which gets one here.
  #: (value, word, ptr, word, word, ptr, value) -> value
  def zr_define_method(klass, mid, fn, arity, kind, meta, cref)
    zr_define_method_as(klass, mid, fn, arity, kind, meta, cref, zr_definition_vis(mid, cref))
  end

  # A def with a direct entry (MEntry.direct): `fn` is zr_direct_fn, and
  # `direct` is the body. The direct entry waits in a static word, because
  # the entry's eight fields already fill the argument registers.
  # zr_define_method_as reads and clears it before any hook runs, because
  # `method_added` can call the method.
  #: (value, word, ptr, ptr, word, word, ptr, value) -> value
  def zr_define_method_direct(klass, mid, fn, direct, arity, takes, meta, cref)
    Machine.store64(zr_direct_pending(), 0, Machine.word(direct))
    Machine.store64(zr_direct_pending(), 8, takes)
    zr_define_method(klass, mid, fn, arity, KIND_DEF, meta, cref)
  end

  #: (value, word, ptr, ptr, word, word, ptr, value) -> value
  def zr_define_method_public_direct(klass, mid, fn, direct, arity, takes, meta, cref)
    Machine.store64(zr_direct_pending(), 0, Machine.word(direct))
    Machine.store64(zr_direct_pending(), 8, takes)
    zr_define_method_public(klass, mid, fn, arity, KIND_DEF, meta, cref)
  end

  # A def in a block that runs in a method. It is public, as a def in
  # the method is, unless an eval gave the block a scope of its own
  # (`class_eval`, `Class.new`): then the scope's visibility and
  # module_function apply, as vm_scope_visibility_get reads them. A
  # define_method body's scope is its method's.
  #: (value, word, ptr, word, word, ptr, value) -> value
  def zr_define_method_nested(klass, mid, fn, arity, kind, meta, cref)
    if cref != QNIL && RCref[cref].eval == 1 && RCref[cref].entry == 0
      return zr_define_method(klass, mid, fn, arity, kind, meta, cref)
    end
    zr_define_method_public(klass, mid, fn, arity, kind, meta, cref)
  end

  #: (value, word, ptr, ptr, word, word, ptr, value) -> value
  def zr_define_method_nested_direct(klass, mid, fn, direct, arity, takes, meta, cref)
    Machine.store64(zr_direct_pending(), 0, Machine.word(direct))
    Machine.store64(zr_direct_pending(), 8, takes)
    zr_define_method_nested(klass, mid, fn, arity, KIND_DEF, meta, cref)
  end

  # The direct entry of the def that is being defined, or 0, and what it
  # takes.
  #: () -> ptr
  def zr_direct_pending
    Machine.static(:direct_pending, 16)
  end

  # How many arguments a direct entry takes (MEntry.takes): `least` of them
  # must be given. A def with TAKES_MORE gives any more than `most` to its
  # receiver's `more_args` (`Primitive.attr! :more_args`).
  TAKES_MORE = 1 << 16

  #: (word) -> word
  def zr_takes_least(takes)
    takes & 255
  end

  #: (word) -> word
  def zr_takes_most(takes)
    (takes >> 8) & 255
  end

  # The body of `e`, which identifies a method: its direct entry if it has
  # one (because each such def's `fn` is zr_direct_fn), else its `fn`.
  #: (ptr) -> ptr
  def zr_entry_body(e)
    direct = MEntry[e].direct
    direct != 0 ? direct : MEntry[e].fn
  end

  # `def obj.name`, and a def in a method body: public, whatever the
  # scope's visibility, except for the initialize family.
  #: (value, word, ptr, word, word, ptr, value) -> value
  def zr_define_method_public(klass, mid, fn, arity, kind, meta, cref)
    zr_define_method_as(klass, mid, fn, arity, kind, meta, cref, zr_definition_vis(mid, Machine.value(QNIL)))
  end

  # A FrameMeta of a builtin, with every field 0 but its kind and an
  # empty box. A malloc'd block holds what it held before, and a field
  # left as it was can hide the frame (`hidden`, `frameless`).
  #: () -> ptr
  def zr_meta_new
    meta = zr_xmalloc(FrameMeta.size)
    Libc.memset(meta, Machine.i32(0), FrameMeta.size)
    FrameMeta[meta].kind = KIND_BUILTIN
    FrameMeta[meta].box = Machine.value(QNIL)
    meta
  end

  #: (value, word, ptr, word, word, ptr, value, word) -> value
  def zr_define_method_as(klass, mid, fn, arity, kind, meta, cref, vis)
    # Under `1.instance_eval`, no singleton class can take the method.
    if cref != QNIL && RCref[cref].eval == EVAL_NO_DEF
      Machine.store64(zr_direct_pending(), 0, 0)
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("can't define singleton"), 22)
    end
    frozen = zr_class_modify_check(klass)
    if frozen == QUNDEF
      Machine.store64(zr_direct_pending(), 0, 0)
      return frozen
    end
    klass = zr_origin(klass)
    relabel = false
    fresh = meta == 0
    if fresh
      meta = zr_meta_new()
      FrameMeta[meta].arity = arity
      zr_meta_copy_keep(klass, meta)
    elsif Machine.word(FrameMeta[meta].owner) != 0 && FrameMeta[meta].owner != klass
      # The same def run under a different class (a class body in a block
      # that runs two times) gets its own meta, so each keeps its owner.
      meta = zr_meta_copy_owned(klass, meta)
      relabel = true
    end
    first = Machine.word(FrameMeta[meta].owner) == 0
    FrameMeta[meta].name = mid
    FrameMeta[meta].owner = klass
    # A def site's own meta keeps its first owner; a fresh meta is the
    # class's, and goes with it.
    if first && !fresh
      zr_keep_meta_owner(klass)
    end
    if FrameMeta[meta].blocks == BLOCKS_USED
      zr_block_name_used(mid)
    end
    modfn = cref != QNIL && RCref[cref].modfn != 0
    # An attr or a Struct's member has no meta that says who defined it.
    # It is the core's own only while a library of the runtime loads.
    core = !zr_program_started_p() || (fresh ? zr_loading_internal() : zr_internal_meta_p(meta)) ? ROW_CORE : 0
    if modfn
      single = zr_singleton_class(klass)
      owned = zr_meta_owned(meta, single)
      r = zr_method_add_row(single, mid, fn, arity, kind, owned, cref, VIS_PUBLIC | core)
      if r == QUNDEF
        Machine.store64(zr_direct_pending(), 0, 0)
        return r
      end
      zr_coverage_method_claim(single, mid, owned)
    end
    told = Machine.roots(TOLD)
    r = zr_method_put(klass, mid, fn, arity, meta, cref, vis | core | (kind << ROW_KIND), told)
    # The compiled frame records the site's own meta, which names the
    # first class; this class's frames show the copy (zr_frame_label_meta).
    if r != QUNDEF && relabel
      MEntry[zr_find_method_at(klass, mid)].label = meta
    end
    if r != QUNDEF
      r = zr_method_told(klass, mid, told)
    end
    if r == QUNDEF
      Machine.store64(zr_direct_pending(), 0, 0)
      return r
    end
    zr_coverage_method_claim(klass, mid, meta)
    # The entries have their direct entry (zr_define_method_direct). The
    # hooks run with none pending.
    Machine.store64(zr_direct_pending(), 0, 0)
    # Under `module_function`, one def makes two methods, and ruby reports
    # both.
    r = zr_method_added(klass, mid)
    return r if r == QUNDEF || !modfn

    zr_method_added(zr_singleton_class(klass), mid)
  end

  # The frame `rec` makes a call through send or super, which does not
  # warn of an unused block (VM_CALL_OPT_SEND, VM_CALL_SUPER). Returns the
  # frame marked before, for zr_unwarned_call_end.
  #: (ptr) -> word
  def zr_unwarned_call_from(rec)
    s = Machine.static(:unwarned_call_from, 8)
    before = Machine.load64(s, 0)
    Machine.store64(s, 0, Machine.word(rec))
    before
  end

  #: (word) -> void
  def zr_unwarned_call_end(before)
    Machine.store64(Machine.static(:unwarned_call_from, 8), 0, before)
  end

  # Whether the method `meta` got an unused block of the call kind `kind`
  # for the first time. The pair is recorded. CRuby keys its table by the
  # caller's pc, which it saves for each kind of block (a literal one, a
  # passed one, one from a builtin) and not for each call.
  #: (ptr, word) -> bool
  def zr_unused_block_site_new(meta, kind)
    sites = zr_global_hash(G_UNUSED_BLOCK_SITES)
    key = zr_fix(zr_hash_mix(zr_hash_mix(Machine.word(meta)) ^ kind) & 4611686018427387903)
    if zr_hash_lookup(sites, key) != QUNDEF
      return false
    end
    zr_hash_store(sites, key, Machine.value(QTRUE))
    true
  end

  # The names of the program's methods that use their block, as a Hash of
  # Symbols. Outside the strict_unused_block category, ruby does not warn
  # for a method whose name another such method has (iseq_set_use_block).
  G_BLOCK_NAMES = 65

  #: (word) -> void
  def zr_block_name_used(mid)
    zr_hash_store(zr_global_hash(G_BLOCK_NAMES), zr_sym(mid), Machine.value(QTRUE))
  end

  # The pairs of a method that does not use its block and a kind of call
  # that gave it one (zr_unused_block_site_new): warn_unused_block's table.
  G_UNUSED_BLOCK_SITES = 71

  # The method of the frame `rec` does not use its block and got one:
  # `file:line: warning: the block passed to 'C#m' defined at file:line
  # may be ignored`, once for each method and kind of call, as
  # warn_unused_block does. The line is the caller's. Warning decides
  # whether to show it. The caller's keyword flag waits for the method,
  # so it is kept.
  #: (ptr) -> void
  def zr_unused_block(rec)
    meta = Frame[rec].meta
    if FrameMeta[meta].blocks != BLOCKS_UNUSED
      return
    end
    # A call through send or super does not warn.
    if Machine.word(Frame[rec].prev) == Machine.load64(Machine.static(:unwarned_call_from, 8), 0)
      return
    end
    caller = zr_frame_with_file(Frame[rec].prev)
    kind = RProc[Frame[rec].blk].passed + (caller == Frame[rec].prev ? 0 : 2)
    if !zr_unused_block_site_new(meta, kind)
      return
    end
    names = zr_global(G_BLOCK_NAMES)
    relaxed = !zr_special_p(names) && zr_hash_lookup(names, zr_sym(FrameMeta[meta].name)) != QUNDEF
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if caller != 0
      zr_buf_push(b, FrameMeta[Frame[caller].meta].file, FrameMeta[Frame[caller].meta].file_len)
      zr_buf_byte(b, 58)
      zr_buf_long(b, zr_frame_line(caller))
      zr_buf_push(b, Machine.bytes(": "), 2)
    end
    zr_buf_push(b, Machine.bytes("warning: the block passed to '"), 30)
    zr_buf_label(b, zr_frame_label_meta(rec))
    zr_buf_push(b, Machine.bytes("' defined at "), 13)
    zr_buf_push(b, FrameMeta[meta].file, FrameMeta[meta].file_len)
    zr_buf_byte(b, 58)
    zr_buf_long(b, FrameMeta[meta].line)
    zr_buf_push(b, Machine.bytes(" may be ignored\n"), 16)
    t = zr_task()
    kw = zr_kw_own(Task[t].kw)
    slot = Machine.roots(3)
    Machine.store64(slot, 0, Machine.word(zr_buf_take(b)))
    Machine.store64(slot, 8, Machine.word(relaxed ? Machine.value(QTRUE) : Machine.value(QFALSE)))
    Machine.store64(slot, 16, Machine.word(zr_sym(FrameMeta[meta].name)))
    zr_core_send(zr_core_class(Machine.id(:Warning)), Machine.id(:unused_block), 3, slot)
    Task[t].kw = kw
  end

  # `meta` as the method of `owner` shows it: the module function's copy
  # on the singleton class labels its frames `Mod.name`, and the private
  # instance method labels them `Mod#name`.
  #: (ptr, value) -> ptr
  def zr_meta_owned(meta, owner)
    if meta == 0 || FrameMeta[meta].owner == owner
      return meta
    end
    copy = zr_meta_copy_owned(owner, meta)
    FrameMeta[copy].owner = owner
    copy
  end

  # A copy of `meta` for the methods of `klass`, which frees it with
  # itself (zr_meta_copies_free).
  #: (value, ptr) -> ptr
  def zr_meta_copy_owned(klass, meta)
    copy = zr_xmalloc(FrameMeta.size)
    zr_memcpy(copy, meta, FrameMeta.size)
    zr_meta_copy_keep(klass, copy)
    copy
  end

  #: (value, ptr) -> void
  def zr_meta_copy_keep(klass, meta)
    ext = RClass[zr_origin(klass)].ext
    n = ClassExt[ext].ncopies
    if n == ClassExt[ext].copies_cap
      capa = n == 0 ? 4 : n * 2
      grown = zr_xmalloc(capa * 8)
      if n > 0
        zr_memcpy(grown, ClassExt[ext].copies, n * 8)
        zr_xfree(ClassExt[ext].copies)
      end
      ClassExt[ext].copies = grown
      ClassExt[ext].copies_cap = capa
    end
    Machine.store64(ClassExt[ext].copies + (n * 8), 0, Machine.word(meta))
    ClassExt[ext].ncopies = n + 1
  end

  # Frees the meta copies of a freed class. Each entry that names one
  # keeps the class alive (zr_mark_entry), and so does a backtrace row
  # (zr_mark_backtrace). A sampling profiler keeps raw meta
  # addresses as its frames (capi/profile.rb), so after the first sample
  # the copies stay.
  #: (ptr) -> void
  def zr_meta_copies_free(ext)
    if ClassExt[ext].copies == 0
      return
    end
    if Machine.load64(zr_profiled(), 0) == 0
      i = 0
      while i < ClassExt[ext].ncopies
        zr_xfree(Machine.ptr(Machine.load64(ClassExt[ext].copies + (i * 8), 0)))
        i += 1
      end
    end
    zr_xfree(ClassExt[ext].copies)
  end

  # Nonzero once a profiler took frames (rb_profile_frames).
  #: () -> ptr
  def zr_profiled
    Machine.static(:profiled, 8)
  end

  # The visibility that a definition under `cref` gets: the body's current
  # one, private under `module_function`, and always private for
  # `initialize` and related methods.
  #: (word, value) -> word
  def zr_definition_vis(mid, cref)
    if mid == Machine.id(:initialize) || mid == Machine.id(:initialize_copy) || mid == Machine.id(:initialize_clone) ||
       mid == Machine.id(:initialize_dup) || mid == Machine.id(:respond_to_missing?)
      return VIS_PRIVATE
    end
    if cref == QNIL
      return VIS_PUBLIC
    end
    if RCref[cref].modfn != 0
      return VIS_PRIVATE
    end
    RCref[cref].vis
  end

  # Whether a `def` under `cref` also copies itself to the singleton
  # class, as `module_function` requires.
  #: (value) -> value
  def zr_cref_modfn_p(cref)
    zr_bool(cref != QNIL && RCref[cref].modfn != 0)
  end

  # A method whose body is the Proc `body`, kept in the entry's cref slot.
  # `cref` gives the visibility.
  #: (value, word, ptr, value, value) -> value
  def zr_define_bmethod(klass, mid, meta, body, cref)
    klass = zr_origin(klass)
    FrameMeta[meta].name = mid
    FrameMeta[meta].owner = klass
    modfn = cref != QNIL && RCref[cref].modfn != 0
    # `meta` is the frame of the call, which a backtrace shows. Coverage
    # shows the block, so the entry gets its coverage from the Proc's own
    # meta. A Proc from a Symbol or a Method has none, as CRuby's
    # rb_proc_get_iseq returns nothing for it.
    block_meta = RProc[body].meta
    # The ractor of the program that defines the method, which a call
    # from another ractor checks (zr_bmethod_ractor_check). The core
    # library's own are C methods in CRuby, which any ractor calls.
    if zr_program_started_p()
      ractor = (Machine.gates & GATE_RACTOR) == 0 ? 0 : Task[zr_task()].ractor
      zr_state_set(body, zr_sym(Machine.id(:__defined_in__)), zr_fix(ractor))
    end
    # The entry's `fn` is the block's twin, if it has one (FrameMeta).
    twin = 0
    if block_meta != 0 && RProc[body].fn == FrameMeta[block_meta].fn
      twin = FrameMeta[block_meta].twin
    end
    if modfn
      single = zr_singleton_class(klass)
      r = zr_method_add_vis(single, mid, twin, 0 - 1, KIND_BMETHOD, meta, body, VIS_PUBLIC)
      return r if r == QUNDEF
      zr_coverage_method_claim(single, mid, block_meta)
    end
    r = zr_method_add_vis(klass, mid, twin, 0 - 1, KIND_BMETHOD, meta, body, zr_definition_vis(mid, cref))
    return r if r == QUNDEF
    zr_coverage_method_claim(klass, mid, block_meta)
    r = zr_method_added(klass, mid)
    return r if r == QUNDEF || !modfn

    zr_method_added(zr_singleton_class(klass), mid)
  end

  # Calls the `method_added` hook, or `singleton_method_added` on the
  # object that a singleton class is attached to. Nothing until the hooks
  # exist.
  #: (value, word) -> value
  def zr_method_added(klass, mid)
    # Before the program starts, only the core's own empty hooks could
    # run, and the core may not have defined them yet. CRuby calls none
    # either before it runs a program (method_added, `ruby_running`).
    if !zr_program_started_p()
      return Machine.value(QNIL)
    end
    if zr_type(klass) == T_ICLASS
      klass = RClass[klass].attached
    end
    if zr_singleton_p(klass)
      recv = RClass[klass].attached
      hook = Machine.id(:singleton_method_added)
    else
      recv = klass
      hook = Machine.id(:method_added)
    end
    # A helper of an extension's Ruby part is no method in ruby.
    e = zr_find_method_at(zr_origin(klass), mid)
    if e != 0 && zr_core_helper_p(e) && zr_program_started_p()
      return Machine.value(QNIL)
    end
    # BasicObject and Module define both hooks, so a program that finds
    # none undefined it, and the call goes to method_missing as
    # rb_funcall sends it.
    zr_hook(recv, hook, zr_sym(mid))
  end

  #: (value, word, ptr, word, word, ptr, value) -> value
  def zr_method_add(klass, mid, fn, arity, kind, meta, cref)
    zr_method_add_vis(klass, mid, fn, arity, kind, meta, cref, VIS_PUBLIC)
  end

  # Adds the entry to the table with the meta unchanged (an alias keeps the
  # original's name). Returns nil, or undef when a warning about the entry
  # raised (zr_method_add_row).
  #: (value, word, ptr, word, word, ptr, value, word) -> value
  def zr_method_add_vis(klass, mid, fn, arity, kind, meta, cref, vis)
    zr_method_add_row(klass, mid, fn, arity, kind, meta, cref, zr_program_started_p() ? vis : vis | ROW_CORE)
  end

  # Whether `meta` is a method from the runtime's own Ruby, whose frames
  # show no file. A library such as zlib is also part of the core library,
  # although it loads after the program starts.
  #: (ptr) -> bool
  def zr_internal_meta_p(meta)
    meta != 0 && FrameMeta[meta].file_len == 0 && (FrameMeta[meta].kind == KIND_BUILTIN || FrameMeta[meta].kind == KIND_HIDDEN)
  end

  # The same, with ROW_CORE in `vis` when the core library defines the
  # entry. The core library's sends find that entry even after a program
  # overwrites it.
  ROW_CORE = 256

  # Writes a method entry, then gives the warnings about it
  # (zr_method_put, zr_method_told).
  #: (value, word, ptr, word, word, ptr, value, word) -> value
  def zr_method_add_row(klass, mid, fn, arity, kind, meta, cref, vis)
    told = Machine.roots(TOLD)
    r = zr_method_put(klass, mid, fn, arity, meta, cref, vis | (kind << ROW_KIND), told)
    return r if r == QUNDEF
    zr_method_told(klass, mid, told)
  end

  # How far the kind of an entry is shifted in the `row` of zr_method_put.
  ROW_KIND = 9

  # What rb_method_entry_make has to say about a new entry, in words of the
  # caller's root frame: the text about a redefinition, the one about a name
  # that ruby itself depends on (each a String or nil), and 1 for a basic
  # operator of the core.
  TOLD = 3

  # Writes a method entry, and finds what there is to warn about. As in
  # ruby 4.1's rb_method_entry_make, no warning comes here, where the entry
  # is not complete: a program's Warning.warn can define or remove a
  # method, which moves the table. The caller completes the entry, and
  # then lets zr_method_told give the warnings in `told`. Undef, with
  # nothing written, when the warning of an undef raised, which comes
  # before the change.
  # The kind of the entry is in `row`, above the visibility and ROW_CORE.
  #: (value, word, ptr, word, ptr, value, word, ptr) -> value
  def zr_method_put(klass, mid, fn, arity, meta, cref, row, told)
    kind = row >> ROW_KIND
    core = (row & ROW_CORE) != 0
    vis = row & (ROW_CORE - 1)
    owner = klass
    klass = zr_origin(klass)
    direct = Machine.load64(zr_direct_pending(), 0)
    Machine.store64(told, 0, QNIL)
    Machine.store64(told, 8, QNIL)
    Machine.store64(told, 16, 0)
    if !core && zr_program_started_p() && !zr_hidden_now()
      if kind == KIND_UNDEF && zr_warn_undefining(mid) == QUNDEF
        return Machine.value(QUNDEF)
      end
      Machine.store64(told, 8, Machine.word(zr_problem_text(owner, mid)))
    end
    # Only a small number of names have a gate, so get the bit before
    # checking the ancestor list for a redefinition. What the runtime itself
    # defines closes none.
    #
    # A def in `refine C` refines C: the gate of its name on C closes as
    # for a definition on C, at the definition and not at the `using`. This
    # is sooner than necessary, and for each site, but it lets a site under
    # `using` keep an operator's fast path.
    over = klass
    if zr_type(klass) == T_MODULE && ClassExt[RClass[klass].ext].refined != QNIL
      over = ClassExt[RClass[klass].ext].refined
      zr_refinement_defined(over, mid)
    end
    # A def in a box's shadow of a core class closes the gate of the
    # shared class: a site cannot tell which box runs it.
    if zr_box_origin(over) != QNIL
      over = zr_box_origin(over)
    end
    bit = zr_gate_bit(over, mid)
    booting = !zr_gates_taken_p() || (kind == KIND_BUILTIN && !zr_program_started_p())
    if bit != 0 && !booting && zr_find_method(over, mid) != 0
      Machine.gates_set(Machine.gates | bit)
    end
    # The type checks have no class of their own: after program start, a
    # definition of the name on any class closes the gate.
    if zr_program_started_p()
      if mid == Machine.id(:is_a?) || mid == Machine.id(:kind_of?)
        Machine.gates_set(Machine.gates | GATE_IS_A)
      elsif mid == Machine.id(:instance_of?)
        Machine.gates_set(Machine.gates | GATE_INSTANCE_OF)
      elsif mid == Machine.id(:nil?)
        Machine.gates_set(Machine.gates | GATE_NIL_P)
      end
    end
    zr_methods_changed()
    if !core
      zr_core_class_touched(owner)
    end
    ext = RClass[klass].ext
    # A redefinition uses the name's existing entry, as ruby does:
    # `instance_methods` shows it at the position of the first definition,
    # and a later `remove_method` leaves nothing.
    e = zr_find_method_at(klass, mid)
    if !core
      Machine.store64(told, 16, e != 0 && zr_operator_core_p(owner, mid, e) ? 1 : 0)
      text = zr_redefined_text(owner, ext, mid, e, direct == 0 ? fn : Machine.ptr(direct), kind, meta, cref)
      return text if text == QUNDEF
      Machine.store64(told, 0, Machine.word(text))
      # Warning.redefinition ran, which is Ruby code.
      e = zr_find_method_at(klass, mid)
      zr_save_core_row(ext, e)
    end
    # A method that a file loads onto a class of the program while the
    # eval support loads that file stays out of the program's sight, as a
    # constant does, until the program requires the file itself
    # (zr_feature_reveal). A method that eval support defines for the
    # program, as an FFI attach does, is the program's.
    conceal = !core && zr_program_started_p() && zr_loading_hidden() && (RBasic[klass].flags & FL_CONCEALED) == 0
    conceal = conceal && (e == 0 || MEntry[e].concealed != 0)
    if e == 0
      n = ClassExt[ext].mlen
      if n == ClassExt[ext].mcap
        cap = n * 2
        if cap < 8
          cap = 8
        end
        tab = zr_xmalloc(cap * MEntry.size)
        old = ClassExt[ext].mtab
        if old != 0
          zr_memcpy(tab, old, n * MEntry.size)
          zr_retire_table(ext, old)
        end
        ClassExt[ext].mtab = tab
        ClassExt[ext].mcap = cap
      end
      e = ClassExt[ext].mtab + (n * MEntry.size)
      ClassExt[ext].mlen = n + 1
      MEntry[e].mid = mid
      zr_method_index_add(ext, n)
    end
    MEntry[e].mid = mid
    MEntry[e].fn = fn
    MEntry[e].arity = arity
    MEntry[e].kind = kind
    MEntry[e].meta = meta
    MEntry[e].cref = cref
    zr_write_barrier(klass, cref)
    MEntry[e].vis = vis
    MEntry[e].orig = mid
    MEntry[e].from = Machine.value(QNIL)
    MEntry[e].core = core ? 1 : 0
    MEntry[e].cover = 0
    MEntry[e].direct = Machine.ptr(direct)
    MEntry[e].takes = direct == 0 ? 0 : Machine.load64(zr_direct_pending(), 8)
    zr_entry_word_set(e, 0)
    MEntry[e].concealed = conceal ? 1 : 0
    MEntry[e].body = 0
    MEntry[e].imported = 0
    MEntry[e].label = 0
    MEntry[e].using = core || meta == 0 ? 0 : zr_using_defined(meta)
    # A def in the body of a refined Proc keeps its refinements when it
    # runs later (Proc#refined). Each call of it counts as refined code
    # that runs, as a copied method's does (zr_imported_invoke).
    if !core && meta != 0 && FrameMeta[meta].kind == KIND_DEF && zr_refined_running_p()
      list = zr_frame_refined_list(Task[zr_task()].top)
      if list != QNIL
        MEntry[e].using = zr_activation_find(list) + 1
        MEntry[e].imported = 1
      end
    end
    if conceal
      zr_hidden_defined_method(klass, mid)
    end
    if !core
      zr_vis_copies_drop(klass, mid)
      zr_vis_copies_resolve(mid)
    end
    zr_gates_recheck(mid)
    Machine.value(QNIL)
  end

  # The warnings that zr_method_put left in `told`, in the order of
  # method_entry_warnings_emit. Undef when one raised. The method that is
  # being defined keeps its direct entry for the second one of a
  # `module_function` def; what Warning.warn defines has none of it.
  #: (value, word, ptr) -> value
  def zr_method_told(klass, mid, told)
    if Machine.load64(told, 0) == QNIL && Machine.load64(told, 8) == QNIL && Machine.load64(told, 16) == 0
      return Machine.value(QNIL)
    end
    direct = Machine.load64(zr_direct_pending(), 0)
    Machine.store64(zr_direct_pending(), 0, 0)
    i = 0
    while i < 16
      text = Machine.value(Machine.load64(told + i, 0))
      if text != QNIL && zr_warn_here_m(text) == QUNDEF
        return Machine.value(QUNDEF)
      end
      i += 8
    end
    if Machine.load64(told, 16) != 0 && zr_warn_operator(klass, mid) == QUNDEF
      return Machine.value(QUNDEF)
    end
    Machine.store64(zr_direct_pending(), 0, direct)
    Machine.value(QNIL)
  end

  # The visibility copies that `public :m` (and its kin) made of an
  # ancestor's method, as [class, name] pairs. Ruby makes a zsuper entry
  # there, which calls the method that the search above the class finds
  # at the call. A copy takes that method again after each change of the
  # name (zr_vis_copies_resolve).
  G_VIS_COPIES = 67

  # Whether `holder`'s own entry for `mid` is a copy that a visibility
  # call made of an ancestor's method (G_VIS_COPIES).
  #: (value, word) -> bool
  def zr_vis_copy_p(holder, mid)
    list = zr_global(G_VIS_COPIES)
    if zr_special_p(list)
      return false
    end
    i = 0
    while i < RArray[list].len
      if zr_origin(zr_ary_at(list, i)) == holder && zr_sym2id(zr_ary_at(list, i + 1)) == mid
        return true
      end
      i += 2
    end
    false
  end

  # Each copy of `mid` (of every name for 0) takes the method that the
  # search above its class finds now, with the copy's visibility. With no
  # method there, the copy stays listed, but a call goes to
  # `method_missing` and `instance_method` raises, as a zsuper entry
  # with nothing above it does. The walk leaves `Task.found` as it was.
  #: (word) -> void
  def zr_vis_copies_resolve(mid)
    list = zr_global(G_VIS_COPIES)
    if zr_special_p(list)
      return
    end
    found = Task[zr_task()].found
    i = 0
    while i < RArray[list].len
      # A prepend after the copy moves it to the class's new origin.
      holder = zr_origin(zr_ary_at(list, i))
      name = zr_sym2id(zr_ary_at(list, i + 1))
      copy = mid == 0 || name == mid ? zr_find_method_at(holder, name) : Machine.ptr(0)
      if copy != 0 && MEntry[copy].from != QNIL
        above = RClass[holder].superclass
        # Above a refinement is the class that it refines.
        if zr_type(holder) == T_MODULE && ClassExt[RClass[holder].ext].refined != QNIL
          above = ClassExt[RClass[holder].ext].refined
        end
        e = zr_special_p(above) ? Machine.ptr(0) : zr_search_method(above, name)
        if e == 0
          zr_vis_copy_missing(copy)
        else
          zr_vis_copy_take(holder, copy, e)
        end
      end
      i += 2
    end
    Task[zr_task()].found = found
    zr_methods_changed()
  end

  # The copy `copy` in `holder` takes the body of `e`, which
  # zr_search_method just found. `super` in it continues from the node of
  # `e`, or from the node that `e` itself continues from.
  #: (value, ptr, ptr) -> void
  def zr_vis_copy_take(holder, copy, e)
    from = MEntry[e].from
    if from == QNIL
      from = Task[zr_task()].found
      if zr_type(holder) == T_MODULE && zr_type(from) == T_ICLASS
        from = RClass[from].attached
      end
    end
    MEntry[copy].fn = MEntry[e].fn
    MEntry[copy].arity = MEntry[e].arity
    MEntry[copy].kind = MEntry[e].kind
    MEntry[copy].meta = MEntry[e].meta
    MEntry[copy].cref = MEntry[e].cref
    MEntry[copy].orig = MEntry[e].orig
    MEntry[copy].direct = MEntry[e].direct
    MEntry[copy].takes = MEntry[e].takes
    MEntry[copy].body = MEntry[e].body
    MEntry[copy].cover = MEntry[e].cover
    zr_entry_word_set(copy, 0)
    MEntry[copy].from = from
    zr_write_barrier(holder, MEntry[e].cref)
    zr_write_barrier(holder, from)
  end

  # A copy with no method above its class: a call goes to
  # `method_missing`, as for a name with no method.
  #: (ptr) -> void
  def zr_vis_copy_missing(copy)
    MEntry[copy].fn = 0
    MEntry[copy].arity = 0 - 1
    MEntry[copy].kind = KIND_MISSING
    MEntry[copy].direct = 0
    MEntry[copy].body = 0
    zr_entry_word_set(copy, 0)
  end

  # A definition, an alias or a removal of `mid` in `klass` itself ends
  # the copy that a visibility call made there.
  #: (value, word) -> void
  def zr_vis_copies_drop(klass, mid)
    list = zr_global(G_VIS_COPIES)
    if zr_special_p(list)
      return
    end
    kept = 0
    i = 0
    while i < RArray[list].len
      if zr_origin(zr_ary_at(list, i)) != klass || zr_sym2id(zr_ary_at(list, i + 1)) != mid
        zr_ary_store(list, kept, zr_ary_at(list, i))
        zr_ary_store(list, kept + 1, zr_ary_at(list, i + 1))
        kept += 2
      end
      i += 2
    end
    RArray[list].len = kept
  end


  # Whether `mid` on `klass` is one of CRuby's basic operators, which the
  # interpreter and the JITs run inline while the core's entry is in place.
  # As CRuby boots, every C method named as a basic operator joins the
  # table (vm.c's add_opt_method_entry), not only the ones that
  # vm_init_redefined_flag lists, and a redefinition warns in the classes
  # that vm_redefinition_check_flag names.
  #: (value, word) -> bool
  def zr_basic_operator_p(klass, mid)
    if klass == zr_global(G_INTEGER)
      return mid == Machine.id(:+) || mid == Machine.id(:-) || mid == Machine.id(:*) || mid == Machine.id(:/) ||
        mid == Machine.id(:%) || mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:<) ||
        mid == Machine.id(:<=) || mid == Machine.id(:>) || mid == Machine.id(:>=) || mid == Machine.id(:<<) ||
        mid == Machine.id(:>>) || mid == Machine.id(:[]) || mid == Machine.id(:size) || mid == Machine.id(:succ) ||
        mid == Machine.id(:-@) || mid == Machine.id(:&) || mid == Machine.id(:|) || mid == Machine.id(:<=>)
    elsif klass == zr_global(G_FLOAT)
      return mid == Machine.id(:+) || mid == Machine.id(:-) || mid == Machine.id(:*) || mid == Machine.id(:/) ||
        mid == Machine.id(:%) || mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:<) ||
        mid == Machine.id(:<=) || mid == Machine.id(:>) || mid == Machine.id(:>=) || mid == Machine.id(:-@) ||
        mid == Machine.id(:hash) || mid == Machine.id(:<=>)
    elsif klass == zr_global(G_STRING)
      return mid == Machine.id(:+) || mid == Machine.id(:*) || mid == Machine.id(:%) || mid == Machine.id(:==) ||
        mid == Machine.id(:===) || mid == Machine.id(:<<) || mid == Machine.id(:[]) ||
        mid == Machine.id(:[]=) || mid == Machine.id(:length) || mid == Machine.id(:size) ||
        mid == Machine.id(:empty?) || mid == Machine.id(:succ) || mid == Machine.id(:=~) ||
        mid == Machine.id(:freeze) || mid == Machine.id(:-@) || mid == Machine.id(:hash) ||
        mid == Machine.id(:<=>)
    elsif klass == zr_global(G_ARRAY)
      return mid == Machine.id(:+) || mid == Machine.id(:-) || mid == Machine.id(:*) || mid == Machine.id(:==) ||
        mid == Machine.id(:<<) || mid == Machine.id(:[]) || mid == Machine.id(:[]=) ||
        mid == Machine.id(:length) || mid == Machine.id(:size) || mid == Machine.id(:empty?) ||
        mid == Machine.id(:freeze) || mid == Machine.id(:max) || mid == Machine.id(:min) ||
        mid == Machine.id(:hash) || mid == Machine.id(:&) || mid == Machine.id(:|) ||
        mid == Machine.id(:<=>) || mid == Machine.id(:pack) || mid == Machine.id(:include?)
    elsif klass == zr_global(G_HASH)
      return mid == Machine.id(:==) || mid == Machine.id(:<) || mid == Machine.id(:<=) || mid == Machine.id(:>) ||
        mid == Machine.id(:>=) || mid == Machine.id(:[]) || mid == Machine.id(:[]=) ||
        mid == Machine.id(:length) || mid == Machine.id(:size) || mid == Machine.id(:empty?) ||
        mid == Machine.id(:freeze) || mid == Machine.id(:hash) || mid == Machine.id(:default)
    elsif klass == zr_global(G_SYMBOL)
      return mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:[]) ||
        mid == Machine.id(:length) || mid == Machine.id(:size) || mid == Machine.id(:empty?) ||
        mid == Machine.id(:succ) || mid == Machine.id(:=~) || mid == Machine.id(:<=>)
    elsif klass == zr_global(G_REGEXP)
      return mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:=~) ||
        mid == Machine.id(:hash)
    elsif klass == zr_global(G_NIL)
      return mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:=~) || mid == Machine.id(:&) ||
        mid == Machine.id(:|) || mid == Machine.id(:nil?)
    elsif klass == zr_global(G_TRUE)
      return mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:&) || mid == Machine.id(:|)
    elsif klass == zr_global(G_FALSE)
      return mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:&) || mid == Machine.id(:|)
    elsif klass == zr_global(G_PROC)
      return mid == Machine.id(:==) || mid == Machine.id(:===) || mid == Machine.id(:<<) ||
        mid == Machine.id(:[]) || mid == Machine.id(:hash) || mid == Machine.id(:call)
    end
    false
  end

  # Whether entry `e` of `klass` is the core's own for a basic operator
  # (also where the core shares one body under two names, as Integer#===
  # and #==, which CRuby defines apart). Ruby warns when a program
  # overwrites it, removes it, undefines it or puts a prepended entry
  # before it (rb_vm_check_redefinition_opt_method). The core's entry goes
  # with the first of these, so a second one gives no warning.
  #: (value, word, ptr) -> bool
  def zr_operator_core_p(klass, mid, e)
    zr_program_started_p() && MEntry[e].core != 0 && zr_basic_operator_p(klass, mid)
  end

  # The `Redefining 'Integer#+' disables interpreter and JIT optimizations`
  # warning, under `Warning[:performance]`. Undef when it raised.
  #: (value, word) -> value
  def zr_warn_operator(klass, mid)
    slot = Machine.slot(16)
    Machine.store64(slot, 0, Machine.word(klass))
    Machine.store64(slot, 8, Machine.word(zr_sym(mid)))
    zr_core_send(zr_core_class(Machine.id(:Warning)), Machine.id(:operator_redefined), 2, slot)
  end

  # After a prepend into `klass`: warns for each basic operator whose core
  # entry is no longer first in the ancestor list, as
  # rb_vm_check_redefinition_by_prepend walks the origin's table. `r` is
  # what the warning before gave: after one that raised, no other comes.
  #: (value, word, value) -> value
  def zr_warn_prepended_operator(klass, mid, r)
    return r if r == QUNDEF
    e = zr_find_method_at(zr_origin(klass), mid)
    if e != 0 && zr_find_method(klass, mid) != e && zr_operator_core_p(klass, mid, e)
      return zr_warn_operator(klass, mid)
    end
    r
  end

  #: (value) -> value
  def zr_warn_prepended_operators(klass)
    r = Machine.value(QNIL)
    r = zr_warn_prepended_operator(klass, Machine.id(:+), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:-), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:*), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:/), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:%), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:==), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:===), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:<), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:<=), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:>), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:>=), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:<<), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:>>), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:[]), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:[]=), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:length), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:size), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:empty?), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:succ), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:=~), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:freeze), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:-@), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:max), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:min), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:hash), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:call), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:&), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:|), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:nil?), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:<=>), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:default), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:include?), r)
    r = zr_warn_prepended_operator(klass, Machine.id(:pack), r)
    r
  end

  # `method redefined; discarding old m`, where rb_method_entry_make
  # warns: under `$VERBOSE` true, for a definition over an entry that is
  # not an undef, not an alias, not a copy that a visibility call made of
  # an ancestor's method, and not aliased. A method written in Ruby tells
  # where it was defined. The runtime's own definitions give no warning.
  # `body` is what identifies the new method (zr_entry_body). Nil where
  # ruby says nothing, and undef when the lookup in ruby's table raised.
  #: (value, ptr, word, ptr, ptr, word, ptr, value) -> value
  def zr_redefined_text(owner, ext, mid, e, body, kind, meta, cref)
    if zr_gvar_get(Machine.id(:$VERBOSE)) != QTRUE || !zr_program_started_p() || Task[zr_task()].top == 0 || zr_hidden_now()
      return Machine.value(QNIL)
    end
    if kind == KIND_UNDEF || (zr_internal_meta_p(meta) && !zr_word_entry_p(kind))
      return Machine.value(QNIL)
    end
    # A name that ruby defines in its core: the table from ruby decides,
    # whatever entry the runtime keeps for it (a builtin, an alias of
    # another name, or one on an ancestor). Only an alias that the program
    # made keeps it quiet, as it does in ruby. A core method that the
    # program removed is no longer there to redefine.
    if e == 0 && zr_saved_row(ext, mid) != 0
      return Machine.value(QNIL)
    end
    if e == 0 || (MEntry[e].core & 1) != 0
      known = Machine.value(QNIL)
      # An entry that `alias m m` marked, or a visibility copy, is an alias
      # or a ZSUPER entry in ruby, whose redefinition does not warn.
      if e == 0 || (MEntry[e].kind != KIND_UNDEF && !zr_entry_hidden_p(e) && MEntry[e].from == QNIL && !zr_program_aliased_p(ext, e, mid))
        known = zr_core_redefined_text(owner, mid)
      end
      return known if known != QFALSE
      if e == 0
        return Machine.value(QNIL)
      end
    end
    if MEntry[e].kind == KIND_UNDEF || MEntry[e].orig != mid || MEntry[e].from != QNIL || zr_entry_hidden_p(e)
      return Machine.value(QNIL)
    end
    # The same definition again, as from `alias_method :m, :m` or a second
    # `module_function :m`: the same body, or the same Proc.
    if MEntry[e].kind == kind && (kind == KIND_BMETHOD ? MEntry[e].cref == cref : zr_entry_body(e) == body && !zr_word_entry_p(kind))
      return Machine.value(QNIL)
    end
    if MEntry[e].fn == 0 && MEntry[e].kind != KIND_BMETHOD && !zr_word_entry_p(MEntry[e].kind)
      return Machine.value(QNIL)
    end
    if zr_program_aliased_p(ext, e, mid)
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("method redefined; discarding old "), 33)
    zr_buf_sym(b, mid)
    old = MEntry[e].meta
    if (MEntry[e].kind == KIND_DEF || MEntry[e].kind == KIND_BMETHOD) && old != 0 && FrameMeta[old].file_len > 0
      zr_buf_byte(b, 10)
      zr_buf_push(b, FrameMeta[old].file, FrameMeta[old].file_len)
      zr_buf_byte(b, 58)
      zr_buf_long(b, FrameMeta[old].line)
      zr_buf_push(b, Machine.bytes(": warning: previous definition of "), 34)
      zr_buf_sym(b, mid)
      zr_buf_push(b, Machine.bytes(" was here"), 9)
    end
    zr_buf_take(b)
  end

  # Whether `ext` holds an alias of `mid` other than the entry `e`: an
  # aliased method gives no warning when it is redefined. The core's own
  # aliases do not count, because ruby's core has other ones.
  #: (ptr, ptr, word) -> bool
  def zr_program_aliased_p(ext, e, mid)
    i = 0
    while i < ClassExt[ext].mlen
      row = ClassExt[ext].mtab + (i * MEntry.size)
      if row != e && MEntry[row].orig == mid && MEntry[row].mid != mid && MEntry[row].kind != KIND_UNDEF && (MEntry[row].core & 1) == 0
        return true
      end
      i += 1
    end
    false
  end

  # The text of the warning for a method of the core that a program
  # redefines, as ruby gives it: Warning.redefinition reads the generated
  # table (lib/zr/runtime/core/redefinitions.rb), which knows the methods
  # that ruby does not warn for and the <internal:*> line of each def. Nil
  # for one of those methods, false for a name that the table does not
  # know, and undef after a raise.
  #: (value, word) -> value
  def zr_core_redefined_text(owner, mid)
    slot = Machine.slot(16)
    Machine.store64(slot, 0, Machine.word(owner))
    Machine.store64(slot, 8, Machine.word(zr_sym(mid)))
    where = zr_core_send(zr_core_class(Machine.id(:Warning)), Machine.id(:redefinition), 2, slot)
    if where == QTRUE || where == QFALSE
      return where == QTRUE ? Machine.value(QFALSE) : Machine.value(QNIL)
    end
    return where if where == QUNDEF
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("method redefined; discarding old "), 33)
    zr_buf_sym(b, mid)
    if where != QNIL
      zr_buf_byte(b, 10)
      zr_buf_push(b, RString[where].ptr, RString[where].len)
      zr_buf_push(b, Machine.bytes(": warning: previous definition of "), 34)
      zr_buf_sym(b, mid)
      zr_buf_push(b, Machine.bytes(" was here"), 9)
    end
    zr_buf_take(b)
  end

  # What rb_method_entry_make says, whatever $VERBOSE is unless it is nil,
  # of a name that ruby itself depends on: four names on Object, and
  # object_id, __id__ or __send__ where one exists. Any new entry over one
  # of them warns: a def, a reader, a define_method, a Struct member, an
  # alias or an undef. Nil for another name.
  #: (value, word) -> value
  def zr_problem_text(owner, mid)
    # An extension's Ruby part is C in ruby, whose definitions do not warn.
    if zr_loading_internal()
      return Machine.value(QNIL)
    end
    object = mid == Machine.id(:initialize) || mid == Machine.id(:respond_to_missing?)
    object = object || mid == Machine.id(:method_missing) || mid == Machine.id(:respond_to?)
    object = object && owner == zr_global(G_OBJECT)
    if !object && !(zr_serious_name_p(mid, false) && zr_find_method(owner, mid) != 0)
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if object
      zr_buf_push(b, Machine.bytes("redefining Object#"), 18)
      zr_buf_sym(b, mid)
      zr_buf_push(b, Machine.bytes(" may cause infinite loop"), 24)
    else
      zr_buf_push(b, Machine.bytes("redefining '"), 12)
      zr_buf_sym(b, mid)
      zr_buf_push(b, Machine.bytes("' may cause serious problems"), 28)
    end
    zr_buf_take(b)
  end

  # rb_undef warns for the names that ruby itself depends on, then adds its
  # undef entry as any new entry is added. C's rb_undef_method adds the
  # entry with no warning. Undef when the warning raised.
  #: (word) -> value
  def zr_warn_undefining(mid)
    if zr_loading_internal() || !zr_serious_name_p(mid, true) || Machine.load64(Machine.static(:c_undef, 8), 0) != 0
      return Machine.value(QNIL)
    end
    zr_warn_serious(Machine.bytes("undefining '"), 12, mid)
  end

  # The names that ruby itself depends on: object_id, __id__ and
  # __send__, and initialize where `init` is true (undef and remove).
  #: (word, bool) -> bool
  def zr_serious_name_p(mid, init)
    mid == Machine.id(:object_id) || mid == Machine.id(:__id__) || mid == Machine.id(:__send__) || (init && mid == Machine.id(:initialize))
  end

  # rb_remove_method_id warns before it looks the name up.
  #: (word) -> value
  def zr_warn_removing(mid)
    if !zr_serious_name_p(mid, true)
      return Machine.value(QNIL)
    end
    zr_warn_serious(Machine.bytes("removing '"), 10, mid)
  end

  #: (ptr, word, word) -> value
  def zr_warn_serious(doing, n, mid)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, doing, n)
    zr_buf_sym(b, mid)
    zr_buf_push(b, Machine.bytes("' may cause serious problems"), 28)
    r = zr_warn_here(Buf[b].ptr, Buf[b].len)
    zr_buf_free(b)
    r
  end

  # Whether the program has started: all of the core library's own
  # definitions are written.
  #: () -> bool
  def zr_program_started_p
    Machine.load64(Machine.static(:program_started, 8), 0) != 0
  end

  # Marks that the runtime's own definitions are all written. All later
  # definitions are the program's, starting with the gem prelude's
  # libraries.
  #: () -> void
  def zr_runtime_written
    Machine.store64(Machine.static(:program_started, 8), 0, 1)
    # From here on a lookup passes the helpers by (zr_passed_by_p).
    zr_methods_changed()
  end

  # Whether a refinement of Class defines or undefines `new`. In CRuby
  # that makes Class's own entry for `new` a refined one, whether or not
  # a `using` is in force, so opt_new no longer finds the builtin and
  # sends `new` (vm_opt_new): a TracePoint hears the call, as power_assert
  # needs (its enable_tracepoint_events refines Class#new for this).
  #: () -> bool
  def zr_class_new_refined_p
    Machine.load64(Machine.static(:class_new_refined, 8), 0) != 0
  end

  # Notes a def or undef of `mid` in a refinement of `refined`.
  #: (value, word) -> void
  def zr_refinement_defined(refined, mid)
    if refined == zr_global(G_CLASS) && mid == Machine.id(:new)
      Machine.store64(Machine.static(:class_new_refined, 8), 0, 1)
    end
  end

  # Saves entry `e` of `ext`, a core library entry that a program is about
  # to overwrite or remove, for the core library's own sends. It saves
  # nothing for other entries, and saves each name only one time.
  #: (ptr, ptr) -> void
  def zr_save_core_row(ext, e)
    if e == 0 || MEntry[e].core == 0 || !zr_program_started_p() || zr_saved_row(ext, MEntry[e].mid) != 0
      return
    end
    n = ClassExt[ext].slen
    tab = zr_xmalloc((n + 1) * MEntry.size)
    if n > 0
      zr_memcpy(tab, ClassExt[ext].saved, n * MEntry.size)
      zr_retire_table(ext, ClassExt[ext].saved)
    end
    zr_memcpy(tab + (n * MEntry.size), e, MEntry.size)
    ClassExt[ext].saved = tab
    ClassExt[ext].slen = n + 1
  end

# Keeps the table `old` that a bigger copy replaced until the class goes.
# A running method's frame holds its entry (Frame.entry), which points
# into the table of its time, as a CRuby frame holds its method entry.
#: (ptr, ptr) -> void
def zr_retire_table(ext, old)
  link = zr_xmalloc(16)
  Machine.store64(link, 0, old)
  Machine.store64(link, 8, ClassExt[ext].retired)
  ClassExt[ext].retired = link
end

# Frees the tables that zr_retire_table kept for `ext`.
#: (ptr) -> void
def zr_free_retired(ext)
  link = ClassExt[ext].retired
  while link != 0
    after = Machine.ptr(Machine.load64(link, 8))
    zr_xfree(Machine.ptr(Machine.load64(link, 0)))
    zr_xfree(link)
    link = after
  end
  ClassExt[ext].retired = 0
end

  #: (ptr, word) -> ptr
  def zr_saved_row(ext, mid)
    i = 0
    while i < ClassExt[ext].slen
      e = ClassExt[ext].saved + (i * MEntry.size)
      if MEntry[e].mid == mid
        return e
      end
      i += 1
    end
    0
  end

  # Whether the runtime made `klass`, before the program started. A class's
  # singleton class counts as its attached class. Any other singleton class
  # counts as the class after it.
  #: (value) -> bool
  def zr_core_class_p(klass)
    if !zr_program_started_p()
      return false
    end
    while klass != QNIL && (RBasic[klass].flags & FL_SINGLETON) != 0
      attached = RClass[klass].attached
      if !zr_special_p(attached) && (zr_type(attached) == T_CLASS || zr_type(attached) == T_MODULE)
        klass = attached
      else
        klass = RClass[klass].superclass
      end
    end
    klass != QNIL && ClassExt[RClass[klass].ext].serial <= Machine.load64(Machine.static(:master_serial, 8), 0)
  end

  # The program changes the methods of `klass`: gives it one, or puts a
  # module on its ancestor list. Notes that for a class of the core
  # (zr_core_send_mode).
  #: (value) -> void
  def zr_core_class_touched(klass)
    if zr_core_class_p(klass)
      Machine.store64(Machine.static(:core_touched, 8), 0, 1)
    end
  end

  # The entry for `mid` on `klass` that a core library send finds: the
  # core library's own entry, even if a program overwrote it, removed it,
  # or put a module before it. This matches CRuby, where a call in C gets a
  # C function, not a method that the program defines. Returns 0 when the
  # core library defines no such method in the ancestor list; then the send
  # finds what any send finds.
  #: (value, word) -> ptr
  def zr_search_core_method(klass, mid)
    k = klass
    while k != QNIL
      ext = RClass[k].ext
      e = zr_saved_row(ext, mid)
      if e == 0
        e = zr_find_method_at(k, mid)
        if e != 0 && MEntry[e].core == 0
          e = 0
        end
      end
      if e != 0
        if MEntry[e].kind == KIND_UNDEF
          return 0
        end
        Task[zr_task()].found = k
        return e
      end
      k = RClass[k].superclass
    end
    0
  end

  # The same, from the method cache under a separate key.
  #: (value, word) -> ptr
  def zr_find_core_method(klass, mid)
    zr_find_keyed(klass, mid, CORE_KEY)
  end

  # What zr_search_own_method finds, from the method cache.
  #: (value, word) -> ptr
  def zr_find_own_method(klass, mid)
    zr_find_keyed(klass, mid, OWN_KEY)
  end

  #: (value, word, word) -> ptr
  def zr_find_keyed(klass, mid, kind)
    mode = Machine.load64(Machine.static(:mcache_mode, 8), 0)
    if mode == MCACHE_OFF
      return zr_search_keyed(klass, mid, kind)
    end
    key = mid | kind
    h = ((Machine.word(klass) / CELL_MIN) ^ Machine.mul_wrap(key, 31)) & (MCACHE_ROWS - 1)
    row = Machine.static(:mcache, MCACHE_ROWS * MCache.size) + (h * MCache.size)
    stamp = Machine.load64(Machine.static(:mcache_stamp, 8), 0)
    if MCache[row].stamp == stamp && MCache[row].klass == klass && MCache[row].mid == key
      e = MCache[row].entry
      if e != 0
        Task[zr_task()].found = MCache[row].found
      end
      if mode == MCACHE_VERIFY && e != zr_search_keyed(klass, mid, kind)
        zr_bug(Machine.bytes("the method cache answered what the core chain does not\n"), 55)
      end
      return e
    end
    e = zr_search_keyed(klass, mid, kind)
    MCache[row].klass = klass
    MCache[row].mid = key
    MCache[row].entry = e
    MCache[row].found = e == 0 ? Machine.value(QNIL) : Task[zr_task()].found
    MCache[row].stamp = stamp
    MCache[row].refine = Machine.value(QNIL)
    e
  end

  #: (value, word, word) -> ptr
  def zr_search_keyed(klass, mid, kind)
    kind == CORE_KEY ? zr_search_core_method(klass, mid) : zr_search_own_method(klass, mid)
  end

  # A method cache entry for a core library send uses the name with one of
  # these bits as its key. No symbol id has them.
  CORE_KEY = 1 << 62
  OWN_KEY = 1 << 61

  # Adds entry `e` again on `klass` as `mid`, then gives the warnings
  # about it. Undef when one raised.
  #: (value, word, ptr, ptr, word, bool) -> value
  def zr_method_copy(klass, mid, e, meta, vis, found)
    told = Machine.roots(TOLD)
    r = zr_method_copy_put(klass, mid, e, meta, vis, found, told)
    return r if r == QUNDEF
    zr_method_told(klass, mid, told)
  end

  # The copy without its warnings, which are in `told` (zr_method_put). It
  # keeps the name of the first definition and, when `zr_find_method` just
  # found `e` (`found`), the ancestor list node where it was.
  #: (value, word, ptr, ptr, word, bool, ptr) -> value
  def zr_method_copy_put(klass, mid, e, meta, vis, found, told)
    orig = MEntry[e].orig
    from = MEntry[e].from
    if found && from == QNIL
      from = Task[zr_task()].found
      # A module's own ancestor list is not the receiver's: a node in it
      # stands for its module, which `super` finds again in the receiver's.
      if zr_type(klass) == T_MODULE && zr_cell_p(from, T_ICLASS)
        from = RClass[from].attached
      end
    end
    cover = MEntry[e].cover
    direct = MEntry[e].direct
    takes = MEntry[e].takes
    body = MEntry[e].body
    # A core alias has its own name in each copy (zr_alias). The label of a
    # program's method can go with its class, so a copy has none.
    label = MEntry[e].core != 0 ? MEntry[e].label : Machine.ptr(0)
    if !zr_program_started_p() || zr_loading_internal()
      vis = vis | ROW_CORE
    end
    r = zr_method_put(klass, mid, MEntry[e].fn, MEntry[e].arity, meta, MEntry[e].cref, vis | (MEntry[e].kind << ROW_KIND), told)
    return r if r == QUNDEF
    e = zr_find_method_at(zr_origin(klass), mid)
    MEntry[e].orig = orig
    MEntry[e].body = body
    MEntry[e].label = label
    MEntry[e].from = from
    # An alias or a visibility copy of a def with a direct entry keeps it.
    MEntry[e].direct = direct
    MEntry[e].takes = takes
    zr_write_barrier(klass, from)
    # An alias counts for coverage where its original counts, as
    # rb_resolve_me_location does for the :call event.
    MEntry[e].cover = cover
    r
  end

  # `private`, `public`, `protected` and `module_function` in a class
  # body. With no names, they set the visibility of later defs through
  # the cref of the code that calls. With names, they change those
  # methods on `klass`. A call with no Ruby code around it
  # (`Thread.new(&C.method(:private))`) has no later defs to change: it
  # returns nil, where ruby crashes.
  #: (value, word, ptr, word, word) -> value
  def zr_set_visibility(klass, argc, argv, vis, modfn)
    if argc == 0
      up = Frame[Task[zr_task()].top].prev
      # scope_visibility_check: a method body has no later defs for this.
      if up != 0 && FrameMeta[Frame[up].meta].kind == KIND_DEF && zr_warn_bare_visibility(vis, modfn) == QUNDEF
        return Machine.value(QUNDEF)
      end
      up = zr_frame_written(up)
      cref = up == 0 ? Machine.value(QNIL) : Frame[up].cref
      if cref == QNIL
        return Machine.value(QNIL)
      end
      if modfn != 0
        RCref[cref].modfn = 1
      else
        RCref[cref].vis = vis
        RCref[cref].modfn = 0
      end
      return Machine.value(QNIL)
    end
    r = zr_set_method_visibility(klass, argc, argv, vis)
    return r if r == QUNDEF
    # rb_mod_modfunc copies the methods after all of them are private.
    slot = Machine.slot(8)
    i = 0
    while modfn != 0 && i < argc
      r = zr_name_id(Machine.value(Machine.load64(argv + (i * 8), 0)), slot)
      return r if r == QUNDEF
      r = zr_module_function_copy(klass, Machine.load64(slot, 0))
      return r if r == QUNDEF
      i += 1
    end
    if argc == 1
      return Machine.value(Machine.load64(argv, 0))
    end
    zr_ary_of(argc, argv)
  end

  # Warns that `private` (or the call that `vis` and `modfn` name)
  # without arguments in a method changes nothing that follows.
  #: (word, word) -> value
  def zr_warn_bare_visibility(vis, modfn)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("calling "), 8)
    if modfn != 0
      zr_buf_push(b, Machine.bytes("module_function"), 15)
    elsif vis == VIS_PRIVATE
      zr_buf_push(b, Machine.bytes("private"), 7)
    elsif vis == VIS_PROTECTED
      zr_buf_push(b, Machine.bytes("protected"), 9)
    else
      zr_buf_push(b, Machine.bytes("public"), 6)
    end
    zr_buf_push(b, Machine.bytes(" without arguments inside a method may not have the intended effect"), 67)
    r = zr_warn_here(Buf[b].ptr, Buf[b].len)
    zr_buf_free(b)
    r
  end

  # Gives each method that `argv` names, or that the one Array there
  # names, the visibility `vis` on `klass` (set_method_visibility).
  #: (value, word, ptr, word) -> value
  def zr_set_method_visibility(klass, argc, argv, vis)
    r = zr_class_modify_check(klass)
    names = argc == 1 && r != QUNDEF ? zr_check_ary(Machine.value(Machine.load64(argv, 0))) : r
    return names if names == QUNDEF
    listed = argc == 1 && names != QNIL
    slot = Machine.slot(8)
    i = 0
    # The conversion of a name can change the Array.
    while i < (listed ? RArray[names].len : argc)
      name = listed ? zr_ary_at(names, i) : Machine.value(Machine.load64(argv + (i * 8), 0))
      r = zr_name_id(name, slot)
      return r if r == QUNDEF
      r = zr_export_method(klass, Machine.load64(slot, 0), vis)
      return r if r == QUNDEF
      i += 1
    end
    Machine.value(QNIL)
  end

  # The method `mid` that a visibility call on `klass` finds, or 0.
  # rb_export_method searches from the origin, so a prepended module's
  # method of the name is not the one that changes.
  #: (value, word) -> ptr
  def zr_find_exported(klass, mid)
    e = zr_find_named(zr_origin(klass), mid)
    module_p = zr_type(klass) == T_MODULE
    # A refinement's superclass is the class it refines, so `public :m`
    # in `refine C` finds C#m, as it does in CRuby.
    if e == 0 && module_p && ClassExt[RClass[klass].ext].refined != QNIL
      e = zr_find_named(ClassExt[RClass[klass].ext].refined, mid)
    end
    # A module looks in Object too: `module Kernel; public :m; end` for an
    # m that Object defines.
    e == 0 && module_p ? zr_find_named(zr_global(G_OBJECT), mid) : e
  end

  # Gives the method `mid` the visibility `vis` on `klass`
  # (rb_export_method). A method of an ancestor that has the visibility
  # stays where it is; one that does not gets a copy here.
  #: (value, word, word) -> value
  def zr_export_method(klass, mid, vis)
    e = zr_find_exported(klass, mid)
    if e != 0 && MEntry[e].vis != vis && zr_operator_core_p(klass, mid, e)
      r = zr_warn_operator(klass, mid)
      return r if r == QUNDEF
      # The program's `Warning.warn` can have changed the class.
      e = zr_find_exported(klass, mid)
    end
    if e == 0
      # With the name and the receiver, which did_you_mean reads.
      return zr_undefined_method(klass, mid, VIS_PUBLIC)
    end
    if MEntry[e].vis == vis
      return Machine.value(QNIL)
    end
    # A new entry is a definition, so it calls the hook. A change to an
    # entry that this class has calls none.
    if zr_find_method_at(zr_origin(klass), mid) != e
      return zr_vis_copy_make(klass, mid, e, vis)
    end
    MEntry[e].vis = vis
    zr_methods_changed()
    zr_gates_recheck(mid)
    Machine.value(QNIL)
  end

  # A copy on `klass` of an ancestor's method, the entry `e` that
  # zr_find_method just found, with the visibility `vis` (G_VIS_COPIES).
  #: (value, word, ptr, word) -> value
  def zr_vis_copy_make(klass, mid, e, vis)
    klass = zr_origin(klass)
    r = zr_method_copy(klass, mid, e, MEntry[e].meta, vis, true)
    return r if r == QUNDEF
    copies = zr_global_list(G_VIS_COPIES)
    zr_ary_push(copies, klass)
    zr_ary_push(copies, zr_sym(mid))
    zr_vis_copies_resolve(mid)
    zr_method_added(klass, mid)
  end

  # `module_function :m`: the method again as a public singleton method.
  # Where the module's own entry is a visibility copy, the method is the
  # one that a search above the module finds. With nothing above it, ruby
  # copies the ZSUPER entry itself, whose call goes on to the singleton
  # class's ancestors.
  #: (value, word) -> value
  def zr_module_function_copy(klass, mid)
    single = zr_singleton_class(klass)
    m = klass
    while !zr_special_p(m)
      e = zr_find_named(m, mid)
      if e == 0
        e = zr_find_named(zr_global(G_OBJECT), mid)
      end
      if e == 0
        return zr_undefined_method(klass, mid, VIS_PUBLIC)
      end
      holder = Task[zr_task()].found
      # An include node of a module stands for the module.
      owner = zr_type(holder) == T_ICLASS ? RClass[holder].attached : holder
      if MEntry[e].from == QNIL || !zr_vis_copy_p(owner, mid)
        r = zr_method_copy(single, mid, e, zr_meta_owned(MEntry[e].meta, single), VIS_PUBLIC, false)
        return r if r == QUNDEF
        # The program's Warning.warn can have removed it.
        copy = zr_find_method_at(zr_origin(single), mid)
        if copy != 0
          MEntry[copy].label = zr_meta_owned(MEntry[copy].label, single)
        end
        return zr_method_added(single, mid)
      end
      m = RClass[m].superclass
    end
    e = zr_find_named(RClass[zr_origin(single)].superclass, mid)
    e == 0 ? zr_undefined_method(klass, mid, VIS_PUBLIC) : zr_vis_copy_make(single, mid, e, VIS_PUBLIC)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_private(recv, argc, argv, cref, blk)
    zr_set_visibility(recv, argc, argv, VIS_PRIVATE, 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_public(recv, argc, argv, cref, blk)
    zr_set_visibility(recv, argc, argv, VIS_PUBLIC, 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_protected(recv, argc, argv, cref, blk)
    zr_set_visibility(recv, argc, argv, VIS_PROTECTED, 0)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_module_function(recv, argc, argv, cref, blk)
    # rb_mod_modfunc: a Class that this method was bound to refuses.
    if zr_type(recv) != T_MODULE
      return zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("module_function must be called for modules"), 42)
    end
    zr_set_visibility(recv, argc, argv, VIS_PRIVATE, 1)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_private_class_method(recv, argc, argv, cref, blk)
    zr_class_method_visibility(recv, argc, argv, VIS_PRIVATE, Machine.id(:private_class_method))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_public_class_method(recv, argc, argv, cref, blk)
    zr_class_method_visibility(recv, argc, argv, VIS_PUBLIC, Machine.id(:public_class_method))
  end

  # The method `name` returns the receiver, whatever it was given. With no
  # argument, it only warns.
  #: (value, word, ptr, word, word) -> value
  def zr_class_method_visibility(recv, argc, argv, vis, name)
    single = zr_singleton_class(recv)
    r = argc == 0 ? zr_class_modify_check(single) : zr_set_method_visibility(single, argc, argv, vis)
    if argc == 0 && r != QUNDEF
      r = zr_warn_no_argument(name)
    end
    r == QUNDEF ? r : recv
  end

  # Whether `e` is a helper that the core library keeps for itself (a def
  # marked `Primitive.attr! :hidden`), where CRuby has no method. No list
  # shows it, and `respond_to?` and `method_defined?` return false. A
  # method from `define_method` has its caller's meta, so only a compiled
  # def or a builtin counts. So does a method that the eval support defined
  # on a class of the program, except to the eval support itself.
  #: (ptr) -> bool
  def zr_entry_hidden_p(e)
    if MEntry[e].concealed != 0 && !zr_hidden_now()
      return true
    end
    zr_core_helper_p(e)
  end

  # Whether `e` is a def marked `Primitive.attr! :hidden`.
  #: (ptr) -> bool
  def zr_core_helper_p(e)
    (MEntry[e].kind == KIND_DEF || MEntry[e].kind == KIND_BUILTIN) && MEntry[e].meta != 0 && FrameMeta[MEntry[e].meta].kind == KIND_HIDDEN
  end

  # Adds the names in one level's table to `out`, filtered by `vis` (a
  # visibility, or -1 for all except private). A name found at an earlier
  # level is in `seen` and was decided there, also an undef. A helper of
  # the core library decides nothing: a lookup passes it by.
  #: (value, value, value, word) -> void
  def zr_level_method_names(level, out, seen, vis)
    ext = RClass[level].ext
    i = 0
    while i < ClassExt[ext].mlen
      e = ClassExt[ext].mtab + (i * MEntry.size)
      name = zr_sym(MEntry[e].mid)
      if !zr_core_helper_p(e) && zr_ary_index_of(seen, name) < 0
        zr_ary_push(seen, name)
        e = zr_find_method_at(level, MEntry[e].mid)
        if MEntry[e].kind != KIND_UNDEF && !zr_entry_hidden_p(e) && (vis < 0 ? MEntry[e].vis != VIS_PRIVATE : MEntry[e].vis == vis)
          zr_ary_push(out, name)
        end
      end
      i += 1
    end
  end

  # `undefined_instance_methods`: the names that this module's own table
  # undefines, where a call stops at the module.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_undefined_instance_methods(recv, argc, argv, cref, blk)
    ext = RClass[zr_origin(recv)].ext
    out = zr_ary_new(4)
    i = 0
    while i < ClassExt[ext].mlen
      e = ClassExt[ext].mtab + (i * MEntry.size)
      if MEntry[e].kind == KIND_UNDEF && zr_ary_index_of(out, zr_sym(MEntry[e].mid)) < 0
        zr_ary_push(out, zr_sym(MEntry[e].mid))
      end
      i += 1
    end
    out
  end

  # `instance_methods` and the three by visibility, on a module (`all`
  # includes the ancestors) or, for `methods` on an object, on its
  # ancestor list: the singleton class and its extended modules come first.
  #: (value, word, word, bool) -> value
  def zr_method_names(klass, all, vis, object)
    out = zr_ary_new(8)
    seen = zr_ary_new(8)
    k = all == 0 ? zr_origin(klass) : klass
    if object
      while k != QNIL && (zr_singleton_p(k) || zr_type(k) == T_ICLASS)
        zr_level_method_names(k, out, seen, vis)
        k = RClass[k].superclass
      end
      # class_instance_method_list: the object's class keeps its own
      # methods in its origin when a module is prepended to it.
      if all == 0 && k != QNIL
        k = zr_origin(k)
      end
    end
    while k != QNIL
      zr_level_method_names(k, out, seen, vis)
      if all == 0
        k = Machine.value(QNIL)
      else
        k = zr_refinement_next(k)
      end
    end
    out
  end

  # zr_method_names, with `all` from the arguments of the method that asks.
  #: (value, word, ptr, word, bool) -> value
  def zr_method_names_asked(klass, argc, argv, vis, object)
    all = zr_flag_operand(argc, argv)
    if all < 0
      return Machine.value(QUNDEF)
    end
    zr_method_names(klass, all, vis, object)
  end

  # The one argument that a reflection method can take (`methods(all = true)`,
  # `constants(inherit = true)`): 0 for false and nil, else 1. -1 with an
  # ArgumentError pending when there is more than one.
  #: (word, ptr) -> word
  def zr_flag_operand(argc, argv)
    if argc == 0
      return 1
    end
    if argc > 1
      zr_wrong_arity_range(argc, 0, 1)
      return 0 - 1
    end
    flag = Machine.value(Machine.load64(argv, 0))
    flag == QFALSE || flag == QNIL ? 0 : 1
  end

  # The next class of a method search from `k`: its superclass, or after a
  # refinement's own chain, the class it refines, as CRuby's refinement
  # reaches its refined class (`alias`, `instance_methods`).
  #: (value) -> value
  def zr_refinement_next(k)
    up = RClass[k].superclass
    if up == QNIL && zr_type(k) == T_MODULE && ClassExt[RClass[k].ext].refined != QNIL
      return ClassExt[RClass[k].ext].refined
    end
    up
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_instance_methods(recv, argc, argv, cref, blk)
    zr_method_names_asked(recv, argc, argv, 0 - 1, false)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_public_instance_methods(recv, argc, argv, cref, blk)
    zr_method_names_asked(recv, argc, argv, VIS_PUBLIC, false)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_private_instance_methods(recv, argc, argv, cref, blk)
    zr_method_names_asked(recv, argc, argv, VIS_PRIVATE, false)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_mod_protected_instance_methods(recv, argc, argv, cref, blk)
    zr_method_names_asked(recv, argc, argv, VIS_PROTECTED, false)
  end

  #: (value, word, ptr, word) -> void
  def zr_builtin(klass, mid, fn, arity)
    zr_define_method(klass, mid, fn, arity, KIND_BUILTIN, 0, Machine.value(QNIL))
  end

  # `rb_f_notimplement`: the entry for a call that this platform does not
  # have. It is listed, reflects as taking no arguments, and `respond_to?`
  # returns false. A call raises NotImplementedError with the function name.
  #: (value, word, ptr, value, value) -> value
  def zr_f_notimplement(recv, argc, argv, cref, blk)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_sym(b, zr_frame_mid(Task[zr_task()].top))
    zr_buf_push(b, Machine.bytes("() function is unimplemented on this machine"), 44)
    zr_raise_buf(zr_core_class(Machine.id(:NotImplementedError)), b)
  end

  # The core's way to give `klass` such an entry under `name`, a Symbol.
  #: (value, value) -> value
  def zr_define_notimplement(klass, name)
    zr_builtin(klass, zr_sym2id(name), Machine.addr(:zr_f_notimplement), 0 - 1)
    Machine.value(QNIL)
  end

  # A private builtin, as Kernel's `puts` and `raise` are.
  #: (value, word, ptr, word) -> void
  def zr_builtin_private(klass, mid, fn, arity)
    zr_builtin(klass, mid, fn, arity)
    MEntry[zr_find_method_at(zr_origin(klass), mid)].vis = VIS_PRIVATE
    zr_methods_changed()
  end

  # A private builtin that the core library keeps for itself, as for a def
  # marked `Primitive.attr! :hidden`: no list shows it and no backtrace has
  # a frame for it.
  #: (value, word, ptr, word) -> void
  def zr_builtin_hidden(klass, mid, fn, arity)
    zr_builtin_private(klass, mid, fn, arity)
    FrameMeta[MEntry[zr_find_method_at(zr_origin(klass), mid)].meta].kind = KIND_HIDDEN
  end

  # Makes the method `mid` on `klass` visible. The eval support defined it,
  # and now the program required the file that defines it.
  #: (value, word) -> void
  def zr_method_reveal(klass, mid)
    e = zr_find_method_at(klass, mid)
    if e != 0 && MEntry[e].concealed != 0
      MEntry[e].concealed = 0
      zr_methods_changed()
    end
  end

  # The entry for `mid` on `klass` only, or 0; the last definition wins.
  # A method table of this length or more has a hash index of its names.
  # The index is built at the first lookup that needs it and dropped when
  # an entry is removed (const.rb does the same for constants). Kernel's
  # and Object's tables have hundreds of entries, and each ancestor walk
  # passes them. A shorter table is scanned. A name has one entry (a
  # redefinition uses its existing entry), so a bin contains that entry's
  # number plus one, or zero when empty.
  METHOD_INDEX_MIN = 16

  #: (ptr) -> void
  def zr_method_index_drop(ext)
    if ClassExt[ext].midx != 0
      zr_xfree(ClassExt[ext].midx)
      ClassExt[ext].midx = 0
    end
  end

  #: (ptr, word) -> void
  def zr_method_index_put(ext, row)
    mask = ClassExt[ext].mbins - 1
    h = Machine.mul_wrap(MEntry[ClassExt[ext].mtab + (row * MEntry.size)].mid, 2654435761) & mask
    while Machine.load64(ClassExt[ext].midx + (h * 8), 0) != 0
      h = (h + 1) & mask
    end
    Machine.store64(ClassExt[ext].midx + (h * 8), 0, row + 1)
  end

  # Puts each entry into a new index with at least four bins per entry.
  #: (ptr) -> void
  def zr_method_index_build(ext)
    zr_method_index_drop(ext)
    n = ClassExt[ext].mlen
    bins = 64
    while bins < n * 4
      bins = bins * 2
    end
    ClassExt[ext].midx = zr_xmalloc(bins * 8)
    Libc.memset(ClassExt[ext].midx, Machine.i32(0), bins * 8)
    ClassExt[ext].mbins = bins
    i = 0
    while i < n
      zr_method_index_put(ext, i)
      i += 1
    end
  end

  # Adds a new last entry to the index while the bins stay under half full.
  # Else it drops the index, and the next lookup builds a larger one.
  #: (ptr, word) -> void
  def zr_method_index_add(ext, row)
    if ClassExt[ext].midx == 0
      return
    end
    if (row + 1) * 2 > ClassExt[ext].mbins
      zr_method_index_drop(ext)
      return
    end
    zr_method_index_put(ext, row)
  end

  # The entry number of `mid` in the table plus one, or 0.
  #: (ptr, word) -> word
  def zr_method_index_find(ext, mid)
    if ClassExt[ext].midx == 0
      zr_method_index_build(ext)
    end
    mask = ClassExt[ext].mbins - 1
    h = Machine.mul_wrap(mid, 2654435761) & mask
    slot = Machine.load64(ClassExt[ext].midx + (h * 8), 0)
    while slot != 0
      if MEntry[ClassExt[ext].mtab + ((slot - 1) * MEntry.size)].mid == mid
        return slot
      end
      h = (h + 1) & mask
      slot = Machine.load64(ClassExt[ext].midx + (h * 8), 0)
    end
    0
  end

  #: (value, word) -> ptr
  def zr_find_method_at(klass, mid)
    ext = RClass[klass].ext
    n = ClassExt[ext].mlen
    tab = ClassExt[ext].mtab
    if n >= METHOD_INDEX_MIN
      slot = zr_method_index_find(ext, mid)
      return slot == 0 ? 0 : tab + ((slot - 1) * MEntry.size)
    end
    i = n - 1
    while i >= 0
      e = tab + (i * MEntry.size)
      if MEntry[e].mid == mid
        return e
      end
      i -= 1
    end
    0
  end

  # The result of an ancestor walk for one (class, name): the entry, the
  # ancestor list node that contained it, and the method stamp at that
  # time. `refine` is the activation list of the lookup (Task.refine), or
  # nil. A refined lookup has a separate entry, and never serves a plain
  # lookup. A `using` and a refinement's definition change the stamp.
  class MCache < Layout
    attr_accessor :klass #: value
    attr_accessor :mid #: word
    attr_accessor :entry #: ptr
    attr_accessor :found #: value
    attr_accessor :stamp #: word
    attr_accessor :refine #: value
  end

  MCACHE_ROWS = 2048
  # `ZR_MCACHE=0` does a walk for each send. `ZR_MCACHE=verify` gets both
  # results and stops if they differ, which finds a change to a method
  # table or an ancestor list that changes the stamp too late. Both also
  # apply to the call-site cache entries (cache.rb).
  MCACHE_OFF = 1
  MCACHE_VERIFY = 2

  #: () -> void
  def zr_mcache_init
    v = Libc.getenv(Machine.bytes("ZR_MCACHE\0"))
    if v != 0
      first = Machine.u8(Machine.load8(v, 0))
      if first == 48
        Machine.store64(Machine.static(:mcache_mode, 8), 0, MCACHE_OFF)
      elsif first == 118
        Machine.store64(Machine.static(:mcache_mode, 8), 0, MCACHE_VERIFY)
      end
    end
    # In both modes, a site's own check of its cache entry never hits: each
    # send goes through the kernel, which fills no entry or verifies each hit.
    if Machine.load64(Machine.static(:mcache_mode, 8), 0) != 0
      Machine.store64(Machine.static(:site_stamp, 8), 0, 0 - 1)
    end
  end

  # Changes the method stamp, and empties the call caches. Called for a
  # definition, an alias, an undef, a visibility change, a module inserted
  # into an ancestor list, a class whose superclass is set, and a
  # collection (a swept class's address can go to a new class, and a cache
  # entry identifies classes by address). A constant lookup walks the same
  # ancestor lists, so the constant stamp changes too.
  #: () -> void
  def zr_methods_changed
    s = Machine.static(:mcache_stamp, 8)
    stamp = Machine.load64(s, 0) + 1
    Machine.store64(s, 0, stamp)
    zr_cells_clear()
    if Machine.load64(Machine.static(:mcache_mode, 8), 0) == 0 && !zr_imports_running_p()
      Machine.store64(Machine.static(:site_stamp, 8), 0, stamp)
    end
    zr_consts_changed()
  end

  # Whether a lookup passes the entry `e` by: a helper of the core library
  # (zr_core_helper_p) is no method in ruby, so a call of its name goes on
  # to a method above it, or to method_missing. The core library's own
  # sends find it (zr_core_answer, zr_internal_answer). Until the program
  # starts, all code is the core library's.
  #: (ptr) -> bool
  def zr_passed_by_p(e)
    zr_core_helper_p(e) && zr_program_started_p() && !zr_stand_in_p(MEntry[e].mid)
  end

  # Whether a hidden def named `mid` stands in for ruby's method of that
  # name, where CRuby has an allocator, a type's own flag or a C struct to
  # copy (Thread::Queue.allocate, Thread#freeze). A call reaches it, and
  # reflection shows ruby's method above it.
  #: (word) -> bool
  def zr_stand_in_p(mid)
    mid == Machine.id(:initialize) || mid == Machine.id(:new) || mid == Machine.id(:allocate) ||
      mid == Machine.id(:initialize_copy) || mid == Machine.id(:freeze) || mid == Machine.id(:frozen?)
  end

  # Whether the class of `recv` has such a stand-in for Kernel's method
  # `mid`, which a Method of Kernel's own passes over: a Thread's freeze.
  #: (value, word) -> bool
  def zr_stood_in_p(recv, mid)
    if zr_special_p(recv) || zr_type(recv) != T_OBJECT
      return false
    end
    e = zr_find_method(zr_class_of(recv), mid)
    e != 0 && zr_core_helper_p(e)
  end

  # The same lookup as the core library's own code sees the table, with
  # its helpers.
  #: (value, word) -> ptr
  def zr_search_own_method(klass, mid)
    while klass != QNIL
      e = zr_find_method_at(klass, mid)
      if e != 0
        if MEntry[e].kind == KIND_UNDEF
          return 0
        end
        Task[zr_task()].found = klass
        return e
      end
      klass = RClass[klass].superclass
    end
    0
  end

  # The method that a change of a method table names (`private :m`,
  # `alias`). An extension's Ruby part, while it loads, and eval support
  # name their helpers too.
  #: (value, word) -> ptr
  def zr_find_named(klass, mid)
    zr_loading_internal() || zr_hidden_now() ? zr_find_own_method(klass, mid) : zr_find_method(klass, mid)
  end

  # The entry for `mid` on `klass` or an ancestor, or 0. An undef found on
  # the way also gives 0.
  #: (value, word) -> ptr
  def zr_search_method(klass, mid)
    while klass != QNIL
      e = zr_find_method_at(klass, mid)
      if e != 0 && !zr_passed_by_p(e)
        if MEntry[e].kind == KIND_UNDEF
          return 0
        end
        # The frame of the call uses this as the class where it was defined.
        Task[zr_task()].found = klass
        return e
      end
      klass = RClass[klass].superclass
    end
    0
  end

  # The same result as a walk, from the cache while the cache has one.
  # Each send comes through here, so the statics are read where they are
  # used: a helper for each costs more than it saves.
  #: (value, word) -> ptr
  def zr_find_method(klass, mid)
    # A refinement in use is checked at its own position in the ancestor
    # list (zr_refined_search), and the result is kept under its activation
    # list. Thus a site that sees a hundred node classes under `using` (the
    # prism port's `node.reify`) probes as a plain site does.
    refine = Task[zr_task()].refine
    mode = Machine.load64(Machine.static(:mcache_mode, 8), 0)
    if mode == MCACHE_OFF
      return refine == QNIL ? zr_search_method(klass, mid) : zr_refined_search(klass, mid)
    end
    # A cell is CELL_MIN-aligned, so its low bits are always zero.
    h = ((Machine.word(klass) / CELL_MIN) ^ Machine.mul_wrap(mid, 31) ^ (Machine.word(refine) / CELL_MIN)) & (MCACHE_ROWS - 1)
    row = Machine.static(:mcache, MCACHE_ROWS * MCache.size) + (h * MCache.size)
    stamp = Machine.load64(Machine.static(:mcache_stamp, 8), 0)
    if MCache[row].stamp == stamp && MCache[row].klass == klass && MCache[row].mid == mid && MCache[row].refine == refine
      e = MCache[row].entry
      if e != 0
        Task[zr_task()].found = MCache[row].found
      end
      if mode == MCACHE_VERIFY && e != (refine == QNIL ? zr_search_method(klass, mid) : zr_refined_search(klass, mid))
        zr_bug(Machine.bytes("the method cache answered what the chain does not\n"), 50)
      end
      return e
    end
    e = refine == QNIL ? zr_search_method(klass, mid) : zr_refined_search(klass, mid)
    MCache[row].klass = klass
    MCache[row].mid = mid
    MCache[row].entry = e
    MCache[row].found = e == 0 ? Machine.value(QNIL) : Task[zr_task()].found
    MCache[row].stamp = stamp
    MCache[row].refine = refine
    e
  end

  # Whether `recv`'s `mid` is still the core library's own entry, which
  # rb_method_basic_definition_p checks before the C code skips a call.
  #: (value, word) -> bool
  def zr_basic_method_p(recv, mid)
    e = zr_find_method(zr_class_of(recv), mid)
    e != 0 && MEntry[e].core != 0
  end

  # The same for the core: `Primitive.zr_basic_method_m(self, :each)`.
  #: (value, value) -> value
  def zr_basic_method_m(recv, name)
    zr_bool(zr_basic_method_p(recv, zr_sym2id(name)))
  end

  #: (value) -> value
  def zr_class_of(v)
    # A heap object first, with its class in its header: the low three bits
    # of a cell are clear and its address is above all special values. A
    # fixnum is odd, a flonum ends in 10, and a symbol in 1100.
    if (Machine.word(v) & 7) == 0 && Machine.word(v) > QUNDEF
      return RBasic[v].klass
    end
    zr_special_class(v)
  end

  # The class of a value that is no pointer to a cell.
  #: (value) -> value
  def zr_special_class(v)
    if zr_fixnum_p(v)
      zr_global(G_INTEGER)
    elsif v == QNIL
      zr_global(G_NIL)
    elsif v == QTRUE
      zr_global(G_TRUE)
    elsif v == QFALSE
      zr_global(G_FALSE)
    elsif zr_symbol_p(v)
      zr_global(G_SYMBOL)
    else
      zr_global(G_FLOAT)
    end
  end

  # Whether `klass` is `target`, inherits from it, or includes it.
  # `supers` is the classes in a class's ancestor list, the nearest last,
  # and `rank` is their count: `supers[d]` is the ancestor at depth `d`.
  # Thus a class `c` is an ancestor when its rank is at most `klass`'s and
  # `supers[rank(c) - 1]` is `c`: one step, where a walk takes one step per
  # ancestor. It is built at the first call from the ancestor list, without
  # proxies. An ancestor list that does not get to BasicObject (a class from
  # `Class.allocate`, not yet initialized) stays unbuilt, because its
  # superclass is not set yet. The rank is 0 for it.
  #: (value) -> word
  def zr_class_rank(klass)
    ext = RClass[klass].ext
    if ClassExt[ext].supers != 0
      return ClassExt[ext].rank
    end
    n = 0
    top = klass
    k = klass
    while k != QNIL
      if (RBasic[k].flags & T_MASK) == T_CLASS
        n += 1
        top = k
      end
      k = RClass[k].superclass
    end
    if top != zr_global(G_BASIC_OBJECT)
      return 0
    end
    s = zr_xmalloc(n * 8)
    i = n
    k = klass
    while k != QNIL
      if (RBasic[k].flags & T_MASK) == T_CLASS
        i -= 1
        Machine.store64(s + (i * 8), 0, Machine.word(k))
      end
      k = RClass[k].superclass
    end
    ClassExt[ext].supers = s
    ClassExt[ext].rank = n
    zr_class_ranked(klass)
    n
  end

  # Sets FL_RANKED on `klass` when its table contains Object and no box
  # has touched it (zr_box_bind clears the flag). With it, a site does a
  # type check with two ranks and one load, and a `nil?` with only the
  # flag. A BasicObject's class has neither.
  #: (value) -> void
  def zr_class_ranked(klass)
    ext = RClass[klass].ext
    o = zr_global(G_OBJECT)
    if o == QFALSE || ClassExt[ext].boxed != QNIL || ClassExt[ext].shadow != QNIL
      return
    end
    ro = zr_class_rank(o)
    if ro != 0 && ro <= ClassExt[ext].rank && Machine.value(Machine.load64(ClassExt[ext].supers + ((ro - 1) * 8), 0)) == o
      RBasic[klass].flags = RBasic[klass].flags | FL_RANKED
    end
  end

  # Whether `target` is in `klass`'s ancestor list. For two classes it
  # uses the superclass list, else a walk.
  #: (value, value) -> bool
  def zr_class_inherits(klass, target)
    if !zr_special_p(target) && !zr_special_p(klass) && (RBasic[target].flags & T_MASK) == T_CLASS && (RBasic[klass].flags & T_MASK) == T_CLASS
      r = zr_class_rank(target)
      n = zr_class_rank(klass)
      if r != 0 && n != 0
        return r <= n && Machine.value(Machine.load64(ClassExt[RClass[klass].ext].supers + ((r - 1) * 8), 0)) == target
      end
    end
    zr_chain_includes(klass, target)
  end

  #: (value, value) -> bool
  def zr_is_a(v, klass)
    k = zr_class_of(v)
    if ClassExt[RClass[k].ext].boxed != QNIL
      k = zr_box_view(k)
    end
    if k == klass || zr_class_inherits(k, klass)
      return true
    end
    # A box shadow is in place of the shared class, so the shadow responds
    # to what the shared class responds to.
    o = zr_box_origin(klass)
    o != QNIL && zr_class_inherits(k, o)
  end

  # Marks a method table's crefs, and the Procs of block-defined methods.
  #: (ptr) -> void
  def zr_mark_mtab(ext)
    zr_mark_entries(ClassExt[ext].mtab, ClassExt[ext].mlen)
    zr_mark_entries(ClassExt[ext].saved, ClassExt[ext].slen)
  end

  # Marks what `n` method entries from `tab` contain: a cref or a body,
  # the node that a copy came from, and a define_method body's own cref.
  #: (ptr, word) -> void
  def zr_mark_entries(tab, n)
    i = 0
    while i < n
      zr_mark_entry(tab + (i * MEntry.size))
      i += 1
    end
  end

  #: (ptr) -> void
  def zr_mark_entry(e)
    zr_mark(MEntry[e].cref)
    zr_mark(MEntry[e].from)
    # An entry that a copy put in another class names the first class's
    # meta, which goes with that class.
    meta = MEntry[e].meta
    if meta != 0
      zr_mark(FrameMeta[meta].owner)
    end
    label = MEntry[e].label
    if label != 0
      zr_mark(FrameMeta[label].owner)
    end
    if MEntry[e].kind == KIND_BMETHOD
      zr_mark(zr_bmethod_cref_kept(e))
    end
  end

  # Marks what a cell contains in addition to its class, by type, with the
  # common kinds first. A String, a Float or a bignum contains no Value, and
  # zr_mark_cell handles those without a queue.
  #: (value) -> void
  def zr_mark_children(v)
    flags = RBasic[v].flags
    t = flags & T_MASK
    if flags < 0
      # A plain object: the values in its cell.
      at = zr_obj_field(v, 0)
      last = zr_obj_field(v, zr_shape_len(flags))
      while at < last
        zr_mark(Machine.value(Machine.load64(at, 0)))
        at += 8
      end
    elsif t == T_ARRAY
      zr_mark_ary(v)
    elsif t == T_HASH
      zr_mark_hash(v)
    elsif t == T_STRING
      if zr_str_shared_p(v)
        zr_mark(SharedString[v].root)
      end
    elsif t == T_FLOAT || t == T_BIGNUM
      return
    elsif t == T_ICLASS
      # A refinement's proxy (zr_refinement_iclass) does not keep its node:
      # the node's class does while the program uses it, and the
      # refinement's table drops the proxy when the node goes.
      attached = RClass[v].attached
      if ClassExt[RClass[attached].ext].refined == QNIL || RClass[attached].origin == v
        zr_mark(RClass[v].superclass)
      end
      zr_mark(RClass[v].attached)
      if RClass[RClass[v].attached].origin == v
        zr_mark_mtab(RClass[v].ext)
      end
    elsif t == T_CLASS || t == T_MODULE
      zr_mark(RClass[v].name)
      zr_mark(RClass[v].superclass)
      zr_mark(RClass[v].attached)
      ext = RClass[v].ext
      zr_mark_mtab(ext)
      n = ClassExt[ext].clen
      i = 0
      while i < n
        zr_mark(CEntry[ClassExt[ext].ctab + (i * CEntry.size)].value)
        i += 1
      end
      zr_mark_ivtab(Machine.ptr(ClassExt[ext].iv))
      zr_mark_ivtab(Machine.ptr(ClassExt[ext].cv))
      zr_mark(ClassExt[ext].refined)
      zr_mark(ClassExt[ext].active)
      zr_mark(ClassExt[ext].boxed)
      zr_mark(ClassExt[ext].shadow)
      zr_mark(ClassExt[ext].autoloads)
    elsif t == T_EXCEPTION
      zr_mark(RException[v].message)
      zr_mark(RException[v].bt)
      zr_mark(RException[v].strs)
      if RException[v].cause != QUNDEF
        zr_mark(RException[v].cause)
      end
      zr_mark(RException[v].frames)
    elsif t == T_BACKTRACE
      zr_mark_backtrace(v)
    elsif t == T_CREF
      zr_mark(RCref[v].klass)
      zr_mark(RCref[v].lazy)
      zr_mark(RCref[v].next)
    elsif t == T_ENV
      zr_mark_env(v)
    elsif t == T_PROC
      zr_mark_proc(v)
    elsif t == T_METHOD
      zr_mark_method(v)
    elsif t == T_FIBER
      zr_mark_fiber(v)
    elsif t == T_REGEXP
      zr_mark_regexp(v)
    elsif t == T_MATCH
      zr_mark_match(v)
    elsif t == T_DATA
      zr_mark_data(v)
    elsif t == T_FILE
      zr_mark_rfile(v)
    end
  end

  # Frees what a cell owns outside the arena. The kinds that a sweep frees
  # in large numbers come first, each with one check. The others, and the
  # caches that a freed class or cref must clear, go to zr_release_other.
  #: (value) -> void
  def zr_release(v)
    t = RBasic[v].flags & T_MASK
    if t == T_STRING
      zr_str_buf_free(v)
    elsif t == T_ARRAY
      zr_ary_buf_free(v)
    elsif t == T_HASH
      if zr_hash_block_p(v)
        zr_sized_xfree(RHash[v].entries, zr_hash_block_bytes(RHash[v].cap))
      end
    elsif t == T_BIGNUM
      if (RBasic[v].flags & FL_EMBED) == 0
        zr_sized_xfree(RBignum[v].ptr, RBignum[v].len * 8)
      end
    else
      zr_release_other(v, t)
    end
  end

  #: (value, word) -> void
  def zr_release_other(v, t)
    if t == T_ICLASS || t == T_CLASS || t == T_MODULE
      # A freed class's address can go to another class, so a method cache
      # entry with it as key must not match the new class.
      zr_methods_changed()
    end
    if t == T_CREF
      # The same applies to a cref's address, and a constant cache entry
      # uses one as key.
      zr_consts_changed()
    end
    if t == T_ICLASS
      if RClass[RClass[v].attached].origin == v
        zr_meta_owners_drop(RClass[v].ext, v)
        zr_meta_copies_free(RClass[v].ext)
        if ClassExt[RClass[v].ext].mtab != 0
          zr_xfree(ClassExt[RClass[v].ext].mtab)
        end
        zr_free_retired(RClass[v].ext)
        zr_method_index_drop(RClass[v].ext)
        zr_xfree(RClass[v].ext)
      end
    elsif t == T_CLASS || t == T_MODULE
      ext = RClass[v].ext
      zr_meta_owners_drop(ext, v)
      zr_meta_copies_free(ext)
      if ClassExt[ext].mtab != 0
        zr_xfree(ClassExt[ext].mtab)
      end
      if ClassExt[ext].saved != 0
        zr_xfree(ClassExt[ext].saved)
      end
      zr_free_retired(ext)
      if ClassExt[ext].ctab != 0
        zr_xfree(ClassExt[ext].ctab)
      end
      if ClassExt[ext].supers != 0
        zr_xfree(ClassExt[ext].supers)
      end
      zr_method_index_drop(ext)
      zr_const_index_drop(ext)
      zr_release_ivtab(Machine.ptr(ClassExt[ext].iv))
      zr_release_ivtab(Machine.ptr(ClassExt[ext].cv))
      zr_xfree(ext)
    elsif t == T_BACKTRACE
      zr_xfree(RBacktrace[v].rows)
    elsif t == T_FIBER
      zr_release_fiber(v)
    elsif t == T_REGEXP
      zr_release_regexp(v)
    elsif t == T_ENV
      zr_sized_xfree(REnv[v].slots, REnv[v].nslots * 8)
    elsif t == T_DATA
      zr_release_data(v)
    elsif t == T_FILE
      zr_release_rfile(v)
    end
  end

  # The metas of the methods of the freed class `klass` (or origin) that
  # name it as their owner forget it: a profiler can keep such a meta as
  # a frame after the class goes (capi/profile.rb). A def site's own meta
  # keeps its first owner alive (zr_keep_meta_owner), so this changes the
  # copies that later classes, aliases and module functions got, and the
  # meta of a def on an object's singleton class.
  #: (ptr, value) -> void
  def zr_meta_owners_drop(ext, klass)
    i = 0
    while i < ClassExt[ext].mlen
      e = ClassExt[ext].mtab + (i * MEntry.size)
      if MEntry[e].meta != 0 && FrameMeta[MEntry[e].meta].owner == klass
        FrameMeta[MEntry[e].meta].owner = Machine.value(QNIL)
      end
      if MEntry[e].label != 0 && FrameMeta[MEntry[e].label].owner == klass
        FrameMeta[MEntry[e].label].owner = Machine.value(QNIL)
      end
      i += 1
    end
  end

  # `set_temporary_name`: a name that a later constant assignment
  # replaces; nil clears it. Returns whether the module had a permanent
  # name, which cannot change.
  #: (value, value) -> value
  def zr_mod_set_temporary_name(mod, name)
    owned = zr_class_owner_check(mod)
    return owned if owned == QUNDEF
    if RClass[mod].name != QNIL && (RBasic[mod].flags & FL_TEMP_NAME) == 0
      return Machine.value(QFALSE)
    end
    RClass[mod].name = name
    if name == QNIL
      RBasic[mod].flags = RBasic[mod].flags & (0 - (FL_TEMP_NAME + 1))
    else
      RBasic[mod].flags = RBasic[mod].flags | FL_TEMP_NAME
    end
    zr_rename_nested(mod, name)
    Machine.value(QTRUE)
  end

  # --- refinements -------------------------------------------------------

  G_REFINEMENT = 46
  # One activation entry for each `using` in the program. A call site
  # refers to the entry that applies to it.
  G_ACTIVATIONS = 47

  # The holder module that `refine` makes: a usual module that knows the
  # class it refines. Its activation list is `active`, which all
  # refinements of the same module share, as rb_mod_refine shares
  # activated_refinements. Thus a call in one refine block finds the
  # module's other refinements, also the later ones.
  #: (value, value) -> value
  def zr_refinement_new(klass, active)
    h = zr_class_alloc(T_MODULE, Machine.value(QNIL), zr_global(G_REFINEMENT))
    ext = RClass[h].ext
    ClassExt[ext].refined = klass
    zr_write_barrier(h, klass)
    zr_ary_push(active, h)
    ClassExt[ext].active = active
    zr_write_barrier(h, active)
    h
  end

  #: (value) -> value
  def zr_refined_class(h)
    ClassExt[RClass[h].ext].refined
  end

  # The current value of activation entry `id`. An entry whose `using` a
  # condition skipped contains the id of the entry before it, which is used
  # in its place. An entry that nothing has touched contains nil.
  #: (value, word) -> value
  def zr_activation_row(rows, id)
    if zr_special_p(rows) || id < 0 || id >= RArray[rows].len
      return Machine.value(QNIL)
    end
    row = zr_ary_at(rows, id)
    while zr_fixnum_p(row)
      from = zr_fix2long(row)
      row = Machine.value(QNIL)
      if from >= 0 && from < RArray[rows].len
        row = zr_ary_at(rows, from)
      end
    end
    row
  end

  # The activation list that a call site refers to, which each send under
  # it reads.
  #: (word) -> value
  def zr_activate(id)
    Task[zr_task()].refine = zr_activation_row(zr_global(G_ACTIVATIONS), id)
    Machine.value(QNIL)
  end

  # The toplevels where an eval ran `using`: a Hash of each one's scope
  # meta to the activation entry that the eval left (zr_using_toplevel_m).
  # It stays unset in a program that never does this.
  G_USING_TOPLEVEL = 74

  # The classes that a def site's own meta names as its owner: the first
  # class that ran the def. A compiled frame records that meta, and a
  # backtrace and `super` read its owner, so the class stays alive while
  # the program runs. A later class gets a copy of the meta in its
  # method entry (zr_define_method_as). The list grows by one class
  # for each def site at most.
  G_META_OWNERS = 75

  # `using` at the toplevel of an eval that runs in `binding`, a Binding
  # of a toplevel. Ruby's rb_mod_using gives that toplevel's
  # frame a copy of its cref with the refinement, so the frame's own code
  # from then on, and each later eval or Binding there, runs under it. zr
  # notes entry `id` for the toplevel's scope, and drops the method
  # caches, so each send there misses its cache and looks under the entry
  # (zr_using_toplevel_refine).
  #: (value, value) -> value
  def zr_using_toplevel_m(binding, id)
    scope = zr_backref_scope_meta(RProc[binding].meta)
    if scope == 0 || (FrameMeta[scope].kind != KIND_MAIN && FrameMeta[scope].kind != KIND_TOP)
      return Machine.value(QNIL)
    end
    zr_hash_store(zr_global_hash(G_USING_TOPLEVEL), zr_fix(scope), id)
    zr_methods_changed()
    Machine.value(QNIL)
  end

  # The later of `using`, an activation entry or nil, and the entry that
  # an eval's `using` left for the toplevel of `meta`.
  #: (value, ptr) -> value
  def zr_using_latest(using, meta)
    table = zr_global(G_USING_TOPLEVEL)
    if zr_special_p(table)
      return using
    end
    scope = zr_using_scope(meta)
    if scope == 0
      return using
    end
    left = zr_hash_lookup(table, zr_fix(scope))
    if left == QUNDEF || (using != QNIL && zr_fix2long(using) >= zr_fix2long(left))
      return using
    end
    left
  end

  # The toplevel whose cref the code of `meta` runs under: through its
  # blocks, evals and class bodies, but not a def, whose cref is the one
  # it was defined with (MEntry#using). 0 for none.
  #: (ptr) -> ptr
  def zr_using_scope(meta)
    while meta != 0
      kind = FrameMeta[meta].kind
      if kind == KIND_MAIN || kind == KIND_TOP
        return meta
      end
      if kind == KIND_DEF || kind == KIND_BUILTIN
        return 0
      end
      meta = FrameMeta[meta].parent
    end
    0
  end

  # The `using` entry plus one that a def of `meta` takes: the entry that
  # an eval's `using` left for the toplevel that runs the def, as the def
  # takes that toplevel's cref then. 0 for none.
  #: (ptr) -> word
  def zr_using_defined(meta)
    top = Task[zr_task()].top
    if zr_special_p(zr_global(G_USING_TOPLEVEL)) || FrameMeta[meta].kind != KIND_DEF || top == 0
      return 0
    end
    id = zr_using_latest(Machine.value(QNIL), Frame[top].meta)
    id == QNIL ? 0 : zr_fix2long(id) + 1
  end

  # The refinements of a send from the frame on top that misses its
  # cache, when an eval's `using` left an entry for the frame's toplevel,
  # or for a def that the toplevel defined after it. They apply to this
  # send only, which fills no cache entry (zr_dispatch). Returns whether
  # they apply.
  #: () -> bool
  def zr_using_toplevel_refine
    t = zr_task()
    top = Task[t].top
    if Task[t].refine != QNIL || top == 0
      return false
    end
    # The body of a refined Proc, or code that it wrote (Proc#refined).
    if zr_refined_running_p()
      list = zr_frame_refined_list(top)
      if list != QNIL
        Task[t].refine = list
        return true
      end
    end
    if zr_special_p(zr_global(G_USING_TOPLEVEL))
      return false
    end
    id = zr_using_latest(Machine.value(QNIL), Frame[top].meta)
    if id == QNIL
      id = zr_using_of_def(top)
    end
    if id == QNIL
      return false
    end
    Task[t].refine = zr_activation_row(zr_global(G_ACTIVATIONS), zr_fix2long(id))
    true
  end

  # The refinements of the refined Proc (Proc#refined) whose code
  # runs in frame `rec`: the Proc's own frame, a def that its body
  # defined (MEntry#using), or, for any other scope, the frame on the
  # stack of the scope that wrote it (a block yielded to, a class body).
  # nil for code that no refined Proc wrote.
  #: (ptr) -> value
  def zr_frame_refined_list(rec)
    while rec != 0
      meta = Frame[rec].meta
      if meta == 0
        return Machine.value(QNIL)
      end
      kind = FrameMeta[meta].kind
      if kind == KIND_DEF
        e = Frame[rec].entry
        if e == 0 || MEntry[e].using == 0
          return Machine.value(QNIL)
        end
        return zr_activation_row(zr_global(G_ACTIVATIONS), MEntry[e].using - 1)
      end
      p = Frame[rec].entry
      if kind == KIND_BLOCK && p != 0 && RProc[p].fn == Machine.addr(:zr_refined_block)
        return RProc[p].refined
      end
      parent = FrameMeta[meta].parent
      rec = Frame[rec].prev
      if parent == 0
        # A class body captures nothing, so its meta names no parent: the
        # frame that ran the `class` statement is the one under it.
        if kind != KIND_CLASS && kind != KIND_MODULE && kind != KIND_SCLASS
          return Machine.value(QNIL)
        end
      else
        while rec != 0 && Frame[rec].meta != parent
          rec = Frame[rec].prev
        end
      end
    end
    Machine.value(QNIL)
  end

  # Keeps `klass` alive as the owner of a def site's meta (G_META_OWNERS).
  #: (value) -> void
  def zr_keep_meta_owner(klass)
    # An object's singleton class would keep the object: its methods' frames
    # show the copy in their entry's label (zr_frame_label_meta).
    if zr_singleton_p(klass)
      attached = RClass[klass].attached
      if zr_special_p(attached) || (zr_type(attached) != T_CLASS && zr_type(attached) != T_MODULE)
        return
      end
    end
    zr_ary_push(zr_global_list(G_META_OWNERS), klass)
  end

  # The activation entry that holds the refinements `list`: one that has
  # the same refinements in the same order, else a new one at the end.
  # A def in a refined Proc's body takes one (MEntry#using).
  #: (value) -> word
  def zr_activation_find(list)
    rows = zr_global(G_ACTIVATIONS)
    n = zr_special_p(rows) ? 0 : RArray[rows].len
    i = 0
    while i < n
      row = zr_ary_at(rows, i)
      if zr_cell_p(row, T_ARRAY) && zr_same_elements_p(row, list)
        return i
      end
      i += 1
    end
    rows = zr_activation_rows(n)
    zr_ary_store(rows, n, list)
    n
  end

  # Whether two Arrays have the same objects in the same order.
  #: (value, value) -> bool
  def zr_same_elements_p(a, b)
    if RArray[a].len != RArray[b].len
      return false
    end
    i = 0
    while i < RArray[a].len
      if zr_ary_at(a, i) != zr_ary_at(b, i)
        return false
      end
      i += 1
    end
    true
  end

  # The entry that the def whose code runs in frame `rec`, in its own body
  # or in a block there, took when it was defined (MEntry#using), or nil.
  #: (ptr) -> value
  def zr_using_of_def(rec)
    scope = zr_backref_scope_meta(Frame[rec].meta)
    if scope == 0 || FrameMeta[scope].kind != KIND_DEF
      return Machine.value(QNIL)
    end
    while rec != 0 && (Frame[rec].meta == 0 || FrameMeta[Frame[rec].meta].kind != KIND_DEF || FrameMeta[Frame[rec].meta].locals != FrameMeta[scope].locals)
      rec = Frame[rec].prev
    end
    if rec == 0 || Frame[rec].entry == 0 || MEntry[Frame[rec].entry].using == 0
      return Machine.value(QNIL)
    end
    zr_fix(MEntry[Frame[rec].entry].using - 1)
  end

  # In a `refine` block, the refinement that it defines is in use, so a
  # sibling method is available by its bare name. The refinements in use
  # where `refine` was called come after it, as CRuby searches each cref
  # out from the block's.
  #: (ptr) -> value
  def zr_activate_owner(rec)
    meta = zr_method_meta_of(rec)
    holder = Machine.value(QNIL)
    if meta != 0
      owner = FrameMeta[meta].owner
      if !zr_special_p(owner) && (zr_type(owner) == T_MODULE || zr_type(owner) == T_CLASS) && ClassExt[RClass[owner].ext].active != QNIL
        holder = owner
      end
    end
    # The refine block's own code, outside any method: the refinement it
    # defines is its cref.
    cref = Frame[rec].cref
    if holder == QNIL && cref != QNIL && RCref[cref].lazy == QNIL
      k = RCref[cref].klass
      if !zr_special_p(k) && (zr_type(k) == T_MODULE || zr_type(k) == T_CLASS)
        holder = k
      end
    end
    list = Machine.value(QNIL)
    if holder != QNIL
      list = zr_holder_activation(holder)
    end
    Task[zr_task()].refine = list
    Machine.value(QNIL)
  end

  # The refinements in use in a `refine` block of `holder`: the ones that
  # its module defines, after the ones in use where `refine` was called.
  #: (value) -> value
  def zr_holder_activation(holder)
    list = ClassExt[RClass[holder].ext].active
    outer = zr_ivar_get(holder, Machine.id(:__outer__))
    if list != QNIL && zr_cell_p(outer, T_ARRAY)
      both = zr_ary_hidden_new(RArray[outer].len + RArray[list].len)
      zr_ary_splat(both, outer)
      zr_ary_splat(both, list)
      list = both
    end
    list
  end

  # The refinements in use where the method of entry `e` was written: in a
  # `refine` block, those of the block; else the entry in force where the
  # def or block is written (FrameMeta#using), or the one that an eval's
  # toplevel left for it (MEntry#using); else none.
  #: (ptr) -> value
  def zr_entry_activation(e)
    meta = zr_method_meta(e)
    if meta != 0
      # A `using` in a `refine` block gives the defs after it an entry.
      if FrameMeta[meta].using != 0
        return zr_activation_row(zr_global(G_ACTIVATIONS), FrameMeta[meta].using - 1)
      end
      owner = FrameMeta[meta].owner
      if !zr_special_p(owner) && (zr_type(owner) == T_MODULE || zr_type(owner) == T_CLASS) && ClassExt[RClass[owner].ext].active != QNIL
        return zr_holder_activation(owner)
      end
    end
    if MEntry[e].using != 0
      return zr_activation_row(zr_global(G_ACTIVATIONS), MEntry[e].using - 1)
    end
    Machine.value(QNIL)
  end

  # `Module#refine`: a builtin, so it reads the refinements that its
  # call's site uses before a ruby frame clears them. The core's
  # refine_under keeps them for the block.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_refine(recv, argc, argv, cref, blk)
    # refine writes the refinement tables into the receiver too.
    owned = zr_class_owner_check(recv)
    return owned if owned == QUNDEF
    target = Machine.value(Machine.load64(argv, 0))
    if !zr_special_p(target) && (zr_type(target) == T_CLASS || zr_type(target) == T_MODULE)
      owned = zr_class_owner_check(target)
      return owned if owned == QUNDEF
    end
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(Task[zr_task()].refine))
    Machine.store64(args, 8, Machine.load64(argv, 0))
    zr_core_send_blk(recv, Machine.id(:refine_under), 2, args, blk)
  end

  # The table of activation entries, long enough to contain entry `id`.
  #: (word) -> value
  def zr_activation_rows(id)
    rows = zr_global_list(G_ACTIVATIONS)
    while RArray[rows].len <= id
      zr_ary_push(rows, Machine.value(QNIL))
    end
    rows
  end

  # Reserves each entry that the program was compiled with, before its
  # first line. Else an entry is made where its `using` runs, and one under
  # a condition that is never true is never made. Then the table alone
  # does not give the program's entry count, and a compile at run time
  # could reuse an entry number that the program already has.
  #: (word) -> value
  def zr_activations_reserve(count)
    if count > 0
      zr_activation_rows(count - 1)
    end
    Machine.value(QNIL)
  end

  # The same, plus the count of reserved entries, for the compiler that a
  # program carries (eval support): it numbers a snippet's entries after them, then reserves
  # them.
  #: (value) -> value
  def zr_activations_reserve_m(count)
    zr_activations_reserve(zr_fix2long(count))
  end

  #: () -> value
  def zr_activations_count
    rows = zr_global(G_ACTIVATIONS)
    zr_fix(zr_special_p(rows) ? 0 : RArray[rows].len)
  end

  # A `using` under a condition can never run. Until it runs, its entry
  # refers to entry `from`, with the value that entry has when a call reads
  # it. An entry that a `using` already filled keeps its own value.
  #: (word, word) -> value
  def zr_using_default(id, from)
    rows = zr_activation_rows(id)
    if zr_ary_at(rows, id) == QNIL
      zr_ary_store(rows, id, zr_fix(from))
    end
    Machine.value(QNIL)
  end

  # `using mod` at entry `id`: the entries in `from` now, then each holder
  # that `mod` refines. `from` is -1 when nothing was in use.
  #: (word, value, word) -> value
  def zr_using_activate(id, mod, from)
    # The refinements of a refined Proc are fixed when it is made
    # (CREF_REFINED_PROC).
    if zr_refined_running_p() && zr_frame_refined_list(Task[zr_task()].top) != QNIL
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("Module#using is not permitted in a proc with refinements"), 56)
    end
    rows = zr_activation_rows(id)
    list = zr_ary_hidden_new(4)
    prior = zr_activation_row(rows, from)
    if prior != QNIL
      zr_ary_splat(list, prior)
    end
    r = zr_using_holders(list, mod)
    return r if r == QUNDEF
    zr_ary_store(rows, id, list)
    # A site under this entry can have cache entries filled under the entry
    # that it replaces (SEND_USING).
    zr_methods_changed()
    Machine.value(QNIL)
  end

  # Appends each holder that `mod` and the modules it includes refine to
  # `list`, an included module's first, as using_module_recursive walks
  # the ancestors. `Module#refinements` returns them, so a module written
  # in Ruby also works.
  #: (value, value) -> value
  def zr_using_holders(list, mod)
    if !zr_cell_p(mod, T_MODULE)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
      zr_buf_class_of(b, mod)
      zr_buf_push(b, Machine.bytes(" (expected Module)"), 18)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    ancestors = zr_core_send(mod, Machine.id(:ancestors), 0, 0)
    return ancestors if ancestors == QUNDEF
    i = RArray[ancestors].len - 1
    while i >= 0
      found = zr_core_send(zr_ary_at(ancestors, i), Machine.id(:refinements), 0, 0)
      return found if found == QUNDEF
      zr_ary_splat(list, found)
      i -= 1
    end
    list
  end

  # The class that an activation entry's element refines, or nil for
  # anything else in the entry. The entry is filled from
  # `Module#refinements`, which is Ruby, and a program can return any value
  # from it.
  #: (value) -> value
  def zr_refined_target(h)
    if !zr_cell_p(h, T_MODULE)
      return Machine.value(QNIL)
    end
    ClassExt[RClass[h].ext].refined
  end

  # Whether a holder for `target` comes before `stop` in the entry.
  #: (value, value, word) -> bool
  def zr_refined_target_seen_p(list, target, stop)
    i = 0
    while i < stop
      if zr_refined_target(zr_ary_at(list, i)) == target
        return true
      end
      i += 1
    end
    false
  end

  # `Module.used_refinements`: each refinement in force at the caller, in
  # CRuby's order. CRuby's table has the refined class as key and the head
  # of that class's list as value. Thus its result is the refined classes
  # in the order that a `using` first found them and, for each, the newest
  # refinement first. The activation entry is one flat list in `using`
  # order, so one walk for each distinct target gives both orders.
  #
  # This is a builtin because a compiled Ruby frame starts with no
  # refinements in use (they belong to the call site, not to the method it
  # called). A builtin's frame keeps the entry that the site filled.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_used_refinements(recv, argc, argv, cref, blk)
    out = zr_ary_new(4)
    list = Task[zr_task()].refine
    if !zr_cell_p(list, T_ARRAY)
      return out
    end
    n = RArray[list].len
    i = 0
    while i < n
      target = zr_refined_target(zr_ary_at(list, i))
      if target != QNIL && !zr_refined_target_seen_p(list, target, i)
        k = n - 1
        while k >= 0
          h = zr_ary_at(list, k)
          if zr_refined_target(h) == target
            zr_ary_push(out, h)
          end
          k -= 1
        end
      end
      i += 1
    end
    out
  end

  # `Module.used_modules`: the module where each refinement in use was
  # written, in the same order and without duplicates. A module that
  # refines two classes is in two lists, and CRuby removes duplicates.
  #: (value, word, ptr, value, value) -> value
  def zr_mod_used_modules(recv, argc, argv, cref, blk)
    found = zr_mod_used_refinements(recv, argc, argv, cref, blk)
    out = zr_ary_new(4)
    i = 0
    while i < RArray[found].len
      origin = zr_ivar_get(zr_ary_at(found, i), Machine.id(:__origin__))
      if zr_ary_index_of(out, origin) < 0
        zr_ary_push(out, origin)
      end
      i += 1
    end
    out
  end

  # The lookup walk with refinements in use. At each node of the ancestor
  # list, a refinement of that node's class or module comes before the
  # node's own table. Thus a subclass's own method still wins over a
  # refinement of its ancestor, as CRuby resolves a refined entry where the
  # refined class is.
  #: (value, word) -> ptr
  def zr_refined_search(klass, mid)
    k = klass
    while k != QNIL
      e = zr_refined_entry_at(zr_type(k) == T_ICLASS ? RClass[k].attached : k, mid)
      if e != 0
        # A refinement's undef hides the method.
        if MEntry[e].kind == KIND_UNDEF
          return 0
        end
        # The method of a module's refinement goes on from this node.
        found = Task[zr_task()].found
        if zr_type(k) == T_ICLASS && zr_type(found) == T_MODULE && ClassExt[RClass[found].ext].refined != QNIL
          Task[zr_task()].found = zr_refinement_iclass(k, found)
        end
        return e
      end
      e = zr_find_method_at(k, mid)
      if e != 0 && !zr_passed_by_p(e)
        if MEntry[e].kind == KIND_UNDEF
          return 0
        end
        Task[zr_task()].found = k
        return e
      end
      k = RClass[k].superclass
    end
    0
  end

  # The entry that a refinement in use gives for `mid` on `target` itself,
  # newest first, or 0. An undef in a refinement is an entry here, which
  # hides the refined class's method.
  #: (value, word) -> ptr
  def zr_refined_entry_at(target, mid)
    list = Task[zr_task()].refine
    if !zr_cell_p(list, T_ARRAY)
      return 0
    end
    i = RArray[list].len - 1
    while i >= 0
      h = zr_ary_at(list, i)
      if zr_cell_p(h, T_MODULE) && ClassExt[RClass[h].ext].refined == target
        k = h
        while k != QNIL
          e = zr_find_method_at(k, mid)
          if e != 0
            Task[zr_task()].found = k
            return e
          end
          k = RClass[k].superclass
        end
      end
      i -= 1
    end
    0
  end

  # The same as zr_refined_entry_at, for `super` in a refinement's method:
  # a refinement whose entry is that method's definition (`skip`, its
  # meta) gives nothing, and the search goes on to the older ones.
  #: (value, word, ptr) -> ptr
  def zr_refined_entry_skip(target, mid, skip)
    list = Task[zr_task()].refine
    if !zr_cell_p(list, T_ARRAY)
      return 0
    end
    i = RArray[list].len - 1
    while i >= 0
      h = zr_ary_at(list, i)
      if zr_cell_p(h, T_MODULE) && ClassExt[RClass[h].ext].refined == target
        k = h
        while k != QNIL
          e = zr_find_method_at(k, mid)
          if e != 0
            if skip == 0 || zr_method_meta(e) != skip
              Task[zr_task()].found = k
              return e
            end
            break
          end
          k = RClass[k].superclass
        end
      end
      i -= 1
    end
    0
  end

  # The refinement where the last lookup found its entry, or nil. A Method
  # made from a refined name is owned by its holder.
  #: () -> value
  def zr_found_refinement
    zr_refinement_holder(Task[zr_task()].found)
  end

  # The refinement that `v` stands for: `v` itself when it is a refinement,
  # the refinement of a refinement proxy (zr_refinement_iclass), else nil.
  #: (value) -> value
  def zr_refinement_holder(v)
    if zr_special_p(v)
      return Machine.value(QNIL)
    end
    if zr_type(v) == T_ICLASS
      v = RClass[v].attached
    end
    if zr_type(v) == T_MODULE && ClassExt[RClass[v].ext].refined != QNIL
      return v
    end
    Machine.value(QNIL)
  end

  # The proxy of refinement `h` at `node`, an include node of the module
  # that `h` refines: the place where a lookup found `h`'s method. A
  # `super` in that method goes on from `node`, also when the module is in
  # the ancestor list more than once (rb_vm_module_refinement_iclass). The
  # refinement keeps its proxies in a table whose keys, the nodes, are
  # weak: each one is made once, and it goes with the refinement or the
  # node, when the program no longer uses either (one of many
  # Proc#refined calls, or of many classes).
  #: (value, value) -> value
  def zr_refinement_iclass(node, h)
    id = Machine.id(:__proxies__)
    table = zr_ivar_get(h, id)
    if zr_special_p(table)
      table = zr_weak_table_new(WEAK_KEY, true)
      zr_state_set(h, zr_sym(id), table)
    else
      found = zr_hash_lookup(table, node)
      if found != QUNDEF
        return found
      end
    end
    ri = zr_alloc_owner(T_ICLASS, h, RClass.size)
    RClass[ri].name = Machine.value(QNIL)
    RClass[ri].superclass = node
    RClass[ri].ext = RClass[h].ext
    RClass[ri].attached = h
    RClass[ri].origin = Machine.value(QNIL)
    RClass[ri].seq = 0
    zr_write_barrier_all(ri)
    zr_hash_store(table, node, ri)
    ri
  end

  # The node where `super` in refinement `h`'s method goes on, for a
  # lookup that started at `klass`: the first include node of the module
  # that `h` refines, else the refined class or module itself.
  #: (value, value) -> value
  def zr_refined_node(klass, h)
    target = ClassExt[RClass[h].ext].refined
    if zr_type(target) == T_MODULE
      k = klass
      while k != QNIL
        if zr_type(k) == T_ICLASS && RClass[k].attached == target
          return k
        end
        k = RClass[k].superclass
      end
    end
    target
  end
end
