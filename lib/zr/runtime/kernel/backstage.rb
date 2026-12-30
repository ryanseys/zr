module Zr::Kern
  # Eval support is Ruby here and C in ruby, where a program cannot see it at
  # work. So a task goes backstage while it parses, compiles or builds a tree
  # for a program (`Zr::Eval::Runtime.backstage`). There:
  #
  # - No safe point runs a signal's command, a finalizer or a job that C
  #   postponed, raises an interrupt or gives the turn to another thread
  #   (zr_preempt_expired). All of them wait for the end of the stretch, or
  #   for a pause in a long one.
  # - The objects that the task makes are concealed (zr_alloc_slow):
  #   ObjectSpace does not show them.
  # - The separators that the core reads from globals are ruby's defaults,
  #   and the program's come back after, with no hook and no warning.
  # - GC.stress asks for no collection (zr_alloc_watched). The compiler keeps
  #   about 90,000 objects and makes about 30,000 for an eval: a mark of all
  #   of them for each new one takes minutes.

  # Task#backstage: the task is backstage, and a safe point there left work
  # for later.
  BACKSTAGE = 1
  BACKSTAGE_CALLED = 2

  #: () -> value
  def zr_backstage_p
    zr_bool(Task[zr_task()].backstage != 0)
  end

  # Starts, or with false ends, a stretch that the current task runs
  # backstage. Returns whether the task was there. From the first task
  # backstage to the last, each run of free cells has its end at 0, so that
  # every allocation comes to zr_alloc_slow.
  #: (value) -> value
  def zr_backstage(flag)
    h = zr_heap()
    t = zr_task()
    was = Task[t].backstage
    if flag == QTRUE && was == 0
      zr_separators_plain()
      Task[t].backstage = BACKSTAGE
      Heap[h].backstage = Heap[h].backstage + 1
      c = 0
      while c < SIZE_CLASSES
        SizeClass[zr_size_class(c)].stop = 0
        c += 1
      end
    elsif flag != QTRUE && was != 0
      Task[t].backstage = 0
      Heap[h].backstage = Heap[h].backstage - 1
      zr_separators_own()
      if was == BACKSTAGE_CALLED
        zr_poll_set()
      end
    end
    zr_bool(was != 0)
  end

  # A pause in a long stretch: what waits for its end gets its turn now.
  # Undef when it raised.
  #: () -> value
  def zr_backstage_pause
    if Task[zr_task()].backstage != BACKSTAGE_CALLED
      return Machine.value(QNIL)
    end
    zr_backstage(Machine.value(QFALSE))
    r = zr_preempt_expired()
    zr_backstage(Machine.value(QTRUE))
    r
  end

  # The header `flags` for an object made while a task is backstage: one
  # that this task makes there is concealed. An object with the layout of a
  # plain one, whose header is negative, has no such flag; its class is
  # concealed where it is one of eval support's own.
  #: (word) -> word
  def zr_backstage_flags(flags)
    flags > 0 && Task[zr_task()].backstage != 0 ? flags | FL_CONCEALED : flags
  end

  # The program's `$,`, `$;`, `$/` and `$\` while a task is backstage, then
  # ruby's defaults of them. One row is enough for all tasks: a thread switch
  # happens only on stage, where the globals have the program's values.
  G_SEPARATORS = 79
  SEPARATORS = 4

  #: (word) -> word
  def zr_separator_id(i)
    if i == 0
      return Machine.id(:$,)
    elsif i == 1
      return Machine.id(:$;)
    end
    i == 2 ? Machine.id(:$/) : Machine.id(:$\)
  end

  #: () -> void
  def zr_separators_plain
    row = zr_global(G_SEPARATORS)
    if zr_special_p(row)
      row = zr_ary_hidden_new(SEPARATORS * 2)
      zr_ary_store(row, SEPARATORS + 2, zr_core_send(zr_global(G_STRING), Machine.id(:default_rs), 0, Machine.ptr(0)))
      zr_ary_store(row, SEPARATORS + 3, Machine.value(QNIL))
      zr_set_global(G_SEPARATORS, row)
    end
    i = 0
    while i < SEPARATORS
      zr_ary_store(row, i, zr_gvar_get(zr_separator_id(i)))
      zr_separator_change(row, i, SEPARATORS + i)
      i += 1
    end
  end

  #: () -> void
  def zr_separators_own
    i = 0
    while i < SEPARATORS
      zr_separator_change(zr_global(G_SEPARATORS), i, i)
      i += 1
    end
  end

  # Gives separator `i` the value at `to`, unless the program has the default.
  #: (value, word, word) -> void
  def zr_separator_change(row, i, to)
    if zr_ary_at(row, i) != zr_ary_at(row, SEPARATORS + i)
      zr_gvar_set(zr_separator_id(i), zr_ary_at(row, to))
    end
  end
end
