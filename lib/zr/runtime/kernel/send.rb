# Dispatch: a lookup in the receiver's ancestor list, then a call
# through the method entry's code pointer. A miss raises NoMethodError.

module Zr::Kern
  # Raises the error for a miss, with CRuby's message. A bare identifier
  # (`vcall`) raises NameError and shows main as `main`. A `super` with no
  # method above it has its own message. `private_call?` is true for a call
  # with no receiver or `self` (`implicit`), as for `super`.
  #: (value, word, bool, bool, bool, word, ptr) -> value
  def zr_no_method_from(recv, mid, vcall, from_super, implicit, argc, argv)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if from_super
      zr_buf_push(b, Machine.bytes("super: no superclass method '"), 29)
    elsif vcall
      zr_buf_push(b, Machine.bytes("undefined local variable or method '"), 36)
    else
      zr_buf_push(b, Machine.bytes("undefined method '"), 18)
    end
    zr_buf_sym(b, mid)
    zr_buf_push(b, Machine.bytes("' for "), 6)
    zr_buf_receiver(b, recv)
    e = zr_exc_new(zr_global(vcall ? G_NAME_ERROR : G_NO_METHOD_ERROR), zr_buf_take_at(b, ENC_USASCII))
    zr_exc_detail(e, Machine.id(:name), zr_sym(mid))
    zr_exc_detail(e, Machine.id(:receiver), recv)
    if !vcall
      zr_exc_detail(e, Machine.id(:args), zr_ary_of(argc, argv))
      if implicit || from_super
        zr_exc_detail(e, Machine.id(:private_call), Machine.value(QTRUE))
      end
    end
    # Keep the locals of the Ruby scope that contains the send and of the
    # scopes around a block, for NameError#local_variables. CRuby's
    # name_err_init_attr keeps the frame's ISEQ for the same purpose.
    source = zr_frame_with_file(Task[zr_task()].top)
    if source != 0
      zr_exc_detail(e, Machine.id(:local_variables), zr_reachable_local_names(Frame[source].meta))
    end
    traced = zr_trace_missing_raise(e)
    return traced if traced == QUNDEF
    zr_raise_missing(e)
  end

  # Raises `wrong number of arguments (given 3, expected 1..2)`. `max` is
  # equal to `min` for an exact count, and -1 for no limit. For a def with
  # required keywords, the message gives them after the count.
  #: (word, word, word, ptr, word) -> value
  def zr_wrong_arity_kw(given, min, max, ids, nkw)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("wrong number of arguments (given "), 33)
    zr_buf_long(b, given)
    zr_buf_push(b, Machine.bytes(", expected "), 11)
    zr_buf_long(b, min)
    if max < 0
      zr_buf_byte(b, 43)
    elsif max != min
      zr_buf_push(b, Machine.bytes(".."), 2)
      zr_buf_long(b, max)
    end
    if nkw > 0
      zr_buf_push(b, Machine.bytes("; required keyword"), 18)
      if nkw > 1
        zr_buf_byte(b, 115)
      end
      zr_buf_push(b, Machine.bytes(": "), 2)
      i = 0
      while i < nkw
        if i > 0
          zr_buf_push(b, Machine.bytes(", "), 2)
        end
        zr_buf_sym(b, Machine.load64(ids + (i * 8), 0))
        i += 1
      end
    end
    zr_buf_byte(b, 41)
    zr_raise_arity(b)
  end

  # Raises the ArgumentError in `b` for the arguments of a call, and takes
  # ownership of `b`. CRuby raises it as it sets up the callee's frame,
  # before the frame is on the stack, so its :raise is the caller's
  # (zr_trace_raise).
  #: (ptr) -> value
  def zr_raise_arity(b)
    t = zr_task()
    raised = Machine.static(:arity_raised, 16)
    Machine.store64(raised, 0, Machine.word(t))
    Machine.store64(raised, 8, Machine.word(Task[t].top))
    zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
  end

  #: (ptr, word) -> value
  def zr_raise_arity_msg(bytes, len)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, bytes, len)
    zr_raise_arity(b)
  end

  # `&nil`: raises for a block given.
  #: (value) -> value
  def zr_no_block(blk)
    if blk == QNIL
      return Machine.value(QNIL)
    end
    zr_raise_arity_msg(Machine.bytes("no block accepted"), 17)
  end

  #: (word, word) -> value
  def zr_wrong_arity(given, expected)
    zr_wrong_arity_kw(given, expected, expected, 0, 0)
  end

  #: (word, word, word) -> value
  def zr_wrong_arity_range(given, min, max)
    zr_wrong_arity_kw(given, min, max, 0, 0)
  end

  #: (word, word) -> value
  def zr_wrong_arity_min(given, min)
    zr_wrong_arity_kw(given, min, 0 - 1, 0, 0)
  end

  # A call that passes keywords sets the task's keyword word immediately
  # before the send. The word is 1 for a flagged trailing Hash. Otherwise
  # it is the address (above 1) of a table: the count, then the ids. The
  # table's values are the call's last arguments. This is how `k: v` pairs
  # with plain Symbol keys go to the callee. A compiled def reads the word
  # in its prologue. A def that declares keywords reads the table's values
  # by position (`zr_kw_shape`). A def that declares none makes the values
  # one Hash argument (`zr_kw_undeclared`). A builtin, an accessor or a
  # `method_missing` gets a flagged Hash, made from the table
  # (`zr_kw_tab_in`).
  #: () -> void
  def zr_kw_pass
    Task[zr_task()].kw = 1
  end

  # The word of a `**h` that is lent: the Hash is the caller's own, in the
  # argument slot at `Task#kw_at`. A compiled def that reads keywords
  # reads it in place, as CRuby's VM passes a splatted Hash; every other
  # reader makes it the callee's own first (`zr_kw_own`), as the copy that
  # CRuby makes for a kwrest or a positional Hash. Tables are addresses,
  # far above it.
  KW_LENT = 3
  # The word of a Hash that the call built for this call alone, which a
  # def's kwrest may keep as it is, as CRuby's VM_CALL_KW_SPLAT_MUT lets
  # it. Every other reader reads it as 1.
  KW_MUT = 2

  # zr_kw_argc for a lone `**h`: an empty Hash passes no keywords, any
  # other is lent.
  #: (word, ptr) -> word
  def zr_kw_argc_lent(argc, argv)
    at = argv + ((argc - 1) * 8)
    h = Machine.value(Machine.load64(at, 0))
    if RHash[h].live == 0
      return argc - 1
    end
    t = zr_task()
    Task[t].kw = KW_LENT
    Task[t].kw_at = at
    argc
  end

  # Whether the entry hands the keyword word on to a block as it is
  # (Proc#call, #[] and #yield): the block's own prologue reads it.
  #: (ptr) -> bool
  def zr_kw_forwards_p(e)
    MEntry[e].fn == Machine.addr(:zr_proc_call)
  end

  inline :zr_kw_forwards_p

  # The count of positional arguments among `argc` under the keyword
  # word `kw`: a table's values or a Hash are the last ones.
  #: (word, word) -> word
  def zr_kw_positional(kw, argc)
    if kw == 0
      return argc
    end
    if kw > KW_LENT
      return argc - Machine.load64(kw, 0)
    end
    argc - 1
  end

  # A forwarding call's keywords (Function#forward_call): the word that
  # its def got, with a Hash lent from where it now is, the last of the
  # `argc` arguments at `argv`. A table goes as it is: its values stay the
  # last ones. Returns `argc`.
  #: (word, ptr, word) -> word
  def zr_kw_forward(argc, argv, kw)
    t = zr_task()
    if kw == 0 || kw > KW_LENT
      Task[t].kw = kw
      return argc
    end
    Task[t].kw = KW_LENT
    Task[t].kw_at = argv + ((argc - 1) * 8)
    argc
  end

  # zr_kw_argc_lent for a yield, or a Proc's call: an empty Hash is a
  # table of no keywords, as zr_kw_argc_yield gives.
  #: (word, ptr) -> word
  def zr_kw_argc_lent_yield(argc, argv)
    h = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
    if RHash[h].live == 0
      Task[zr_task()].kw = Machine.word(Machine.static(:kw_none, 8))
      return argc - 1
    end
    zr_kw_argc_lent(argc, argv)
  end

  # The keyword word `kw` with a lent Hash made the callee's own: a copy
  # in its argument slot, and the word 1, also in the task.
  #: (word) -> word
  def zr_kw_own(kw)
    # No keywords, a Hash or a table: nothing to do.
    if kw < KW_MUT || kw > KW_LENT
      return kw
    end
    t = zr_task()
    if kw == KW_MUT
      if Task[t].kw == KW_MUT
        Task[t].kw = 1
      end
      return 1
    end
    if kw != KW_LENT
      return kw
    end
    at = Task[t].kw_at
    Machine.store64(at, 0, Machine.word(zr_kw_copy(Machine.value(Machine.load64(at, 0)))))
    if Task[t].kw == KW_LENT
      Task[t].kw = 1
    end
    1
  end

  # A call's own copy of the keywords Hash `lent`: a plain one, also of a
  # ruby2_keywords one.
  #: (value) -> value
  def zr_kw_copy(lent)
    copy = zr_hash_tables_copy(zr_copy_cell(lent), lent)
    RBasic[copy].flags = RBasic[copy].flags ^ (RBasic[copy].flags & FL_RUBY2)
    copy
  end

  # Puts the table's values into one Hash, in place of the first value.
  # Returns the new argument count.
  #: (word, word, ptr) -> word
  def zr_kw_tab_in(tab, argc, argv)
    n = Machine.load64(tab, 0)
    if n == 0
      return argc
    end
    count = argc - n
    values = argv + (count * 8)
    Machine.store64(values, 0, Machine.word(zr_hash_of_keywords(tab, values)))
    count + 1
  end

  # Returns the argument count of a send whose last argument is the
  # keywords Hash. An empty Hash, as from `**{}`, is not passed.
  #: (word, ptr) -> word
  def zr_kw_argc(argc, argv)
    h = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
    if RHash[h].live == 0
      return argc - 1
    end
    # The call built the Hash for itself (KW_MUT).
    Task[zr_task()].kw = KW_MUT
    argc
  end

  # The keyword word after zr_kw_tab_in: 1 for the Hash that it made, or
  # 0 for a table of no keywords, which makes none.
  #: (word) -> word
  def zr_kw_hashed(tab)
    if Machine.load64(tab, 0) == 0
      return 0
    end
    1
  end

  # `zr_kw_argc` for a yield. An empty Hash is not passed, but the
  # keyword word is a table of no keywords: a block that ruby does not
  # count as simple then takes a lone Array whole, as
  # setup_parameters_complex allows no autosplat after a `**h`, even an
  # empty one. Every reader of a table finds no keywords in it.
  #: (word, ptr) -> word
  def zr_kw_argc_yield(argc, argv)
    h = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
    if RHash[h].live == 0
      Task[zr_task()].kw = Machine.word(Machine.static(:kw_none, 8))
      return argc - 1
    end
    # The yield built the Hash for itself (KW_MUT).
    Task[zr_task()].kw = KW_MUT
    argc
  end

  # `ruby2_keywords`: the marked methods, by their function address. All
  # code that the tree walker runs has one function, so there the record of
  # the code takes the mark.
  #: () -> ptr
  def zr_ruby2_fns
    Machine.static(:ruby2_fns, IvTab.size)
  end

  #: (value, value) -> value
  def zr_ruby2_mark_m(klass, name)
    slot = Machine.slot(8)
    r = zr_name_id(name, slot)
    return r if r == QUNDEF
    e = zr_find_method(klass, Machine.load64(slot, 0))
    if e != 0 && MEntry[e].kind == KIND_BMETHOD
      # A define_method method runs its block, and the block's function
      # binds the rest argument, so the mark goes on the block's function.
      return zr_ruby2_mark_proc(MEntry[e].cref)
    elsif e != 0 && MEntry[e].fn != 0
      zr_ivtab_set(zr_ruby2_fns(), Machine.word(MEntry[e].fn), Machine.value(QTRUE))
    end
    Machine.value(QNIL)
  end

  #: (value) -> value
  def zr_ruby2_mark_proc(pr)
    walked = zr_walked(pr)
    if walked != QNIL
      return zr_walked_ask(walked, Machine.id(:ruby2_keywords), pr)
    end
    zr_ivtab_set(zr_ruby2_fns(), Machine.word(RProc[pr].fn), Machine.value(QTRUE))
    pr
  end

  # For a def or block that declares no keywords, called with the keyword
  # word `kw` set. A table's values become one Hash argument. A
  # `ruby2_keywords` rest (the function `fn`, 0 for no rest) flags the Hash
  # that it gets, so a later `*rest` passes it as keywords again. Returns
  # the new argument count.
  #: (word, word, ptr, ptr) -> word
  def zr_kw_undeclared(kw, argc, argv, fn)
    marked = 0
    if fn != 0 && zr_ivtab_get(zr_ruby2_fns(), Machine.word(fn)) != QUNDEF
      marked = 1
    end
    zr_kw_hash_in(kw, argc, argv, marked)
  end

  # The keyword word `kw` as one Hash argument, which `marked` (1) flags
  # for a ruby2_keywords rest. Returns the new argument count.
  #: (word, word, ptr, word) -> word
  def zr_kw_hash_in(kw, argc, argv, marked)
    kw = zr_kw_own(kw)
    # A table of no keywords (an empty `**{}` given to a block) makes no
    # Hash, so the last argument is a positional one and takes no flag.
    hashed = kw == 1
    if kw > KW_LENT
      hashed = zr_kw_hashed(Machine.ptr(kw)) == 1
      argc = zr_kw_tab_in(kw, argc, argv)
    end
    if hashed && marked != 0 && argc > 0
      h = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
      RBasic[h].flags = RBasic[h].flags | FL_RUBY2
    end
    argc
  end

  # A splat whose last element is a flagged Hash passes that Hash as
  # keywords, in a new Hash without the flag.
  #: (word, ptr) -> word
  def zr_kw_ruby2_out(argc, argv)
    if !zr_kw_ruby2_flagged(argc, argv)
      return argc
    end
    # The flagged Hash is lent as a `**h` is: a copy without the flag
    # only where the callee keeps it (zr_kw_own).
    zr_kw_argc_lent(argc, argv)
  end

  # Whether the last of `argc` arguments is a flagged Hash.
  #: (word, ptr) -> bool
  def zr_kw_ruby2_flagged(argc, argv)
    if argc == 0
      return false
    end
    h = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
    zr_cell_p(h, T_HASH) && (RBasic[h].flags & FL_RUBY2) != 0
  end

  # The same for a yield, where an empty flagged Hash still counts as
  # keywords given, so a block that takes keywords spreads no lone Array
  # (zr_kw_argc_yield, Bug #19759).
  #: (word, ptr) -> word
  def zr_kw_ruby2_out_yield(argc, argv)
    if !zr_kw_ruby2_flagged(argc, argv)
      return argc
    end
    # Lent as zr_kw_ruby2_out lends it; an empty one is still keywords.
    zr_kw_argc_lent_yield(argc, argv)
  end

  #: () -> word
  def zr_kw_take
    t = zr_task()
    kw = Task[t].kw
    Task[t].kw = 0
    zr_kw_own(kw)
  end

  # zr_kw_take for a caller that hands the word on: a lent Hash stays lent.
  #: () -> word
  def zr_kw_take_lent
    t = zr_task()
    kw = Task[t].kw
    Task[t].kw = 0
    kw
  end

  # Why a call went to `method_missing`. The base `method_missing` uses it
  # for the message. Either no method has the name (called with an
  # implicit receiver, as a bare identifier, or with an explicit
  # receiver), or the method is private or protected.
  MISS_IMPLICIT = 1
  MISS_VCALL = 2
  MISS_EXPLICIT = 3
  MISS_PRIVATE = 4
  MISS_PROTECTED = 5
  MISS_SUPER = 6

  # Sends a miss to the receiver's `method_missing`, with the name before
  # the arguments. The base `method_missing` raises as a plain miss does.
  #: (value, word, word, ptr, value, word, word) -> value
  def zr_method_missing(recv, mid, argc, argv, blk, kw, reason)
    kw = zr_kw_own(kw)
    if reason != MISS_PRIVATE && reason != MISS_PROTECTED && reason != MISS_SUPER
      e = zr_imported_refined_method(recv, mid)
      if e != 0
        return zr_invoke(e, recv, argc, argv, blk, kw)
      end
    end
    if kw > KW_LENT
      argc = zr_kw_tab_in(kw, argc, argv)
      kw = zr_kw_hashed(kw)
    end
    # A call of a method_missing that the class undefined: the arguments
    # name the missing method, as raise_method_missing reads them.
    # A private or protected method_missing that is called by name is
    # refused as any such method is, by its own name.
    if mid == Machine.id(:method_missing) && reason != MISS_PRIVATE && reason != MISS_PROTECTED
      Task[zr_task()].missing = reason
      return zr_obj_method_missing(recv, argc, argv, Machine.value(QNIL), blk)
    end
    # A refined method_missing does not answer a miss: ruby looks it up
    # without the refinements in use.
    e = zr_search_method(zr_box_view(zr_class_of(recv)), Machine.id(:method_missing))
    if e == 0 || MEntry[e].fn == Machine.addr(:zr_obj_method_missing)
      traced = zr_trace_c_popped(recv, Machine.id(:method_missing))
      return traced if traced == QUNDEF
      return zr_miss_error(recv, mid, reason, argc, argv)
    end
    mark = zr_spread_mark()
    args = zr_spread_take_with(zr_sym(mid), argc, argv)
    Task[zr_task()].missing = reason
    r = zr_invoke(e, recv, argc + 1, RArray[args].ptr, blk, kw)
    zr_spread_give(mark)
    r
  end

  # A method that Refinement#import_methods copied runs with its
  # refinement active, as the cref of CRuby's copy has it. Its body was
  # compiled outside the `refine`, so its sends do not name the
  # refinement. Thus while such a method runs (zr_imported_invoke), a send
  # from a method that runs as a refinement's method looks with that
  # refinement active first, and so does a send that misses. Returns the
  # entry, or 0.
  #: (value, word) -> ptr
  def zr_imported_refined_method(recv, mid)
    t = zr_task()
    top = Task[t].top
    if top == 0 || Task[t].refine != QNIL
      return 0
    end
    # The code that sends is in a def, or in a block in it. The nearest
    # frame of that def tells where its method was found: in the
    # refinement for the copy, elsewhere for the module's own method.
    scope = zr_backref_scope_meta(Frame[top].meta)
    if scope == 0 || FrameMeta[scope].kind != KIND_DEF
      return 0
    end
    rec = top
    while rec != 0 && (Frame[rec].meta == 0 || FrameMeta[Frame[rec].meta].kind != KIND_DEF || FrameMeta[Frame[rec].meta].locals != FrameMeta[scope].locals)
      rec = Frame[rec].prev
    end
    if rec == 0
      return 0
    end
    r = zr_refinement_holder(Frame[rec].defined)
    if r == QNIL
      return 0
    end
    list = zr_ary_hidden_new(1)
    zr_ary_push(list, r)
    Task[t].refine = list
    e = zr_refined_search(zr_box_view(zr_class_of(recv)), mid)
    Task[t].refine = Machine.value(QNIL)
    e
  end

  # Whether a method that Refinement#import_methods copied runs now.
  #: () -> bool
  def zr_imports_running_p
    Machine.load64(Machine.static(:imports_running, 8), 0) != 0
  end

  # Calls a method that Refinement#import_methods copied. Its body's
  # sends, which the module's own method shares, look up under the
  # refinement while it runs (zr_imported_refined_method). So a new method
  # stamp leaves each cache entry stale, and no entry is filled until it
  # returns (zr_call_cache_fill). No cache entry holds such a method, so
  # each call of it comes here.
  #: (ptr, value, word, ptr, value) -> value
  def zr_imported_invoke(e, recv, argc, argv, blk)
    running = Machine.static(:imports_running, 8)
    Machine.store64(running, 0, Machine.load64(running, 0) + 1)
    Machine.store64(Machine.static(:site_stamp, 8), 0, 0 - 1)
    zr_methods_changed()
    r = Method.call(MEntry[e].fn, recv, argc, argv, e, blk, zr_entry_found(e))
    Machine.store64(running, 0, Machine.load64(running, 0) - 1)
    if Machine.load64(running, 0) == 0
      zr_methods_changed()
    end
    r
  end

  #: (value, word, word, word, ptr) -> value
  def zr_miss_error(recv, mid, reason, argc, argv)
    if reason == MISS_PRIVATE
      return zr_hidden_method(recv, mid, VIS_PRIVATE, argc, argv)
    end
    if reason == MISS_PROTECTED
      return zr_hidden_method(recv, mid, VIS_PROTECTED, argc, argv)
    end
    if reason == MISS_SUPER
      return zr_no_method_from(recv, mid, false, true, false, argc, argv)
    end
    zr_no_method_from(recv, mid, reason == MISS_VCALL, false, reason == MISS_IMPLICIT, argc, argv)
  end

  # Raises the error of a miss. BasicObject#method_missing, when a call
  # runs it, leaves its own frame first (rb_vm_pop_cfunc_frame), so the
  # backtrace starts at its caller.
  #: (value) -> value
  def zr_raise_missing(e)
    t = zr_task()
    rec = Task[t].top
    unless rec != 0 && Frame[rec].entry != 0 && MEntry[Frame[rec].entry].fn == Machine.addr(:zr_obj_method_missing)
      return zr_raise(e)
    end
    Task[t].top = Frame[rec].prev
    r = zr_raise(e)
    Task[t].top = rec
    r
  end

  # `BasicObject#method_missing`: raises the NoMethodError for a miss.
  #: (value, word, ptr, value, value) -> value
  def zr_obj_method_missing(recv, argc, argv, cref, blk)
    if argc < 1
      return zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("no method name given"), 20)
    end
    m = Machine.value(Machine.load64(argv, 0))
    unless zr_symbol_p(m)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("method name must be a Symbol but "), 33)
      shown = zr_buf_class_shown(b, m)
      if shown == QUNDEF
        zr_buf_free(b)
        return shown
      end
      zr_buf_push(b, Machine.bytes(" is given"), 9)
      return zr_raise_buf(zr_global(G_ARGUMENT_ERROR), b)
    end
    # The reason stays, as ec->method_missing_reason does in CRuby: a
    # direct call of method_missing reports the last miss's kind.
    zr_miss_error(recv, zr_sym2id(m), Task[zr_task()].missing, argc - 1, argv + 8)
  end

  # Raises `private method 'x' called for ...`, or the protected form.
  #: (value, word, word, word, ptr) -> value
  def zr_hidden_method(recv, mid, vis, argc, argv)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, vis == VIS_PRIVATE ? Machine.bytes("private method '") : Machine.bytes("protected method '"), vis == VIS_PRIVATE ? 16 : 18)
    zr_buf_sym(b, mid)
    zr_buf_push(b, Machine.bytes("' called for "), 13)
    zr_buf_receiver(b, recv)
    e = zr_exc_new(zr_global(G_NO_METHOD_ERROR), zr_buf_take_at(b, ENC_USASCII))
    zr_exc_detail(e, Machine.id(:name), zr_sym(mid))
    zr_exc_detail(e, Machine.id(:receiver), recv)
    zr_exc_detail(e, Machine.id(:args), zr_ary_of(argc, argv))
    # `private_call?` is true when the call had no explicit receiver. A
    # call that finds a private or protected method always has one.
    zr_exc_detail(e, Machine.id(:private_call), Machine.value(QFALSE))
    traced = zr_trace_missing_raise(e)
    return traced if traced == QUNDEF
    zr_raise_missing(e)
  end

  # Writes how a message shows the receiver: main, a special constant,
  # `#<Foo:0x...>` when it has a singleton class, else `an instance of Foo`.
  #: (ptr, value) -> void
  def zr_buf_receiver(b, recv)
    if recv == zr_global(G_MAIN)
      zr_buf_push(b, Machine.bytes("main"), 4)
    elsif recv == QNIL
      zr_buf_push(b, Machine.bytes("nil"), 3)
    elsif recv == QTRUE
      zr_buf_push(b, Machine.bytes("true"), 4)
    elsif recv == QFALSE
      zr_buf_push(b, Machine.bytes("false"), 5)
    elsif !zr_special_p(recv) && (zr_type(recv) == T_CLASS || zr_type(recv) == T_MODULE)
      zr_buf_push(b, zr_type(recv) == T_CLASS ? Machine.bytes("class ") : Machine.bytes("module "), zr_type(recv) == T_CLASS ? 6 : 7)
      zr_buf_str(b, zr_error_name(recv))
    elsif !zr_special_p(recv) && zr_singleton_p(RBasic[recv].klass)
      zr_buf_obj_head(b, recv)
      zr_buf_byte(b, 62)
    else
      zr_buf_push(b, Machine.bytes("an instance of "), 15)
      zr_buf_str(b, zr_error_name(zr_real_class(recv)))
    end
  end

  # name_err_mesg_to_str: the String by which a NameError's message names
  # `v`. It is what `name` gives for a class or a module, and `inspect`
  # where that is nil or raises. A program's own methods count. The plain
  # `#<Class:0x...>` takes their place when `inspect` raises too, or when
  # they give no String.
  #
  # ruby makes the text when something reads the message, zr when the error
  # comes up. So an `inspect` that raises such an error itself would run
  # again for it, without end: while the text of `v` is being made, `v` has
  # the plain form.
  #: (value) -> value
  def zr_error_name(v)
    mod = !zr_special_p(v) && (zr_type(v) == T_CLASS || zr_type(v) == T_MODULE)
    named = mod && !zr_program_method_p(v, Machine.id(:name))
    if named && RClass[v].name != QNIL
      return RClass[v].name
    end
    t = zr_task()
    outer = Task[t].naming
    at = outer
    while at != 0
      if Machine.load64(at, 8) == Machine.word(v)
        return zr_any_to_s(v)
      end
      at = Machine.ptr(Machine.load64(at, 0))
    end
    record = Machine.slot(16)
    Machine.store64(record, 0, Machine.word(outer))
    Machine.store64(record, 8, Machine.word(v))
    Task[t].naming = record
    s = mod && !named ? zr_module_name_sent(v) : Machine.value(QNIL)
    if s == QNIL
      s = zr_inspect(v)
    end
    Task[t].naming = outer
    if s == QUNDEF
      Task[t].pending = Machine.value(QNIL)
    end
    zr_cell_p(s, T_STRING) ? s : zr_any_to_s(v)
  end

  # name_err_mesg_receiver_name: what a program's own `name` gives for the
  # module `mod`, or nil when there is no such method or it raises.
  #: (value) -> value
  def zr_module_name_sent(mod)
    s = zr_check_funcall(mod, Machine.id(:name))
    if s == QTRUE
      s = zr_send(mod, Machine.id(:name), 0, 0)
    end
    if s == QUNDEF
      Task[zr_task()].pending = Machine.value(QNIL)
    end
    s == QUNDEF || s == QFALSE ? Machine.value(QNIL) : s
  end

  # Whether a call from the top frame can call `e` with `mode`. `mode` is 0
  # for an implicit or self receiver, 2 for an explicit receiver, and 3 for
  # `public_send` (its caller is the frame below its own). A private method
  # needs an implicit receiver. A protected method needs a caller whose
  # self is an instance of the owner. Returns 0, or the visibility that
  # stopped the call.
  #: (ptr, word) -> word
  def zr_visibility_refused(e, mode)
    mode = mode & SEND_MODE
    if mode < 2 || MEntry[e].vis == VIS_PUBLIC
      return 0
    end
    if MEntry[e].vis == VIS_PROTECTED && mode != 3
      owner = FrameMeta[MEntry[e].meta].owner
      # A refinement's protected method checks the class it refines.
      if zr_cell_p(owner, T_MODULE) && ClassExt[RClass[owner].ext].refined != QNIL
        owner = ClassExt[RClass[owner].ext].refined
      end
      caller = Task[zr_task()].top
      if caller != 0 && zr_is_a(Frame[caller].self, owner)
        return 0
      end
    end
    MEntry[e].vis
  end

  # A send from the core library, to a name outside the protocol that
  # CRuby's C code sends by name. It finds the core library's own method,
  # whatever a program defines under that name in a reopened core class,
  # in a class of its own or in a module (zr_core_answer).
  SEND_CORE = 8
  SEND_MODE = 7
  # A send written under `using`. The site sets its own active
  # refinements on the task before each send (the lowering's `activate`,
  # inline), and clears them after. Thus at that site the lookup result
  # depends only on the class and the stamp, and its cache entries can
  # keep it. The site checks its cache entry and takes an operator's fast
  # path, as any site does. A refinement's definition increments the
  # stamp, as any definition does, and closes the gate of the name that it
  # refines (zr_method_add_row). A `using` also increments the stamp.
  SEND_USING = 16
  # A send that CRuby's C makes by name (rb_funcall, rb_check_funcall,
  # a Symbol's to_proc): TracePoint hears the C method that it calls,
  # whatever frame is on top, as vm_call0 fires its events.
  SEND_FUNCALL = 32
  # A send from the core library, of any name: its object questions
  # reach any object, as the C that it stands in for asks them with no
  # send (zr_object_question_p).
  SEND_INTERNAL = 64
  # A site that gives the same number of arguments each time, four at most,
  # with no keywords. It passes them in registers, so its cache entry has
  # a function that takes them there (zr_entry_call).
  SEND_COUNTED = 128
  # A site that reads or writes an accessor's instance variable itself. Its
  # cache entry then has the variable's place, and no function to call.
  SEND_PLACE = 256
  # With SEND_CORE: the send passes by only what the program did to a core
  # class, and a class of its own answers with its own method. So does a
  # send from eval support, which has classes of its own, and the
  # `initialize` of a `new`, which C sends by name (rb_obj_call_init).
  SEND_REOPENED = 512
  # The first bit of the form that the site tests before all others
  # (FORM_NONE is the call): zr_call_cache_fill marks an entry that has it.
  SEND_FIRST = 10

  # Whether `mid` is a question that CRuby's C answers for any object
  # with no send (zr_dispatch): rb_obj_is_kind_of, NIL_P, CLASS_OF, and
  # rb_respond_to, which checks the methods of an object that has no
  # respond_to? of its own.
  #: (word) -> bool
  def zr_object_question_p(mid)
    mid == Machine.id(:is_a?) || mid == Machine.id(:kind_of?) || mid == Machine.id(:instance_of?) || mid == Machine.id(:nil?) ||
      mid == Machine.id(:frozen?) || mid == Machine.id(:equal?) || mid == Machine.id(:class) || mid == Machine.id(:respond_to?)
  end

  # The entry of the core library's own method that a send from the core
  # library finds whatever the program defined, or 0 when the send finds
  # what any send finds. CRuby's C calls its functions directly, so no
  # method of a program's class, or of its subclass of a core class, runs
  # in their place. The names that C sends are in the lowering's PROTOCOL,
  # or a literal `send` in the core, or an operation of the program's own
  # number (zr_operation_sent_p). And a helper that only the core library
  # sees is no method in CRuby, whatever the send.
  #: (value, value, word, word) -> ptr
  def zr_core_answer(klass, recv, mid, mode)
    if !zr_program_started_p()
      return 0
    end
    question = (mode & SEND_CORE) != 0 && zr_object_question_p(mid)
    if (mode & SEND_REOPENED) != 0 && !zr_core_class_p(klass)
      e = (mode & SEND_INTERNAL) != 0 ? zr_find_own_method(klass, mid) : Machine.ptr(0)
      if e != 0 && (zr_core_helper_p(e) || (question && zr_support_method_p(e)))
        return e
      end
      if !question
        return 0
      end
    end
    e = zr_find_core_method(klass, mid)
    # A BasicObject's chain has no Kernel.
    if e == 0 && question
      e = zr_find_core_method(zr_global(G_KERNEL), mid)
    end
    if e == 0 || zr_core_helper_p(e)
      return e
    end
    (mode & SEND_CORE) != 0 && !zr_operation_sent_p(klass, recv, e) ? e : 0
  end

  # Whether a file of eval support defines the method of entry `e`: a
  # Prism node's own `frozen?` answers eval support.
  #: (ptr) -> bool
  def zr_support_method_p(e)
    MEntry[e].meta != 0 && FrameMeta[MEntry[e].meta].hidden != 0
  end

  # What a send of the core library or of eval support finds where a
  # program's send finds no method: a helper that eval support has on a
  # class of its own, or the answer to a question that CRuby's C asks of
  # any object with no send (rb_obj_is_kind_of, NIL_P, CLASS_OF, ...), so
  # of a BasicObject, whose chain has no Kernel.
  #: (value, word) -> ptr
  def zr_internal_answer(klass, mid)
    e = zr_find_own_method(klass, mid)
    if e == 0 && zr_object_question_p(mid)
      e = zr_find_core_method(zr_global(G_KERNEL), mid)
    end
    e
  end

  # Whether the core's method of entry `e` is an operation that CRuby's C
  # sends by name to `recv`: it can read a number of its own classes, but
  # not one of a program's Numeric or Comparable (num_funcall1, f_add,
  # cmpint).
  #: (value, value, ptr) -> bool
  def zr_operation_sent_p(klass, recv, e)
    if zr_special_p(recv) || RBasic[recv].flags > 0 || zr_core_class_p(klass)
      return false
    end
    owner = FrameMeta[MEntry[e].meta].owner
    owner == zr_global(G_NUMERIC) || owner == zr_core_class(Machine.id(:Comparable))
  end

  # `argv` points at `argc` Values that the caller keeps rooted. `mode` is
  # 0 for an implicit or self receiver, 1 for a bare identifier, 2 for an
  # explicit receiver, plus SEND_CORE for a send from the core library. A
  # builtin runs under a frame that this pushes, so a backtrace shows it.
  # A compiled method pushes its own frame. `cc` is the send site's cache
  # entry (cache.rb), which gets the result, or 0 for a send without one.
  #: (ptr, value, word, word, ptr, word, value) -> value
  def zr_dispatch(cc, recv, mid, argc, argv, mode, blk)
    # A lent Hash stays lent to a compiled def (zr_invoke).
    kw = zr_kw_take_lent()
    klass = zr_box_view(zr_class_of(recv))
    e = 0
    if zr_imports_running_p()
      e = zr_imported_refined_method(recv, mid)
    end
    refined = zr_using_toplevel_refine()
    if e == 0 && (mode & (SEND_CORE | SEND_INTERNAL)) != 0
      e = zr_core_answer(klass, recv, mid, mode)
    end
    if e == 0
      e = zr_find_method(klass, mid)
    end
    if e == 0 && (mode & SEND_INTERNAL) != 0
      e = zr_internal_answer(klass, mid)
    end
    # A box's own Object methods reach every object of the box; the site
    # keeps no entry of one, which the other boxes must not see.
    boxed = 0
    if e == 0
      e = zr_box_object_method(recv, mid)
      boxed = e
    end
    if refined && (e == 0 || zr_visibility_refused(e, mode) != 0)
      Task[zr_task()].refine = Machine.value(QNIL)
    end
    if e == 0
      how = mode & SEND_MODE
      return zr_method_missing(recv, mid, argc, argv, blk, kw, how == 1 ? MISS_VCALL : (how == 0 ? MISS_IMPLICIT : MISS_EXPLICIT))
    end
    vis = zr_visibility_refused(e, mode)
    if vis != 0
      return zr_method_missing(recv, mid, argc, argv, blk, kw, vis == VIS_PRIVATE ? MISS_PRIVATE : MISS_PROTECTED)
    end
    # `public_send` runs a visibility copy as CRuby's vm_call0 runs a
    # zsuper entry: with no method above it, the miss is a super's.
    if (mode & SEND_MODE) == 3 && MEntry[e].kind == KIND_MISSING && MEntry[e].from != QNIL
      return zr_method_missing(recv, mid, argc, argv, blk, kw, MISS_SUPER)
    end
    if zr_trace_sends_p() && ((mode & SEND_CORE) == 0 && zr_trace_c_caller_p() || ((mode & SEND_FUNCALL) != 0 && zr_trace_funcall_heard_p()))
      if zr_trace_ruby_entry_p(e)
        return zr_trace_send_invoke(e, recv, mid, argc, argv, blk, kw, TRACE_CALL)
      end
      if zr_trace_c_entry_p(e)
        return zr_trace_send_invoke(e, recv, mid, argc, argv, blk, kw, TRACE_C_CALL)
      end
    end
    if cc != 0 && boxed == 0
      zr_call_cache_fill(cc, klass, e, mid, mode, argc)
    end
    r = zr_invoke(e, recv, argc, argv, blk, kw)
    # A site activates refinements for this send only: for the lookup, and
    # for a builtin such as `send` or `respond_to?` that uses them. A site
    # that checks its own cache entry never uses them.
    Task[zr_task()].refine = Machine.value(QNIL)
    r
  end

  # `super`: calls the next method with the frame's method name, after the
  # frame's owner in the receiver's ancestor list. The frame's block goes
  # to the callee unless `blk` is a different block. In a method from
  # `define_method`, the owner is the method entry's owner, and the name is
  # the name of the definition. An alias keeps that name (`orig`), as a
  # def's frame keeps the def's name.
  #: (ptr, ptr, word, ptr, value) -> value
  def zr_super(cc, rec, argc, argv, blk)
    if blk == QNIL
      return zr_super_call(cc, rec, argc, argv, blk)
    end
    before = zr_unwarned_call_from(rec)
    r = zr_super_call(cc, rec, argc, argv, blk)
    zr_unwarned_call_end(before)
    r
  end

  #: (ptr, ptr, word, ptr, value) -> value
  def zr_super_call(cc, rec, argc, argv, blk)
    recv = Frame[rec].self
    entry = zr_bmethod_entry(rec)
    if entry != 0
      owner = FrameMeta[MEntry[entry].meta].owner
      mid = MEntry[entry].orig
      skip = zr_method_meta(entry)
    else
      meta = zr_method_meta_of(rec)
      if meta == 0
        zr_kw_take()
        return zr_raise_msg(zr_global(G_NO_METHOD_ERROR), Machine.bytes("super called outside of method"), 30)
      end
      owner = FrameMeta[meta].owner
      mid = FrameMeta[meta].name
      skip = meta
    end
    k = zr_super_from(rec, recv, owner, entry != 0)
    checked = zr_super_self_check(recv, owner, k)
    return checked if checked == QUNDEF
    # The site's cache entry is valid for the node and name that it was
    # filled for, under the method stamp, as for a send. The callee reads
    # the keywords that the site set.
    t = zr_task()
    traced = zr_trace_sends_p() && zr_trace_program_frame_p(rec)
    if cc != 0 && !traced && k != QNIL && SuperCache[cc].node == k && SuperCache[cc].mid == mid && SuperCache[cc].stamp == Machine.load64(Machine.static(:mcache_stamp, 8), 0) && Task[t].refine == QNIL
      checked = zr_super_above_check(recv, k, SuperCache[cc].found)
      return checked if checked == QUNDEF
      return Method.call(SuperCache[cc].fn, recv, argc, argv, SuperCache[cc].entry, blk, SuperCache[cc].found)
    end
    kw = zr_kw_take()
    e = 0
    refined = false
    h = zr_refinement_holder(k)
    if h != QNIL
      # `super` in a refined method finds the method that the refinement
      # overrides (zr_refined_super_search).
      e = zr_refined_super_search(h, k, mid, skip)
      refined = true
    elsif k != QNIL
      # A helper's `super` finds a helper too.
      above = RClass[k].superclass
      e = FrameMeta[skip].kind == KIND_HIDDEN ? zr_search_own_method(above, mid) : zr_find_method(above, mid)
    end
    # vm_call_super: with no method above, the receiver's method_missing
    # gets the call (MISSING_SUPER).
    if e == 0
      return zr_method_missing(recv, mid, argc, argv, blk, kw, MISS_SUPER)
    end
    found = zr_entry_found(e)
    checked = zr_super_above_check(recv, k, found)
    return checked if checked == QUNDEF
    if cc != 0 && !refined && Task[t].refine == QNIL && Machine.load64(Machine.static(:mcache_mode, 8), 0) == 0 && !zr_imports_running_p() && MEntry[e].imported == 0
      SuperCache[cc].node = k
      SuperCache[cc].mid = mid
      SuperCache[cc].stamp = Machine.load64(Machine.static(:mcache_stamp, 8), 0)
      SuperCache[cc].entry = e
      SuperCache[cc].found = found
      SuperCache[cc].fn = zr_entry_fn(e)
    end
    # A super from the program into a C method fires :c_call and
    # :c_return, with the class that has the method.
    if traced && zr_trace_c_entry_p(e)
      above = Task[t].found
      if zr_cell_p(above, T_ICLASS)
        above = RClass[above].attached
      end
      r = zr_trace_owned_invoke(e, above, recv, argc, argv, blk, kw, TRACE_C_CALL)
    else
      r = zr_invoke(e, recv, argc, argv, blk, kw)
    end
    # The site activated the refinements for this super only.
    Task[t].refine = Machine.value(QNIL)
    r
  end

  # `super` in a method of refinement `h`, found at `at` (`h`, or its proxy
  # at an include node of the module that `h` refines). First the other
  # refinements of the same class or module that the super site uses,
  # newest first: the method's own definition (`skip`, its meta) is
  # skipped, as search_refined_method skips it. Then the refined class's
  # own methods, at its node, up to its origin. Above them, the
  # refinements that the super site uses apply, as search_refined_method
  # goes on to the superclass.
  #: (value, value, word, ptr) -> ptr
  def zr_refined_super_search(h, at, mid, skip)
    refined = ClassExt[RClass[h].ext].refined
    node = zr_type(at) == T_ICLASS ? RClass[at].superclass : refined
    e = zr_refined_entry_skip(refined, mid, skip)
    if e != 0
      found = Task[zr_task()].found
      if zr_type(node) == T_ICLASS && zr_type(found) == T_MODULE && ClassExt[RClass[found].ext].refined != QNIL
        Task[zr_task()].found = zr_refinement_iclass(node, found)
      end
      return MEntry[e].kind == KIND_UNDEF ? Machine.ptr(0) : e
    end
    if zr_type(node) == T_ICLASS
      e = zr_find_method_at(node, mid)
      if e != 0 && !zr_passed_by_p(e)
        if MEntry[e].kind == KIND_UNDEF
          return 0
        end
        Task[zr_task()].found = node
        return e
      end
      if RClass[node].superclass == QNIL
        return 0
      end
      return zr_find_method(RClass[node].superclass, mid)
    end
    origin = zr_origin(refined)
    k = refined
    while k != QNIL
      e = zr_find_method_at(k, mid)
      if e != 0 && !zr_passed_by_p(e)
        if MEntry[e].kind == KIND_UNDEF
          return 0
        end
        Task[zr_task()].found = k
        return e
      end
      if k == origin
        break
      end
      k = RClass[k].superclass
    end
    if RClass[origin].superclass == QNIL
      return 0
    end
    zr_find_method(RClass[origin].superclass, mid)
  end

  # vm_search_super_method: `self` must still be a kind of the method's
  # class, which an instance_eval in the method can change. That class is
  # the node `k` where the method was found (a clone's singleton class or
  # a dup's copy, which the meta's owner is not), else the owner. A
  # module's method makes no check here, but one of the method that its
  # `super` finds (zr_super_above_check). Returns undef after the raise,
  # else nil.
  #: (value, value, value) -> value
  def zr_super_self_check(recv, owner, k)
    cls = k == QNIL ? owner : k
    if zr_type(cls) == T_ICLASS
      cls = RClass[cls].attached
    end
    if zr_type(cls) == T_MODULE || zr_is_a(recv, cls)
      return Machine.value(QNIL)
    end
    zr_super_wrong_self(recv, cls)
  end

  # vm_super_check_self: the method that `super` in a module's or a
  # refinement's method found at `found` runs on `self` only when that is
  # a kind of the class that has the method.
  #: (value, value, value) -> value
  def zr_super_above_check(recv, k, found)
    if zr_special_p(k) || zr_special_p(found)
      return Machine.value(QNIL)
    end
    below = zr_type(k) == T_ICLASS ? RClass[k].attached : k
    if zr_type(below) != T_MODULE
      return Machine.value(QNIL)
    end
    above = zr_type(found) == T_ICLASS ? RClass[found].attached : found
    if zr_type(above) == T_MODULE
      above = ClassExt[RClass[above].ext].refined
    end
    if above == QNIL || zr_type(above) == T_MODULE || zr_is_a(recv, above)
      return Machine.value(QNIL)
    end
    zr_super_wrong_self(recv, above)
  end

  # The error of both checks. Its text sends `to_s`, which must not take
  # the keywords of the super.
  #: (value, value) -> value
  def zr_super_wrong_self(recv, expected)
    zr_kw_take()
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    # Both classes show through their own to_s, as %PRIsVALUE writes them.
    zr_buf_push(b, Machine.bytes("self has wrong type to call super in this context: "), 51)
    shown = zr_buf_class_shown(b, recv)
    if shown == QUNDEF
      zr_buf_free(b)
      return shown
    end
    zr_buf_push(b, Machine.bytes(" (expected "), 11)
    shown = zr_obj_as_string(expected)
    if shown == QUNDEF
      zr_buf_free(b)
      return shown
    end
    zr_buf_str(b, shown)
    zr_buf_byte(b, 41)
    zr_raise_buf(zr_global(G_TYPE_ERROR), b)
  end

  # Returns the ancestor list node where the lookup found the frame's
  # method (through its blocks). Returns nil for a frame that the kernel
  # pushed.
  #: (ptr) -> value
  def zr_frame_defined(rec)
    meta = zr_method_meta_of(rec)
    if FrameMeta[meta].env == ENV_WALKED
      call = zr_walk_call(rec, meta)
      return call == QNIL ? call : RProc[call].found
    end
    r = rec
    while r != 0 && Frame[r].meta != meta
      r = Frame[r].prev
    end
    if r == 0
      r = zr_def_frame_by_homes(rec, meta)
    end
    if r == 0
      return Machine.value(QNIL)
    end
    Frame[r].defined
  end

  # Whether frame `rec` with `serial` is on the stack of this task, of a
  # fiber of this thread, or of any live fiber (another thread's).
  #: (ptr, word) -> bool
  def zr_frame_live_anywhere(rec, serial)
    if zr_frame_live_near(rec, serial)
      return true
    end
    l = zr_fiber_list()
    i = 0
    while i < FiberList[l].len
      w = Machine.load64(FiberList[l].ptr + (i * 8), 0) & (0 - 2)
      task = RFiber[Machine.value(w)].task
      if task != 0 && zr_frame_on_stack(Task[task].top, rec, serial)
        return true
      end
      i += 1
    end
    false
  end

  # The frame of the def `meta` that block frame `rec` runs in, when
  # another thread or fiber runs the block: each block's Proc leads to the
  # frame that made it while that frame is live. Returns 0 when none does.
  #: (ptr, ptr) -> ptr
  def zr_def_frame_by_homes(rec, meta)
    r = rec
    while r != 0 && Frame[r].meta != meta
      fm = Frame[r].meta
      home = Machine.ptr(0)
      if fm != 0 && FrameMeta[fm].kind == KIND_BLOCK && Frame[r].entry != 0
        p = Machine.value(Frame[r].entry)
        if RProc[p].home != 0 && zr_frame_live_anywhere(RProc[p].home, RProc[p].serial)
          home = RProc[p].home
        end
      end
      r = home != 0 ? home : Frame[r].prev
    end
    r
  end

  # The node where the call of the `define_method` method that frame
  # `rec` runs in found it (RProc#found of the copy that runs the call),
  # or nil. A node whose table no longer holds the method gives nil.
  #: (ptr) -> value
  def zr_bmethod_found(rec)
    e = zr_bmethod_entry(rec)
    r = rec
    while r != 0
      fm = Frame[r].meta
      if fm != 0 && FrameMeta[fm].kind == KIND_BLOCK && Frame[r].entry != 0
        p = Machine.value(Frame[r].entry)
        if (RBasic[p].flags & FL_BMETHOD_RUN) != 0 && RProc[p].cref != QNIL && RCref[RProc[p].cref].entry == e
          found = RProc[p].found
          at = zr_find_method_at(found, MEntry[e].mid)
          if at != 0 && MEntry[at].cref == MEntry[e].cref
            return found
          end
          return Machine.value(QNIL)
        end
      end
      r = Frame[r].prev
    end
    Machine.value(QNIL)
  end

  # Returns the method entry of the `define_method` method that the frame
  # runs in, or 0. An instance_eval in that method pushes its own cref
  # in front of the method's.
  #: (ptr) -> ptr
  def zr_bmethod_entry(rec)
    cref = Frame[rec].cref
    while cref != QNIL && RCref[cref].eval != 0
      if RCref[cref].entry != 0
        return zr_bmethod_body_p(rec, RCref[cref].entry) ? RCref[cref].entry : 0
      end
      cref = RCref[cref].next
    end
    0
  end

  # Whether the frame runs in the body of the define_method entry `e`,
  # and not in a def written in that body, which shares the body's cref
  # (`def obj.m` in the block): the def is a method of its own, as its
  # frame's method entry is in CRuby.
  #: (ptr, ptr) -> bool
  def zr_bmethod_body_p(rec, e)
    body = RProc[MEntry[e].cref].meta
    meta = Frame[rec].meta
    while meta != 0 && meta != body && !(FrameMeta[meta].env == ENV_WALKED && zr_walked_body_p(e, meta))
      if FrameMeta[meta].kind == KIND_DEF
        return false
      end
      meta = FrameMeta[meta].parent
    end
    true
  end

  # Returns the meta of the def that contains the frame, through its
  # blocks and evals. Returns 0 in a class body or at the top level.
  #: (ptr) -> ptr
  def zr_method_meta_of(rec)
    meta = Frame[rec].meta
    while (FrameMeta[meta].kind == KIND_BLOCK || FrameMeta[meta].kind == KIND_HIDDEN || FrameMeta[meta].kind == KIND_EVAL) && FrameMeta[meta].parent != 0
      meta = FrameMeta[meta].parent
    end
    if FrameMeta[meta].kind != KIND_DEF && FrameMeta[meta].kind != KIND_BUILTIN
      return 0
    end
    meta
  end

  # `defined?(super)`: whether a method is after this frame's owner.
  #: (ptr) -> value
  def zr_super_defined(rec)
    entry = zr_bmethod_entry(rec)
    if entry != 0
      owner = FrameMeta[MEntry[entry].meta].owner
      mid = MEntry[entry].orig
      skip = zr_method_meta(entry)
    else
      meta = zr_method_meta_of(rec)
      if meta == 0
        return Machine.value(QFALSE)
      end
      owner = FrameMeta[meta].owner
      mid = FrameMeta[meta].name
      skip = meta
    end
    k = zr_super_from(rec, Frame[rec].self, owner, entry != 0)
    if k == QNIL
      return Machine.value(QFALSE)
    end
    # In a refinement's method, as for its `super` (zr_super_call).
    h = zr_refinement_holder(k)
    if h != QNIL
      return zr_bool(zr_refined_super_search(h, k, mid, skip) != 0)
    end
    zr_bool(zr_find_method(RClass[k].superclass, mid) != 0)
  end

  # Returns the node after which a `super` in the frame continues. This is
  # the method frame's defining node when that node represents `owner` (a
  # module included twice has two nodes). Otherwise it is the first node
  # of `owner` in the receiver's ancestor list. Returns nil when there is
  # none. A method from `define_method` (`bmethod`) runs a block whose
  # lexical def is not its method: the node is where its call found it
  # (zr_bmethod_found), else only its owner counts.
  #: (ptr, value, value, bool) -> value
  def zr_super_from(rec, recv, owner, bmethod)
    k = bmethod ? zr_bmethod_found(rec) : zr_frame_defined(rec)
    # A class with a prepended module holds its methods in its origin. An
    # alias made before the prepend still names the class itself.
    if k != QNIL && zr_type(k) == T_CLASS
      k = zr_origin(k)
    end
    # A plain module (not a proxy in a list) is where a bound method was
    # called from (`bind_call`): the search starts from the receiver.
    if k != QNIL && !(zr_type(k) == T_MODULE && ClassExt[RClass[k].ext].refined == QNIL)
      return k
    end
    k = zr_class_of(recv)
    while k != QNIL && !(k == owner || (zr_type(k) == T_ICLASS && RClass[k].attached == owner))
      k = RClass[k].superclass
    end
    # A module's method bound to an object whose class does not include
    # the module (`bind_call`) goes on from the object's class, as through
    # the proxy that umethod_bind puts on it (rb_include_class_new).
    if k == QNIL && zr_cell_p(owner, T_MODULE)
      k = zr_alloc_owner(T_ICLASS, owner, RClass.size)
      RClass[k].name = Machine.value(QNIL)
      RClass[k].superclass = zr_class_of(recv)
      RClass[k].ext = RClass[owner].ext
      RClass[k].attached = owner
      RClass[k].origin = Machine.value(QNIL)
    end
    k
  end

  # A bare `super` in a block. When the block runs as a method from
  # `define_method`, CRuby raises for implicit arguments, in all defs.
  #: (ptr) -> value
  def zr_zsuper_in_block(rec)
    if zr_bmethod_entry(rec) != 0
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("implicit argument passing of super from method defined by define_method() is not supported. Specify all arguments explicitly."), 125)
    end
    Machine.value(QNIL)
  end

  # A bare `super` outside a def. In a method from `define_method` it
  # raises the implicit-argument error. Elsewhere there is no method.
  #: (ptr) -> value
  def zr_zsuper_outside(rec)
    r = zr_zsuper_in_block(rec)
    return r if r == QUNDEF
    zr_raise_msg(zr_global(G_NO_METHOD_ERROR), Machine.bytes("super called outside of method"), 30)
  end

  # Calls through the method entry `e`. A compiled def gets the keywords
  # flag and pushes its own frame. A builtin runs under a frame that this
  # pushes.
  #: (ptr, value, word, ptr, value, word) -> value
  def zr_invoke(e, recv, argc, argv, blk, kw)
    kind = MEntry[e].kind
    # Only a compiled def, or a block through Proc#call, reads a lent
    # Hash in place.
    if kw != 0 && kind != KIND_DEF && !zr_kw_forwards_p(e)
      kw = zr_kw_own(kw)
    end
    # Proc#call gives the block the keyword word as it is: a table, as a
    # yield gives one, and a table of no keywords keeps a lone Array whole.
    if kw > KW_LENT && kind != KIND_DEF && kind != KIND_BMETHOD && !zr_kw_forwards_p(e)
      argc = zr_kw_tab_in(kw, argc, argv)
      kw = zr_kw_hashed(kw)
    end
    if kind == KIND_DEF
      arity = MEntry[e].arity
      if arity >= 0
        # For a def with a fixed count, which declares no keywords, the
        # table's values are one Hash argument.
        given = kw > KW_LENT ? argc - Machine.load64(kw, 0) + zr_kw_hashed(kw) : argc
        if given != arity
          return zr_wrong_arity_in(given, arity, e, recv)
        end
      end
      Task[zr_task()].kw = kw
      if MEntry[e].imported != 0
        return zr_imported_invoke(e, recv, argc, argv, blk)
      end
      return Method.call(MEntry[e].fn, recv, argc, argv, e, blk, zr_entry_found(e))
    end
    # An accessor has no frame, so its arity error comes from the caller.
    if MEntry[e].kind == KIND_ATTR_READER
      if argc != 0
        return zr_wrong_arity(argc, 0)
      end
      return zr_ivar_get(recv, Machine.word(MEntry[e].fn))
    end
    if MEntry[e].kind == KIND_ATTR_WRITER
      if argc != 1
        return zr_wrong_arity(argc, 1)
      end
      return zr_ivar_set(recv, Machine.word(MEntry[e].fn), Machine.value(Machine.load64(argv, 0)))
    end
    if MEntry[e].kind == KIND_STRUCT_AREF
      if argc != 0
        return zr_wrong_arity(argc, 0)
      end
      return zr_struct_get(recv, Machine.word(MEntry[e].fn))
    end
    if MEntry[e].kind == KIND_STRUCT_ASET
      if argc != 1
        return zr_wrong_arity(argc, 1)
      end
      return zr_struct_set(recv, Machine.word(MEntry[e].fn), Machine.value(Machine.load64(argv, 0)))
    end
    if MEntry[e].kind == KIND_FRAMELESS
      Task[zr_task()].kw = kw
      return Builtin.call(MEntry[e].fn, recv, argc, argv, Machine.value(QNIL), blk)
    end
    if MEntry[e].kind == KIND_BMETHOD
      Task[zr_task()].kw = kw
      return zr_bmethod_call(e, recv, argc, argv, blk)
    end
    if MEntry[e].kind == KIND_MISSING
      return zr_method_missing(recv, MEntry[e].mid, argc, argv, blk, kw, MISS_EXPLICIT)
    end
    rec = Machine.slot(Frame.size)
    t = zr_task()
    # A builtin can run Ruby that calls builtins again, with no compiled
    # frame between them. Thus its frame does the stack check of a
    # compiled prologue, before it links the frame.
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
    # The entry gives the name used in the call, which can be an alias. An
    # enumerator that the builtin returns records that name.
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

  # Raises an arity error of a compiled method under that method's frame,
  # as CRuby's backtrace shows it.
  #: (word, word, ptr, value) -> value
  def zr_wrong_arity_in(given, expected, e, recv)
    rec = Machine.slot(Frame.size)
    t = zr_task()
    Frame[rec].prev = Task[t].top
    Frame[rec].meta = MEntry[e].meta
    Frame[rec].line = FrameMeta[MEntry[e].meta].line | (FrameMeta[MEntry[e].meta].node << 32)
    Frame[rec].serial = 0
    Frame[rec].self = recv
    Frame[rec].cref = Machine.value(QNIL)
    Frame[rec].blk = Machine.value(QNIL)
    Frame[rec].live = 0
    Frame[rec].entry = e
    Frame[rec].svars = Machine.value(QNIL)
    Frame[rec].defined = Machine.value(QNIL)
    Task[t].top = rec
    r = zr_wrong_arity(given, expected)
    Task[t].top = Frame[rec].prev
    r
  end

  # Returns the ancestor list node that a method's frame records as its
  # definition point. For an alias or a visibility copy, it is the source
  # node: for a module's method, the module's first node after the node
  # that holds the copy. Otherwise it is the node where the lookup found
  # the method.
  #: (ptr) -> value
  def zr_entry_found(e)
    from = MEntry[e].from
    if from == QNIL
      return Task[zr_task()].found
    end
    if zr_type(from) == T_MODULE && ClassExt[RClass[from].ext].refined == QNIL
      return zr_owner_node(Task[zr_task()].found, from)
    end
    from
  end

  # The first node of module `mod` from `start` up, where `start` is the
  # node that holds an alias (its class, when that is the class's origin),
  # or `mod` when there is none (rb_find_defined_class_by_owner). A module
  # that has a prepended module of its own holds its methods in its origin,
  # so the node is the one that shares the origin's table (#16736).
  #: (value, value) -> value
  def zr_owner_node(start, mod)
    k = start
    ext = RClass[zr_origin(mod)].ext
    if zr_special_p(k)
      return mod
    end
    if zr_type(k) == T_ICLASS && zr_type(RClass[k].attached) == T_CLASS && RClass[RClass[k].attached].origin == k
      k = RClass[k].attached
    end
    while k != QNIL
      if zr_type(k) == T_ICLASS && RClass[k].attached == mod && RClass[k].ext == ext
        return k
      end
      k = RClass[k].superclass
    end
    mod
  end

  # The kernel's own sends, which have no site and thus no cache entry.
  # Compiled Ruby sends through `zr_send_cached` (cache.rb).
  #: (value, word, word, ptr) -> value
  def zr_send(recv, mid, argc, argv)
    zr_dispatch(0, recv, mid, argc, argv, 0, Machine.value(QNIL))
  end

  # A send of the kernel where CRuby's C calls its own function, or of a
  # helper (zr_core_helper_p): the core library's own method answers,
  # whatever the program defined.
  #: (value, word, word, ptr) -> value
  def zr_core_send(recv, mid, argc, argv)
    zr_dispatch(0, recv, mid, argc, argv, SEND_CORE, Machine.value(QNIL))
  end

  # The same with the block `blk`.
  #: (value, word, word, ptr, value) -> value
  def zr_core_send_blk(recv, mid, argc, argv, blk)
    zr_dispatch(0, recv, mid, argc, argv, SEND_CORE, blk)
  end

  # A core def marked `Primitive.attr! :more_args` that got more arguments
  # than it declares: its receiver's private `more_args` gets the name
  # that the call used (an alias's, as `__callee__` reads it from the
  # def's frame) or else the def's `name`, then the arguments and the
  # block.
  #: (value, value, word, ptr, value) -> value
  def zr_more_args(recv, name, argc, argv, blk)
    mid = zr_frame_mid(Task[zr_task()].top)
    if mid != 0
      name = zr_sym(mid)
    end
    mark = zr_spread_mark()
    args = zr_spread_take_with(name, argc, argv)
    r = zr_core_send_blk(recv, Machine.id(:more_args), argc + 1, RArray[args].ptr, blk)
    zr_spread_give(mark)
    r
  end

  #: (value, word, word, ptr, value) -> value
  def zr_send_blk(recv, mid, argc, argv, blk)
    zr_dispatch(0, recv, mid, argc, argv, 0, blk)
  end

  # Marks `h` as a hash of keywords that a ruby2_keywords method passes on.
  #: (value) -> value
  def zr_ruby2_hash_mark(h)
    RBasic[h].flags = RBasic[h].flags | FL_RUBY2
    h
  end

  #: (value) -> value
  def zr_ruby2_hash_p(h)
    zr_bool(zr_cell_p(h, T_HASH) && (RBasic[h].flags & FL_RUBY2) != 0)
  end

  # Preemption. A green thread that only computes makes no blocking call,
  # so no other thread can run. Every safe point reads the poll word
  # (`zr_poll_slot`, next to the task word): a compiled loop's back edge,
  # a compiled method's entry, and the kernel's loops through
  # `zr_preempt`. The kernel acts at a safe point only when the word is
  # set. The timer thread sets it every 100 ms after a second thread starts
  # (`zr_os_poll_start`). A caught POSIX signal and a collection that
  # queued a finalizer also set it. Under wasm there is no timer thread,
  # so a count is the clock: compiled back edges decrement it, and the
  # kernel's loops decrement it here. Thread sets the receiver and message
  # when a second thread starts, so a one-thread program never yields to
  # the scheduler.
  PREEMPT_TICKS = 20_000

  # The test switches of the GVL, read at boot: ZR_GVL_CHECK makes each
  # C API call check that its OS thread holds the GVL, and
  # ZR_GVL_STRESS makes every safe point of a program with threads a
  # tick of the scheduler's quantum (zr_gvl_stressed), so a thread of
  # priority 0 hands the GVL on at each one.
  GVL_CHECK = 1
  GVL_STRESS = 2

  #: () -> void
  def zr_gvl_debug_init
    bits = 0
    if Libc.getenv(Machine.bytes("ZR_GVL_CHECK\0")) != 0
      bits = GVL_CHECK
    end
    if Libc.getenv(Machine.bytes("ZR_GVL_STRESS\0")) != 0
      bits |= GVL_STRESS
    end
    Machine.store64(Machine.static(:gvl_debug, 8), 0, bits)
  end

  # Under ZR_GVL_STRESS, from the start of a second thread, the poll word
  # stays set: each safe point runs the scheduler's preempt.
  #: () -> bool
  def zr_gvl_stressed
    (Machine.load64(Machine.static(:gvl_debug, 8), 0) & GVL_STRESS) != 0 &&
      Machine.load64(Machine.static(:preempt_mid, 8), 0) != 0
  end

  #: (value, value) -> value
  def zr_preempt_arm(receiver, message)
    Machine.store64(Machine.static(:preempt_mid, 8), 0, zr_sym2id(message))
    Machine.store64(Machine.static(:preempt_to, 8), 0, Machine.word(receiver))
    if zr_gvl_stressed()
      zr_poll_set()
    end
    zr_os_poll_start()
    Machine.value(QNIL)
  end

  # A forked child has no timer thread: fork copies only the thread that
  # called it. A child of a parent that had one starts its own.
  #: () -> value
  def zr_poll_after_fork
    started = Machine.static(:poll_started, 8)
    if Machine.load64(started, 0) != 0
      Machine.store64(started, 0, 0)
      zr_os_poll_start()
    end
    Machine.value(QNIL)
  end

  # Requests action at the next safe point, for a POSIX signal, a
  # finalizer, or the timer.
  #: () -> void
  def zr_poll_set
    Machine.store64(zr_poll_slot(), 0, 1)
  end

  # The same for an interrupt that waits for the running thread.
  #: () -> value
  def zr_poll_soon
    zr_poll_set()
    Machine.value(QNIL)
  end

  # The timer's tick, or a thread back from C without the GVL: the running
  # thread's turn may end at the next safe point. At a safe point for a
  # signal or a finalizer alone, the thread keeps its turn. If it did not, a
  # thread that sends signals faster than their commands run would leave the
  # main thread no time.
  #: () -> void
  def zr_turn_tick
    Machine.store64(Machine.static(:turn_tick, 8), 0, 1)
    zr_poll_set()
  end

  # Whether such a tick came since the last call.
  #: () -> value
  def zr_turn_ticked
    tick = Machine.static(:turn_tick, 8)
    if Machine.load64(tick, 0) != 0
      Machine.store64(tick, 0, 0)
      return Machine.value(QTRUE)
    end
    zr_bool(zr_gvl_stressed())
  end

  # Whether a second thread started. Until then, each task is alone, and
  # IO does not need to call the scheduler before a system call.
  #: () -> value
  def zr_threaded
    zr_bool(Machine.load64(Machine.static(:preempt_to, 8), 0) != 0)
  end

  #: () -> value
  def zr_preempt
    count = Machine.static(:preempt_count, 8)
    n = Machine.load64(count, 0) - 1
    Machine.store64(count, 0, n)
    if n > 0 && Machine.load64(zr_poll_slot(), 0) == 0
      return Machine.value(QNIL)
    end
    zr_preempt_expired()
  end

  # Runs a requested safe point. It resets the poll word and the count,
  # and raises NoMemoryError when memory is short (zr_memory_due). For a
  # task that is backstage the rest waits until it is back (backstage.rb).
  # Any other task runs the handlers of POSIX signals that arrived and the
  # postponed jobs that C triggered (postponed_jobs.rb). Then, if a second
  # thread set up preemption, it yields to the scheduler, which runs the
  # finalizers that a collection queued where a thread may switch: a
  # finalizer can wait for another thread. Else it runs them here.
  #: () -> value
  def zr_preempt_expired
    Machine.store64(zr_poll_slot(), 0, zr_gvl_stressed() ? 1 : 0)
    Machine.store64(Machine.static(:preempt_count, 8), 0, PREEMPT_TICKS)
    if zr_memory_due() == QUNDEF
      return Machine.value(QUNDEF)
    end
    t = zr_task()
    if Task[t].backstage != 0
      Task[t].backstage = BACKSTAGE_CALLED
      return Machine.value(QNIL)
    end
    # What runs here can rescue, which must not end the task's left error.
    left = Task[t].left_error
    r = zr_interrupts_run()
    Task[t].left_error = left
    r
  end

  #: () -> value
  def zr_interrupts_run
    if zr_trap_check() == QUNDEF || zr_postponed_run() == QUNDEF
      return Machine.value(QUNDEF)
    end
    mid = Machine.load64(Machine.static(:preempt_mid, 8), 0)
    mid == 0 ? zr_finalizers_due() : zr_preempt_send(mid)
  end

  # Runs the free functions and the finalizers that a collection queued,
  # if any.
  #: () -> value
  def zr_finalizers_due
    zr_data_frees_run()
    if WeakList[zr_finalizer_queue()].len > 0
      return zr_finalizers_run()
    end
    Machine.value(QNIL)
  end

  # Yields to the scheduler through the receiver that Thread set. It never
  # does this while this task is already in one of those sends, because
  # the scheduler runs its own compiled Ruby, with back edges.
  #: (word) -> value
  def zr_preempt_send(mid)
    busy = Machine.static(:preempt_busy, 8)
    t = Machine.word(zr_task())
    if Machine.load64(busy, 0) == t
      return Machine.value(QNIL)
    end
    Machine.store64(busy, 0, t)
    r = zr_core_send(Machine.value(Machine.load64(Machine.static(:preempt_to, 8), 0)), mid, 0, Machine.ptr(0))
    Machine.store64(busy, 0, 0)
    r
  end

  # Whether `v` responds to `mid`, as rb_check_funcall decides before a
  # conversion calls it. If the program defines respond_to? and it returns
  # false, the result is false. If a method exists, the result is true.
  # Otherwise, if the program defines respond_to_missing? and it returns
  # true, the result is true and method_missing handles the call. Returns
  # QUNDEF when a hook raised.
  #: (value, word) -> value
  def zr_check_funcall(v, mid)
    klass = zr_class_of(v)
    asks = zr_find_method(klass, Machine.id(:respond_to?))
    if asks != 0 && MEntry[asks].core == 0
      argv = Machine.slot(16)
      Machine.store64(argv, 0, Machine.word(v))
      Machine.store64(argv, 8, Machine.word(zr_sym(mid)))
      r = zr_core_send(zr_global(G_KERNEL), Machine.id(:respond_to_asked), 2, argv)
      return r if r == QUNDEF
      if r == QNIL || r == QFALSE
        return Machine.value(QFALSE)
      end
      # The program said yes: the call goes ahead, to method_missing if
      # no method answers, as check_funcall_respond_to lets it.
      return Machine.value(QTRUE)
    end
    if zr_find_method(klass, mid) != 0
      return Machine.value(QTRUE)
    end
    missing = zr_find_method(klass, Machine.id(:respond_to_missing?))
    if missing == 0 || MEntry[missing].core != 0
      return Machine.value(QFALSE)
    end
    argv = Machine.slot(16)
    Machine.store64(argv, 0, Machine.word(zr_sym(mid)))
    Machine.store64(argv, 8, QTRUE)
    r = zr_send(v, Machine.id(:respond_to_missing?), 2, argv)
    return r if r == QUNDEF
    zr_bool(r != QNIL && r != QFALSE)
  end

  # rb_check_funcall for an implicit conversion (`to_str`, `to_int`):
  # true with the result at `out`, false when `v` does not convert, or
  # undef for a raise. A program's respond_to? or method_missing answers,
  # as in ruby; a method_missing that raises NoMethodError converts nothing.
  #: (value, word, ptr) -> value
  def zr_convert_call(v, mid, out)
    klass = zr_class_of(v)
    found = zr_find_method(klass, mid) != 0
    asks = zr_find_method(klass, Machine.id(:respond_to?))
    if found && asks != 0 && MEntry[asks].core == 0
      responds = zr_check_funcall(v, mid)
      return responds if responds != QTRUE
    end
    unless found
      missing = zr_find_method(klass, Machine.id(:method_missing))
      # The core's own methods alone: nothing to ask, as before.
      if (asks == 0 || MEntry[asks].core != 0) && (missing == 0 || MEntry[missing].core != 0)
        return Machine.value(QFALSE)
      end
      responds = zr_check_funcall(v, mid)
      return responds if responds == QUNDEF
      if responds != QTRUE
        answers = zr_find_method(klass, Machine.id(:respond_to_missing?))
        if (answers != 0 && MEntry[answers].core == 0) || (asks != 0 && MEntry[asks].core == 0)
          return Machine.value(QFALSE)
        end
      end
      if missing == 0 || MEntry[missing].core != 0
        return Machine.value(QFALSE)
      end
    end
    r = zr_send(v, mid, 0, 0)
    if r == QUNDEF
      exc = zr_rescuable()
      if !found && exc != QUNDEF && zr_is_a(exc, zr_global(G_NO_METHOD_ERROR))
        Task[zr_task()].pending = Machine.value(QNIL)
        return Machine.value(QFALSE)
      end
      return r
    end
    Machine.store64(out, 0, Machine.word(r))
    Machine.value(QTRUE)
  end

  # rb_check_funcall with no arguments: the result of `name`, or nil when
  # `v` does not respond to it. As in ruby, a method_missing of the
  # program answers when respond_to_missing? and respond_to? are the
  # core's, and a NoMethodError from it means that `v` does not respond
  # (check_funcall_missing). Works on a BasicObject, which has neither
  # respond_to? nor is_a?. Returns QUNDEF when a call raised.
  #: (value, value) -> value
  def zr_check_call(v, name)
    mid = zr_sym2id(name)
    responds = zr_check_funcall(v, mid)
    return responds if responds == QUNDEF
    klass = zr_class_of(v)
    missing = zr_find_method(klass, Machine.id(:method_missing))
    if responds == QTRUE
      # check_funcall_missing: with no method and the core's
      # method_missing, the call does not happen.
      if zr_find_method(klass, mid) == 0 && (missing == 0 || MEntry[missing].core != 0)
        return Machine.value(QNIL)
      end
      return zr_send(v, mid, 0, 0)
    end
    if missing == 0 || MEntry[missing].core != 0
      return Machine.value(QNIL)
    end
    answers = zr_find_method(klass, Machine.id(:respond_to_missing?))
    asks = zr_find_method(klass, Machine.id(:respond_to?))
    if (answers != 0 && MEntry[answers].core == 0) || (asks != 0 && MEntry[asks].core == 0)
      return Machine.value(QNIL)
    end
    r = zr_send(v, mid, 0, 0)
    if r == QUNDEF
      exc = zr_rescuable()
      if exc != QUNDEF && zr_is_a(exc, zr_global(G_NO_METHOD_ERROR))
        Task[zr_task()].pending = Machine.value(QNIL)
        return Machine.value(QNIL)
      end
    end
    r
  end
end
