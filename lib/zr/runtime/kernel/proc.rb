module Zr::Kern
  # Blocks. A block literal is a function that takes its Proc, the
  # arguments and a block of its own. The Proc contains what the body needs
  # from the place where it was written: the captured locals (an Env),
  # self, the cref, the block of the method, and two homes with their
  # serials. One home is the frame that a `break` returns to (with the
  # number of the call site). The other is the method that a `return`
  # leaves. A `break` or `return` is a pending unwind, as `raise` is: the
  # pending kind of the task tells which.
  #
  # A block literal is not a Proc cell until some code keeps it. The send
  # that passes it writes a Proc image into a slot of its own frame record
  # (`make_block` in the lowering). The image has FL_STACK set and is
  # already marked, so the collector reads nothing through it: the frame
  # roots what it refers to. A kernel function that keeps a block after the
  # call (as a `&b` parameter, in a Binding, a Fiber, a Hash default, an
  # at_exit hook, a define_method body) calls `zr_block_proc` on it first,
  # so no cell points into a stack. A frame gives its serial when it makes
  # a block. Thus a descriptor's frame is different from a later frame at
  # the same address, as for a Proc.
  #
  # The Env of a method or a block starts in its frame record the same way:
  # an REnv image with FL_STACK set, whose `slots` are the local slots of
  # the record, which the frame roots. The first keeper of the frame's scope
  # (`zr_env_escape`: a Proc made from one of its blocks, a Binding, an
  # eval) copies the Env to a cell, parents first. It points the `slots` of
  # the image at the slots of the copy, and keeps the cell in `cell` and in
  # the env slot of the frame. After that, the frame and all its blocks
  # read and write the slots of the cell, and a second keeper gets the same
  # cell.
  class REnv < Layout
    attr_reader :basic #: RBasic
    attr_accessor :parent #: value
    attr_accessor :slots #: ptr
    attr_accessor :nslots #: word
    attr_accessor :names #: ptr
    attr_accessor :cell #: value
    attr_accessor :home #: ptr
    # A method's cell: the name that the call used, as `__callee__` reads
    # it in a block that outlives the method; 0 for any other scope.
    attr_accessor :mid #: word
  end

  class RProc < Layout
    attr_reader :basic #: RBasic
    attr_accessor :fn #: ptr
    attr_accessor :meta #: ptr
    attr_accessor :env #: value
    attr_accessor :self #: value
    attr_accessor :cref #: value
    attr_accessor :blk #: value
    attr_accessor :home #: ptr
    attr_accessor :serial #: word
    attr_accessor :site #: word
    attr_accessor :ret_home #: ptr
    attr_accessor :ret_serial #: word
    attr_accessor :spread #: word
    attr_accessor :lambda #: word
    attr_accessor :passed #: word
    # On the copy that runs a `define_method` method (FL_BMETHOD_RUN): the
    # ancestor list node where the call found the method, where its
    # `super` goes on. Other Procs do not set it.
    attr_accessor :found #: value
    # On a Proc whose function is zr_refined_block (Proc#refined): the
    # list of its refinements, as Task#refine takes it. Other Procs do
    # not set it.
    attr_accessor :refined #: value
  end

  module Block
    #: (ptr, value, word, ptr, value) -> value
    def self.call(fn, v1, n, p, v2) = Machine.indirect
  end

  T_ENV = 26
  T_PROC = 27
  # The descriptor of a block literal in the frame record of the send that
  # passes it.
  FL_STACK = 1 << 9
  # A Proc from `Ractor.shareable_proc`: frozen, calls only what it copied,
  # and has no Binding that reaches its scope. A copy of it is an ordinary
  # Proc, so the copy does not get the bit.
  FL_ISOLATED = 1 << 37
  # The Proc copy that runs one call of a `define_method` method, whose
  # `found` is set (zr_bmethod_fn). A bit of the Proc type only.
  FL_BMETHOD_RUN = 1 << 16
  G_PROC = 28
  G_LOCAL_JUMP_ERROR = 29
  PENDING_RAISE = 0
  PENDING_BREAK = 1
  PENDING_RETURN = 2
  PENDING_THROW = 3
  # rb_fatal's unwind (TAG_FATAL): no rescue stops it, each ensure
  # clause runs, and the program ends with its error.
  PENDING_FATAL = 4

  #: (value, word, ptr) -> value
  def zr_env_new(parent, n, names)
    e = zr_alloc(T_ENV, Machine.value(QNIL), REnv.size)
    REnv[e].parent = parent
    REnv[e].nslots = n
    REnv[e].names = names
    slots = zr_xmalloc(n * 8)
    i = 0
    while i < n
      Machine.store64(slots + (i * 8), 0, QNIL)
      i += 1
    end
    REnv[e].slots = slots
    REnv[e].cell = Machine.value(QNIL)
    REnv[e].home = 0
    REnv[e].mid = 0
    e
  end

  # Returns the Env `env` as a cell. A cell returns itself. A frame
  # record's image becomes a cell once, parents first, and after that its
  # frame reads and writes the slots of the cell.
  #: (value) -> value
  def zr_env_escape(env)
    if env == QNIL || (RBasic[env].flags & FL_STACK) == 0
      return env
    end
    if REnv[env].cell != QNIL
      return REnv[env].cell
    end
    parent = zr_env_escape(REnv[env].parent)
    n = REnv[env].nslots
    e = zr_env_new(parent, n, REnv[env].names)
    zr_memcpy(REnv[e].slots, REnv[env].slots, n * 8)
    if REnv[env].home != 0
      REnv[e].mid = zr_frame_mid(REnv[env].home)
    end
    # A `&b` parameter bound to the block it was given is a Proc on the
    # stack of its caller (Params#raw_block?). The cell lives longer than
    # that frame.
    i = 0
    while i < n
      v = Machine.value(Machine.load64(REnv[e].slots + (i * 8), 0))
      if !zr_special_p(v) && (RBasic[v].flags & FL_STACK) != 0 && zr_type(v) == T_PROC
        Machine.store64(REnv[e].slots + (i * 8), 0, Machine.word(zr_block_proc(v)))
      end
      i += 1
    end
    zr_write_barrier_all(e)
    REnv[env].slots = REnv[e].slots
    REnv[env].cell = e
    Machine.store64(REnv[env].home + Frame.size, 0, Machine.word(e))
    e
  end

  # Returns the Env that is `depth` parents up from `env`.
  #: (value, word) -> value
  def zr_env_up(env, depth)
    while depth > 0
      env = REnv[env].parent
      depth -= 1
    end
    env
  end

  #: (value, word) -> value
  def zr_env_get(env, i)
    Machine.value(Machine.load64(REnv[env].slots + (i * 8), 0))
  end

  # The write barrier for a store into the slots of an Env.
  #
  # A frame record's image has FL_STACK set and is in no arena, so the
  # barrier skips it. That is correct while the slots are the frame's own,
  # because each collection reads them as a root. After a keeper moves the
  # scope to a cell (`zr_env_escape`), the slots are the cell's. A minor
  # collection reaches them only through the cell, and stops at the cell
  # when it is old. So from then on the barrier applies to the cell, and a
  # store through the image records nothing.
  #
  # This is what `vm_env_write_slowpath` (vm_insnhelper.c)
  # does: it remembers `VM_ENV_ENVVAL(ep)`, which is the cell, never the
  # frame. A heap Env has QNIL in `cell` and is its own cell.
  #: (value, value) -> void
  def zr_env_barrier(env, v)
    cell = REnv[env].cell
    zr_write_barrier(cell == QNIL ? env : cell, v)
  end

  inline :zr_env_barrier

  #: (value, word, value) -> value
  def zr_env_set(env, i, v)
    Machine.store64(REnv[env].slots + (i * 8), 0, Machine.word(v))
    zr_env_barrier(env, v)
    v
  end

  # Flip-flop states. A flip-flop keeps its state in a hidden local of the
  # scope it is written in, as CRuby keeps it with `$~` in that scope's
  # special variables. A thread or a fiber whose block was written in the
  # same scope keeps its own states instead (lep_svar, vm.c), so a
  # flip-flop in a block reads and writes them here: slot `i` of the
  # scope's Env `env`, or the task's own slot `i`.
  #: (value, word) -> value
  def zr_flip_flop_get(env, i)
    if zr_flip_flop_owned(env) != 0
      store = Task[zr_task()].flip_flops
      return store == QNIL ? Machine.value(QNIL) : zr_ary_at(store, i)
    end
    zr_env_get(env, i)
  end

  #: (value, word, value) -> value
  def zr_flip_flop_set(env, i, v)
    if zr_flip_flop_owned(env) == 0
      return zr_env_set(env, i, v)
    end
    t = zr_task()
    if Task[t].flip_flops == QNIL
      Task[t].flip_flops = zr_ary_new(i + 1)
    end
    zr_ary_store(Task[t].flip_flops, i, v)
  end

  # 1 if the scope of `env` is the one that the current task's block was
  # written in.
  #: (value) -> word
  def zr_flip_flop_owned(env)
    root = Task[zr_task()].root_env
    if root == QNIL
      return 0
    end
    if (RBasic[env].flags & FL_STACK) != 0
      env = REnv[env].cell
    end
    env == root ? 1 : 0
  end

  # Called as a thread or a fiber starts its block: the task keeps the
  # outermost Env of the block's scope, and has no flip-flop states yet.
  #: (value) -> value
  def zr_task_root(blk)
    env = Machine.value(QNIL)
    if !zr_special_p(blk) && zr_type(blk) == T_PROC && !zr_special_p(RProc[blk].env) && zr_type(RProc[blk].env) == T_ENV
      env = zr_env_escape(RProc[blk].env)
      while env != QNIL && REnv[env].parent != QNIL
        env = REnv[env].parent
      end
    end
    t = zr_task()
    Task[t].root_env = env
    Task[t].flip_flops = Machine.value(QNIL)
    blk
  end

  #: (value) -> void
  def zr_mark_env(e)
    zr_mark(REnv[e].parent)
    n = REnv[e].nslots
    i = 0
    while i < n
      zr_mark(zr_env_get(e, i))
      i += 1
    end
  end

  #: (value) -> void
  def zr_mark_proc(p)
    zr_mark(RProc[p].env)
    zr_mark(RProc[p].self)
    zr_mark(RProc[p].cref)
    blk = RProc[p].blk
    if blk != QNIL && (RBasic[blk].flags & FL_STACK) != 0
      zr_bug(Machine.bytes("a Proc holds a block descriptor of a stack: a keeper missed zr_block_proc\n"), 74)
    end
    zr_mark(blk)
    if (RBasic[p].flags & FL_BMETHOD_RUN) != 0
      zr_mark(RProc[p].found)
    end
    if RProc[p].fn == Machine.addr(:zr_refined_block)
      zr_mark(RProc[p].refined)
    end
  end

  # Returns the self of a block.
  #: (value) -> value
  def zr_proc_self_m(p)
    RProc[p].self
  end

  # Whether the core makes `p`, so it has no code of the program: a
  # Symbol's Proc, a Method's, a Hash's, a curry.
  #: (value) -> value
  def zr_proc_core_m(p)
    meta = RProc[p].meta
    zr_bool(meta == 0 || meta == zr_anonymous_meta() || meta == zr_anonymous_meta1())
  end

  # The Method that Method#to_proc made `p` from, or nil.
  #: (value) -> value
  def zr_proc_method_m(p)
    if RProc[p].fn == Machine.addr(:zr_method_block)
      return RProc[p].self
    end
    Machine.value(QNIL)
  end

  # Whether `p` is one of the Procs the core makes in C in CRuby (an
  # ifunc): a Method's, a Hash's, a curry. A Symbol's Proc is a block of
  # its own kind there, so it is not one.
  #: (value) -> value
  def zr_proc_c_level_m(p)
    meta = RProc[p].meta
    if meta == 0
      return zr_bool(RProc[p].fn != Machine.addr(:zr_symbol_block))
    end
    zr_bool(meta == zr_anonymous_meta() || meta == zr_anonymous_meta1())
  end

  # Returns the same block with a different self, which is what a Ractor
  # runs. The body of the block runs with the ractor as self, and no frame
  # is between the call and the body where a report would show one.
  #: (value, value) -> value
  def zr_proc_rebind_m(p, self_)
    RProc[p].self = self_
    p
  end

  # A captures table entry that stands for `yield`, not for a local.
  CAPTURE_YIELD = 4

  # Whether a block, or a block in it, uses `yield`: ruby counts the
  # method's block as one more outer variable.
  #: (value) -> value
  def zr_proc_yields_m(p)
    walked = zr_walked(p)
    if walked != QNIL
      return zr_send(walked, Machine.id(:yields?), 0, 0)
    end
    table = zr_proc_captures_table(p)
    if table == 0
      return Machine.value(QFALSE)
    end
    n = Machine.load64(table, 0)
    zr_bool(n > 0 && (Machine.load64(table + 8 + ((n - 1) * 16), 8) & CAPTURE_YIELD) != 0)
  end

  # Returns the same locals as `[name, written, rebound]` records: whether
  # the block writes the local, and whether the scope that owns it binds it
  # more than once. `Ractor.shareable_proc` refuses a block for either.
  #: (value) -> value
  def zr_proc_capture_rows_m(p)
    walked = zr_walked(p)
    if walked != QNIL
      return zr_send(walked, Machine.id(:capture_rows), 0, 0)
    end
    out = zr_ary_new(4)
    table = zr_proc_captures_table(p)
    if table == 0
      return out
    end
    n = Machine.load64(table, 0)
    i = 0
    while i < n
      row = table + 8 + (i * 16)
      flags = Machine.load64(row, 8)
      if (flags & CAPTURE_YIELD) == 0
        triple = zr_ary_new(3)
        zr_ary_push(triple, zr_sym(Machine.load64(row, 0)))
        zr_ary_push(triple, zr_bool((flags & 1) != 0))
        zr_ary_push(triple, zr_bool((flags & 2) != 0))
        zr_ary_push(out, triple)
      end
      i += 1
    end
    out
  end

  # The value of one of those locals, from the nearest scope that has the
  # name. An anonymous parameter (`*`, `**`, `&`) is one too, which no
  # Binding names.
  #: (value, value) -> value
  def zr_proc_captured_m(p, name)
    walked = zr_walked(p)
    if walked != QNIL
      return zr_walked_ask(walked, Machine.id(:captured), name)
    end
    place = zr_binding_place(p, name, Machine.value(QTRUE))
    if place == QNIL
      return place
    end
    zr_binding_get(p, zr_ary_at(place, 0), zr_ary_at(place, 1))
  end

  # rb_proc_dup, with a self that is replaced later: a Proc of the same
  # class and code with no instance variables. A literal block becomes a lambda when
  # `lambda` is true. A Proc that was passed in keeps its kind, as ruby's
  # `shareable_lambda(&pr)` does.
  #: (value, value) -> value
  def zr_proc_copy_m(p, lambda)
    bytes = zr_cell_bytes(p)
    copy = zr_alloc(T_PROC, zr_real_class(p), bytes)
    zr_memcpy(Machine.ptr(copy) + RBasic.size, Machine.ptr(p) + RBasic.size, bytes - RBasic.size)
    if lambda == QTRUE && RProc[p].passed == 0
      RProc[copy].lambda = 1
    end
    walked = zr_walked(p)
    if walked != QNIL
      zr_walk_proc_m(copy, RProc[p].self, walked)
    end
    copy
  end

  # RB_OBJ_SET_FROZEN_SHAREABLE and is_isolated: from now on any ractor
  # can call `p`, and no Binding reaches its scope.
  #: (value) -> value
  def zr_proc_isolate_m(p)
    flags = RBasic[p].flags | FL_FREEZE | FL_SHAREABLE
    if RProc[p].meta != 0 || RProc[p].fn == Machine.addr(:zr_method_block)
      flags |= FL_ISOLATED
    end
    RBasic[p].flags = flags
    p
  end

  # A native Proc has no meta, and no outer locals.
  #: (value) -> ptr
  def zr_proc_captures_table(p)
    meta = RProc[p].meta
    if meta == 0
      return 0
    end
    FrameMeta[meta].captures
  end

  # Returns a block as an object. A Proc is one already. A literal's
  # descriptor becomes a Proc in its own cell, its own block first, so a
  # Proc keeps no descriptor. When code keeps the same descriptor two
  # times, it makes two Procs.
  #: (value) -> value
  def zr_block_proc(b)
    if b == QNIL || (RBasic[b].flags & FL_STACK) == 0
      return b
    end
    blk = zr_block_proc(RProc[b].blk)
    env = zr_env_escape(RProc[b].env)
    # An adapter keeps a block as its self: the each adapter its block
    # (zr_enum_each), and the values adapter its inner block
    # (zr_enum_each_values). The block can be a stack image, so it goes to
    # the heap with the adapter.
    self_ = RProc[b].self
    if RProc[b].fn == Machine.addr(:zr_enum_each_block) || RProc[b].fn == Machine.addr(:zr_enum_values_block)
      self_ = zr_block_proc(self_)
    end
    p = zr_alloc(T_PROC, zr_global(G_PROC), RProc.size)
    zr_memcpy(Machine.ptr(p) + RBasic.size, Machine.ptr(b) + RBasic.size, RProc.size - RBasic.size)
    RProc[p].blk = blk
    RProc[p].env = env
    RProc[p].self = self_
    if RProc[p].meta != 0 && FrameMeta[RProc[p].meta].reads_backref != 0 && RProc[p].home != 0
      zr_proc_keep_svars(p)
    end
    # A block that the body of a refined Proc wrote keeps its refinements
    # after the body returns, as CRuby's copied iseq does.
    if zr_refined_running_p() && RProc[p].home != 0 && RProc[p].meta != 0 && FrameMeta[RProc[p].meta].kind == KIND_BLOCK
      list = zr_frame_refined_list(RProc[p].home)
      if list != QNIL
        RProc[p].refined = list
        zr_write_barrier(p, list)
        RProc[p].fn = Machine.addr(:zr_refined_block)
      end
    end
    p
  end

  # Whether the code of a refined Proc may run now (Proc#refined): one was
  # made, and a call of one, or of a method that one defined, is running.
  #: () -> bool
  def zr_refined_running_p
    Machine.load64(Machine.static(:refined_procs, 8), 0) != 0 && Machine.load64(Machine.static(:imports_running, 8), 0) != 0
  end

  # The function of a Proc from Proc#refined: the block's own function,
  # which runs while the count of such code is up, as zr_imported_invoke
  # runs a copied method. So each send misses its cache, and the miss looks
  # with the Proc's refinements (zr_using_toplevel_refine).
  #: (value, word, ptr, value) -> value
  def zr_refined_block(p, argc, argv, blk)
    # The first call of a Proc that Proc#refined returned makes the copy of
    # the block that it runs, as ruby copies the block's code then
    # (Proc#refined_copy, which warns). A Proc that such a body made only
    # inherits the refinements: it is code of the copy.
    t = zr_task()
    kw = zr_kw_own(Task[t].kw)
    copy = Machine.value(QTRUE)
    if !zr_special_p(p) && zr_type(p) == T_PROC && zr_hidden_get(p, zr_sym(Machine.id(:__refined__))) == QTRUE
      copy = zr_hidden_get(p, zr_sym(Machine.id(:__copy__)))
    end
    if copy == QNIL
      Task[t].kw = 0
      r = zr_dispatch(0, p, Machine.id(:refined_copy), 0, argv, SEND_CORE, Machine.value(QNIL))
      Task[t].kw = kw
      return r if r == QUNDEF
      copy = zr_hidden_get(p, zr_sym(Machine.id(:__copy__)))
    end
    # Proc#ruby2_keywords marks a refined Proc itself, not its block's
    # function, which the source Proc and its other refined Procs share:
    # the keywords reach the block as one flagged Hash. A copy made before
    # the block's own mark keeps the block as it was then: its keywords
    # reach the block as a plain Hash.
    if kw != 0 && zr_hidden_get(p, zr_sym(Machine.id(:__ruby2__))) == QTRUE
      Task[t].kw = 0
      argc = zr_kw_hash_in(kw, argc, argv, 1)
    elsif kw != 0 && copy == QFALSE && zr_ruby2_marked_p(p) == QTRUE
      Task[t].kw = 0
      argc = zr_kw_hash_in(kw, argc, argv, 0)
    end
    running = Machine.static(:imports_running, 8)
    Machine.store64(running, 0, Machine.load64(running, 0) + 1)
    Machine.store64(Machine.static(:site_stamp, 8), 0, 0 - 1)
    zr_methods_changed()
    r = Block.call(FrameMeta[RProc[p].meta].fn, p, argc, argv, blk)
    Machine.store64(running, 0, Machine.load64(running, 0) - 1)
    if Machine.load64(running, 0) == 0
      zr_methods_changed()
    end
    r
  end

  # The refinement holders that a refined Proc's body runs with.
  #: (value) -> value
  def zr_proc_refinements(p)
    RProc[p].refined
  end

  # Whether the block of `p` is a ruby2_keywords one: Proc#ruby2_keywords
  # marks the block's function, which all its Procs share.
  #: (value) -> value
  def zr_ruby2_marked_p(p)
    meta = RProc[p].meta
    if meta == 0
      return Machine.value(QFALSE)
    end
    zr_bool(zr_ivtab_get(zr_ruby2_fns(), Machine.word(FrameMeta[meta].fn)) != QUNDEF)
  end

  # Whether the caller of the core method that calls this runs code that
  # a refined Proc wrote, where Module#using is refused.
  #: () -> value
  def zr_refined_caller_m
    top = Task[zr_task()].top
    zr_bool(zr_refined_running_p() && top != 0 && zr_frame_refined_list(Frame[top].prev) != QNIL)
  end

  # `Proc#refined(*mods)`: a copy of `p` whose body runs with the
  # refinements of `mods` in use, after those of `p` if it has some, the
  # last module's first (proc_refined). Only a block of the program can
  # take them.
  #: (value, value) -> value
  def zr_proc_refine_m(p, mods)
    meta = RProc[p].meta
    if meta == 0 || FrameMeta[meta].kind != KIND_BLOCK || FrameMeta[meta].file_len == 0
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("can't apply refinements to a Proc without a Ruby block"), 54)
    end
    list = zr_ary_new(4)
    refined = RProc[p].fn == Machine.addr(:zr_refined_block)
    if refined
      zr_ary_splat(list, RProc[p].refined)
    end
    i = 0
    while i < RArray[mods].len
      r = zr_using_holders(list, zr_ary_at(mods, i))
      return r if r == QUNDEF
      i += 1
    end
    q = zr_alloc(T_PROC, zr_real_class(p), RProc.size)
    zr_memcpy(Machine.ptr(q) + RBasic.size, Machine.ptr(p) + RBasic.size, RProc.size - RBasic.size)
    RProc[q].refined = list
    zr_write_barrier(q, list)
    RProc[q].fn = Machine.addr(:zr_refined_block)
    # The result itself, and not a Proc that its body makes, which only
    # inherits the refinements: define_method refuses this one.
    zr_state_set(q, zr_sym(Machine.id(:__refined__)), Machine.value(QTRUE))
    Machine.store64(Machine.static(:refined_procs, 8), 0, 1)
    q
  end

  # A Proc of a block that reads `$~` keeps the `$~` and `$_` of its
  # scope, as CRuby keeps them in the scope's env: the block sees them
  # after its method returned, and on another stack (zr_backref_home_from).
  # The Array is the one that the scope's frame uses, made now.
  #: (value) -> void
  def zr_proc_keep_svars(p)
    home = zr_backref_home_from(RProc[p].home)
    if home != 0
      zr_state_set(p, zr_sym(Machine.id(:__svars__)), zr_svars(home))
    end
  end

  # `&:name`: a Proc that sends `name` to its first argument, as a call
  # with a receiver and as public_send, so it calls neither a private nor
  # a protected method (the public call of rb_sym_proc_call). The block
  # function reads the Symbol from the self of the Proc. A Proc made where refinements are active keeps their list in
  # its cref. Its send looks up the name under them wherever the Proc is
  # called, as ruby's refined Symbol#to_proc does. A Proc that the core
  # library wrote keeps the mode of the core's send there.
  #: (value, word, ptr, value) -> value
  def zr_symbol_block(p, argc, argv, blk)
    if argc == 0
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("no receiver given"), 17)
    end
    if zr_fixnum_p(RProc[p].cref)
      return zr_dispatch(0, Machine.value(Machine.load64(argv, 0)), zr_sym2id(RProc[p].self), argc - 1, argv + 8, zr_fix2long(RProc[p].cref), blk)
    end
    if RProc[p].cref != QNIL
      t = zr_task()
      Task[t].refine = RProc[p].cref
      r = zr_dispatch(0, Machine.value(Machine.load64(argv, 0)), zr_sym2id(RProc[p].self), argc - 1, argv + 8, 3 | SEND_FUNCALL, blk)
      Task[t].refine = Machine.value(QNIL)
      return r
    end
    zr_dispatch(0, Machine.value(Machine.load64(argv, 0)), zr_sym2id(RProc[p].self), argc - 1, argv + 8, 3 | SEND_FUNCALL | zr_core_send_mode(), blk)
  end

  # Returns the Proc of `sym` under the refinements that are active in the
  # task, or the shared Proc when none are active.
  #: (value) -> value
  def zr_sym_to_proc_here(sym)
    row = Task[zr_task()].refine
    # `&:name` in the body of a refined Proc takes its refinements.
    if row == QNIL && zr_refined_running_p()
      row = zr_frame_refined_list(Task[zr_task()].top)
    end
    if row == QNIL
      return zr_sym_to_proc(sym)
    end
    p = zr_native_proc(Machine.addr(:zr_symbol_block), sym)
    RProc[p].cref = row
    p
  end

  # One lambda for each Symbol for the life of the program, as ruby's
  # rb_sym_to_proc returns.
  #: (value) -> value
  def zr_sym_to_proc(sym)
    zr_kept_sym_proc(sym, sym, Machine.value(QNIL))
  end

  # `&:name` in the code of the core library or of eval support: `x.name`
  # as that code sends it, with `mode` (the lowering's `send_mode`).
  #: (value, word) -> value
  def zr_core_sym_to_proc(sym, mode)
    zr_kept_sym_proc(zr_fix((zr_sym2id(sym) * 1024) + mode), sym, zr_fix(mode))
  end

  # A table that the collector roots keeps these Procs.
  #: (value, value, value) -> value
  def zr_kept_sym_proc(key, sym, cref)
    table = zr_global(G_SYM_PROCS)
    if zr_special_p(table)
      table = zr_hash_new()
      zr_set_global(G_SYM_PROCS, table)
    end
    found = zr_hash_lookup(table, key)
    if found != QUNDEF
      return found
    end
    p = zr_native_proc(Machine.addr(:zr_symbol_block), sym)
    RProc[p].cref = cref
    zr_hash_store(table, key, p)
    p
  end

  G_SYM_PROCS = 61

  # How the core sends a name that ruby's C sends by name too: 0, or as
  # eval support sends when it asked the core method that sends it. CRuby's
  # compiler is C, which walks its own Arrays and Hashes directly. zr's is
  # Ruby: its Enumerable methods send `each`, an Enumerator its method, and
  # `&:name` the name. What the program did to a class of the core must not
  # reach it there. The frames tell only in a program that did something.
  #: () -> word
  def zr_core_send_mode
    if Machine.load64(Machine.static(:core_touched, 8), 0) == 0
      return 0
    end
    rec = zr_asking_frame()
    rec != 0 && FrameMeta[Frame[rec].meta].hidden != 0 ? SEND_CORE | SEND_REOPENED : 0
  end

  # Calls `each` on `recv` and gives `blk` one value for each element: the
  # yielded value, or an Array of them when there are several (nil for
  # none), packed as rb_enum_values_pack packs them. Thus a core method
  # reads each element without a splat Array of its own. `args` go to
  # `each`, or nil. The adapter is a stack image of a Proc whose self is
  # `blk`. An `each` that keeps its block gets a cell (zr_block_proc).
  #: (value, value, value) -> value
  def zr_enum_each(recv, args, blk)
    d = Machine.slot(RProc.size)
    p = Machine.value(d)
    RBasic[p].flags = T_PROC | FL_ALLOCATED | FL_STACK
    RBasic[p].klass = zr_global(G_PROC)
    RProc[p].fn = Machine.addr(:zr_enum_each_block)
    RProc[p].meta = 0
    RProc[p].env = Machine.value(QNIL)
    RProc[p].self = blk
    RProc[p].cref = Machine.value(QNIL)
    RProc[p].blk = Machine.value(QNIL)
    RProc[p].home = 0
    RProc[p].serial = 0
    RProc[p].site = 0
    RProc[p].ret_home = 0
    RProc[p].ret_serial = 0
    RProc[p].spread = 0
    RProc[p].lambda = 0
    RProc[p].passed = 1
    if args == QNIL
      return zr_enum_send_each(recv, 0, 0, p)
    end
    zr_enum_send_each(recv, RArray[args].len, RArray[args].ptr, p)
  end

  # A call of `name` that the core makes with the Array `args`, whose
  # last element is a keyword Hash when `kw` is true, and the block
  # `blk`, as rb_block_call_kw makes it: a private method answers, and
  # TracePoint hears the call.
  #: (value, value, value, value, value) -> value
  def zr_funcall_args_m(recv, name, args, kw, blk)
    if kw == QTRUE
      zr_kw_pass()
    end
    zr_dispatch(0, recv, zr_sym2id(name), RArray[args].len, RArray[args].ptr, SEND_FUNCALL | zr_core_send_mode(), blk)
  end

  # The `each` of an Enumerable method: sent by name, as rb_block_call
  # sends it (zr_core_send_mode).
  #: (value, word, ptr, value) -> value
  def zr_enum_send_each(recv, argc, argv, p)
    mode = zr_core_send_mode()
    # A traced program sees the `each` that its Enumerable call sends.
    if mode == 0 && zr_trace_sends_p()
      return zr_send_for_caller(recv, Machine.id(:each), argc, argv, p)
    end
    zr_dispatch(0, recv, Machine.id(:each), argc, argv, mode, p)
  end

  # Calls `each` on `recv` and yields each step's values, as given, to the
  # program's block `user`, as enum.c's count_iter_i, flat_map_i and the
  # other rb_yield_values2 iterators do: a block of one parameter sees the
  # first of several. Then `inner` gets the step as one value and the
  # block's result. The adapter is on the stack, with `user` in its block
  # slot and `inner` as its self, so a step allocates nothing.
  #: (value, value, value, value) -> value
  def zr_enum_each_values(recv, args, user, inner)
    d = Machine.slot(RProc.size)
    p = Machine.value(d)
    RBasic[p].flags = T_PROC | FL_ALLOCATED | FL_STACK
    RBasic[p].klass = zr_global(G_PROC)
    RProc[p].fn = Machine.addr(:zr_enum_values_block)
    RProc[p].meta = 0
    RProc[p].env = Machine.value(QNIL)
    RProc[p].self = inner
    RProc[p].cref = Machine.value(QNIL)
    RProc[p].blk = user
    RProc[p].home = 0
    RProc[p].serial = 0
    RProc[p].site = 0
    RProc[p].ret_home = 0
    RProc[p].ret_serial = 0
    RProc[p].spread = 0
    RProc[p].lambda = 0
    RProc[p].passed = 1
    if args == QNIL
      return zr_enum_send_each(recv, 0, 0, p)
    end
    zr_enum_send_each(recv, RArray[args].len, RArray[args].ptr, p)
  end

  #: (value, word, ptr, value) -> value
  def zr_enum_values_block(p, argc, argv, blk)
    r = zr_yield(RProc[p].blk, argc, argv)
    return r if r == QUNDEF
    x = Machine.value(QNIL)
    if argc == 1
      x = Machine.value(Machine.load64(argv, 0))
    elsif argc > 1
      x = zr_ary_of(argc, argv)
    end
    zr_yield2(RProc[p].self, x, r)
  end

  # The values of one `each` step, packed as rb_enum_values_pack packs
  # them, and whether there were several, or nil for none (enum_yield reads
  # that, through zr_yield_packed). Two values always go, so a block of `|x, many|`
  # never spreads a single Array.
  #: (value, word, ptr, value) -> value
  def zr_enum_each_block(p, argc, argv, blk)
    if argc == 1
      return zr_yield2(RProc[p].self, Machine.value(Machine.load64(argv, 0)), Machine.value(QFALSE))
    end
    if argc == 0
      return zr_yield2(RProc[p].self, Machine.value(QNIL), Machine.value(QNIL))
    end
    zr_yield2(RProc[p].self, zr_ary_of(argc, argv), Machine.value(QTRUE))
  end

  # enum_yield: values that `each` yielded several at a time go to a
  # lambda of more than one positional parameter spread
  # (rb_yield_force_blockarg); any other block gets them packed. A step of
  # no values, whose `many` is nil, yields none.
  #: (value, value, value) -> value
  def zr_yield_packed(blk, x, many)
    if many == QTRUE && RProc[blk].lambda != 0 && zr_block_positional(blk) > 1
      return zr_yield(blk, RArray[x].len, RArray[x].ptr)
    end
    if many == QNIL
      return zr_yield(blk, 0, Machine.ptr(0))
    end
    zr_yield1(blk, x)
  end

  # Calls `each` on `recv`, yields each value directly to `blk`, and keeps
  # the results of `blk` in an Array. This is rb_block_call with
  # `collect_i`, which yields with rb_yield_values2 and so packs nothing.
  # Thus a block of one parameter sees the first value when `each` yielded
  # several, as `map` requires. A packing adapter cannot give that.
  #
  # This is here and not in `Enumerable#map` because a Ruby block that
  # takes `|*x|` to pass the values on allocates that Array for each
  # element: 2,000,000 elements take 242 ms that way and 65 ms here.
  # The self of the adapter is the pair [Array, block], so the collector
  # already finds both.
  #: (value, value, value) -> value
  def zr_enum_collect(recv, args, blk)
    kept = zr_ary_new(2)
    zr_ary_push(kept, zr_ary_new(4))
    zr_ary_push(kept, blk)
    p = zr_native_proc(Machine.addr(:zr_enum_collect_block), kept)
    # rb_lambda_call gives `each` the arity of the block, so a Hash yields
    # its key and value as two values to a block that takes two or more.
    zr_block_asks_pair(p, blk)
    if args == QNIL
      r = zr_enum_send_each(recv, 0, 0, p)
    else
      r = zr_enum_send_each(recv, RArray[args].len, RArray[args].ptr, p)
    end
    return r if r == QUNDEF
    zr_ary_at(kept, 0)
  end

  # Marks the adapter `p` as a block that takes a pair when `blk` requires
  # two or more values, as the `each` of a Hash asks of its block. A
  # Method as the block (`&method(:m)`) asks by the Method's arity, as
  # CRuby's method proc takes the yielded values.
  #: (value, value) -> void
  def zr_block_asks_pair(p, blk)
    a = zr_fix2long(zr_proc_arity(blk, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL)))
    if a > 1 || a < 0 - 2
      RProc[p].spread = 1
      RProc[p].lambda = 0
    end
  end

  # The positional parameters of `blk`, optional ones too, or 0 for a
  # block with none of its own (from a Symbol or a Method).
  #: (value) -> word
  def zr_block_positional(blk)
    walked = zr_walked(blk)
    if walked != QNIL
      return zr_fix2long(zr_send(walked, Machine.id(:positional), 0, 0))
    end
    if RProc[blk].meta == 0
      return 0
    end
    zr_params_positional(FrameMeta[RProc[blk].meta].params)
  end

  # Calls `each` on `recv` and calls the block for each element, as the
  # find_i of enum.c does through enum_yield: the element and the result of
  # the block go to `ask`. When `each` yields several values at a time, a
  # lambda of two or more parameters gets them spread, and any other block
  # gets one Array (rb_yield_force_blockarg). A Hash yields several values
  # at a time, as rb_block_call2 with RB_BLOCK_NO_USE_PACKED_ARGS makes it do.
  #: (value, value, value, value) -> value
  def zr_enum_each_asked(recv, args, blk, ask)
    kept = zr_ary_new(2)
    zr_ary_push(kept, blk)
    zr_ary_push(kept, ask)
    p = zr_native_proc(Machine.addr(:zr_enum_asked_block), kept)
    RProc[p].spread = 1
    RProc[p].lambda = 0
    if args == QNIL
      return zr_enum_send_each(recv, 0, 0, p)
    end
    zr_enum_send_each(recv, RArray[args].len, RArray[args].ptr, p)
  end

  #: (value, word, ptr, value) -> value
  def zr_enum_asked_block(p, argc, argv, blk)
    kept = RProc[p].self
    user = zr_ary_at(kept, 0)
    if argc == 0
      x = Machine.value(QNIL)
      r = zr_yield(user, 0, argv)
    elsif argc == 1
      x = Machine.value(Machine.load64(argv, 0))
      r = zr_yield1(user, x)
    else
      x = zr_ary_of(argc, argv)
      # rb_yield_force_blockarg spreads the values into a lambda of more
      # than one positional parameter, an optional one included.
      if RProc[user].lambda != 0 && zr_block_positional(user) > 1
        r = zr_yield(user, argc, argv)
      else
        r = zr_yield1(user, x)
      end
    end
    return r if r == QUNDEF
    zr_yield2(zr_ary_at(kept, 1), x, r)
  end

  #: (value, word, ptr, value) -> value
  def zr_enum_collect_block(p, argc, argv, blk)
    kept = RProc[p].self
    v = zr_yield(zr_ary_at(kept, 1), argc, argv)
    return v if v == QUNDEF
    zr_ary_push(zr_ary_at(kept, 0), v)
    Machine.value(QNIL)
  end

  # The lazy stages that keep no state of their own. Each reads one
  # element, calls its block on it, and sends zero or one value on.
  LAZY_MAP = 0
  LAZY_SELECT = 1
  LAZY_REJECT = 2
  LAZY_FILTER_MAP = 3

  # One stage of a lazy enumerator. It calls `each` on `recv` and yields
  # each value directly to `blk`, so a map block of one parameter sees
  # the first value when `each` yielded several, as ruby's lazy does. The
  # values that the stage keeps go to `out`, the block of the next stage.
  #
  # This is here and not in Ruby because a `|*values|` block allocates that
  # Array for each element and each stage. `map` then `select` over
  # 2,000,000 elements, three times, took 1.237 s that way, against ruby's
  # 0.670 s and YJIT's 0.631 s. Here it takes 0.542 s.
  #
  # `out` gets the values that the stage keeps as the element was
  # yielded, for the next stage; packed in one when `packing`, for the
  # block of the lazy's own `each`.
  #: (value, word, value, value, value) -> value
  def zr_lazy_stage(recv, kind, blk, out, packing)
    kept = zr_ary_new(4)
    zr_ary_push(kept, zr_fix(kind))
    zr_ary_push(kept, blk)
    zr_ary_push(kept, out)
    zr_ary_push(kept, packing)
    p = zr_native_proc(Machine.addr(:zr_lazy_stage_block), kept)
    r = zr_enum_send_each(recv, 0, 0, p)
    return r if r == QUNDEF
    Machine.value(QNIL)
  end

  # This adapter is not in `zr_same_block` on purpose. A lazy block is kept
  # and called after the call that took it returns, so a `break` in it is
  # the LocalJumpError that ruby raises. If `zr_same_block` unwrapped the
  # adapter, the `break` would leave the walk instead.
  #: (value, word, ptr, value) -> value
  def zr_lazy_stage_block(p, argc, argv, blk)
    kept = RProc[p].self
    kind = zr_fix2long(zr_ary_at(kept, 0))
    # Each stage reads the yielded values as one (rb_enum_values_pack): nil
    # for none, an Array for several, which the next stage gets. The block of
    # select and reject gets it too; the block of map and filter_map gets
    # several values as they came.
    packed = Machine.value(QNIL)
    if argc == 1
      packed = Machine.value(Machine.load64(argv, 0))
    elsif argc > 1
      packed = zr_ary_new(argc)
      i = 0
      while i < argc
        zr_ary_push(packed, Machine.value(Machine.load64(argv + (i * 8), 0)))
        i += 1
      end
    end
    if argc > 1 && (kind == LAZY_MAP || kind == LAZY_FILTER_MAP)
      v = zr_yield(zr_ary_at(kept, 1), argc, argv)
    else
      v = zr_yield1(zr_ary_at(kept, 1), packed)
    end
    return v if v == QUNDEF
    out = zr_ary_at(kept, 2)
    if kind == LAZY_MAP
      r = zr_yield1(out, v)
      return r if r == QUNDEF
      return Machine.value(QNIL)
    end
    if kind == LAZY_FILTER_MAP
      if v == QNIL || v == QFALSE
        return Machine.value(QNIL)
      end
      r = zr_yield1(out, v)
      return r if r == QUNDEF
      return Machine.value(QNIL)
    end
    kept_p = v != QNIL && v != QFALSE
    if kind == LAZY_REJECT
      kept_p = !kept_p
    end
    if kept_p && zr_ary_at(kept, 3) == QFALSE
      r = zr_yield(out, argc, argv)
      return r if r == QUNDEF
    elsif kept_p
      r = zr_yield1(out, packed)
      return r if r == QUNDEF
    end
    Machine.value(QNIL)
  end

  #: (value, value, value, value) -> value
  def zr_lazy_map(recv, blk, out, packing)
    zr_lazy_stage(recv, LAZY_MAP, blk, out, packing)
  end

  #: (value, value, value, value) -> value
  def zr_lazy_select(recv, blk, out, packing)
    zr_lazy_stage(recv, LAZY_SELECT, blk, out, packing)
  end

  #: (value, value, value, value) -> value
  def zr_lazy_reject(recv, blk, out, packing)
    zr_lazy_stage(recv, LAZY_REJECT, blk, out, packing)
  end

  #: (value, value, value, value) -> value
  def zr_lazy_filter_map(recv, blk, out, packing)
    zr_lazy_stage(recv, LAZY_FILTER_MAP, blk, out, packing)
  end

  # Returns a lambda whose body is the kernel function `fn`, with `self_`
  # as the object it works on: the Proc of a Symbol or a Method.
  #: (ptr, value) -> value
  def zr_native_proc(fn, self_)
    p = zr_alloc(T_PROC, zr_global(G_PROC), RProc.size)
    RProc[p].fn = fn
    RProc[p].meta = 0
    RProc[p].env = Machine.value(QNIL)
    RProc[p].self = self_
    RProc[p].cref = Machine.value(QNIL)
    RProc[p].blk = Machine.value(QNIL)
    RProc[p].home = 0
    RProc[p].serial = 0
    RProc[p].site = 0
    RProc[p].ret_home = 0
    RProc[p].ret_serial = 0
    RProc[p].spread = 0
    RProc[p].lambda = 1
    RProc[p].passed = 1
    p
  end

  # `-> { }`: the Proc of the literal, a lambda, with no call site that a
  # `break` can reach.
  #: (value) -> value
  def zr_proc_lambda(p)
    p = zr_block_proc(p)
    RProc[p].lambda = 1
    RProc[p].home = 0
    p
  end

  # `Proc#call`: calls the block with the arguments and a block of its own.
  #: (value, word, ptr, value, value) -> value
  def zr_proc_call(recv, argc, argv, cref, blk)
    Block.call(RProc[recv].fn, recv, argc, argv, blk)
  end

  # `b.call(args)` on a `&b` parameter bound to the block it was given. That
  # Proc can still be on the stack of its caller (Params#raw_block?). While
  # `call` is the program's own and the receiver is a plain Proc, the block
  # runs as Proc#call would run it. Otherwise the code makes the Proc and
  # sends `call` to it, as to any receiver. Nil gets the send, which raises
  # as usual.
  #: (value, word, word, ptr, word) -> value
  def zr_opt_block_call(recv, mid, argc, argv, mode)
    if recv != QNIL && (Machine.gates & GATE_PROC_CALL) == 0 && RBasic[recv].klass == zr_global(G_PROC)
      return Block.call(RProc[recv].fn, recv, argc, argv, Machine.value(QNIL))
    end
    zr_dispatch(0, zr_block_proc(recv), mid, argc, argv, mode, Machine.value(QNIL))
  end

  # Writes the origin of a block, as rb_block_to_s writes it after the
  # address: `(&:sym)` for the Proc of a Symbol, ` file:line` for a block
  # that a program wrote, and nothing for a core-made or Method Proc.
  # Returns false when the inspect of the Symbol raised; the exception is
  # then pending.
  #: (ptr, value) -> bool
  def zr_buf_block_where(b, blk)
    meta = RProc[blk].meta
    if RProc[blk].fn == Machine.addr(:zr_symbol_block)
      zr_buf_push(b, Machine.bytes("(&"), 2)
      s = zr_inspect(RProc[blk].self)
      if s == QUNDEF
        return false
      end
      zr_buf_str(b, s)
      zr_buf_byte(b, 41)
    elsif zr_walked(blk) != QNIL
      place = zr_send(zr_walked(blk), Machine.id(:place), 0, 0)
      zr_buf_byte(b, 32)
      zr_buf_str(b, zr_ary_at(place, 0))
      zr_buf_byte(b, 58)
      zr_buf_long(b, zr_fix2long(zr_ary_at(place, 1)))
    elsif meta != 0 && FrameMeta[meta].file_len > 0
      zr_buf_byte(b, 32)
      zr_buf_push(b, FrameMeta[meta].file, FrameMeta[meta].file_len)
      zr_buf_byte(b, 58)
      zr_buf_long(b, FrameMeta[meta].line)
    end
    true
  end

  # Returns `#<Proc:0x... file:line (lambda)>`.
  #: (value, word, ptr, value, value) -> value
  def zr_proc_inspect(recv, argc, argv, cref, blk)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    # rb_block_to_s names the class through its own to_s, and the text
    # takes the encoding of a name that is not ASCII.
    zr_buf_push(b, Machine.bytes("#<"), 2)
    shown = zr_obj_as_string(zr_real_class(recv))
    if shown == QUNDEF
      zr_buf_free(b)
      return shown
    end
    zr_buf_str(b, shown)
    zr_buf_obj_address(b, recv)
    if !zr_buf_block_where(b, recv)
      zr_buf_free(b)
      return Machine.value(QUNDEF)
    end
    if RProc[recv].lambda != 0
      zr_buf_push(b, Machine.bytes(" (lambda)"), 9)
    end
    zr_buf_byte(b, 62)
    zr_buf_take_at(b, zr_str_ascii_only(shown) ? ENC_BINARY : zr_str_encoding_index(shown))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_proc_lambda_p(recv, argc, argv, cref, blk)
    zr_bool(RProc[recv].lambda != 0)
  end

  # `proc { }` and `Proc.new { }`: the Proc of the block, with no call site
  # that a `break` can reach after this.
  #: (value, word, ptr, value, value) -> value
  def zr_kernel_proc(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("tried to create Proc object without a block"), 43)
    end
    p = zr_block_proc(blk)
    RProc[p].home = 0
    p
  end

  # `Proc.new { }`: as `proc`, and the arguments go to `initialize`, as
  # rb_proc_s_new passes them. For a subclass, it returns a copy of the
  # block as an instance of the subclass, as proc_new does.
  #: (value, word, ptr, value, value) -> value
  def zr_proc_s_new(recv, argc, argv, cref, blk)
    p = zr_kernel_proc(recv, 0, argv, cref, blk)
    return p if p == QUNDEF
    if RBasic[p].klass != recv
      p = zr_copy_cell(p)
      return p if p == QUNDEF
      RBasic[p].klass = recv
    end
    r = zr_send_blk(p, Machine.id(:initialize), argc, argv, blk)
    return r if r == QUNDEF
    p
  end

  # `lambda { }`: the Proc of the block, strict about its arguments, and
  # `return` leaves the lambda itself. A Proc passed with `&` must already
  # be a lambda (a `->`, a Method's, a Symbol's), and comes back unchanged.
  # It refuses all other Procs.
  #: (value, word, ptr, value, value) -> value
  def zr_kernel_lambda(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("tried to create Proc object without a block"), 43)
    end
    if RProc[blk].passed != 0
      if RProc[blk].lambda != 0
        return blk
      end
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("the lambda method requires a literal block"), 42)
    end
    p = zr_block_proc(blk)
    RProc[p].lambda = 1
    p
  end

  # Whether the Proc came to the call as `&proc`, and so is no literal
  # block.
  #: (value) -> value
  def zr_proc_passed_p_m(p)
    zr_bool(!zr_special_p(p) && zr_type(p) == T_PROC && RProc[p].passed != 0)
  end

  # `&value` at a call: nil passes no block. A Proc passes itself, marked as
  # passed (it is not a literal block, which `lambda` refuses). A Symbol
  # passes its Proc. Any other value must respond to `to_proc`.
  #: (value) -> value
  def zr_block_pass(v)
    if v == QNIL || zr_symbol_p(v)
      if zr_symbol_p(v)
        return zr_sym_to_proc_here(v)
      end
      return v
    end
    if !zr_special_p(v) && zr_type(v) == T_PROC
      RProc[v].passed = 1
      return v
    end
    # rb_check_funcall: a method_missing of the program can answer for
    # to_proc, as it does for the other conversions.
    slot = Machine.slot(8)
    converted = zr_convert_call(v, Machine.id(:to_proc), slot)
    return converted if converted == QUNDEF
    if converted == QFALSE
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("no implicit conversion of "), 26)
      zr_buf_class_of(b, v)
      zr_buf_push(b, Machine.bytes(" into Proc"), 10)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    pr = Machine.value(Machine.load64(slot, 0))
    if !zr_special_p(pr) && zr_type(pr) == T_PROC
      return pr
    end
    zr_raise_gives(v, Machine.bytes("Proc"), 4, Machine.bytes("#to_proc gives "), 15, pr)
  end

  # Calls the block with `argc` arguments. Each yield is a back edge of the
  # loop that makes it, so this one place yields to the scheduler for every
  # kernel iterator. Thus a thread that walks a large table yields to the
  # scheduler as a compiled loop does, and a kill reaches it. A block of
  # the core library is no safe point: each core method runs whole, as
  # CRuby's C does, so the scheduler's own lists never change under it.
  #: (value, word, ptr) -> value
  def zr_yield(blk, argc, argv)
    if blk == QNIL
      # No block takes the keywords the caller flagged.
      zr_kw_take()
      return zr_local_jump_error(Machine.bytes("no block given (yield)"), 22, Machine.id(:noreason), Machine.value(QNIL))
    end
    # The caller flagged its keywords in the task. A switch at the poll
    # runs other code, whose calls take the flag, so it is kept aside.
    kw = zr_kw_take()
    meta = RProc[blk].meta
    if meta == 0 || FrameMeta[meta].kind != KIND_HIDDEN
      tick = zr_preempt()
      return tick if tick == QUNDEF
    end
    Task[zr_task()].kw = kw
    Block.call(RProc[blk].fn, blk, argc, argv, Machine.value(QNIL))
  end

  #: (value, value) -> value
  def zr_yield1(blk, v)
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(v))
    zr_yield(blk, 1, slot)
  end

  #: (value, value, value) -> value
  def zr_yield2(blk, a, b)
    slot = Machine.slot(16)
    Machine.store64(slot, 0, Machine.word(a))
    Machine.store64(slot, 8, Machine.word(b))
    zr_yield(blk, 2, slot)
  end

  # Returns the arguments that a block binds. A single Array, or a value
  # whose `to_ary` returns one, spreads over the parameters when the shape
  # of the block requires it (`spread`). Missing arguments are nil, and
  # extra ones are dropped. The code keeps the spread Array in the slot at
  # `keep` of the block's frame record, so a new result of `to_ary` stays
  # rooted while the parameters bind. A block with optional parameters
  # gets a copy (`spread` is 2), as CRuby copies the arguments before a
  # default runs. Thus a default that changes the Array changes nothing the
  # block was called with. Returns the argument count (a fixnum) to read
  # from `argv_out`, or QUNDEF when `to_ary` raised.
  #: (word, ptr, word, ptr, ptr) -> value
  def zr_block_args(argc, argv, spread, argv_out, keep)
    if spread != 0 && argc == 1
      a = zr_check_ary(Machine.value(Machine.load64(argv, 0)))
      return a if a == QUNDEF
      if a != QNIL
        return zr_block_spread(a, spread, argv_out, keep)
      end
    end
    Machine.store64(argv_out, 0, argv)
    zr_fix(argc)
  end

  # Returns the Array `a` as the arguments of a block: rooted at `keep`,
  # and copied first when the defaults of the block could change it.
  #: (value, word, ptr, ptr) -> value
  def zr_block_spread(a, spread, argv_out, keep)
    Machine.store64(keep, 0, Machine.word(a))
    if spread == 2
      a = zr_ary_of(RArray[a].len, RArray[a].ptr)
      Machine.store64(keep, 0, Machine.word(a))
    end
    Machine.store64(argv_out, 0, RArray[a].ptr)
    zr_fix(RArray[a].len)
  end

  # Reads the arguments again after Ruby code ran between two bindings.
  # The `to_ary` of a destructured parameter can grow or empty the spread
  # Array, so the code reads its buffer and length again.
  #: (value, ptr) -> ptr
  def zr_block_argv(kept, argv)
    if kept == QNIL
      return argv
    end
    RArray[kept].ptr
  end

  #: (value, word) -> word
  def zr_block_argc(kept, argc)
    if kept == QNIL || RArray[kept].len >= argc
      return argc
    end
    RArray[kept].len
  end

  # Returns the serial that makes the frame at `rec` different from all
  # other frames at that address. A frame gets its serial the first time
  # code asks for it, because most frames are never a home. A frame with
  # no serial has 0, which no home has.
  #: (ptr) -> word
  def zr_frame_serial(rec)
    if rec == 0
      return 0
    end
    s = Frame[rec].serial
    if s == 0
      t = zr_task()
      s = Task[t].serial + 1
      Task[t].serial = s
      Frame[rec].serial = s
    end
    s
  end

  # Returns the name that called the method frame `rec`, or 0 for a frame
  # that is not a method or whose name is the name in its meta. A block
  # frame keeps its Proc in `entry`, or 0 for a twin.
  #: (ptr) -> word
  def zr_frame_mid(rec)
    e = Frame[rec].entry
    if e == 0 || zr_block_frame_p(rec)
      return 0
    end
    MEntry[e].mid
  end

  #: (ptr) -> bool
  def zr_block_frame_p(rec)
    Frame[rec].meta != 0 && FrameMeta[Frame[rec].meta].kind == KIND_BLOCK
  end

  # Whether the frame `home` with `serial` is still on the stack.
  #: (ptr, word) -> bool
  def zr_frame_live(home, serial)
    rec = Task[zr_task()].top
    while rec != 0
      if rec == home
        return Frame[rec].serial == serial
      end
      rec = Frame[rec].prev
    end
    false
  end

  # A break or a return starts to unwind: `pending_from` is the frame
  # that runs it, which a trace shows as the one that leaves with the
  # value (zr_trace_fire).
  #: (word, value, ptr, word) -> value
  def zr_signal(kind, value, home, site)
    t = zr_task()
    Task[t].pending_kind = kind
    Task[t].pending = value
    Task[t].pending_home = home
    Task[t].pending_site = site
    Task[t].pending_from = Task[t].top
    Machine.value(QUNDEF)
  end

  # Returns a LocalJumpError with its reason (`:break`, `:return`,
  # `:noreason`) and the value of the jump.
  #: (ptr, word, word, value) -> value
  def zr_local_jump_error(bytes, len, reason, v)
    exc = zr_exc_new_str(zr_global(G_LOCAL_JUMP_ERROR), zr_str_new(bytes, len))
    return exc if exc == QUNDEF
    zr_ivar_set(exc, Machine.id(:@exit_value), v)
    zr_ivar_set(exc, Machine.id(:@reason), zr_sym(reason))
    zr_exc_raise(exc)
  end

  # `break v` in the block `p`.
  #: (value, value) -> value
  def zr_break(p, v)
    unless (RBasic[p].flags & FL_ISOLATED) == 0 && zr_frame_live(RProc[p].home, RProc[p].serial) && zr_block_call_live(p)
      # A block of the core library is a C block in CRuby, whose break
      # (rb_iter_break) gives this message when its call has ended.
      meta = RProc[p].meta
      if meta != 0 && FrameMeta[meta].file_len == 0
        return zr_local_jump_error(Machine.bytes("unexpected break"), 16, Machine.id(:break), v)
      end
      return zr_local_jump_error(Machine.bytes("break from proc-closure"), 23, Machine.id(:break), v)
    end
    zr_signal(PENDING_BREAK, v, RProc[p].home, RProc[p].site)
  end

  # Whether the call that got `p` is still running. A break leaves that
  # call, so after it returns there is nothing to break out of, although
  # the method that contains the block can still run: the block was kept
  # and called later.
  #
  # The call that the frame `home` runs now is the frame whose `prev` is
  # `home`, because a frame makes one call at a time. That call got the
  # block when its block is this block: this Proc, or one made from the
  # same literal in the same run of `home`, as `instance_exec` makes to run
  # the block under a different self.
  #: (value) -> bool
  def zr_block_call_live(p)
    home = RProc[p].home
    rec = Task[zr_task()].top
    while rec != 0 && rec != home
      if Frame[rec].prev == home
        # A `define_method` method gets its block from the call, not from where
        # its body was written. Its frame keeps that block in `defined`.
        if zr_bmethod_entry(rec) != 0 && zr_same_block(Frame[rec].defined, p)
          return true
        end
        # The call at the literal's site got the literal's descriptor. A call
        # that got a Proc in its own cell got it with `&`, after the call at
        # the site returned (`capture { break }` then `yielding(&b)`), and
        # ruby raises there as for any orphan break.
        given = Frame[rec].blk
        if !zr_special_p(given) && zr_type(given) == T_PROC && (RBasic[given].flags & FL_STACK) == 0
          return false
        end
        return zr_same_block(given, p)
      end
      rec = Frame[rec].prev
    end
    false
  end

  # The each adapters of the kernel (zr_enum_each, zr_enum_collect) are in
  # place of the block that they give values to, so a `break` in that block
  # leaves the `each` that got the adapter. One adapter keeps its block as
  # its self, and the other keeps it second in a pair.
  #: (value, value) -> bool
  def zr_same_block(given, p)
    if given == p
      return true
    end
    if zr_special_p(given) || zr_type(given) != T_PROC
      return false
    end
    if RProc[given].fn == Machine.addr(:zr_enum_each_block)
      return zr_same_block(RProc[given].self, p)
    end
    if RProc[given].fn == Machine.addr(:zr_enum_collect_block)
      return zr_same_block(zr_ary_at(RProc[given].self, 1), p)
    end
    RProc[given].fn == RProc[p].fn && RProc[given].home == RProc[p].home && RProc[given].serial == RProc[p].serial && RProc[given].site == RProc[p].site
  end

  # `return v` in the block `p`: leaves the method that contains the block,
  # or the lambda.
  #: (value, value) -> value
  def zr_return(p, v)
    home = zr_block_return_home(p)
    if home == 0
      return zr_unexpected_return(v)
    end
    zr_return_from(home, v)
  end

  # Where a `return` in the block `p` goes on: the frame of the scope that
  # holds the block, outside of the blocks around it that are no lambda.
  # When the block is straight in an eval, and that has ended, it is the
  # frame of the code that ran the eval. 0 when the scope has ended.
  #: (value) -> ptr
  def zr_block_return_home(p)
    # A shareable Proc has no link to the method that contains it, so there
    # is no method for its `return` to leave.
    if (RBasic[p].flags & FL_ISOLATED) != 0
      return Machine.ptr(0)
    end
    if zr_frame_live(RProc[p].ret_home, RProc[p].ret_serial)
      return RProc[p].ret_home
    end
    around = FrameMeta[RProc[p].meta].parent
    if around == 0 || FrameMeta[around].kind != KIND_EVAL
      return Machine.ptr(0)
    end
    zr_env_frame(Task[zr_task()].top, RProc[p].env)
  end

  # A `return` in the scope of the frame `rec`, an eval's or a class body's
  # when compiled code calls this. As vm_throw_start does, it goes out
  # through the evals, the class bodies and the blocks around it to a
  # method or a lambda that still runs, whose frame catches it
  # (zr_catch_return). A return that reaches the toplevel ends the file, or
  # the code of an InstructionSequence (zr_file_return_p). When there is
  # none to leave, it raises LocalJumpError.
  #: (ptr, value) -> value
  def zr_return_from(rec, v)
    in_class = false
    while rec != 0
      meta = Frame[rec].meta
      kind = FrameMeta[meta].kind
      if kind == KIND_CLASS || kind == KIND_MODULE
        in_class = true
        rec = zr_meta_frame(Frame[rec].prev, FrameMeta[meta].lexical)
      elsif kind == KIND_SCLASS
        in_class = true
        rec = zr_meta_frame(Frame[rec].prev, FrameMeta[meta].parent)
      elsif (kind == KIND_MAIN || kind == KIND_TOP || kind == KIND_COMPILED) && (in_class || !zr_file_return_p(rec))
        rec = Machine.ptr(0)
      elsif kind == KIND_EVAL || (kind == KIND_BLOCK && FrameMeta[meta].env == ENV_WALKED)
        rec = zr_env_frame(Frame[rec].prev, REnv[Machine.value(Machine.load64(rec + Frame.size, 0))].parent)
      elsif FrameMeta[meta].env == ENV_WALKED
        return zr_walk_return_to(rec, v)
      elsif kind == KIND_BLOCK && !zr_frame_lambda_p(rec)
        # A block that a site runs inline has no Proc: its frame is above
        # the iterator's, which is above the site's (zr_iter_enter).
        blk = Frame[rec].entry
        rec = blk == 0 ? Frame[Frame[rec].prev].prev : zr_block_return_home(Machine.value(blk))
      else
        return zr_signal(PENDING_RETURN, v, rec, 0)
      end
    end
    zr_unexpected_return(v)
  end

  #: (value) -> value
  def zr_unexpected_return(v)
    zr_local_jump_error(Machine.bytes("unexpected return"), 17, Machine.id(:return), v)
  end

  # Whether a `return` can end the file whose toplevel runs in the frame
  # `top`. As in ruby, the frames of the file's own evals and lambdas that
  # run above it decide, from the newest: a lambda says no, and an eval
  # says whether the file runs it outside of any block.
  #: (ptr) -> bool
  def zr_file_return_p(top)
    ends = true
    rec = Task[zr_task()].top
    while rec != 0 && rec != top
      meta = Frame[rec].meta
      if meta != 0 && (FrameMeta[meta].kind == KIND_EVAL || FrameMeta[meta].kind == KIND_BLOCK) && zr_meta_same(zr_meta_root(meta), Frame[top].meta)
        if FrameMeta[meta].kind == KIND_EVAL
          while FrameMeta[meta].kind == KIND_EVAL
            meta = FrameMeta[meta].parent
          end
          ends = FrameMeta[meta].kind != KIND_BLOCK
        elsif zr_frame_lambda_p(rec)
          ends = false
        end
      end
      rec = Frame[rec].prev
    end
    ends
  end

  # Whether the block of the frame `rec` runs as a lambda: its Proc is one,
  # or it is the body of a method, whose direct function (FrameMeta `twin`)
  # has no Proc. The `home` of a walked one is its own scope
  # (Tree#run_block).
  #: (ptr) -> bool
  def zr_frame_lambda_p(rec)
    meta = Frame[rec].meta
    if FrameMeta[meta].env == ENV_WALKED
      members = zr_struct_values(Machine.value(Machine.load64(rec + Frame.size, 8)))
      return zr_ary_at(members, WALK_HOME) == zr_ary_at(zr_ary_at(members, WALK_CHAIN), 0)
    end
    blk = Frame[rec].entry
    blk == 0 ? FrameMeta[meta].twin != 0 : RProc[Machine.value(blk)].lambda != 0
  end

  # The scope that holds the locals of the block or the eval `meta`: a
  # method, a file, or a class body. 0 for an eval with an unknown scope.
  #: (ptr) -> ptr
  def zr_meta_root(meta)
    while meta != 0 && (FrameMeta[meta].kind == KIND_BLOCK || FrameMeta[meta].kind == KIND_EVAL)
      meta = FrameMeta[meta].parent
    end
    meta
  end

  # Whether two metas are of one scope. A rescue clause of walked code has
  # a copy of its scope's (zr_walk_rescue_meta_m).
  #: (ptr, ptr) -> bool
  def zr_meta_same(a, b)
    a == b || (a != 0 && b != 0 && FrameMeta[a].env == ENV_WALKED && FrameMeta[a].fn == FrameMeta[b].fn)
  end

  # The newest frame from `rec` down that runs the scope of `meta`, or 0.
  #: (ptr, ptr) -> ptr
  def zr_meta_frame(rec, meta)
    while rec != 0 && !zr_meta_same(meta, Frame[rec].meta)
      rec = Frame[rec].prev
    end
    rec
  end

  # The newest frame from `rec` down that has its locals in the Env `env`,
  # or in the nearest Env around it that a frame there has. 0 for none.
  #: (ptr, value) -> ptr
  def zr_env_frame(rec, env)
    while env != QNIL
      up = REnv[env].parent
      if REnv[env].cell != QNIL
        env = REnv[env].cell
      end
      r = rec
      while r != 0
        if Frame[r].meta != 0 && FrameMeta[Frame[r].meta].env != 0
          own = Machine.value(Machine.load64(r + Frame.size, 0))
          if own == env
            return r
          end
        end
        r = Frame[r].prev
      end
      env = up
    end
    Machine.ptr(0)
  end

  # At a call site with a block: returns the value of the pending break
  # when it is for this site, else undef (the pending unwind stays).
  #: (ptr, word) -> value
  def zr_catch_break(rec, site)
    t = zr_task()
    if Task[t].pending_kind == PENDING_BREAK && Task[t].pending_home == rec && Task[t].pending_site == site
      v = Task[t].pending
      Task[t].pending_kind = PENDING_RAISE
      Task[t].pending = Machine.value(QNIL)
      return v
    end
    Machine.value(QUNDEF)
  end

  # In the landing block of a method: returns the value of the pending
  # return when it is for this method, else undef.
  #: (ptr) -> value
  def zr_catch_return(rec)
    t = zr_task()
    if Task[t].pending_kind == PENDING_RETURN && Task[t].pending_home == rec
      v = Task[t].pending
      Task[t].pending_kind = PENDING_RAISE
      Task[t].pending = Machine.value(QNIL)
      return v
    end
    Machine.value(QUNDEF)
  end

  # `block_given?` reads the block of the code that calls it.
  #: (value, word, ptr, value, value) -> value
  def zr_block_given_p(recv, argc, argv, cref, blk)
    caller = zr_frame_written(Frame[Task[zr_task()].top].prev)
    zr_bool(caller != 0 && Frame[caller].blk != QNIL)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_times(recv, argc, argv, cref, blk)
    # A redefined Integer#< or Integer#succ runs for a Bignum too.
    if blk != QNIL && (Machine.gates & (GATE_LT | GATE_SUCC)) != 0
      return zr_int_times_sent(recv, blk)
    end
    if !zr_fixnum_p(recv)
      return zr_big_route_blk(recv, Machine.id(:times), argc, argv, blk)
    end
    if blk == QNIL
      # int_times_size: a negative count runs nothing.
      return zr_enum_for(recv, Machine.id(:times), argc, argv, zr_fix2long(recv) < 0 ? zr_fix(0) : recv)
    end
    n = zr_fix2long(recv)
    i = 0
    while i < n
      r = zr_yield1(blk, zr_fix(i))
      return r if r == QUNDEF
      i += 1
    end
    recv
  end

  # Whether Integer#< is ruby's own, which num_step_negative_p asks
  # (method_basic_p) before it reads a step's sign natively.
  #: () -> value
  def zr_int_lt_basic_p
    zr_bool((Machine.gates & GATE_LT) == 0)
  end

  # Integer#times as <internal:numeric> writes it, for a program that
  # redefined Integer#< or Integer#succ: `while i < self`, then
  # `i = i.succ`, each a send.
  #: (value, value) -> value
  def zr_int_times_sent(recv, blk)
    slot = Machine.slot(8)
    i = zr_fix(0)
    while true
      Machine.store64(slot, 0, Machine.word(recv))
      more = zr_send(i, Machine.id(:<), 1, slot)
      return more if more == QUNDEF
      if more == QNIL || more == QFALSE
        return recv
      end
      r = zr_yield1(blk, i)
      return r if r == QUNDEF
      i = zr_send(i, Machine.id(:succ), 0, slot)
      return i if i == QUNDEF
    end
    recv
  end

  # Writes the bound of `upto` (dir 1) or `downto` (dir -1) to `out`. A
  # fixnum stays as it is, and a Float becomes its floor or ceiling. Any
  # other value coerces or fails, as an Integer operand does.
  #: (value, ptr, ptr, word) -> value
  def zr_int_bound(recv, argv, out, dir)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_float_p(other)
      d = zr_float_value(other)
      if zr_nan_p(d)
        # Nothing compares with NaN, so the loop is empty.
        Machine.store64(out, 0, zr_fix2long(recv) - dir)
        return Machine.value(QNIL)
      end
      d = dir > 0 ? Machine.floor(d) : Machine.ceil(d)
      if d > Machine.f64(4890909195324358656)
        d = Machine.f64(4890909195324358656)
      elsif d < Machine.f64(0) - Machine.f64(4890909195324358656)
        d = Machine.f64(0) - Machine.f64(4890909195324358656)
      end
      Machine.store64(out, 0, Machine.to_int(d))
      return Machine.value(QNIL)
    end
    if zr_big_p(other)
      # A Bignum bound is past every fixnum: the loop runs to the end of the
      # fixnum range, or not at all.
      beyond = zr_core_send(other, Machine.id(:negative?), 0, 0)
      return beyond if beyond == QUNDEF
      toward = beyond == QTRUE ? 0 - 1 : 1
      if toward == dir
        Machine.store64(out, 0, dir > 0 ? 4611686018427387903 : 0 - 4611686018427387904)
      else
        Machine.store64(out, 0, zr_fix2long(recv) - dir)
      end
      return Machine.value(QNIL)
    end
    if !zr_fixnum_p(other)
      return zr_cmperr_coerce(recv, other)
    end
    zr_int_operand(recv, argv, out, 0, 3)
  end

  # Returns the size of `upto` or `downto`: the number of steps to the
  # bound, exact for a Bignum, and 0 on the wrong side. Returns nil for a
  # bound that is not a number.
  #: (value, word, ptr, word) -> value
  def zr_int_step_size(recv, argc, argv, dir)
    if argc != 1
      return Machine.value(QNIL)
    end
    other = Machine.value(Machine.load64(argv, 0))
    if zr_big_p(other)
      slot = Machine.slot(8)
      Machine.store64(slot, 0, Machine.word(dir > 0 ? recv : other))
      span = zr_core_send(dir > 0 ? other : recv, Machine.id(:-), 1, slot)
      return span if span == QUNDEF
      if zr_core_send(span, Machine.id(:negative?), 0, 0) == QTRUE
        return zr_fix(0)
      end
      Machine.store64(slot, 0, Machine.word(zr_fix(1)))
      return zr_core_send(span, Machine.id(:+), 1, slot)
    end
    if !zr_fixnum_p(other) && !zr_float_p(other)
      return Machine.value(QNIL)
    end
    # ruby_float_step_size: an infinite stop ahead never ends, and one
    # behind runs nothing.
    if zr_float_p(other) && zr_inf_p(zr_float_value(other))
      d = zr_float_value(other)
      if (dir > 0) == (d > Machine.f64(0))
        return zr_float_new(dir > 0 ? d : Machine.f64(0) - d)
      end
      return zr_fix(0)
    end
    out = Machine.slot(8)
    r = zr_int_bound(recv, argv, out, dir)
    return r if r == QUNDEF
    n = ((Machine.load64(out, 0) - zr_fix2long(recv)) * dir) + 1
    zr_fix(n < 0 ? 0 : n)
  end

  # Whether an upto or downto stop is no Integer and no Float.
  #: (value) -> bool
  def zr_int_unsized_stop_p(other)
    !zr_fixnum_p(other) && !zr_float_p(other) && !zr_big_p(other)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_upto(recv, argc, argv, cref, blk)
    # A redefined Integer#> or Integer#succ runs for every stop.
    if blk != QNIL && (Machine.gates & (GATE_GT | GATE_SUCC)) != 0
      return zr_int_upto_sent(recv, Machine.value(Machine.load64(argv, 0)), blk)
    end
    if !zr_fixnum_p(recv)
      return zr_big_route_blk(recv, Machine.id(:upto), argc, argv, blk)
    end
    if blk == QNIL
      # A stop that is not a number gets a size that compares the two
      # ends when it is asked for, as ruby_num_interval_step_size does.
      if argc == 1 && zr_int_unsized_stop_p(Machine.value(Machine.load64(argv, 0)))
        slot = Machine.slot(16)
        Machine.store64(slot, 0, Machine.word(zr_sym(Machine.id(:upto))))
        Machine.store64(slot, 8, Machine.load64(argv, 0))
        return zr_core_send(recv, Machine.id(:interval_enum), 2, slot)
      end
      return zr_enum_for(recv, Machine.id(:upto), argc, argv, zr_int_step_size(recv, argc, argv, 1))
    end
    # A stop that is no number is compared with a send for each step.
    if argc == 1 && zr_int_unsized_stop_p(Machine.value(Machine.load64(argv, 0)))
      slot = Machine.slot(16)
      Machine.store64(slot, 0, Machine.word(zr_sym(Machine.id(:upto))))
      Machine.store64(slot, 8, Machine.load64(argv, 0))
      return zr_core_send_blk(recv, Machine.id(:interval_each), 2, slot, blk)
    end
    out = Machine.slot(8)
    r = zr_int_bound(recv, argv, out, 1)
    return r if r == QUNDEF
    i = zr_fix2long(recv)
    last = Machine.load64(out, 0)
    while i <= last
      r = zr_yield1(blk, zr_fix(i))
      return r if r == QUNDEF
      i += 1
    end
    recv
  end

  # Integer#upto as <internal:numeric> writes it, for a program that
  # redefined Integer#> or Integer#succ: `until (cmp = from > to)`, then
  # `from = from.succ`, each a send.
  #: (value, value, value) -> value
  def zr_int_upto_sent(recv, stop, blk)
    slot = Machine.slot(8)
    i = recv
    while true
      Machine.store64(slot, 0, Machine.word(stop))
      past = zr_send(i, Machine.id(:>), 1, slot)
      return past if past == QUNDEF
      if past == QNIL
        return zr_cmperr(i, stop)
      end
      if past != QFALSE
        return recv
      end
      r = zr_yield1(blk, i)
      return r if r == QUNDEF
      i = zr_send(i, Machine.id(:succ), 0, slot)
      return i if i == QUNDEF
    end
    recv
  end

  #: (value, word, ptr, value, value) -> value
  def zr_int_downto(recv, argc, argv, cref, blk)
    if !zr_fixnum_p(recv)
      return zr_big_route_blk(recv, Machine.id(:downto), argc, argv, blk)
    end
    if blk == QNIL
      # A stop that is not a number gets a size that compares the two
      # ends when it is asked for, as ruby_num_interval_step_size does.
      if argc == 1 && zr_int_unsized_stop_p(Machine.value(Machine.load64(argv, 0)))
        slot = Machine.slot(16)
        Machine.store64(slot, 0, Machine.word(zr_sym(Machine.id(:downto))))
        Machine.store64(slot, 8, Machine.load64(argv, 0))
        return zr_core_send(recv, Machine.id(:interval_enum), 2, slot)
      end
      return zr_enum_for(recv, Machine.id(:downto), argc, argv, zr_int_step_size(recv, argc, argv, 0 - 1))
    end
    # A stop that is no number walks as int_downto's generic loop does.
    if argc == 1 && zr_int_unsized_stop_p(Machine.value(Machine.load64(argv, 0)))
      slot = Machine.slot(16)
      Machine.store64(slot, 0, Machine.word(zr_sym(Machine.id(:downto))))
      Machine.store64(slot, 8, Machine.load64(argv, 0))
      return zr_core_send_blk(recv, Machine.id(:interval_each), 2, slot, blk)
    end
    out = Machine.slot(8)
    r = zr_int_bound(recv, argv, out, 0 - 1)
    return r if r == QUNDEF
    i = zr_fix2long(recv)
    last = Machine.load64(out, 0)
    while i >= last
      r = zr_yield1(blk, zr_fix(i))
      return r if r == QUNDEF
      i -= 1
    end
    recv
  end

  # A builtin iterator called with no block: returns
  # `to_enum(:name, *args)`, with the count of values that it would yield,
  # or nil when that count is unknown. A `size` of :__length__ is the
  # length of the Array or Hash at the time it is asked for
  # (ary_enum_length, hash_enum_size).
  #: (value, word, word, ptr, value) -> value
  def zr_enum_for(recv, mid, argc, argv, size)
    # A builtin called through an alias (`filter` for `select`, `each_pair`
    # for `each`) returns an enumerator with the name of the alias, as ruby's
    # records the called name.
    top = Task[zr_task()].top
    if Frame[top].entry != 0 && Frame[top].meta != 0 && FrameMeta[Frame[top].meta].kind == KIND_BUILTIN
      mid = zr_frame_mid(top)
    end
    args = zr_ary_new(argc + 2)
    zr_ary_push(args, zr_sym(mid))
    i = 0
    while i < argc
      zr_ary_push(args, Machine.value(Machine.load64(argv + (i * 8), 0)))
      i += 1
    end
    zr_ary_push(args, size)
    zr_core_send(recv, Machine.id(:enum_with_size), RArray[args].len, RArray[args].ptr)
  end

  # The loop reads the length of the Array again at each step, because the
  # block can change it.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_each(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:each), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    i = 0
    while i < RArray[recv].len
      r = zr_yield1(blk, zr_ary_at(recv, i))
      return r if r == QUNDEF
      i += 1
    end
    recv
  end

  # Sets up the two frames of an iterator that a site runs inline (the
  # lowering's Function::Iterators). The first is the builtin's frame, as
  # zr_builtin_fn makes it. The second is the block's frame, as the block's
  # own prologue would make it. Both are in `recs` on the caller's stack,
  # linked under the caller's frame, which is the top. The site stores the
  # caller's frame back when the loop ends, and its landing block does the
  # same on a pending unwind. The gate that the site checked tells that
  # `mid` is the builtin that the receiver's class finds.
  #: (ptr, value, word, ptr) -> void
  def zr_iter_enter(recs, recv, mid, meta)
    t = zr_task()
    home = Task[t].top
    zr_builtin_frame(recs, home, recv, mid)
    b = recs + Frame.size
    Frame[b].prev = recs
    Frame[b].meta = meta
    Frame[b].line = 0
    Frame[b].serial = 0
    Frame[b].self = Frame[home].self
    Frame[b].cref = Frame[home].cref
    Frame[b].blk = Frame[home].blk
    Frame[b].nvalues = 0
    Frame[b].entry = 0
    Frame[b].svars = Machine.value(QNIL)
    Frame[b].defined = Machine.value(QNIL)
    Task[t].top = b
  end

  # Fills `rec` as the frame of the builtin `mid` of `recv`, linked under
  # `home`, as zr_builtin_fn makes it. The entry is the core's own, which
  # the gate tells that a site of the program finds. The code of eval
  # support runs its loops so whatever the program did to `mid`: it can be
  # redefined, or gone.
  #: (ptr, ptr, value, word) -> void
  def zr_builtin_frame(rec, home, recv, mid)
    e = zr_find_core_method(zr_class_of(recv), mid)
    Frame[rec].prev = home
    Frame[rec].meta = MEntry[e].meta
    Frame[rec].line = 0
    Frame[rec].serial = 0
    Frame[rec].self = recv
    Frame[rec].cref = Machine.value(QNIL)
    Frame[rec].blk = Machine.value(QNIL)
    Frame[rec].nvalues = 0
    Frame[rec].entry = e
    Frame[rec].svars = Machine.value(QNIL)
    Frame[rec].defined = Machine.value(QNIL)
  end

  # Whether `v` is an Array whose `each` is Array's own. Then an Enumerable
  # method can walk it by index and give the same result as `each`.
  #: (value) -> value
  def zr_ary_plain_each_p(v)
    if zr_special_p(v) || zr_type(v) != T_ARRAY
      return Machine.value(QFALSE)
    end
    zr_key_builtin_p(v, Machine.id(:each), Machine.addr(:zr_ary_each)) ? Machine.value(QTRUE) : Machine.value(QFALSE)
  end

  # Enumerable#each_with_index over an Array whose `each` is Array's own
  # (zr_ary_plain_each_p): the walk runs under a frame of Array#each, as
  # the each that rb_block_call calls does, so a backtrace out of the
  # block names it.
  #: (value, value) -> value
  def zr_ary_each_with_index_m(recv, blk)
    t = zr_task()
    home = Task[t].top
    rec = Machine.slot(Frame.size)
    zr_builtin_frame(rec, home, recv, Machine.id(:each))
    Task[t].top = rec
    r = zr_ary_each_with_index(recv, 0, 0, Machine.value(QNIL), blk)
    Task[t].top = home
    r
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_each_with_index(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:each_with_index), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    i = 0
    while i < RArray[recv].len
      r = zr_yield2(blk, zr_ary_at(recv, i), zr_fix(i))
      return r if r == QUNDEF
      i += 1
    end
    recv
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_each_index(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:each_index), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    i = 0
    while i < RArray[recv].len
      r = zr_yield1(blk, zr_fix(i))
      return r if r == QUNDEF
      i += 1
    end
    recv
  end

  # `map`: puts the results into a new Array, which the frame keeps rooted
  # through the receiver's slot.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_map(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:map), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    out = zr_ary_new(RArray[recv].len)
    i = 0
    while i < RArray[recv].len
      r = zr_yield1(blk, zr_ary_at(recv, i))
      return r if r == QUNDEF
      zr_ary_push(out, r)
      i += 1
    end
    out
  end

  # `collect`: the body of map, and an Enumerator with the name `collect`,
  # as CRuby gives the name that it was called by.
  #: (value, word, ptr, value, value) -> value
  def zr_ary_collect(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:collect), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    zr_ary_map(recv, argc, argv, cref, blk)
  end

  # `select`/`reject`: `keep` tells which block results keep the element.
  # select reads the element again after the block (rb_ary_elt), and
  # reject keeps the one it yielded, as array.c does.
  #: (value, value, bool) -> value
  def zr_ary_filter(recv, blk, keep)
    out = zr_ary_new(4)
    i = 0
    while i < RArray[recv].len
      v = zr_ary_at(recv, i)
      r = zr_yield1(blk, v)
      return r if r == QUNDEF
      if (r != QNIL && r != QFALSE) == keep
        zr_ary_push(out, keep ? zr_ary_at(recv, i) : v)
      end
      i += 1
    end
    out
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_select(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:select), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    zr_ary_filter(recv, blk, true)
  end

  #: (value, word, ptr, value, value) -> value
  def zr_ary_reject(recv, argc, argv, cref, blk)
    if blk == QNIL
      return zr_enum_for(recv, Machine.id(:reject), argc, argv, zr_sym(Machine.id(:__length__)))
    end
    zr_ary_filter(recv, blk, false)
  end

  # Returns the element that a block passed on to `each` sees: the one
  # yielded value, or the several values as an Array.
  #: (value) -> value
  def zr_enum_value(values)
    if RArray[values].len == 1
      return zr_ary_at(values, 0)
    end
    if RArray[values].len == 0
      return Machine.value(QNIL)
    end
    values
  end

  # A proc that a core method makes, as `curry` and `>>` do. Its
  # parameters are `[[:rest]]` and its arity is -1, whatever the block
  # behind it takes, as for the procs that CRuby makes in C.
  #: () -> ptr
  def zr_anonymous_meta
    meta = Machine.static(:anonymous_meta, FrameMeta.size)
    if FrameMeta[meta].params == 0
      table = zr_xmalloc(24)
      Machine.store64(table, 0, 1)
      Machine.store64(table, 8, PARAM_REST)
      Machine.store64(table, 16, 0)
      FrameMeta[meta].params = table
      FrameMeta[meta].arity = 0 - 1
      FrameMeta[meta].kind = KIND_BLOCK
      FrameMeta[meta].owner = Machine.value(QNIL)
    end
    meta
  end

  #: (value) -> value
  def zr_proc_anonymous(p)
    RProc[p].meta = zr_anonymous_meta()
    p
  end

  # The frame data of a lambda that the core makes over one argument, as
  # rb_func_lambda_new(fn, obj, 1, 1) makes Hash#to_proc's: arity 1, one
  # unnamed required parameter, and no source location.
  #: () -> ptr
  def zr_anonymous_meta1
    meta = Machine.static(:anonymous_meta1, FrameMeta.size)
    if FrameMeta[meta].params == 0
      table = zr_xmalloc(24)
      Machine.store64(table, 0, 1)
      Machine.store64(table, 8, PARAM_REQ)
      Machine.store64(table, 16, 0)
      FrameMeta[meta].params = table
      FrameMeta[meta].arity = 1
      FrameMeta[meta].kind = KIND_BLOCK
      FrameMeta[meta].owner = Machine.value(QNIL)
    end
    meta
  end

  #: (value) -> value
  def zr_proc_anonymous1(p)
    RProc[p].meta = zr_anonymous_meta1()
    p
  end

  # Two Procs are equal when they wrap one block over one scope, as `dup`
  # and `clone` make them.
  #: (value, word, ptr, value, value) -> value
  def zr_proc_eq(recv, argc, argv, cref, blk)
    other = Machine.value(Machine.load64(argv, 0))
    if zr_special_p(other) || zr_type(other) != T_PROC
      return Machine.value(QFALSE)
    end
    # Two copies from Proc#refined are one when they have one set of
    # refinements, as the memo of proc_refined gives them one iseq.
    if RProc[recv].fn == Machine.addr(:zr_refined_block) && RProc[other].fn == RProc[recv].fn && !zr_same_elements_p(RProc[recv].refined, RProc[other].refined)
      return Machine.value(QFALSE)
    end
    zr_bool(RProc[recv].fn == RProc[other].fn && RProc[recv].env == RProc[other].env &&
            RProc[recv].self == RProc[other].self && RProc[recv].lambda == RProc[other].lambda)
  end

  # The parts that zr_proc_eq compares, but the lambda flag. A Symbol's
  # Proc has the code and no scope of every other one, and its self.
  #: (value, word, ptr, value, value) -> value
  def zr_proc_hash(recv, argc, argv, cref, blk)
    h = zr_hash_mix(Machine.word(RProc[recv].fn) ^ Machine.word(RProc[recv].env))
    zr_fix(zr_hash_mix(h ^ Machine.word(RProc[recv].self)) & 4611686018427387903)
  end
end
