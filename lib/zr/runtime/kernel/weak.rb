module Zr::Kern
  # Weak tables: Hashes whose entries the collector does not keep alive.
  # `FL_WEAK` makes keys and values weak (ObjectSpace::WeakMap).
  # `FL_WEAKKEY` makes only keys weak (ObjectSpace::WeakKeyMap, and the
  # finalizer table). A static list refers to the tables but does not
  # mark them. After marking, each live table removes the entries whose
  # weak key or value is dead. A dead key of the finalizer table queues
  # its procs.
  FL_WEAK = 1 << 19
  FL_WEAKKEY = 1 << 20
  WEAK_BOTH = 1
  WEAK_KEY = 2
  G_FINALIZERS = 45

  class WeakList < Layout
    attr_accessor :ptr #: ptr
    attr_accessor :len #: word
    attr_accessor :capa #: word
  end

  #: () -> ptr
  def zr_weak_list
    Machine.static(:weak_list, WeakList.size)
  end

  #: () -> ptr
  def zr_finalizer_queue
    Machine.static(:finalizer_queue, WeakList.size)
  end

  #: (ptr, value) -> void
  def zr_weak_list_push(l, v)
    n = WeakList[l].len
    if n == WeakList[l].capa
      capa = n < 4 ? 8 : n * 2
      p = zr_xmalloc(capa * 8)
      if WeakList[l].ptr != 0
        zr_memcpy(p, WeakList[l].ptr, n * 8)
        zr_xfree(WeakList[l].ptr)
      end
      WeakList[l].ptr = p
      WeakList[l].capa = capa
    end
    Machine.store64(WeakList[l].ptr + (n * 8), 0, Machine.word(v))
    WeakList[l].len = n + 1
  end

  # Makes a new weak table. `kind` is WEAK_BOTH or WEAK_KEY. If `identity`
  # is set, the table compares keys by identity, else by `eql?`.
  #: (word, bool) -> value
  def zr_weak_table_new(kind, identity)
    h = zr_conceal(zr_hash_new())
    flags = RBasic[h].flags | (kind == WEAK_BOTH ? FL_WEAK : FL_WEAKKEY)
    if identity
      flags = flags | FL_IDENTITY
    end
    RBasic[h].flags = flags
    zr_weak_list_push(zr_weak_list(), h)
    h
  end

  #: (value, value) -> value
  def zr_weak_table_new_m(kind, identity)
    zr_weak_table_new(zr_fix2long(kind), identity != QFALSE && identity != QNIL)
  end

  #: (value) -> bool
  def zr_dead_p(v)
    !zr_special_p(v) && (RBasic[v].flags & FL_STACK) == 0 && !zr_marked_p(v)
  end

  # Runs after marking. The live tables stay in the list, and they lose
  # the entries whose weak key or value is not marked.
  #: () -> void
  def zr_weak_prune
    l = zr_weak_list()
    finalizers = zr_global(G_FINALIZERS)
    heap = zr_heap()
    Heap[heap].weak_refs = 0
    i = 0
    kept = 0
    while i < WeakList[l].len
      h = Machine.value(Machine.load64(WeakList[l].ptr + (i * 8), 0))
      i += 1
      if !zr_dead_p(h)
        Machine.store64(WeakList[l].ptr + (kept * 8), 0, Machine.word(h))
        kept += 1
        zr_weak_prune_table(h, h == finalizers)
        # GC.latest_gc_info counts the objects that hold weak references,
        # as CRuby counts each one that declares them: a program's table,
        # empty or not, is one.
        if h != finalizers
          Heap[heap].weak_refs = Heap[heap].weak_refs + 1
        end
      end
    end
    WeakList[l].len = kept
  end

  # Drops the entries of weak table `h` whose weak key or value died.
  #: (value, bool) -> void
  def zr_weak_prune_table(h, finalizer)
    both = (RBasic[h].flags & FL_WEAK) != 0
    n = RHash[h].len
    i = 0
    while i < n
      e = RHash[h].entries + (i * HEntry.size)
      dead = HEntry[e].live != 0 && (zr_dead_p(HEntry[e].key) || (both && zr_dead_p(HEntry[e].value)))
      if dead
        if finalizer
          zr_weak_list_push(zr_finalizer_queue(), HEntry[e].value)
          # It runs at the next safe point.
          zr_poll_set()
        end
        HEntry[e].live = 0
        HEntry[e].key = Machine.value(QNIL)
        HEntry[e].value = Machine.value(QNIL)
        RHash[h].live = RHash[h].live - 1
      end
      i += 1
    end
  end

  # The queued finalizer entries are roots until they run.
  #: () -> void
  def zr_mark_finalizer_queue
    q = zr_finalizer_queue()
    i = 0
    while i < WeakList[q].len
      zr_mark(Machine.value(Machine.load64(WeakList[q].ptr + (i * 8), 0)))
      i += 1
    end
  end

  # rb_gc_copy_finalizer: a dup or a clone gets the original's
  # finalizers, under its own id. The table compares by identity, so
  # the lookup runs no Ruby code. A finalizer that the core library's
  # own code defined (a block with no file) frees native state, as a
  # T_DATA's dfree does in CRuby, which no copy gets.
  #: (value, value) -> void
  def zr_copy_finalizers(copy, orig)
    t = zr_global(G_FINALIZERS)
    if zr_special_p(t) || RHash[t].live == 0
      return
    end
    e = zr_hash_entry(t, orig)
    if e == 0 || e == HASH_RAISED
      return
    end
    row = HEntry[e].value
    n = RArray[row].len
    fresh = zr_ary_hidden_new(n)
    zr_ary_push(fresh, zr_obj_object_id(copy, 0, 0, Machine.value(QNIL), Machine.value(QNIL)))
    i = 1
    while i < n
      v = Machine.value(Machine.load64(RArray[row].ptr + (i * 8), 0))
      if !zr_core_finalizer_p(v)
        zr_ary_push(fresh, v)
      end
      i += 1
    end
    if RArray[fresh].len > 1
      zr_hash_store(t, copy, fresh)
    end
  end

  # Whether `v` is a block of the core library's own code.
  #: (value) -> bool
  def zr_core_finalizer_p(v)
    if !zr_cell_p(v, T_PROC)
      return false
    end
    meta = RProc[v].meta
    meta != 0 && FrameMeta[meta].file_len == 0
  end

  # The finalizer table: object => [object_id, proc, ...], with weak keys.
  #: () -> value
  def zr_finalizers
    t = zr_global(G_FINALIZERS)
    if zr_special_p(t)
      t = zr_weak_table_new(WEAK_KEY, true)
      zr_set_global(G_FINALIZERS, t)
    end
    t
  end

  #: () -> value
  def zr_finalizers_m
    zr_finalizers()
  end

  # Runs the queued finalizers after a collection that the program
  # requests, and at the next poll after other collections. It never runs
  # inside an allocation, and never inside a finalizer: one that comes up
  # while another runs waits for its turn, as ruby's `finalizing` flag
  # makes it wait. So the finalizers of a long list do not nest.
  #: () -> value
  def zr_finalizers_run
    busy = Machine.static(:finalizers_running, 8)
    if Machine.load64(busy, 0) != 0 || WeakList[zr_finalizer_queue()].len == 0
      return Machine.value(QNIL)
    end
    Machine.store64(busy, 0, 1)
    if zr_threaded() == QFALSE
      r = zr_finalizers_drain_m()
    else
      r = zr_core_send(zr_core_class(Machine.id(:Thread)), Machine.id(:run_finalizers), 0, 0)
    end
    Machine.store64(busy, 0, 0)
    r
  end

  #: () -> value
  def zr_finalizers_drain_m
    zr_finalizers_drain()
    Machine.value(QNIL)
  end

  # The queue runs in the order the objects were found, first in first
  # out, as ruby runs its finalizers. A finalizer can make a collection
  # add to it. The slot of a row that was taken is nil, and once these are
  # half of the list, the rest moves down.
  #: () -> void
  def zr_finalizers_drain
    q = zr_finalizer_queue()
    i = 0
    while i < WeakList[q].len
      row = Machine.value(Machine.load64(WeakList[q].ptr + (i * 8), 0))
      Machine.store64(WeakList[q].ptr + (i * 8), 0, QNIL)
      i += 1
      if i >= 64 && i * 2 >= WeakList[q].len
        n = WeakList[q].len - i
        zr_memcpy(WeakList[q].ptr, WeakList[q].ptr + (i * 8), n * 8)
        WeakList[q].len = n
        i = 0
      end
      zr_finalizer_row_run(row)
    end
    WeakList[q].len = 0
  end

  # Calls each proc of a row with its object's id. A proc that raises gets
  # ruby's warning, `prog:3: warning: Exception in finalizer #<Proc...>`
  # (with no line at the end of the program), then its error, and the next
  # one runs. Under a nil $VERBOSE it gets neither.
  #: (value) -> void
  def zr_finalizer_row_run(row)
    if zr_special_p(row)
      return
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(zr_ary_at(row, 0)))
    i = 1
    while i < RArray[row].len
      # The `call` of a finalizer that the core made is a helper.
      r = zr_dispatch(0, zr_ary_at(row, i), Machine.id(:call), 1, slot, SEND_INTERNAL, Machine.value(QNIL))
      if r == QUNDEF
        raised = Task[zr_task()].pending
        Task[zr_task()].pending = Machine.value(QNIL)
        if zr_gvar_get(Machine.id(:$VERBOSE)) != QNIL
          b = Machine.slot(Buf.size)
          zr_buf_init(b)
          if zr_frame_with_file(Task[zr_task()].top) == 0
            zr_buf_str(b, zr_global(G_ARGV0))
            zr_buf_push(b, Machine.bytes(": "), 2)
          else
            zr_buf_str(b, zr_warn_position())
          end
          zr_buf_push(b, Machine.bytes("warning: Exception in finalizer "), 32)
          shown = zr_inspect(zr_ary_at(row, i))
          if shown == QUNDEF
            Task[zr_task()].pending = Machine.value(QNIL)
          else
            zr_buf_str(b, shown)
          end
          zr_buf_byte(b, 10)
          if zr_warning_write(zr_buf_take(b)) == QUNDEF
            Task[zr_task()].pending = Machine.value(QNIL)
          end
          zr_error_print(raised)
        end
      end
      i += 1
    end
  end

  # Whether the end of the program runs the finalizers now. A stream does
  # not close its descriptor then (IO::Closer).
  #: () -> value
  def zr_finalizing_at_exit
    zr_bool(Machine.load64(Machine.static(:finalizing_at_exit, 8), 0) != 0)
  end

  # At the end of the program, the finalizers that are still queued run,
  # then each one that is still registered, in registration order. One
  # that a finalizer registers on the way runs too.
  #: () -> void
  def zr_finalizers_at_exit
    Machine.store64(Machine.static(:finalizing_at_exit, 8), 0, 1)
    Machine.store64(Machine.static(:finalizers_running, 8), 0, 1)
    t = zr_global(G_FINALIZERS)
    if zr_special_p(t)
      return
    end
    # The error that ends the program is not `$!` in a finalizer, so an
    # error that one raises has no cause.
    Task[zr_task()].errinfo = Machine.value(QNIL)
    zr_finalizers_drain()
    while zr_hash_first(t) < RHash[t].len
      zr_finalizer_row_run(zr_hash_remove(t, RHash[t].entries + (RHash[t].first * HEntry.size)))
      if zr_hash_first(t) == RHash[t].len
        zr_finalizers_drain()
      end
    end
  end
end
