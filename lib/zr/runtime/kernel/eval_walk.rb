# What the kernel does for the code that the eval walker runs
# (lib/zr/eval/interpreter/tree.rb): a call, a constant, an assignment, or
# any other work of a node that can call the program or raise.
#
# The walker's own frames show in no backtrace, as ruby's compiler and VM
# are C (Lower::Function#walker_frame?). So the work of a node runs under
# a frame that this file pushes (zr_walk_push): its FrameMeta names the
# walked scope (an eval's code, a method or a block that the string
# defines), and its line is that of the node. It has the self, the cref,
# the block, the `$~` and the locals of that scope.
# So a backtrace, caller_locations, a warning's place, `private`, a match,
# an eval and a `binding` see the walked code, as they see compiled code.
#
# `ctx` is the walker's context of the node (Tree::Ctx) and `line` its
# line, in each function that takes them.

module Zr::Kern
  # A FrameMeta for one scope of walked code, never freed: the walker
  # keeps one for each scope, so their number is that of the scopes. `row`
  # is what World.walk_meta gives, in order: the KIND_ number, the name
  # (a Symbol or nil), the class of a method or nil, the path that the
  # frame shows, the meta of the scope around it (a block's, an eval's
  # caller) as an Integer or nil, whether the code has no absolute path,
  # the Ruby::Box of the code or nil for main, the parameters of a method
  # as Method#parameters gives them or nil (an eval in the method builds
  # its bare `super` from them), and the table of the names of its locals
  # (zr_walk_env_table_m), which a NameError in it lists.
  #: (value) -> value
  def zr_walk_meta_m(row)
    name = zr_ary_at(row, 1)
    file = zr_ary_at(row, 3)
    parent = zr_ary_at(row, 4)
    box = zr_ary_at(row, 6)
    params = zr_ary_at(row, 7)
    m = zr_xmalloc(FrameMeta.size)
    Libc.memset(m, Machine.i32(0), FrameMeta.size)
    kind = zr_fix2long(zr_ary_at(row, 0))
    FrameMeta[m].kind = kind
    if name != QNIL
      FrameMeta[m].name = zr_sym2id(name)
    end
    FrameMeta[m].owner = zr_ary_at(row, 2)
    len = RString[file].len
    path = zr_xmalloc(len + 1)
    zr_memcpy(path, RString[file].ptr, len)
    Machine.store8(path + len, 0, Machine.i8(0))
    FrameMeta[m].file = path
    FrameMeta[m].file_len = len
    if parent != QNIL
      if kind == KIND_CLASS || kind == KIND_MODULE
        FrameMeta[m].lexical = Machine.ptr(zr_fix2long(parent))
      else
        FrameMeta[m].parent = Machine.ptr(zr_fix2long(parent))
      end
    end
    if zr_ary_at(row, 5) == QTRUE
      FrameMeta[m].evaled = 1
    end
    if box != QNIL
      FrameMeta[m].box = box
    end
    if params != QNIL
      FrameMeta[m].params = zr_param_table(params)
    end
    FrameMeta[m].locals = Machine.ptr(zr_fix2long(zr_ary_at(row, 8)))
    FrameMeta[m].env = ENV_WALKED
    # The walker runs the code, so it has no function. Its address here
    # tells one scope from another (zr_walk_rescue_meta_m keeps it).
    FrameMeta[m].fn = m
    zr_fix(Machine.word(m))
  end

  # The meta of a rescue clause in walked code: a copy of `meta` whose
  # rescues table (zr_frame_levels) has the clause's `begin` line first,
  # then the lines of the clauses around it. CRuby runs a rescue clause in
  # a frame of its own, so a caller list from the clause counts a level
  # more, which shows the scope at the `begin`.
  #: (value, value) -> value
  def zr_walk_rescue_meta_m(meta, line)
    from = Machine.ptr(zr_fix2long(meta))
    m = zr_xmalloc(FrameMeta.size)
    zr_memcpy(m, from, FrameMeta.size)
    old = FrameMeta[from].rescues
    n = old == 0 ? 0 : Machine.load64(old, 0)
    table = zr_xmalloc(16 + (n * 8))
    Machine.store64(table, 0, n + 1)
    # The node id of a frame that zr_walk_send_m pushes for this meta.
    node = FrameMeta[from].evaled != 0 ? 1 : 0
    Machine.store64(table, 8, (node << 32) | (zr_fix2long(line) & WALK_LINE_MASK))
    if n > 0
      zr_memcpy(table + 16, old + 8, n * 8)
    end
    FrameMeta[m].rescues = table
    zr_fix(Machine.word(m))
  end

  # The bits of Frame.line that hold the line (the node id is above them).
  WALK_LINE_MASK = 4294967295
  # The node id of a frame in a walked eval: the walker keeps no spots,
  # so a Location there is one in an eval whose lines were not kept
  # (zr_frame_place_id), as a compiled eval's is.
  WALK_EVAL_NODE = 4294967296

  # The place of each member of a Tree::Ctx, a Data, that a frame has.
  WALK_SELF = 0
  WALK_CREF = 1
  WALK_CHAIN = 2
  WALK_BLOCK = 3
  WALK_SVARS = 4
  WALK_META = 5
  WALK_HOME = 6

  # Pushes `rec`, a Frame with two values in the caller's stack, for the
  # walked code of `ctx` at `line`. The values are the Env of its innermost
  # scope and `ctx` itself (ENV_WALKED). zr_walk_pop pops it.
  #: (ptr, value, value) -> void
  def zr_walk_push(rec, ctx, line)
    t = zr_task()
    members = zr_struct_values(ctx)
    meta = Machine.ptr(zr_fix2long(zr_ary_at(members, WALK_META)))
    Frame[rec].prev = Task[t].top
    Frame[rec].meta = meta
    Frame[rec].line = zr_fix2long(line) & WALK_LINE_MASK
    if FrameMeta[meta].evaled != 0
      Frame[rec].line = Frame[rec].line | WALK_EVAL_NODE
    end
    Frame[rec].serial = 0
    Frame[rec].self = zr_ary_at(members, WALK_SELF)
    Frame[rec].cref = zr_ary_at(members, WALK_CREF)
    Frame[rec].blk = zr_ary_at(members, WALK_BLOCK)
    Frame[rec].live = 7 # both slots
    Frame[rec].entry = 0
    Frame[rec].svars = zr_ary_at(members, WALK_SVARS)
    Frame[rec].defined = Machine.value(QNIL)
    scope = zr_ary_at(zr_ary_at(members, WALK_CHAIN), 0)
    env = scope == QNIL ? scope : zr_ivar_get(scope, Machine.id(:@env))
    Machine.store64(rec + Frame.size, 0, Machine.word(env))
    Machine.store64(rec + Frame.size, 8, Machine.word(ctx))
    Task[t].top = rec
  end

  # Pops `rec` and returns `r`, the value of the work under it.
  #: (ptr, value) -> value
  def zr_walk_pop(rec, r)
    Task[zr_task()].top = Frame[rec].prev
    r
  end

  # Runs the walker's own block `blk` under the frame, for an error that
  # the walker raises itself.
  #: (value, value, value) -> value
  def zr_walk_under_m(ctx, line, blk)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_yield(blk, 0, Machine.ptr(0)))
  end

  # Sends `name` with the Array `args` to `recv`. `mode` is zr_dispatch's
  # (0 for no receiver or self, 2 for another receiver), plus
  # WALK_KEYWORDS when the last element of `args` is a keyword Hash, and
  # WALK_NEW for a `new` that compiles to opt_new (zr_new_cached).
  WALK_KEYWORDS = 256
  WALK_NEW = 512

  #: (value, value, value, value, value, value, value) -> value
  def zr_walk_send_m(ctx, line, recv, name, args, blk, mode)
    m = zr_fix2long(mode)
    if (m & WALK_KEYWORDS) != 0
      zr_kw_pass()
      m = m - WALK_KEYWORDS
    end
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    if (m & WALK_NEW) != 0
      return zr_walk_pop(rec, zr_walk_new(recv, args, blk, m - WALK_NEW))
    end
    zr_walk_pop(rec, zr_dispatch(0, recv, zr_sym2id(name), RArray[args].len, RArray[args].ptr, m, blk))
  end

  # `recv.new(*args)` as opt_new runs it: the object and its initialize,
  # with no frame and no event of Class#new. The walker keeps no call cache
  # for a site.
  #: (value, value, value, word) -> value
  def zr_walk_new(recv, args, blk, mode)
    zr_new_cached(0, recv, RArray[args].len, RArray[args].ptr, blk, mode)
  end

  # A `yield` with the Array `args` to the block of the method, or the
  # error when it has none. `keywords` is true when the last element of
  # `args` is a keyword Hash.
  #: (value, value, value, value) -> value
  def zr_walk_yield_m(ctx, line, args, keywords)
    if keywords == QTRUE
      zr_kw_pass()
    end
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_yield(Frame[rec].blk, RArray[args].len, RArray[args].ptr))
  end

  # `super` with the Array `args`: the frame tells the method that it goes
  # on from. `bare` is true for a bare `super` in a block, which CRuby
  # refuses where define_method made the block a method.
  #: (value, value, value, value, value, value) -> value
  def zr_walk_super_m(ctx, line, args, blk, keywords, bare)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    if bare == QTRUE && zr_zsuper_in_block(rec) == QUNDEF
      return zr_walk_pop(rec, Machine.value(QUNDEF))
    end
    if keywords == QTRUE
      zr_kw_pass()
    end
    zr_walk_pop(rec, zr_super(0, rec, RArray[args].len, RArray[args].ptr, blk))
  end

  # A bare `super` outside a def, which raises (zr_zsuper_outside), and
  # `defined?(super)`.
  #: (value, value) -> value
  def zr_walk_zsuper_m(ctx, line)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_zsuper_outside(rec))
  end

  #: (value, value) -> value
  def zr_walk_super_defined_m(ctx, line)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_super_defined(rec))
  end

  # The call that runs the walked def `meta`, from the frame `rec` down, or
  # nil when it has returned: the walker's Proc for the def (Tree#define)
  # runs as a define_method method, and this is the copy of that Proc
  # which the call runs (zr_bmethod_fn).
  #: (ptr, ptr) -> value
  def zr_walk_call(rec, meta)
    while rec != 0
      fm = Frame[rec].meta
      if fm != 0 && FrameMeta[fm].kind == KIND_BLOCK && Frame[rec].entry != 0
        p = Machine.value(Frame[rec].entry)
        if (RBasic[p].flags & FL_BMETHOD_RUN) != 0 && RProc[p].cref != QNIL && zr_walked_body_p(RCref[RProc[p].cref].entry, meta)
          return p
        end
      end
      rec = Frame[rec].prev
    end
    Machine.value(QNIL)
  end

  # The name that the call of the method around the walked frame `rec` used
  # (`__callee__`), which an alias changes, or 0 outside a walked method.
  #: (ptr) -> word
  def zr_walk_callee(rec)
    meta = zr_method_meta_of(rec)
    if meta == 0 || FrameMeta[meta].env != ENV_WALKED
      return 0
    end
    call = zr_walk_call(rec, meta)
    call == QNIL ? FrameMeta[meta].name : MEntry[RCref[RProc[call].cref].entry].mid
  end

  # Whether the method entry `e` runs the walked code of the scope `meta`.
  # It sends nothing: a `super` asks while its keywords wait (Task#kw).
  #: (ptr, ptr) -> bool
  def zr_walked_body_p(e, meta)
    if e == 0
      return false
    end
    walked = zr_walked_method(e)
    if walked == QNIL
      return false
    end
    body = Machine.ptr(zr_fix2long(zr_ivar_get(walked, Machine.id(:@meta))))
    FrameMeta[body].fn == FrameMeta[meta].fn
  end

  # `return` in walked code that is in no walked method and no lambda: it
  # leaves the method of the code that called eval, or the file, or raises
  # LocalJumpError, as for compiled eval code.
  #: (value, value, value) -> value
  def zr_walk_return_m(ctx, line, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_return_from(rec, v))
  end

  # A `return` that ends the walked method or file of the frame `rec`: a
  # throw to the place that the walker catches (Tree#landing), its `home`
  # or, for a file, its scope.
  #: (ptr, value) -> value
  def zr_walk_return_to(rec, v)
    members = zr_struct_values(Machine.value(Machine.load64(rec + Frame.size, 8)))
    place = zr_ary_at(members, WALK_HOME)
    if place == QNIL
      place = zr_ary_at(zr_ary_at(members, WALK_CHAIN), 0)
    end
    if zr_catch_tag_p(place) == QTRUE
      return zr_throw(place, v)
    end
    zr_unexpected_return(v)
  end

  # A jump of walked code to the zr_catch for `place`, with `value`: a
  # throw. A `break` or a `return` (`kind`) whose place has ended, or runs
  # in another task, raises LocalJumpError, as zr_break and zr_return do.
  #: (value, value, value, value, value) -> value
  def zr_walk_leave_m(ctx, line, place, value, kind)
    if zr_catch_tag_p(place) == QTRUE
      return zr_throw(place, value)
    end
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    id = zr_sym2id(kind)
    if id == Machine.id(:break)
      return zr_walk_pop(rec, zr_local_jump_error(Machine.bytes("break from proc-closure"), 23, id, value))
    end
    zr_walk_pop(rec, zr_unexpected_return(value))
  end

  # A `class` and a `module`: the constant records the walked file and
  # line, as compiled code's does (zr_const_set_at).
  #: (value, value, value, value, value, value, value) -> value
  def zr_walk_class_define_m(ctx, line, scope, name, sup, given, scoped)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_class_define_m(scope, name, sup, given, scoped))
  end

  #: (value, value, value, value, value) -> value
  def zr_walk_module_define_m(ctx, line, scope, name, scoped)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_module_define_scoped_m(scope, name, scoped))
  end

  # The singleton class of `obj`, for `def obj.name` and, with `shown`, for
  # `class << obj`.
  #: (value, value, value, value) -> value
  def zr_walk_singleton_m(ctx, line, obj, shown)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, shown == QTRUE ? zr_singleton_class_shown(obj) : zr_singleton_class(obj))
  end

  # The class that a `def` changes, or the error when it can have no
  # methods.
  #: (value, value) -> value
  def zr_walk_definee_m(ctx, line)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_cref_definee(Frame[rec].cref))
  end

  # A `def`: a method of `klass` that the Proc `body` runs. A def with a
  # receiver (`single`) is public. Another one has the visibility of the
  # code around it, and the copy that a `module_function` there makes.
  # `cover` is the def's site for Coverage (Hir::Def#cover, which a
  # FrameMeta keeps plus one), or nil: a bmethod counts its runs
  # (zr_bmethod_fn).
  #: (value, value, value, value, value, value, value) -> value
  def zr_walk_method_define_m(ctx, line, klass, name, body, single, cover)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    if zr_class_modify_check(klass) == QUNDEF
      return zr_walk_pop(rec, Machine.value(QUNDEF))
    end
    mid = zr_sym2id(name)
    cref = single == QTRUE ? Machine.value(QNIL) : zr_walk_definer(rec)
    r = zr_define_bmethod(klass, mid, zr_meta_site(rec, mid, klass), body, cref)
    if cover != QNIL
      zr_coverage_method_claim_site(klass, mid, zr_fix2long(cover) + 1)
      if zr_cref_modfn_p(cref) == QTRUE
        zr_coverage_method_claim_site(zr_singleton_class(klass), mid, zr_fix2long(cover) + 1)
      end
    end
    zr_walk_pop(rec, r)
  end

  # The cref that gives a `def` in the walked frame `rec` its visibility,
  # or nil in the body of a def, whose defs are public
  # (vm_scope_visibility_get). A block that class_eval runs there has a
  # cref of its own, with a visibility.
  #: (ptr) -> value
  def zr_walk_definer(rec)
    cref = Frame[rec].cref
    if RCref[cref].eval != 0 && RCref[cref].entry == 0
      return cref
    end
    meta = Frame[rec].meta
    while FrameMeta[meta].kind == KIND_BLOCK && FrameMeta[meta].parent != 0
      meta = FrameMeta[meta].parent
    end
    FrameMeta[meta].kind == KIND_DEF ? Machine.value(QNIL) : cref
  end

  # `undef name` and `alias new old`.
  #: (value, value, value) -> value
  def zr_walk_undef_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    klass = zr_cref_definee(Frame[rec].cref)
    zr_walk_pop(rec, klass == QUNDEF ? klass : zr_undef_value(klass, name))
  end

  #: (value, value, value, value) -> value
  def zr_walk_alias_m(ctx, line, new_name, old_name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    klass = zr_cref_definee(Frame[rec].cref)
    zr_walk_pop(rec, klass == QUNDEF ? klass : zr_alias_value(klass, new_name, old_name))
  end

  # `Name`, `scope::Name` and `defined?` of each, as compiled code reads
  # them. The cell for the read starts empty, as the walker keeps none for
  # a site.
  #: (value, value, value) -> value
  def zr_walk_const_get_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    cc = Machine.slot(ConstCache.size)
    Libc.memset(cc, Machine.i32(0), ConstCache.size)
    zr_walk_pop(rec, zr_const_read_cached(cc, Frame[rec].cref, zr_sym2id(name)))
  end

  #: (value, value, value, value) -> value
  def zr_walk_const_get_at_m(ctx, line, scope, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    cc = Machine.slot(ConstCache.size)
    Libc.memset(cc, Machine.i32(0), ConstCache.size)
    zr_walk_pop(rec, zr_const_read_at_cached(cc, scope, zr_sym2id(name)))
  end

  #: (value, value, value) -> value
  def zr_walk_const_defined_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_const_defined(Frame[rec].cref, zr_sym2id(name)))
  end

  #: (value, value, value, value) -> value
  def zr_walk_const_defined_at_m(ctx, line, scope, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_const_defined_at(scope, zr_sym2id(name)))
  end

  # `Name = v` in `klass`, or for nil in the class of the lexical scope.
  #: (value, value, value, value, value) -> value
  def zr_walk_const_set_m(ctx, line, klass, name, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    r = zr_walk_refinement_warn(rec)
    zr_walk_pop(rec, r == QUNDEF ? r : zr_const_set(klass, zr_sym2id(name), v))
  end

  # The warning of a constant or a class variable that a block whose self
  # is a refinement writes, as compiled code gives it.
  #: (ptr) -> value
  def zr_walk_refinement_warn(rec)
    FrameMeta[Frame[rec].meta].kind == KIND_BLOCK ? zr_refinement_self_warn() : Machine.value(QNIL)
  end

  # `@@name`, `@@name = v` and `defined?(@@name)`.
  #: (value, value, value) -> value
  def zr_walk_cvar_get_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_cvar_get(Frame[rec].cref, zr_sym2id(name)))
  end

  #: (value, value, value, value) -> value
  def zr_walk_cvar_set_m(ctx, line, name, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    r = zr_walk_refinement_warn(rec)
    zr_walk_pop(rec, r == QUNDEF ? r : zr_cvar_set(Frame[rec].cref, zr_sym2id(name), v))
  end

  #: (value, value, value) -> value
  def zr_walk_cvar_defined_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_cvar_defined(Frame[rec].cref, zr_sym2id(name)))
  end

  # `@name` and `@name = v`: a class's may raise in another Ractor, and a
  # write to a frozen object does.
  #: (value, value, value) -> value
  def zr_walk_ivar_get_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_ivar_get(Frame[rec].self, zr_sym2id(name)))
  end

  #: (value, value, value, value) -> value
  def zr_walk_ivar_set_m(ctx, line, name, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_ivar_set(Frame[rec].self, zr_sym2id(name), v))
  end

  # `defined?(@name)`.
  #: (value, value) -> value
  def zr_walk_ivar_defined_m(obj, name)
    zr_ivar_defined(obj, zr_sym2id(name))
  end

  # `$name`, `$name = v` and `defined?($name)`. A write uses the hooked
  # form, which refuses a value that ruby refuses (`$stdout = 1`): the
  # walked code is the program's. `shown` is the name that it wrote.
  #: (value, value, value) -> value
  def zr_walk_gvar_get_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    id = zr_sym2id(name)
    zr_walk_pop(rec, id == Machine.id(:$=) ? zr_gvar_ignorecase() : zr_gvar_read(id))
  end

  #: (value, value, value, value, value) -> value
  def zr_walk_gvar_set_m(ctx, line, shown, name, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    id = zr_sym2id(name)
    if id == Machine.id(:$~)
      return zr_walk_pop(rec, zr_backref_assign(v))
    end
    if zr_ractor_gvar_check(id) == QUNDEF
      return zr_walk_pop(rec, Machine.value(QUNDEF))
    end
    zr_walk_pop(rec, zr_gvar_hooked(zr_sym2id(shown), id, v))
  end

  #: (value, value, value) -> value
  def zr_walk_gvar_defined_m(ctx, line, name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_gvar_defined(zr_sym2id(name)))
  end

  # `alias $new $old`.
  #: (value, value, value, value) -> value
  def zr_walk_gvar_alias_m(ctx, line, new_name, old_name)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_gvar_alias(zr_sym2id(new_name), zr_sym2id(old_name)))
  end

  # `$~` of the walked code whose `$~` and `$_` are in the Array `svars`.
  #: (value) -> value
  def zr_walk_last_match_m(svars)
    zr_backref_given(zr_ary_at(svars, 0))
  end

  # `$1` and the like (Hir::BackRef): the group `n` of `$~`, or the part of
  # it that `kind` names.
  #: (value, value, value, value) -> value
  def zr_walk_backref_m(ctx, line, kind, n)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_walk_backref(zr_sym2id(kind), n))
  end

  #: (word, value) -> value
  def zr_walk_backref(kind, n)
    if kind == Machine.id(:nth)
      return zr_backref_nth(zr_fix2long(n))
    end
    if kind == Machine.id(:pre)
      return zr_backref_pre()
    end
    kind == Machine.id(:post) ? zr_backref_post() : zr_backref_last()
  end

  # The conversions of a value of any class, a BasicObject too: `*v`; the
  # values of `a, b = v`; `&v`; and the String of an interpolation with the
  # values `parts`.
  #: (value, value, value) -> value
  def zr_walk_splat_m(ctx, line, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_splat_to_a(v))
  end

  #: (value, value, value) -> value
  def zr_walk_values_m(ctx, line, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_masgn_ary(v))
  end

  #: (value, value, value) -> value
  def zr_walk_block_pass_m(ctx, line, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_block_pass(v))
  end

  # Each of the parts of zr_walk_interp_m is a literal, or a text that
  # zr_walk_interp_text_m made of a `#{v}`.
  #: (value, value, value) -> value
  def zr_walk_interp_m(ctx, line, parts)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    n = RArray[parts].len
    zr_walk_pop(rec, zr_str_interp(n, 0, 0, n, RArray[parts].ptr))
  end

  #: (value, value, value) -> value
  def zr_walk_interp_text_m(ctx, line, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_interp_text(v))
  end

  # A Hash literal: `**v` into `hash`, and the Array `pairs`, key then
  # value, which it stores after all of them ran.
  #: (value, value, value, value) -> value
  def zr_walk_hash_update_m(ctx, line, hash, v)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_hash_update(hash, v))
  end

  #: (value, value, value, value) -> value
  def zr_walk_hash_store_m(ctx, line, hash, pairs)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    n = RArray[pairs].len / 2
    if RHash[hash].live == 0
      zr_hash_set_ar_bound(hash, n)
    end
    zr_walk_pop(rec, zr_hash_store_pairs(hash, n, RArray[pairs].ptr))
  end

  # `low..high`, or `low...high` with `exclusive`.
  #: (value, value, value, value, value) -> value
  def zr_walk_range_m(ctx, line, low, high, exclusive)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_range_new(low, high, exclusive == QTRUE ? 1 : 0))
  end

  # Whether a rescue clause for `klass` catches `error`.
  #: (value, value, value, value) -> value
  def zr_walk_exc_match_m(ctx, line, error, klass)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_exc_match(error, klass))
  end

  # `defined?(recv.name)`, where `explicit` is false for a call with no
  # receiver.
  #: (value, value, value, value, value) -> value
  def zr_walk_method_defined_m(ctx, line, recv, name, explicit)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_method_defined(recv, zr_sym2id(name), explicit == QTRUE))
  end

  # The core's own class or module `name` (Hir::Core).
  #: (value) -> value
  def zr_walk_core_m(name)
    zr_core_class(zr_sym2id(name))
  end

  # Raises SystemStackError when ruby's VM stack would not hold the
  # receiver and `n` arguments, as a compiled call checks.
  #: (value, value, value) -> value
  def zr_walk_vm_stack_m(ctx, line, n)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_vm_stack_args(zr_fix2long(n) + 1))
  end

  # The error of a feature `what` that zr has no file for (Hir::Stop).
  #: (value, value, value) -> value
  def zr_walk_unloadable_m(ctx, line, what)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_unloadable(what))
  end

  # The locals of walked code. Each scope has an Env, as compiled code has
  # one for a scope that an eval or a Binding reads.

  # The table of the names of a scope (REnv `names`), for an Array of
  # Symbols, as an Integer. It is never freed: the walker keeps one for
  # each list of names.
  #: (value) -> value
  def zr_walk_env_table_m(names)
    n = RArray[names].len
    table = zr_xmalloc((n + 1) * 8)
    Machine.store64(table, 0, n)
    i = 0
    while i < n
      Machine.store64(table + ((i + 1) * 8), 0, zr_sym2id(zr_ary_at(names, i)))
      i += 1
    end
    zr_fix(Machine.word(table))
  end

  # A new scope with the names of `table`, inside the Env `outer`, or nil
  # for the scope of a method or a class body.
  #: (value, value) -> value
  def zr_walk_env_m(outer, table)
    names = Machine.ptr(zr_fix2long(table))
    zr_env_new(outer, Machine.load64(names, 0), names)
  end

  #: (value, value) -> value
  def zr_walk_env_get_m(env, i)
    zr_env_get(env, zr_fix2long(i))
  end

  #: (value, value, value) -> value
  def zr_walk_env_set_m(env, i, v)
    zr_env_set(env, zr_fix2long(i), v)
  end

  # The names of `env`'s slots, and the Env around it, or nil.
  #: (value) -> value
  def zr_walk_env_names_m(env)
    zr_local_names(REnv[env].names)
  end

  #: (value) -> value
  def zr_walk_env_outer_m(env)
    REnv[env].parent
  end

  # The innermost scope of a Binding, or nil. A Binding#eval that has new
  # locals gives the Binding a scope for them, as zr_binding_run does.
  #: (value) -> value
  def zr_walk_binding_env_m(b)
    RProc[b].env
  end

  #: (value, value) -> value
  def zr_walk_binding_env_set_m(b, env)
    RProc[b].env = env
    zr_write_barrier(b, env)
    env
  end

  # The meta of the scope that a Binding holds, as an Integer.
  #: (value) -> value
  def zr_walk_binding_meta_m(b)
    zr_fix(Machine.word(RProc[b].meta))
  end

  # The Binding of the walked code of `ctx`.
  #: (value, value) -> value
  def zr_walk_binding_m(ctx, line)
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    zr_walk_pop(rec, zr_binding_at(rec))
  end

  # The cref of a walked block that class_exec or instance_exec runs:
  # the crefs that the exec pushed (`eval`), over `outer`, the block's own
  # cref. Without it, they were over the walker's, so a `class` keyword
  # in the block defined its class in the walker's module.
  #: (value, value) -> value
  def zr_walk_cref_m(here, outer)
    if RCref[here].eval == 0
      return here
    end
    zr_walk_cref_onto(here, outer)
  end

  #: (value, value) -> value
  def zr_walk_cref_onto(here, outer)
    if RCref[here].eval == 0
      return outer
    end
    rest = zr_walk_cref_onto(RCref[here].next, outer)
    c = zr_cref_push(RCref[here].klass, rest)
    RCref[c].vis = RCref[here].vis
    RCref[c].modfn = RCref[here].modfn
    RCref[c].eval = RCref[here].eval
    RCref[c].entry = RCref[here].entry
    RCref[c].lazy = RCref[here].lazy
    c
  end

  # Eval support's own require (Hir::Require :hidden) from walked code:
  # the file that the program carries runs hidden from it, as compiled
  # code's require does (REQUIRE_KINDS `hidden`).
  #: (value) -> value
  def zr_walk_require_hidden_m(path)
    fn = zr_unit_for(path)
    if fn == QNIL
      return zr_load_error(RString[path].ptr, RString[path].len)
    end
    zr_require(path, Machine.ptr(zr_fix2long(fn)), 3)
  end

  # A frozen String literal of walked code, as the compiled literal gives
  # it (zr_str_literal_freeze and its kin): `kind` 0 is the one frozen
  # String of `text`; 1 the same unless the program redefined
  # String#freeze, which then runs; 2 the same for String#-@.
  #: (value, value) -> value
  def zr_walk_frozen_m(text, kind)
    # @type var mid: word
    k = zr_fix2long(kind)
    mid = 0
    if k == 1 && (Machine.gates & GATE_FREEZE) != 0
      mid = Machine.id(:freeze)
    elsif k == 2 && (Machine.gates & GATE_STR_UMINUS) != 0
      mid = Machine.id(:-@)
    end
    if mid != 0
      return zr_send(zr_str_exact_copy(zr_str_new(RString[text].ptr, RString[text].len), text), mid, 0, 0)
    end
    zr_str_pinned(RString[text].ptr, RString[text].len, zr_str_encoding_index(text))
  end

  # Under debug_frozen_string_literal a literal names `file:line`, where it
  # was made: a frozen copy of `text` (zr_str_debug_frozen), or `text`
  # itself, a new chilled String, marked so (zr_str_created).
  #: (value, value, value) -> value
  def zr_walk_debug_string_m(text, file, line)
    copy = zr_walk_created_m(zr_str_exact_copy(zr_str_new(RString[text].ptr, RString[text].len), text), file, line)
    RBasic[copy].flags = RBasic[copy].flags | FL_FREEZE
    copy
  end

  #: (value, value, value) -> value
  def zr_walk_created_m(string, file, line)
    zr_str_created(string, RString[file].ptr, RString[file].len, zr_fix2long(line))
  end

  # A TracePoint event of walked code, as zr_trace_fire fires it for
  # compiled code: `event` is a RUBY_EVENT_ bit (with TRACE_LAMBDA for a
  # lambda's :b_call and :b_return), and `value` is a closing event's
  # value. The walker counts its lines for Coverage itself
  # (zr_coverage_line_at_m), so this fires only the hooks, while one
  # listens. Returns `value`, or undef when a hook raised.
  #: (value, value, value, value) -> value
  def zr_walk_trace_m(ctx, line, event, value)
    ev = zr_fix2long(event)
    if (Machine.load64(Machine.static(:trace_events, 8), 0) & ev & 4294967295) == 0
      return value
    end
    rec = Machine.slot(Frame.size + 16)
    zr_walk_push(rec, ctx, line)
    r = zr_trace_send(rec, ev, value)
    zr_walk_pop(rec, r == QUNDEF ? r : value)
  end

  # The Procs of walked code. Such a Proc runs a block of the walker
  # (Tree#make_proc, Tree#define), so its meta and its Env are the
  # walker's. They tell nothing of the program, and the Env holds values
  # that are no objects, such as a cref, which no program may get. So the
  # Proc keeps a record of the walked code (Tree::Walked), and each reader
  # of a Proc's meta or Env asks the record first.

  # Gives `proc` the self of its walked code, and its record.
  #: (value, value, value) -> value
  def zr_walk_proc_m(proc, self_, walked)
    RProc[proc].self = self_
    zr_write_barrier(proc, self_)
    zr_state_set(proc, zr_sym(Machine.id(:__walked__)), walked)
    proc
  end

  # The record of the walked code that the Proc `proc` runs, or nil. For
  # a Binding of walked code it is the walker's context there
  # (zr_binding_at).
  #: (value) -> value
  def zr_walked(proc)
    zr_ivar_get(proc, Machine.id(:__walked__))
  end

  # The same for the method entry `e`: a def of walked code, or a walked
  # block that define_method took.
  #: (ptr) -> value
  def zr_walked_method(e)
    if MEntry[e].kind != KIND_BMETHOD || zr_special_p(MEntry[e].cref)
      return Machine.value(QNIL)
    end
    zr_walked(MEntry[e].cref)
  end

  # What the record `walked` answers to `mid` with one argument.
  #: (value, word, value) -> value
  def zr_walked_ask(walked, mid, arg)
    argv = Machine.slot(8)
    Machine.store64(argv, 0, Machine.word(arg))
    zr_send(walked, mid, 1, argv)
  end

  # Whether the walker's block that calls (Tree#make_proc) runs as a
  # lambda: also a copy that Ractor.shareable_lambda made one, and the
  # body of a method (zr_bmethod_fn).
  #: () -> value
  def zr_walk_lambda_p
    rec = zr_eval_frame()
    zr_bool(rec != 0 && Frame[rec].entry != 0 && RProc[Machine.value(Frame[rec].entry)].lambda != 0)
  end
end
