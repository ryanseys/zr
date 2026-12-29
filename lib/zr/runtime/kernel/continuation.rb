# Continuations. `callcc` saves the machine stack from its current
# position to the top of the fiber's stack, with the machine context and
# the task. A call runs on a separate side stack. It puts all of them
# back at the same addresses and resumes where the capture switched
# away. No object moves in the heap, so the references in the copy stay
# correct. An Array in the Continuation, its `roots`, keeps the Values of
# the saved frames alive.
#
# Not all that the frames use is on the stack. When they end, the lists of
# the task (its guards, the tags of its catches, its spread stack) and the
# bytes that a `Buf` grew into change or go away. Thus the capture copies
# them too, and a call puts them back.

module Zr::Kern
  # `low` and `high` are the limits of the saved stack, and `bytes`
  # contains its bytes, with space for `room`. `ctx` is the context that
  # the capture switched away from. `task` is a copy of the task at that
  # time, whose `guards` and `catches` are copies of the lists, and
  # `kroots` is the kernel's root list at that time. `spread` and `bufs`
  # are the rows of zr_cont_spread_save and zr_cont_bufs_save. `resumed` is
  # 1 after a call comes back through the capture.
  class ContState < Layout
    attr_accessor :low #: word
    attr_accessor :high #: word
    attr_accessor :bytes #: ptr
    attr_accessor :room #: word
    attr_accessor :ctx #: ptr
    attr_accessor :task #: ptr
    attr_accessor :kroots #: ptr
    attr_accessor :spread #: value
    attr_accessor :bufs #: ptr
    attr_accessor :resumed #: word
  end

  # The most that the stack grows between a slot of zr_cont_capture and the
  # switch that it calls.
  CONT_FRAME_BYTES = 8192
  CONT_SIDE_BYTES = 1048576
  CONT_CAPTURE = 1
  CONT_RESTORE = 2

  #: () -> ptr
  def zr_cont_side_ctx
    Machine.static(:cont_side_ctx, CONTEXT_BYTES)
  end

  # The work on the side stack. `cont_op` identifies the state, and
  # `cont_mode` identifies the job: copy the stack out, or copy it back.
  # Then it switches back to the capture's context.
  #: () -> void
  def zr_cont_side
    while true
      s = Machine.ptr(Machine.load64(Machine.static(:cont_op, 8), 0))
      if Machine.load64(Machine.static(:cont_mode, 8), 0) == CONT_CAPTURE
        low = zr_arch_context_sp(ContState[s].ctx)
        size = ContState[s].high - low
        if size > ContState[s].room
          zr_bug(Machine.bytes("[BUG] callcc has no room for the stack\n"), 39)
        end
        zr_memcpy(ContState[s].bytes, Machine.ptr(low), size)
        ContState[s].low = low
      else
        zr_memcpy(Machine.ptr(ContState[s].low), ContState[s].bytes, ContState[s].high - ContState[s].low)
        zr_cont_bufs_put(ContState[s].bufs)
      end
      zr_switch(zr_cont_side_ctx(), ContState[s].ctx)
    end
  end

  # The top of the current fiber's stack, or 0 if the host does not give
  # access to it.
  #: () -> word
  def zr_cont_stack_high
    f = zr_fiber_current()
    if RFiber[f].stack != 0
      return Machine.word(RFiber[f].stack) + FIBER_STACK_BYTES
    end
    zr_os_stack_high()
  end

  # A block of `n` bytes that lives as long as `roots`: it is in a String,
  # which the program does not see.
  #: (value, word) -> ptr
  def zr_cont_block(roots, n)
    s = zr_alloc(T_STRING, zr_global(G_STRING), zr_str_cell_bytes(n))
    zr_str_buf_new(s, n)
    RString[s].len = 0
    RBasic[s].flags = RBasic[s].flags | FL_CONCEALED
    zr_ary_push(roots, s)
    RString[s].ptr
  end

  # A copy of the task's list `list`, or nil for none, which the program
  # does not see either.
  #: (value) -> value
  def zr_cont_list(list)
    if list == QNIL
      return list
    end
    copy = zr_ary_of(RArray[list].len, RArray[list].ptr)
    RBasic[copy].flags = RBasic[copy].flags | FL_CONCEALED
    copy
  end

  # The Arrays of the spread stack that calls hold now, in rows of four:
  # the Array, a copy of its elements, and the address and the room of its
  # buffer. A saved frame can have that address, for the arguments of its
  # call. So from now on nothing else changes such an Array
  # (FL_ARY_KEPT), but for a call that has not all its arguments yet.
  #: () -> value
  def zr_cont_spread_save
    t = zr_task()
    n = Task[t].spread_top
    rows = zr_ary_new(n * 4)
    RBasic[rows].flags = RBasic[rows].flags | FL_CONCEALED
    i = 0
    while i < n
      a = zr_ary_at(Task[t].spread, i)
      RBasic[a].flags = RBasic[a].flags | FL_ARY_KEPT
      zr_ary_push(rows, a)
      zr_ary_push(rows, zr_cont_list(a))
      zr_ary_push(rows, zr_fix(Machine.word(RArray[a].ptr)))
      zr_ary_push(rows, zr_fix(RArray[a].capa))
      i += 1
    end
    rows
  end

  # Puts the elements back into the Arrays of `rows`, and returns a new
  # spread stack of them. An Array that got a new buffer since then loses
  # it: another continuation can have its address.
  #: (value) -> value
  def zr_cont_spread_put(rows)
    n = RArray[rows].len / 4
    list = zr_ary_new(n + 4)
    RBasic[list].flags = RBasic[list].flags | FL_CONCEALED
    i = 0
    while i < n
      a = zr_ary_at(rows, i * 4)
      copy = zr_ary_at(rows, (i * 4) + 1)
      ptr = Machine.ptr(zr_fix2long(zr_ary_at(rows, (i * 4) + 2)))
      zr_copy_words(ptr, RArray[copy].ptr, RArray[copy].len)
      RArray[a].ptr = ptr
      RArray[a].base = ptr
      RArray[a].len = RArray[copy].len
      RArray[a].capa = zr_fix2long(zr_ary_at(rows, (i * 4) + 3))
      embedded = Machine.word(ptr) == Machine.word(a) + RArray.size
      RBasic[a].flags = embedded ? RBasic[a].flags | FL_EMBED : RBasic[a].flags & FL_EMBED_CLEAR
      zr_write_barrier_all(a)
      zr_ary_push(list, a)
      i += 1
    end
    list
  end

  # Copies the bytes of each Buf between `low` and `high` that grew out of
  # its own tail. The block has their number, then for each one its
  # address, its length, its capacity and its bytes.
  #: (value, word, word) -> ptr
  def zr_cont_bufs_save(roots, low, high)
    n = WeakList[zr_grown_bufs()].len
    size = 8
    i = 0
    while i < n
      if zr_cont_buf_p(i, low, high)
        size += 24 + zr_cont_buf_bytes(i)
      end
      i += 3
    end
    block = zr_cont_block(roots, size)
    # The allocation can end the stack of a dead fiber, with its rows.
    n = WeakList[zr_grown_bufs()].len
    count = 0
    at = block + 8
    i = 0
    while i < n
      if zr_cont_buf_p(i, low, high)
        b = Machine.ptr(Machine.load64(zr_grown_row_at(i), 0))
        Machine.store64(at, 0, Machine.word(b))
        Machine.store64(at, 8, Buf[b].len)
        Machine.store64(at, 16, Buf[b].capa)
        zr_memcpy(at + 24, Buf[b].ptr, Buf[b].len)
        at += 24 + zr_cont_buf_bytes(i)
        count += 1
      end
      i += 3
    end
    Machine.store64(block, 0, count)
    block
  end

  # Whether the row at `i` (zr_grown_bufs) is of a Buf between `low` and
  # `high` that still has the bytes of the row.
  #: (word, word, word) -> bool
  def zr_cont_buf_p(i, low, high)
    row = zr_grown_row_at(i)
    b = Machine.load64(row, 0)
    if b < low || b >= high || Buf[Machine.ptr(b)].ptr != Machine.ptr(Machine.load64(row, 8))
      return false
    end
    Buf[Machine.ptr(b)].len >= 0 && Buf[Machine.ptr(b)].len <= Machine.load64(row, 16)
  end

  # The length of the Buf of row `i`, in whole words.
  #: (word) -> word
  def zr_cont_buf_bytes(i)
    (Buf[Machine.ptr(Machine.load64(zr_grown_row_at(i), 0))].len + 7) & (0 - 8)
  end

  # Gives the Bufs of a stack that is back in its place bytes of their own
  # again.
  #: (ptr) -> void
  def zr_cont_bufs_put(block)
    n = Machine.load64(block, 0)
    at = block + 8
    while n > 0
      b = Machine.ptr(Machine.load64(at, 0))
      len = Machine.load64(at, 8)
      capa = Machine.load64(at, 16)
      p = zr_xmalloc(capa)
      zr_memcpy(p, at + 24, len)
      Buf[b].len = len
      zr_buf_grown(b, p, capa)
      at += 24 + ((len + 7) & (0 - 8))
      n -= 1
    end
  end

  # Adds `v` to `roots`, where the collector reads it while the
  # continuation is alive. A Proc or an Env on the machine stack is not in
  # an arena, and the saved stack restores its bytes. But its frame can
  # return before the continuation is called. Then that stack memory
  # contains other bytes, and a pointer in `roots` would make the
  # collector read them as a cell. Thus zr adds only the objects that such
  # a cell refers to. The frame loop adds the Values in an Env's slots,
  # because they belong to the frame record.
  #: (value, value) -> void
  def zr_cont_root(roots, v)
    if zr_special_p(v) || (RBasic[v].flags & FL_STACK) == 0
      zr_ary_push(roots, v)
    elsif (RBasic[v].flags & T_MASK) == T_PROC
      zr_cont_root(roots, RProc[v].env)
      zr_cont_root(roots, RProc[v].self)
      zr_cont_root(roots, RProc[v].cref)
      zr_cont_root(roots, RProc[v].blk)
      zr_cont_root(roots, zr_proc_svars(v))
    else
      zr_cont_root(roots, REnv[v].parent)
      zr_cont_root(roots, REnv[v].cell)
    end
  end

  # `$~` and `$_` of the frame `rec`. The frame can come back to life after
  # the next searches, so none of them writes over its match.
  #: (ptr) -> value
  def zr_cont_svars(rec)
    m = zr_backref_at(rec)
    if zr_cell_p(m, T_MATCH)
      zr_match_found_p(m)
    end
    Frame[rec].svars
  end

  # Adds each Value in the frames and in the kernel's roots to `roots`.
  #
  # The locals of the program's scopes move to the heap here, so a call of
  # the continuation finds the values that they have then, as in CRuby
  # (rb_vm_stack_to_heap). A core method's locals stay on the stack, and a
  # call puts back the ones of the capture, as it does with the locals of
  # CRuby's C.
  #: (value) -> void
  def zr_cont_roots(roots)
    # @type var i: word
    t = zr_task()
    rec = Task[t].top
    while rec != 0
      meta = Frame[rec].meta
      if meta != 0 && FrameMeta[meta].file_len != 0
        zr_frame_env(rec)
      end
      zr_cont_root(roots, Frame[rec].self)
      zr_cont_root(roots, Frame[rec].cref)
      zr_cont_root(roots, Frame[rec].blk)
      zr_cont_root(roots, zr_cont_svars(rec))
      # A block's frame keeps there the block that its call received.
      zr_cont_root(roots, Frame[rec].defined)
      # A frame record's Env image is on the stack, not in a cell. Its
      # slots belong to the frame record, so this loop adds them here.
      live = Frame[rec].live
      i = zr_live_slot(live, 0)
      while i >= 0
        zr_cont_root(roots, Machine.value(Machine.load64(rec + Frame.size + (i * 8), 0)))
        i = zr_live_slot(live, i + 1)
      end
      rec = Frame[rec].prev
    end
    frame = Machine.ptr(Machine.load64(zr_kroots(), 0))
    while frame != 0
      live = Machine.load64(frame, 8)
      i = zr_live_slot(live, 0)
      while i >= 0
        zr_cont_root(roots, Machine.value(Machine.load64(frame + 16 + (i * 8), 0)))
        i = zr_live_slot(live, i + 1)
      end
      frame = Machine.ptr(Machine.load64(frame, 0))
    end
    zr_cont_root(roots, Task[t].pending)
    zr_cont_root(roots, Task[t].errinfo)
    zr_cont_root(roots, Task[t].throw_tag)
    zr_cont_root(roots, Task[t].found)
    zr_cont_root(roots, Task[t].refine)
    zr_cont_root(roots, Task[t].root_env)
    zr_cont_root(roots, Task[t].root_from)
    zr_cont_root(roots, Task[t].root_svars)
    zr_cont_root(roots, Task[t].flip_flops)
    zr_cont_root(roots, Task[t].parked)
    zr_cont_root(roots, Task[t].c_unwind)
    # C's frames hold Values that no record lists (zr_mark_task).
    c = Task[t].cframe
    while c != 0
      at = CFrame[c].lo
      while at < CFrame[c].hi
        w = Machine.load64(at, 0)
        if zr_live_cell_p(w)
          zr_cont_root(roots, Machine.value(w))
        end
        at += 8
      end
      c = CFrame[c].prev
    end
  end

  # Captures the `callcc` state into `cont`. Returns false the first time,
  # and true each time a call comes back through the capture.
  #: (value) -> value
  def zr_cont_capture(cont)
    high = zr_cont_stack_high()
    if high == 0
      return zr_unimplemented(zr_str_new(Machine.bytes("callcc where the stack is out of reach"), 38))
    end
    side = Machine.static(:cont_side_ready, 8)
    if Machine.load64(side, 0) == 0
      stack = zr_os_stack_map(CONT_SIDE_BYTES)
      if stack == 0
        return zr_fiber_stack_error(zr_errno())
      end
      zr_arch_context_start(zr_cont_side_ctx(), Machine.addr(:zr_cont_side), Machine.word(stack) + CONT_SIDE_BYTES)
      Machine.store64(side, 0, 1)
    end
    roots = zr_ary_new(64)
    RBasic[roots].flags = RBasic[roots].flags | FL_CONCEALED
    zr_hidden_set(cont, zr_sym(Machine.id(:__roots__)), roots)
    zr_hidden_set(cont, zr_sym(Machine.id(:__fiber__)), zr_fiber_current())
    zr_cont_roots(roots)
    t = zr_task()
    guards = zr_cont_list(Task[t].guards)
    zr_ary_push(roots, guards)
    catches = zr_cont_list(Task[t].catches)
    zr_ary_push(roots, catches)
    spread = zr_cont_spread_save()
    zr_ary_push(roots, spread)
    low = Machine.word(Machine.slot(8)) - CONT_FRAME_BYTES
    # One block for the context, the state, the task and the stack.
    ctx = zr_cont_block(roots, CONTEXT_BYTES + ContState.size + Task.size + (high - low))
    s = ctx + CONTEXT_BYTES
    ContState[s].ctx = ctx
    ContState[s].task = s + ContState.size
    ContState[s].bytes = ContState[s].task + Task.size
    ContState[s].room = high - low
    ContState[s].high = high
    ContState[s].spread = spread
    ContState[s].bufs = zr_cont_bufs_save(roots, low, high)
    ContState[s].kroots = Machine.ptr(Machine.load64(zr_kroots(), 0))
    ContState[s].resumed = 0
    zr_hidden_set(cont, zr_sym(Machine.id(:__state__)), zr_fix(Machine.word(s)))
    # The match that a frame left is no part of the capture (zr_backref_left).
    Task[t].match = Machine.value(QNIL)
    zr_memcpy(ContState[s].task, t, Task.size)
    Task[ContState[s].task].guards = guards
    Task[ContState[s].task].catches = catches
    Machine.store64(Machine.static(:cont_op, 8), 0, Machine.word(s))
    Machine.store64(Machine.static(:cont_mode, 8), 0, CONT_CAPTURE)
    zr_switch(ContState[s].ctx, zr_cont_side_ctx())
    zr_bool(ContState[s].resumed != 0)
  end

  # Calls `cont`. It restores the task, the kernel's roots and the stack
  # as the capture saved them. Then it resumes the capture's context, so
  # this function does not return. The frames that run now end here.
  #: (value) -> value
  def zr_cont_resume(cont)
    s = Machine.ptr(zr_fix2long(zr_hidden_get(cont, zr_sym(Machine.id(:__state__)))))
    ContState[s].resumed = 1
    guards = zr_cont_list(Task[ContState[s].task].guards)
    counts = zr_guard_counts(guards)
    catches = zr_cont_list(Task[ContState[s].task].catches)
    spread = zr_cont_spread_put(ContState[s].spread)
    t = zr_task()
    recursive = Task[t].recursive
    zr_grown_bufs_drop(Machine.word(Task[t].stack_low) - STACK_MARGIN, ContState[s].high)
    zr_memcpy(t, ContState[s].task, Task.size)
    Task[t].guards = guards
    Task[t].guard_counts = counts
    Task[t].catches = catches
    Task[t].spread = spread
    # The fiber keeps this one, and not the frames.
    Task[t].recursive = recursive
    Task[t].stack_limit = Task[t].stack_low
    # A collection since then can have freed what these had at that time.
    Task[t].backtrace = Machine.value(QNIL)
    Task[t].askers = Machine.value(QNIL)
    Machine.store64(zr_kroots(), 0, Machine.word(ContState[s].kroots))
    Machine.store64(Machine.static(:cont_op, 8), 0, Machine.word(s))
    Machine.store64(Machine.static(:cont_mode, 8), 0, CONT_RESTORE)
    zr_switch(Machine.slot(CONTEXT_BYTES), zr_cont_side_ctx())
    Machine.value(QNIL)
  end
end
