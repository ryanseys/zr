# `$~` and `$_`: the last match and the last line read. They are in the
# frame record of a method, as in CRuby. `Frame.svars` is nil, or the match,
# or an Array of the two (zr_svars).

module Zr::Kern
  # The kinds of frame that are written inside another scope: a block, a
  # block of the core library, and an eval.
  INNER_KINDS = (1 << KIND_BLOCK) | (1 << KIND_HIDDEN) | (1 << KIND_EVAL)

  # The frame of a scope is near a block's frame when at most this many bytes
  # of the stack are between them: few frames, which each match of the block
  # can walk over again (zr_backref_home_from).
  BACKREF_NEAR = 4096

  # Whether the scope `meta` is written inside another one.
  #: (ptr) -> bool
  def zr_inner_scope_p(meta)
    kinds = INNER_KINDS >> FrameMeta[meta].kind
    (kinds & 1) != 0
  end

  # Returns the frame record whose `$~` the running code sees. A block
  # uses the one of the scope that it is written in (a block of the core
  # library too), an eval the one of its Binding or of the code that called
  # it, and a core method the one of its caller, unless it matches for its
  # own work (`owns_backref`): then the match stays in its own record and
  # the program's `$~` is left alone, as a C function's matches leave it.
  #: () -> ptr
  def zr_backref_home
    zr_backref_home_from(Task[zr_task()].top)
  end

  # The same, for code that runs in the frame `rec`. A block's frame keeps
  # the pair of its scope once it has found it, so the next access has it
  # at hand, and so has the next call of a block that calls itself
  # (zr_backref_around). A scope that is far away gets a pair for that.
  #: (ptr) -> ptr
  def zr_backref_home_from(rec)
    block = Machine.ptr(0)
    while rec != 0 && Frame[rec].svars == QNIL
      meta = Frame[rec].meta
      if meta == 0
        break
      end
      if zr_inner_scope_p(meta) && FrameMeta[meta].parent != 0
        up = zr_backref_around(rec)
        if up == rec
          break
        end
        if block == 0
          block = rec
        end
        rec = up
      elsif FrameMeta[meta].file_len != 0 || FrameMeta[meta].owns_backref != 0
        break
      else
        rec = Frame[rec].prev
      end
    end
    if block != 0 && rec != 0
      if zr_cell_p(Frame[rec].svars, T_ARRAY) || Machine.word(rec) - Machine.word(block) > BACKREF_NEAR
        Frame[block].svars = zr_svars(rec)
      end
    end
    rec
  end

  # One step from the frame `rec` of a block or an eval to the scope whose
  # `$~` it uses: the frame of the code that it is written in. It is `rec`
  # itself when that has the pair now, or when there is no frame and no
  # pair of the scope to share: then the `$~` is the call's own.
  #: (ptr) -> ptr
  def zr_backref_around(rec)
    meta = Frame[rec].meta
    up = Frame[rec].prev
    if FrameMeta[meta].kind == KIND_EVAL
      # The frame that runs the code has the pair of its Binding
      # (zr_binding_run), if it runs in one.
      if up != 0 && zr_cell_p(Frame[up].svars, T_ARRAY) && Frame[up].meta != 0 && FrameMeta[Frame[up].meta].file_len == 0
        Frame[rec].svars = Frame[up].svars
        return rec
      end
      return zr_backref_nearest(rec)
    end
    if Frame[rec].entry == 0
      # A block that a site runs inline has no Proc: its frame is above
      # the iterator's, which is above the site's (zr_iter_enter). The
      # body of a define_method method has none either.
      return FrameMeta[meta].twin == 0 ? Frame[up].prev : zr_backref_nearest(rec)
    end
    p = Machine.value(Frame[rec].entry)
    if (RBasic[p].flags & FL_PROC_SVARS) != 0
      Frame[rec].svars = zr_stack_svars(RProc[p].svars)
      return rec
    end
    if (RBasic[p].flags & FL_ISOLATED) != 0
      return rec
    end
    while up != 0
      if up == RProc[p].home && Frame[up].serial == RProc[p].serial
        return up
      end
      if up == RProc[p].ret_home && Frame[up].serial == RProc[p].ret_serial
        return up
      end
      if Frame[up].svars != QNIL && zr_backref_shared_p(up, p)
        return up
      end
      up = Frame[up].prev
    end
    rec
  end

  # Whether the frame `rec`, which has a `$~`, is one of a block that is in
  # the same scope as the block `p`: a `return` in both leaves the same
  # frame.
  #: (ptr, value) -> bool
  def zr_backref_shared_p(rec, p)
    if !zr_block_frame_p(rec) || Frame[rec].entry == 0 || RProc[p].ret_serial == 0
      return false
    end
    q = Machine.value(Frame[rec].entry)
    (RBasic[q].flags & FL_ISOLATED) == 0 && RProc[q].ret_home == RProc[p].ret_home && RProc[q].ret_serial == RProc[p].ret_serial
  end

  # The nearest frame of the scope around the block or the eval that runs in
  # `rec`, or of a scope further out when that one has returned, or `rec`.
  #: (ptr) -> ptr
  def zr_backref_nearest(rec)
    meta = Frame[rec].meta
    while zr_inner_scope_p(meta)
      meta = FrameMeta[meta].parent
      if meta == 0
        return rec
      end
      up = Frame[rec].prev
      while up != 0 && Frame[up].meta != meta
        up = Frame[up].prev
      end
      if up != 0
        return up
      end
    end
    rec
  end

  # The def, class body or file that the block or eval scope `meta` is in.
  #: (ptr) -> ptr
  def zr_backref_scope_meta(meta)
    while meta != 0 && zr_inner_scope_p(meta)
      meta = FrameMeta[meta].parent
    end
    meta
  end

  # The `$~` and `$_` of the scope that called the core method that runs
  # now, as CRuby's ifunc keeps them in `svar_lep` when the method makes
  # its block. A block of the core library can run after its method
  # returned (an `each` that keeps the block calls it later). Then its
  # matches still set `$~` of that scope, through the pair this returns.
  #: () -> value
  def zr_backref_scope_m
    zr_scope_svars(Task[zr_task()].top)
  end

  # A match that a core block made sets the `$~` of the scope that
  # zr_backref_scope_m gave, as well as its own.
  #: (value) -> value
  def zr_backref_forward_m(svars)
    if svars != QNIL
      zr_ary_store(zr_stack_svars(svars), 0, zr_backref_get())
    end
    Machine.value(QNIL)
  end

  # The pair of the `$~` and `$_` of the scope that the code in the frame
  # `rec` is written in, for a Proc, a Binding or a core block that uses
  # them later, maybe on another stack (zr_stack_svars).
  #: (ptr) -> value
  def zr_scope_svars(rec)
    home = zr_backref_home_from(rec)
    pair = home == 0 ? zr_svars_new(Machine.value(QNIL)) : zr_svars(home)
    t = zr_task()
    pair == Task[t].root_svars ? Task[t].root_from : pair
  end

  # The pair that the stack which runs now uses for a scope whose own is
  # `pair`. The stack of a Thread or a Fiber has another one for the scope
  # of the block that it started with (rb_fiber_start sets ec->root_lep to
  # its lep, so its svars are in ec->root_svar).
  #: (value) -> value
  def zr_stack_svars(pair)
    t = zr_task()
    if pair != Task[t].root_from
      return pair
    end
    if Task[t].root_svars == QNIL
      Task[t].root_svars = zr_svars_new(Machine.value(QNIL))
    end
    Task[t].root_svars
  end

  # Whether the frame `rec` with `serial` is on a stack that waits for
  # this one: this task's, the stack of each fiber that resumed this
  # fiber, or the main task's. Their records stay mapped while they wait.
  #: (ptr, word) -> bool
  def zr_frame_live_near(rec, serial)
    if zr_frame_live(rec, serial)
      return true
    end
    fiber = RFiber[zr_fiber_current()].prev
    while !zr_special_p(fiber)
      if zr_frame_on_stack(Task[RFiber[fiber].task].top, rec, serial)
        return true
      end
      fiber = RFiber[fiber].prev
    end
    zr_frame_on_stack(Task[Machine.static(:task, Task.size)].top, rec, serial)
  end

  #: (ptr, ptr, word) -> bool
  def zr_frame_on_stack(top, rec, serial)
    while top != 0
      if top == rec
        return Frame[top].serial == serial
      end
      top = Frame[top].prev
    end
    false
  end

  # The pair of the `$~` and `$_` of the frame, an Array that is made now if
  # there is none. From here on a Proc, a Binding or a walked eval can keep
  # it after the frame has returned.
  #: (ptr) -> value
  def zr_svars(home)
    m = Frame[home].svars
    if zr_cell_p(m, T_ARRAY)
      return m
    end
    if m != QNIL
      RBasic[m].flags = RBasic[m].flags & FL_MATCH_LOOSE_CLEAR
    end
    pair = zr_svars_new(m)
    Frame[home].svars = pair
    pair
  end

  # A pair with the `$~` `m` and a `$_` of nil.
  #: (value) -> value
  def zr_svars_new(m)
    pair = zr_ary_hidden_new(2)
    zr_ary_push(pair, m)
    zr_ary_push(pair, Machine.value(QNIL))
    pair
  end

  # `$~` of the frame `home` (0 for no frame) as it is: a spare match can be
  # empty, which is a `$~` of nil.
  #: (ptr) -> value
  def zr_backref_at(home)
    if home == 0
      return Machine.value(QNIL)
    end
    cell = Frame[home].svars
    zr_cell_p(cell, T_ARRAY) ? zr_ary_at(cell, 0) : cell
  end

  # Whether the next match can write `n` groups over `m`: only a `$~` has it,
  # and its cell has room for them.
  #: (value, word) -> bool
  def zr_match_spare_p(m, n)
    !zr_special_p(m) && (RBasic[m].flags & (T_MASK | FL_MATCH_SPARE)) == (T_MATCH | FL_MATCH_SPARE) && n <= Machine.sword(RMatch[m].room)
  end

  # A spare match for `n` groups that is `$~` of the frame `home`.
  #: (ptr, word) -> value
  def zr_backref_spare(home, n)
    m = zr_backref_at(home)
    if zr_match_spare_p(m, n)
      return m
    end
    if home != 0 && Frame[home].svars == QNIL
      m = zr_backref_left()
      if zr_match_spare_p(m, n)
        Frame[home].svars = m
        Task[zr_task()].match_home = home
        return m
      end
    end
    m = zr_match_alloc(zr_global(G_MATCH_DATA), n)
    if home != 0
      zr_backref_seat(home, m)
    end
    m
  end

  # Puts the new match `m`, which nothing else has, into `$~` of the frame
  # `home`.
  #: (ptr, value) -> void
  def zr_backref_seat(home, m)
    cell = Frame[home].svars
    if zr_cell_p(cell, T_ARRAY)
      RBasic[m].flags = RBasic[m].flags | FL_MATCH_SPARE
      zr_ary_store(cell, 0, m)
      return
    end
    RBasic[m].flags = RBasic[m].flags | FL_MATCH_SPARE | FL_MATCH_LOOSE
    Frame[home].svars = m
    t = zr_task()
    Task[t].match = m
    Task[t].match_home = home
  end

  # The match that the last seated frame of this task left in its record, if
  # that frame has returned, or nil. So a method that matches once, called
  # again and again, uses one cell.
  #
  # The stack grows down, so the walk ends at the first frame of a program's
  # own code above that frame. Only the frames of a loop that the compiler put
  # into its method can be above the method's.
  #: () -> value
  def zr_backref_left
    t = zr_task()
    m = Task[t].match
    if m == QNIL || (RBasic[m].flags & FL_MATCH_LOOSE) == 0
      return Machine.value(QNIL)
    end
    home = Task[t].match_home
    rec = Task[t].top
    while rec != 0
      if rec == home
        return Frame[rec].svars == m ? Machine.value(QNIL) : m
      end
      meta = Frame[rec].meta
      if rec > home && meta != 0 && FrameMeta[meta].file_len != 0 && !zr_inner_scope_p(meta)
        return m
      end
      rec = Frame[rec].prev
    end
    m
  end

  # How `$~` keeps the text of a match: as rb_str_new_frozen makes it, or a
  # String of class String as a String pattern gives
  # (rb_str_new_frozen_String), or one that is never the text itself, as
  # `sub` gives, which searches a duplicate.
  TEXT_KEPT = 0
  TEXT_STRING = 1
  TEXT_NEW = 2

  # The match of `re` (nil for a String pattern) in `text` with the `n`
  # groups that the matcher left at `region`. It is `$~` of the frame `home`
  # from now on, and spare if there is such a frame.
  #: (ptr, value, value, ptr, word, word) -> value
  def zr_backref_put(home, re, text, region, n, how)
    m = zr_backref_spare(home, n)
    RMatch[m].text = zr_backref_text(m, text, how)
    RMatch[m].regexp = re
    zr_match_put(m, region, n, RString[text].len)
    m
  end

  # The frozen String that the spare match `m` keeps of `text`. A short text
  # is copied, over the copy that the last match left there if it fits.
  #: (value, value, word) -> value
  def zr_backref_text(m, text, how)
    klass = how == TEXT_KEPT ? zr_str_class(text) : zr_global(G_STRING)
    len = RString[text].len
    if len > STR_EMBED_MOST
      RBasic[m].flags = RBasic[m].flags & FL_MATCH_COPY_CLEAR
      return zr_str_root(text, klass)
    end
    if (RBasic[text].flags & FL_FREEZE) != 0 && how != TEXT_NEW && zr_str_class(text) == klass
      RBasic[m].flags = RBasic[m].flags & FL_MATCH_COPY_CLEAR
      return text
    end
    copy = RMatch[m].text
    if (RBasic[m].flags & FL_MATCH_COPY) == 0 || RString[copy].capa < len || RBasic[copy].klass != klass
      copy = zr_str_room(len)
      RBasic[copy].klass = klass
      RBasic[copy].flags = RBasic[copy].flags | FL_FREEZE
      RBasic[m].flags = RBasic[m].flags | FL_MATCH_COPY
    end
    zr_copy_bytes(RString[copy].ptr, RString[text].ptr, len)
    Machine.store8(RString[copy].ptr + len, 0, Machine.i8(0))
    RString[copy].len = len
    zr_str_exact_copy(copy, text)
  end

  # A search found nothing, so `$~` of the frame `home` is nil from now on. A
  # spare match stays where it is, empty, for the next search.
  #: (ptr) -> void
  def zr_backref_clear(home)
    m = zr_backref_at(home)
    if m == QNIL
      return
    end
    if zr_match_spare_p(m, 0)
      zr_match_empty(m)
    elsif Frame[home].svars == m
      Frame[home].svars = Machine.value(QNIL)
    else
      zr_ary_store(Frame[home].svars, 0, Machine.value(QNIL))
    end
  end

  # Takes the match out of the cell `m`. A copied text stays as its room.
  #: (value) -> void
  def zr_match_empty(m)
    RMatch[m].count = Machine.i32(0)
    RMatch[m].regexp = Machine.value(QNIL)
    if (RBasic[m].flags & FL_MATCH_COPY) == 0
      RMatch[m].text = Machine.value(QNIL)
    end
  end

  # `$~ = v` of the core's own code. `v` is nil, or a MatchData that a
  # program can have too.
  #: (value) -> value
  def zr_backref_set(v)
    zr_backref_store(zr_backref_home(), v)
    v
  end

  # The same for the frame `home`, or none if that is 0.
  #: (ptr, value) -> void
  def zr_backref_store(home, v)
    if home != 0
      if zr_cell_p(Frame[home].svars, T_ARRAY) || (v != QNIL && !zr_cell_p(v, T_MATCH))
        zr_ary_store(zr_svars(home), 0, v)
      else
        Frame[home].svars = v
      end
    end
  end

  # `$~ = v` from a program: `v` must be a MatchData or nil, as the hook
  # of Kernel checks.
  #: (value) -> value
  def zr_backref_assign(v)
    argv = Machine.slot(24)
    Machine.store64(argv, 0, Machine.word(zr_sym(Machine.id(:$~))))
    Machine.store64(argv, 8, Machine.word(zr_sym(Machine.id(:$~))))
    Machine.store64(argv, 16, Machine.word(v))
    if zr_core_send(zr_global(G_KERNEL), Machine.id(:hooked_global), 3, argv) == QUNDEF
      return Machine.value(QUNDEF)
    end
    zr_backref_set(v)
  end

  # `$~` for a program, or for whatever keeps it: a match that no later one
  # writes over, or nil.
  #: () -> value
  def zr_backref_get
    zr_backref_given(zr_backref_at(zr_backref_home()))
  end

  # The same for the word `m` of a frame or of its Array.
  #: (value) -> value
  def zr_backref_given(m)
    if !zr_match_spare_p(m, 0)
      return m
    end
    zr_match_count(m) == 0 ? Machine.value(QNIL) : zr_match_keep(m)
  end

  # `$1`, `$&`, `$+`, `` $` `` and `$'` read the groups of `$~` and leave a
  # spare match to the next search.

  #: (word) -> value
  def zr_backref_nth(n)
    m = zr_backref_read(zr_backref_at(zr_backref_home()))
    zr_special_p(m) ? m : zr_match_nth(m, n)
  end

  #: () -> value
  def zr_backref_last
    m = zr_backref_read(zr_backref_at(zr_backref_home()))
    zr_special_p(m) ? m : zr_match_last(m)
  end

  #: () -> value
  def zr_backref_pre
    m = zr_backref_read(zr_backref_at(zr_backref_home()))
    zr_special_p(m) ? m : zr_match_pre(m)
  end

  #: () -> value
  def zr_backref_post
    m = zr_backref_read(zr_backref_at(zr_backref_home()))
    zr_special_p(m) ? m : zr_match_post(m)
  end

  # Regexp.last_match(index): the group with that number or name.
  #: (value) -> value
  def zr_backref_aref_m(index)
    m = zr_backref_read(zr_backref_at(zr_backref_home()))
    return m if zr_special_p(m)
    i = zr_match_index(m, index, false)
    i == MATCH_NO_INDEX ? Machine.value(QUNDEF) : zr_match_nth(m, i)
  end

  # The match that the word `m` of a frame or of its Array has, or nil. A
  # MatchData that `allocate` made has none to read, which is an error.
  #: (value) -> value
  def zr_backref_read(m)
    if m == QNIL || zr_match_count(m) > 0
      return m
    end
    zr_match_spare_p(m, 0) ? Machine.value(QNIL) : zr_match_uninitialized()
  end

  # `$_`, the last line read, is next to `$~`.
  #: (value) -> value
  def zr_lastline_set(v)
    home = zr_backref_home()
    if home != 0
      zr_ary_store(zr_svars(home), 1, v)
    end
    v
  end

  #: () -> value
  def zr_lastline_get
    home = zr_backref_home()
    if home == 0 || !zr_cell_p(Frame[home].svars, T_ARRAY)
      return Machine.value(QNIL)
    end
    zr_ary_at(Frame[home].svars, 1)
  end
end
