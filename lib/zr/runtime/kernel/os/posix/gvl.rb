module Zr::Kern
  # Native threads with a GVL, on the OSes that have POSIX threads. Each
  # Ruby thread but the main one runs on an OS thread of its own, and
  # only the thread that holds the GVL runs Ruby. The scheduler in
  # core/thread.rb chooses which thread runs next, as it does for green
  # threads; its switch hands the GVL to that thread's OS thread, which
  # wakes in the fiber where it stopped, and the giver waits for its own
  # next turn.
  #
  # A handoff is a fiber switch split in two. The giver saves the words
  # that each thread keeps for itself (the lock plan's `:thread` rows: the
  # running fiber, its task and its kernel root frames) into its fiber;
  # the thread that wakes loads its own back, and its gate register. The
  # kernel's other state is the GVL holder's, as it is the running green
  # thread's, and a handoff comes only where a green switch would.
  #
  # The GVL holder takes the asynchronous signals. A thread masks them
  # before it gives the GVL away and unmasks them when it wakes, so a
  # signal interrupts the blocking call of the thread that runs, as it
  # does on one OS thread. Two more places take them. The main thread, which
  # runs their commands, does not mask them for C that it runs without the
  # GVL: one ends the C's system call, as in ruby. And while it waits for
  # its turn, it looks at each tick of the timer thread for those that came
  # as every thread masked them (zr_gvl_look).
  #
  # Threads are native by default; ZR_THREADS=green keeps every thread on
  # one OS thread, switched as fibers (the wasi model).

  # One thread's OS thread and its turn. The root fiber of each Ruby
  # thread has one (RFiber#native) from its first handoff. The mutex guards
  # `turn` and `region`: a region does not end while another thread runs
  # its `ubf`.
  class ThreadState < Layout
    attr_accessor :mutex #: ptr
    attr_accessor :cond #: ptr
    # 1 from the handoff that gives this thread the GVL until it wakes,
    # and 1 while it sleeps on `cond` for that, so a handoff signals only
    # a thread that sleeps.
    attr_accessor :turn #: word
    attr_accessor :sleeping #: word
    # How many times its next wait yields its CPU before it sleeps
    # (zr_gvl_wait).
    attr_accessor :spins #: word
    # The OS thread (pthread_t), or 0 until Thread.new starts it, and its
    # id (Thread#native_thread_id), or 0 until it has run.
    attr_accessor :pthread #: word
    attr_accessor :tid #: word
    # The thread's root fiber, whose stack the OS thread runs on.
    attr_accessor :fiber #: word
    # The context of the OS thread's own stack. A thread that ends
    # switches back to it, and gives the GVL to `next` from there, or
    # frees it when `next` is GVL_GOES_FREE.
    attr_accessor :entry #: ptr
    attr_accessor :next #: ptr
    # REGION_FREE while the thread runs C without the GVL (a region), or
    # REGION_KEPT while it keeps the GVL, since no other thread runs; else
    # 0. The C runs in fiber `cur`, and `ubf(ubf_data)` stops it for an
    # interrupt.
    attr_accessor :region #: word
    attr_accessor :cur #: word
    attr_accessor :ubf #: ptr
    attr_accessor :ubf_data #: ptr
    # 1 while the GVL's `asked` lists this thread.
    attr_accessor :asked #: word
    # The next thread in the list of the GVL that this one is in: `asked`
    # during a region, `back` after it.
    attr_accessor :link #: ptr
    # 1 when the thread ended before its first turn: its OS thread ends.
    # 2 when that OS thread reads this state no more.
    attr_accessor :cancel #: word
    # Why this thread has the GVL when no switch handed it on:
    # GRANTED_BACK, GRANTED_SIGNAL, or 0.
    attr_accessor :granted #: word
  end

  REGION_FREE = 1
  REGION_KEPT = 2

  # The thread was back from a region and waited for the GVL
  # (zr_gvl_let_go).
  GRANTED_BACK = 1
  # A signal came for the main thread, which sleeps (zr_gvl_look).
  GRANTED_SIGNAL = 2

  # The GVL's state for the threads that run C without it. The GVL
  # holder hands the GVL on at a switch; a thread that comes back from a
  # region takes it while it is free, or joins `back` and waits for a
  # switch to it. It sets the poll word and writes to the pipe, so the
  # holder's next safe point or idle wait moves it to the run queue. The
  # mutex guards `free` and the lists.
  class Gvl < Layout
    attr_accessor :mutex #: ptr
    attr_accessor :free #: word
    attr_accessor :back #: ptr
    # The threads whose system call in a region an interrupt ends with a
    # signal (zr_region_ask).
    attr_accessor :asked #: ptr
    # 1 from the first region, which makes the rest (zr_gvl).
    attr_accessor :ready #: word
    # The thread-local key of a thread's state while it runs a region.
    attr_accessor :key #: word
    attr_accessor :wake_r #: word
    attr_accessor :wake_w #: word
  end

  # rb_thread_call_without_gvl's RUBY_UBF_IO and RUBY_UBF_PROCESS: a
  # signal ends the C's system call (ubf_select).
  UBF_SIGNAL = 0 - 1
  # The signal that ends it: SIGVTALRM, as ruby's ubf uses, with a handler
  # that does nothing and restarts no call.
  SIGNAL_VTALRM = 26

  # ThreadState#next of a thread that ends with nothing to run: its OS
  # thread frees the GVL.
  GVL_GOES_FREE = 1

  THREADS_GREEN = 1
  THREADS_NATIVE = 2

  # Whether threads are native: unless ZR_THREADS=green, read once.
  #: () -> bool
  def zr_threads_native
    mode = Machine.static(:threads_mode, 8)
    if Machine.load64(mode, 0) == 0
      v = Libc.getenv(Machine.bytes("ZR_THREADS\0"))
      native = v == 0 || !zr_bytes_eq(v, zr_cstr_len(v), Machine.bytes("green"), 5)
      Machine.store64(mode, 0, native ? THREADS_NATIVE : THREADS_GREEN)
    end
    Machine.load64(mode, 0) == THREADS_NATIVE
  end

  # ZR_GVL_CHECK's check at a C API call: the GVL holder's root fiber
  # runs on this OS thread, and the thread is in no region.
  #: () -> void
  def zr_gvl_check
    if !zr_threads_native()
      return
    end
    if zr_region_self() != 0
      zr_bug(Machine.bytes("[BUG] a C API call from a thread that gave the GVL up\n"), 54)
    end
    home = RFiber[zr_fiber_current()].home
    if home == QNIL || RFiber[home].native == 0
      return
    end
    pthread = ThreadState[RFiber[home].native].pthread
    if pthread != 0 && pthread != Machine.word(Libc.pthread_self())
      zr_bug(Machine.bytes("[BUG] a C API call on an OS thread that does not hold the GVL\n"), 62)
    end
  end

  #: () -> value
  def zr_threads_native_m
    zr_bool(zr_threads_native())
  end

  # The state of the thread whose root fiber is `root`. The first one of
  # the running thread names this OS thread; any other has no OS thread
  # until zr_thread_spawn or its first turn starts one.
  #: (value, bool) -> ptr
  def zr_thread_state(root, running)
    ts = RFiber[root].native
    if ts != 0
      return ts
    end
    ts = zr_xmalloc(ThreadState.size)
    ThreadState[ts].mutex = zr_xmalloc(PTHREAD_OBJECT_BYTES)
    ThreadState[ts].cond = zr_xmalloc(PTHREAD_OBJECT_BYTES)
    Libc.pthread_mutex_init(ThreadState[ts].mutex, Machine.ptr(0))
    Libc.pthread_cond_init(ThreadState[ts].cond, Machine.ptr(0))
    ThreadState[ts].turn = 0
    ThreadState[ts].sleeping = 0
    ThreadState[ts].spins = GVL_SPINS
    ThreadState[ts].pthread = running ? Machine.word(Libc.pthread_self()) : 0
    ThreadState[ts].tid = running ? zr_os_thread_id() : 0
    ThreadState[ts].fiber = Machine.word(root)
    ThreadState[ts].entry = zr_xmalloc(CONTEXT_BYTES)
    ThreadState[ts].next = Machine.ptr(0)
    ThreadState[ts].region = 0
    ThreadState[ts].asked = 0
    ThreadState[ts].link = Machine.ptr(0)
    ThreadState[ts].cancel = 0
    ThreadState[ts].granted = 0
    RFiber[root].native = ts
    ts
  end

  # Frees a root fiber's thread state with the fiber. Its OS thread has
  # ended or never started.
  #: (ptr) -> void
  def zr_thread_state_free(ts)
    Libc.pthread_mutex_destroy(ThreadState[ts].mutex)
    Libc.pthread_cond_destroy(ThreadState[ts].cond)
    zr_thread_state_drop(ts)
  end

  #: (ptr) -> void
  def zr_thread_state_drop(ts)
    zr_xfree(ThreadState[ts].mutex)
    zr_xfree(ThreadState[ts].cond)
    zr_xfree(ThreadState[ts].entry)
    zr_xfree(ts)
  end

  # The scheduler's switch to `to`, the fiber where another thread
  # stopped, with native threads: gives that thread the GVL and waits for
  # this one's next turn. A thread that has ended (`exiting`) waits for
  # none: its OS thread leaves the fiber's stack, gives the GVL away and
  # ends. Returns false with green threads, which switch fibers.
  #: (value, value, bool) -> bool
  def zr_native_switch(cur, to, exiting)
    if !zr_threads_native()
      return false
    end
    me = zr_thread_state(RFiber[cur].home, true)
    them = zr_thread_state(RFiber[to].home, false)
    RFiber[cur].kroots = Machine.ptr(Machine.load64(zr_kroots(), 0))
    zr_signals_mask(true)
    if exiting
      ThreadState[me].next = them
      zr_switch(RFiber[cur].ctx, ThreadState[me].entry)
    end
    zr_gvl_give(them)
    zr_gvl_wait(me)
    zr_gvl_enter(Machine.word(cur))
    zr_gates_reload()
    true
  end

  # Hands the GVL to `ts`, and starts its OS thread at its first turn.
  # The giver touches only `ts` from here, since the thread that wakes
  # owns the kernel's state.
  any_thread :zr_gvl_give

  #: (ptr) -> void
  def zr_gvl_give(ts)
    started = ThreadState[ts].pthread != 0
    Libc.pthread_mutex_lock(ThreadState[ts].mutex)
    ThreadState[ts].turn = 1
    if ThreadState[ts].sleeping != 0
      Libc.pthread_cond_broadcast(ThreadState[ts].cond)
    end
    Libc.pthread_mutex_unlock(ThreadState[ts].mutex)
    if !started && zr_thread_start(ts) != 0
      zr_bug(Machine.bytes("can't create a native thread\n"), 29)
    end
  end

  # Marks this OS thread as one that runs Ruby, with a thread-local key,
  # which the boot makes. Each thread that zr starts marks itself.
  any_thread :zr_os_thread_mark

  #: () -> void
  def zr_os_thread_mark
    key = Machine.static(:os_thread_key, 8)
    Libc.pthread_setspecific(Machine.load64(key, 0), key)
  end

  # Takes the mark off a thread that ends, before it gives the GVL away:
  # its destructors of thread-local keys run C after that.
  any_thread :zr_os_thread_unmark

  #: () -> void
  def zr_os_thread_unmark
    Libc.pthread_setspecific(Machine.load64(Machine.static(:os_thread_key, 8), 0), Machine.ptr(0))
  end

  # The boot's mark, on the main thread.
  #: () -> void
  def zr_os_thread_init
    Libc.pthread_key_create(Machine.static(:os_thread_key, 8), Machine.ptr(0))
    zr_os_thread_mark()
  end

  # Whether this OS thread runs Ruby. False on a thread that C started,
  # and on one that ended.
  any_thread :zr_os_thread_marked

  #: () -> bool
  def zr_os_thread_marked
    Libc.pthread_getspecific(Machine.load64(Machine.static(:os_thread_key, 8), 0)) != 0
  end

  # Starts the OS thread of `ts`, which waits for its first turn. Returns
  # 0, or pthread_create's error.
  any_thread :zr_thread_start

  #: (ptr) -> word
  def zr_thread_start(ts)
    tid = Machine.slot(8)
    err = Machine.u32(Libc.pthread_create(tid, Machine.ptr(0), Machine.addr(:zr_thread_entry), ts))
    if err == 0
      ThreadState[ts].pthread = Machine.load64(tid, 0)
      Libc.pthread_detach(Machine.ptr(Machine.load64(tid, 0)))
    end
    err
  end

  # Thread.new with native threads: the thread's OS thread starts now, as
  # in ruby, and waits for its first turn. Raises ThreadError as
  # thread_create_core does when the OS gives no thread.
  #: (value) -> value
  def zr_thread_spawn(root)
    if !zr_threads_native()
      return Machine.value(QNIL)
    end
    err = zr_thread_start(zr_thread_state(root, false))
    if err != 0
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("can't create Thread: "), 21)
      text = Libc.strerror(Machine.i32(err))
      zr_buf_push(b, text, zr_cstr_len(text))
      return zr_raise_buf(zr_core_class(Machine.id(:ThreadError)), b)
    end
    Machine.value(QNIL)
  end

  # Thread#native_thread_id with native threads: the OS's id of the
  # thread's OS thread, which a thread that has not run yet gives as soon
  # as its OS thread has started. Nil with green threads.
  #: (value) -> value
  def zr_thread_native_id(root)
    if !zr_threads_native()
      return Machine.value(QNIL)
    end
    running = root == RFiber[zr_fiber_current()].home
    ts = zr_thread_state(root, running)
    if ThreadState[ts].pthread == 0 && zr_thread_start(ts) != 0
      return Machine.value(QNIL)
    end
    Libc.pthread_mutex_lock(ThreadState[ts].mutex)
    while ThreadState[ts].tid == 0
      Libc.pthread_cond_wait(ThreadState[ts].cond, ThreadState[ts].mutex)
    end
    Libc.pthread_mutex_unlock(ThreadState[ts].mutex)
    zr_fix(ThreadState[ts].tid)
  end

  # A thread that ends before its first turn (Thread#kill of a new
  # thread): its OS thread, which waits for that turn, ends instead. The
  # caller waits until that OS thread reads the thread's state no more,
  # since the collection can free the state with the fiber after this.
  #: (value) -> value
  def zr_thread_cancel(root)
    ts = RFiber[root].native
    if ts != 0 && ThreadState[ts].pthread != 0
      ThreadState[ts].cancel = 1
      zr_gvl_give(ts)
      Libc.pthread_mutex_lock(ThreadState[ts].mutex)
      while ThreadState[ts].cancel != 2
        Libc.pthread_cond_wait(ThreadState[ts].cond, ThreadState[ts].mutex)
      end
      Libc.pthread_mutex_unlock(ThreadState[ts].mutex)
    end
    Machine.value(QNIL)
  end

  # The pthread_t of a thread's OS thread, as the deadlock report names it
  # (`native:`), or nil with green threads.
  #: (value) -> value
  def zr_thread_pthread(root)
    if !zr_threads_native() || RFiber[root].native == 0
      return Machine.value(QNIL)
    end
    zr_fix(ThreadState[RFiber[root].native].pthread)
  end

  # In a forked child only the thread that forked runs: its OS thread has a
  # new id, and its lock and the GVL's lock and pipe are the child's own.
  #: () -> value
  def zr_gvl_after_fork
    if !zr_threads_native()
      return Machine.value(QNIL)
    end
    root = zr_fiber_root()
    ts = zr_thread_state(root, true)
    ThreadState[ts].pthread = Machine.word(Libc.pthread_self())
    ThreadState[ts].tid = zr_os_thread_id()
    ThreadState[ts].fiber = Machine.word(root)
    zr_thread_states_forked(ts)
    # The parent's timer thread can have held the mutexes.
    zr_xfree(ThreadState[ts].mutex)
    ThreadState[ts].mutex = zr_xmalloc(PTHREAD_OBJECT_BYTES)
    Libc.pthread_mutex_init(ThreadState[ts].mutex, Machine.ptr(0))
    g = Machine.static(:gvl, Gvl.size)
    if Gvl[g].mutex != 0
      zr_xfree(Gvl[g].mutex)
      Gvl[g].mutex = Machine.ptr(0)
      Gvl[g].free = 0
      Gvl[g].back = Machine.ptr(0)
      Gvl[g].asked = Machine.ptr(0)
    end
    if Gvl[g].ready != 0
      Libc.close(Machine.i32(Gvl[g].wake_r))
      Libc.close(Machine.i32(Gvl[g].wake_w))
      zr_gvl_pipe(g)
    end
    Machine.value(QNIL)
  end

  # Drops the states of the threads that only the parent has, all but
  # `mine`. This process's copy of a condition variable counts the threads
  # that wait on it in the parent, and glibc's pthread_cond_destroy waits
  # until each has left. Here none does, so the collection that frees such
  # a thread would wait forever.
  #: (ptr) -> void
  def zr_thread_states_forked(mine)
    l = zr_fiber_list()
    i = 0
    while i < FiberList[l].len
      f = Machine.value(Machine.load64(FiberList[l].ptr + (i * 8), 0) & (0 - 2))
      ts = RFiber[f].native
      if ts != 0 && ts != mine
        RFiber[f].native = Machine.ptr(0)
        zr_thread_state_drop(ts)
      end
      i += 1
    end
  end

  # The most times a thread that waits for its turn reads it again before
  # it sleeps on its condition variable: a few microseconds of CPU. A
  # handoff that comes within them, as a Queue's pop and push between two
  # threads give, wakes no thread from the kernel.
  GVL_SPINS = 65_536

  # Waits until a handoff gives this thread the GVL. The spin reads the
  # turn without the lock; the lock then orders the reads after it. A
  # spin that finds the turn doubles the thread's budget, and one that
  # does not quarters it, so a thread whose waits are mostly long (on a
  # pipe that another thread fills) hardly spins.
  any_thread :zr_gvl_wait

  #: (ptr) -> void
  def zr_gvl_wait(ts)
    budget = ThreadState[ts].spins
    spins = 0
    while ThreadState[ts].turn == 0 && spins < budget
      spins += 1
      # The call keeps the read in the loop, and lets another thread
      # have this CPU now and then.
      if (spins & 4095) == 0
        Libc.sched_yield()
      end
    end
    Libc.pthread_mutex_lock(ThreadState[ts].mutex)
    if ThreadState[ts].turn == 0
      ThreadState[ts].spins = budget >> 2
    elsif budget < GVL_SPINS
      ThreadState[ts].spins = budget < 64 ? 64 : budget << 1
    end
    while ThreadState[ts].turn == 0
      ThreadState[ts].sleeping = 1
      Libc.pthread_cond_wait(ThreadState[ts].cond, ThreadState[ts].mutex)
      ThreadState[ts].sleeping = 0
      if ThreadState[ts].turn == 0
        zr_gvl_look(ts)
      end
    end
    ThreadState[ts].turn = 0
    Libc.pthread_mutex_unlock(ThreadState[ts].mutex)
  end

  # The timer thread woke the main thread, which waits for its turn. It
  # takes the signals that came while every thread masked them: Linux keeps
  # such a signal for the first thread that unmasks it, but macOS for the
  # main thread alone. When a command waits and the GVL is free, no switch
  # comes to wake this thread, so it takes the GVL.
  any_thread :zr_gvl_look

  #: (ptr) -> void
  def zr_gvl_look(ts)
    zr_signals_mask(false)
    zr_signals_mask(true)
    if !zr_signal_waits()
      return
    end
    g = Machine.static(:gvl, Gvl.size)
    Libc.pthread_mutex_lock(Gvl[g].mutex)
    if Gvl[g].free != 0
      Gvl[g].free = 0
      ThreadState[ts].granted = GRANTED_SIGNAL
      ThreadState[ts].turn = 1
    end
    Libc.pthread_mutex_unlock(Gvl[g].mutex)
  end

  # The thread holds the GVL again, in fiber `f`: the per-thread words are
  # its own, and it takes signals. Its caller reloads the gate register
  # (zr_gates_reload).
  any_thread :zr_gvl_enter

  #: (word) -> void
  def zr_gvl_enter(f)
    Machine.store64(Machine.static(:current_fiber, 8), 0, f)
    Machine.store64(zr_current_task_slot(), 0, Machine.word(RFiber[Machine.value(f)].task))
    Machine.store64(zr_kroots(), 0, Machine.word(RFiber[Machine.value(f)].kroots))
    zr_signals_mask(false)
  end

  # The start of a thread's OS thread, at its first turn: it runs the
  # thread's root fiber on that fiber's stack. When the thread ends, the
  # fiber switches back here, and this OS thread gives the GVL to the
  # thread that runs next and ends. It reads nothing of `ts` after that
  # handoff, since the fiber and its state may be freed from then on.
  any_thread :zr_thread_entry

  #: (ptr) -> ptr
  def zr_thread_entry(ts)
    Machine.gates_enter
    zr_os_thread_mark()
    altstack = zr_crash_thread_init()
    # Its id, for Thread#native_thread_id, which may wait for it.
    Libc.pthread_mutex_lock(ThreadState[ts].mutex)
    ThreadState[ts].tid = zr_os_thread_id()
    Libc.pthread_cond_broadcast(ThreadState[ts].cond)
    Libc.pthread_mutex_unlock(ThreadState[ts].mutex)
    zr_gvl_wait(ts)
    if ThreadState[ts].cancel != 0
      zr_os_thread_unmark()
      # The thread that cancels waits for this (zr_thread_cancel).
      Libc.pthread_mutex_lock(ThreadState[ts].mutex)
      ThreadState[ts].cancel = 2
      Libc.pthread_cond_broadcast(ThreadState[ts].cond)
      Libc.pthread_mutex_unlock(ThreadState[ts].mutex)
      zr_crash_thread_end(altstack)
      return Machine.ptr(0)
    end
    zr_gvl_enter(ThreadState[ts].fiber)
    zr_gates_reload()
    zr_switch(ThreadState[ts].entry, RFiber[Machine.value(ThreadState[ts].fiber)].ctx)
    # A thread that ended with nothing to run frees the GVL, whose mutex
    # it holds (zr_gvl_release_idle); any other gives the GVL to `next`.
    zr_os_thread_unmark()
    to = ThreadState[ts].next
    if to == GVL_GOES_FREE
      g = Machine.static(:gvl, Gvl.size)
      Gvl[g].free = 1
      Libc.pthread_mutex_unlock(Gvl[g].mutex)
    else
      zr_gvl_give(to)
    end
    zr_crash_thread_end(altstack)
    Machine.ptr(0)
  end

  # The timer thread, which starts with the second Ruby thread. Every 100
  # ms it sets the poll word (send.rb), so a thread that computes with no
  # call into the kernel yields to the scheduler at its next back edge or
  # method entry, as with CRuby's timer thread, and it looks after the
  # signals and the threads that run C without the GVL.
  #: (ptr) -> ptr
  def zr_poll_timer(arg)
    Machine.gates_enter
    zr_signals_mask(true)
    ts = Machine.slot(16)
    Machine.store64(ts, 0, 0)
    Machine.store64(ts, 8, 100000000)
    while true
      Libc.nanosleep(ts, 0)
      zr_trap_remind()
      zr_turn_tick()
      zr_gvl_tick()
    end
    arg
  end

  #: () -> void
  def zr_os_poll_start
    started = Machine.static(:poll_started, 8)
    if Machine.load64(started, 0) != 0
      return
    end
    Machine.store64(started, 0, 1)
    zr_gvl_lockable()
    if zr_threads_native()
      # The timer thread reads the main thread's state. The first call
      # comes from that thread.
      zr_thread_state(zr_fiber_root(), true)
    end
    tid = Machine.slot(8)
    if Libc.pthread_create(tid, 0, Machine.addr(:zr_poll_timer), 0) == Machine.i32(0)
      Libc.pthread_detach(Machine.ptr(Machine.load64(tid, 0)))
    end
  end

  # A tick of the timer thread. The threads that an interrupt asked to stop
  # get its signal again (zr_region_ask). The main thread looks for signals
  # if it waits for its turn, and C that it runs in a region stops while a
  # signal's command waits.
  any_thread :zr_gvl_tick

  #: () -> void
  def zr_gvl_tick
    g = Machine.static(:gvl, Gvl.size)
    Libc.pthread_mutex_lock(Gvl[g].mutex)
    ts = Gvl[g].asked
    while ts != 0
      zr_region_signal(ts)
      ts = ThreadState[ts].link
    end
    Libc.pthread_mutex_unlock(Gvl[g].mutex)
    main = zr_main_state()
    if main == 0
      return
    end
    Libc.pthread_mutex_lock(ThreadState[main].mutex)
    if ThreadState[main].sleeping != 0
      Libc.pthread_cond_broadcast(ThreadState[main].cond)
    elsif ThreadState[main].region != 0 && zr_signal_waits()
      zr_region_stop(main)
    end
    Libc.pthread_mutex_unlock(ThreadState[main].mutex)
  end

  # The main thread's state, or 0 while the program has one thread.
  any_thread :zr_main_state

  #: () -> ptr
  def zr_main_state
    RFiber[Machine.value(Machine.load64(Machine.static(:root_fiber, 8), 0))].native
  end

  # Whether a signal came whose command has not run.
  any_thread :zr_signal_waits

  #: () -> bool
  def zr_signal_waits
    Machine.load64(Machine.static(:signal_pending, 8), 0) != 0
  end

  # Gives up the GVL with no thread to hand it to. It goes to the thread
  # that waits longest for it since it came back from a region, if one
  # does: no switch comes to move that thread to the run queue. Else it
  # goes free.
  any_thread :zr_gvl_let_go

  #: (ptr) -> void
  def zr_gvl_let_go(g)
    Libc.pthread_mutex_lock(Gvl[g].mutex)
    to = zr_gvl_back_take(g)
    if to == 0
      Gvl[g].free = 1
    end
    Libc.pthread_mutex_unlock(Gvl[g].mutex)
    if to != 0
      ThreadState[to].granted = GRANTED_BACK
      zr_gvl_give(to)
    end
  end

  # Whether this thread, the main one, has the GVL for a signal that came
  # while it was free. No switch chose the thread, which sleeps still.
  #: () -> value
  def zr_gvl_for_signal
    ts = RFiber[RFiber[zr_fiber_current()].home].native
    if ts == 0 || ThreadState[ts].granted != GRANTED_SIGNAL
      return Machine.value(QFALSE)
    end
    ThreadState[ts].granted = 0
    Machine.value(QTRUE)
  end

  # The GVL's words with the mutex, which the timer thread locks at each
  # tick: they are made before that thread starts.
  #: () -> ptr
  def zr_gvl_lockable
    g = Machine.static(:gvl, Gvl.size)
    if Gvl[g].mutex == 0
      Gvl[g].mutex = zr_xmalloc(PTHREAD_OBJECT_BYTES)
      Libc.pthread_mutex_init(Gvl[g].mutex, Machine.ptr(0))
    end
    g
  end

  # The GVL's region state, made at the first region.
  #: () -> ptr
  def zr_gvl
    g = zr_gvl_lockable()
    if Gvl[g].ready != 0
      return g
    end
    key = Machine.slot(8)
    Machine.store64(key, 0, 0)
    Libc.pthread_key_create(key, Machine.ptr(0))
    Gvl[g].key = Machine.load64(key, 0)
    zr_gvl_pipe(g)
    old = Machine.slot(16)
    zr_os_sigaction(Machine.i32(SIGNAL_VTALRM), Machine.word(Machine.addr(:zr_trap_dropped)), old)
    Gvl[g].ready = 1
    g
  end

  # The pipe that ends the scheduler's wait (zr_gvl_wake). Whether a
  # descriptor was free for it.
  #: (ptr) -> bool
  def zr_gvl_pipe(g)
    fds = Machine.slot(8)
    if Libc.pipe(fds) < Machine.i32(0)
      Gvl[g].wake_r = -1
      Gvl[g].wake_w = -1
      return false
    end
    read_end = zr_fix(Machine.u32(Machine.load32(fds, 0)))
    write_end = zr_fix(Machine.u32(Machine.load32(fds, 4)))
    zr_io_cloexec(read_end)
    zr_io_cloexec(write_end)
    zr_io_set_nonblock(read_end, zr_fix(1))
    zr_io_set_nonblock(write_end, zr_fix(1))
    Gvl[g].wake_r = zr_fix2long(read_end)
    Gvl[g].wake_w = zr_fix2long(write_end)
    true
  end

  # The state of the thread that runs a region on this OS thread, or 0:
  # C without the GVL asks (rb_thread_call_with_gvl, ruby_thread_has_gvl_p).
  any_thread :zr_region_self

  #: () -> ptr
  def zr_region_self
    g = Machine.static(:gvl, Gvl.size)
    if Gvl[g].ready == 0
      return Machine.ptr(0)
    end
    Libc.pthread_getspecific(Gvl[g].key)
  end

  # rb_thread_call_without_gvl with native threads: `fn(data)` runs on
  # this thread's OS thread while another thread holds the GVL, or while
  # this one keeps it if no other runs. An interrupt that waits for a
  # blocking call arrives first; one that comes meanwhile calls
  # `ubf(ubf_data)`, and arrives after. Without `check` neither does.
  #: (ptr, ptr, ptr, ptr, bool) -> ptr
  def zr_region_call(fn, data, ubf, ubf_data, check)
    out = Machine.slot(8)
    if !zr_region_run(fn, data, ubf, ubf_data, check, out)
      zr_c_unwind()
    end
    Machine.ptr(Machine.load64(out, 0))
  end

  # `fn(data)` in a region, its result into `out`, and errno as it left it.
  # False when an interrupt raised, before the call or after it: the task's
  # pending unwind.
  #: (ptr, ptr, ptr, ptr, bool, ptr) -> bool
  def zr_region_run(fn, data, ubf, ubf_data, check, out)
    if check && !zr_blocking_point()
      return false
    end
    cur = zr_fiber_current()
    me = zr_thread_state(RFiber[cur].home, true)
    zr_region_release(me, Machine.word(cur), zr_region_plan(), ubf, ubf_data)
    Machine.store64(out, 0, zr_gc_call(fn, data, Machine.ptr(0)))
    errno = zr_errno()
    if !zr_region_back(me, Machine.word(cur), check)
      return false
    end
    zr_os_set_errno(errno)
    true
  end

  # Where a call that can block starts or ends (Thread.blocking_point).
  # False when a signal's command or an interrupt raised.
  #: () -> bool
  def zr_blocking_point
    zr_core_send(zr_core_class(Machine.id(:Thread)), Machine.id(:blocking_point), 0, Machine.ptr(0)) != QUNDEF
  end

  # Where the GVL goes for a region (Thread.region_enter): 0 when this
  # thread keeps it, 1 when it goes free, else the state of the thread to
  # hand it to. A thread keeps it while the GVL has no pipe: no other could
  # wake the scheduler as the region ends.
  #: () -> ptr
  def zr_region_plan
    g = zr_gvl()
    if Gvl[g].wake_r < 0 && !zr_gvl_pipe(g)
      return Machine.ptr(0)
    end
    to = zr_core_send(zr_core_class(Machine.id(:Thread)), Machine.id(:region_enter), 0, Machine.ptr(0))
    if to == QNIL || to == QUNDEF
      Task[zr_task()].pending = Machine.value(QNIL)
      return Machine.ptr(0)
    end
    if to == QFALSE
      return Machine.ptr(1)
    end
    # As zr_fiber_scheduler_switch readies the fiber it switches to.
    cur = zr_fiber_current()
    if Task[RFiber[cur].task].ractor != Task[RFiber[to].task].ractor
      zr_consts_changed()
    end
    zr_fiber_run_prepare(to, 0, 0)
    zr_thread_state(RFiber[to].home, false)
  end

  # Starts a region: gives the GVL away as `plan` says, for C that runs in
  # fiber `cur`. From here until zr_region_back this OS thread touches
  # neither the kernel's state nor the heap.
  any_thread :zr_region_release

  #: (ptr, word, ptr, ptr, ptr) -> void
  def zr_region_release(me, cur, plan, ubf, ubf_data)
    g = zr_gvl()
    ThreadState[me].cur = cur
    ThreadState[me].ubf = ubf
    ThreadState[me].ubf_data = ubf_data
    Libc.pthread_setspecific(Gvl[g].key, me)
    if plan == 0
      if ubf != 0
        zr_os_poll_start()
      end
      zr_region_mark(me, REGION_KEPT)
      return
    end
    zr_region_mark(me, REGION_FREE)
    RFiber[Machine.value(cur)].kroots = Machine.ptr(Machine.load64(zr_kroots(), 0))
    if me != zr_main_state()
      zr_signals_mask_region()
    end
    if plan == 1
      zr_gvl_let_go(g)
    else
      zr_gvl_give(plan)
    end
  end

  # The start or the end of a region. The threads that stop its C do so
  # under the same mutex, as ruby's `interrupt_lock`, since the frame of the
  # region's caller can hold what `ubf` reads.
  any_thread :zr_region_mark

  #: (ptr, word) -> void
  def zr_region_mark(me, region)
    Libc.pthread_mutex_lock(ThreadState[me].mutex)
    ThreadState[me].region = region
    Libc.pthread_mutex_unlock(ThreadState[me].mutex)
  end

  # The end of a region: the thread, in fiber `cur`, has the GVL again.
  # With `check`, a signal or an interrupt that came meanwhile arrives.
  # Whether nothing raised. Only defs with no root frame run until the GVL
  # is back: a root frame's link and unlink write the holder's kernel root
  # chain.
  any_thread :zr_region_back

  #: (ptr, word, bool) -> bool
  def zr_region_back(me, cur, check)
    g = Machine.static(:gvl, Gvl.size)
    Libc.pthread_setspecific(Gvl[g].key, Machine.ptr(0))
    kept = ThreadState[me].region == REGION_KEPT
    zr_region_mark(me, 0)
    if kept
      return !check || zr_blocking_point()
    end
    took = zr_region_take(g, me)
    zr_gvl_enter(cur)
    zr_gates_reload()
    zr_region_left(cur, took, check)
  end

  # Takes the first of the threads that came back out of the GVL's list,
  # which has the last one at its head. Zero if none waits.
  any_thread :zr_gvl_back_take

  #: (ptr) -> ptr
  def zr_gvl_back_take(g)
    ts = Gvl[g].back
    if ts == 0
      return ts
    end
    if ThreadState[ts].link == 0
      Gvl[g].back = Machine.ptr(0)
      return ts
    end
    before = ts
    ts = ThreadState[ts].link
    while ThreadState[ts].link != 0
      before = ts
      ts = ThreadState[ts].link
    end
    ThreadState[before].link = Machine.ptr(0)
    ts
  end

  # The GVL is back after a region: the scheduler hears of it
  # (Thread.region_leave), and with `check` an interrupt that came
  # meanwhile arrives, as a raise. Whether nothing raised.
  #: (word, bool, bool) -> bool
  def zr_region_left(cur, took, check)
    argv = Machine.slot(24)
    Machine.store64(argv, 0, Machine.word(RFiber[Machine.value(cur)].home))
    Machine.store64(argv, 8, Machine.word(zr_bool(took)))
    Machine.store64(argv, 16, Machine.word(zr_bool(check)))
    zr_core_send(zr_core_class(Machine.id(:Thread)), Machine.id(:region_leave), 3, argv) != QUNDEF
  end

  # Takes the GVL while it is free, or joins the threads that came back
  # and waits for the switch that gives it to this one. Whether no switch
  # did: it was free, or a thread that would have freed it gave it.
  any_thread :zr_region_take

  #: (ptr, ptr) -> bool
  def zr_region_take(g, me)
    Libc.pthread_mutex_lock(Gvl[g].mutex)
    if ThreadState[me].asked != 0
      zr_region_answered(g, me)
    end
    if Gvl[g].free != 0
      Gvl[g].free = 0
      Libc.pthread_mutex_unlock(Gvl[g].mutex)
      return true
    end
    ThreadState[me].link = Gvl[g].back
    Gvl[g].back = me
    Libc.pthread_mutex_unlock(Gvl[g].mutex)
    zr_signals_mask(true)
    zr_turn_tick()
    zr_gvl_wake()
    zr_gvl_wait(me)
    granted = ThreadState[me].granted != 0
    ThreadState[me].granted = 0
    granted
  end

  # Ends the wait of a scheduler that sleeps until a deadline or watches
  # descriptors (zr_gvl_wake_fd), from any thread and from a signal's
  # handler.
  any_thread :zr_gvl_wake

  #: () -> void
  def zr_gvl_wake
    g = Machine.static(:gvl, Gvl.size)
    if Gvl[g].ready == 0
      return
    end
    byte = Machine.slot(8)
    Machine.store8(byte, 0, Machine.i8(1))
    Libc.write(Machine.i32(Gvl[g].wake_w), byte, 1)
  end

  # The region that an interrupt asked to stop ends, so no signal comes to
  # it from here. The caller holds the GVL's mutex.
  any_thread :zr_region_answered

  #: (ptr, ptr) -> void
  def zr_region_answered(g, me)
    ThreadState[me].asked = 0
    ts = Gvl[g].asked
    if ts == me
      Gvl[g].asked = ThreadState[me].link
      return
    end
    while ThreadState[ts].link != me
      ts = ThreadState[ts].link
    end
    ThreadState[ts].link = ThreadState[me].link
  end

  # rb_thread_call_with_gvl from C in a region: the thread has the GVL for
  # `fn(data)`, then gives it away again.
  any_thread :zr_region_with_gvl

  #: (ptr, ptr, ptr) -> ptr
  def zr_region_with_gvl(me, fn, data)
    cur = ThreadState[me].cur
    ubf = ThreadState[me].ubf
    ubf_data = ThreadState[me].ubf_data
    zr_region_back(me, cur, false)
    r = zr_region_callback(fn, data)
    zr_region_release(me, cur, zr_region_plan(), ubf, ubf_data)
    r
  end

  # An unwind out of C that keeps the GVL ends the region that the C runs
  # in. (C that gave the GVL away must not raise.)
  #: () -> void
  def zr_region_unwound
    me = zr_region_self()
    if me != 0 && ThreadState[me].region == REGION_KEPT
      Libc.pthread_setspecific(Gvl[Machine.static(:gvl, Gvl.size)].key, Machine.ptr(0))
      zr_region_mark(me, 0)
    end
  end

  # `fn(data)` with the GVL, inside a region. When it unwinds, the unwind
  # leaves the C of the region too, up to the C call that made the region
  # (zr_region_call), and the thread keeps the GVL.
  #: (ptr, ptr) -> ptr
  def zr_region_callback(fn, data)
    zr_c_entered()
    zr_c_call_result(fn, data)
  end

  # The threads that came back from a region, by their root fibers, or nil
  # if none came. Empties the GVL's list and its pipe.
  #: () -> value
  def zr_gvl_returned
    g = Machine.static(:gvl, Gvl.size)
    if Gvl[g].ready == 0
      return Machine.value(QNIL)
    end
    Libc.pthread_mutex_lock(Gvl[g].mutex)
    ts = Gvl[g].back
    Gvl[g].back = Machine.ptr(0)
    Libc.pthread_mutex_unlock(Gvl[g].mutex)
    buf = Machine.slot(64)
    while Machine.sword(Libc.read(Machine.i32(Gvl[g].wake_r), buf, 64)) > 0
    end
    if ts == 0
      return Machine.value(QNIL)
    end
    roots = zr_ary_new(0)
    while ts != 0
      zr_ary_push(roots, Machine.value(ThreadState[ts].fiber))
      ts = ThreadState[ts].link
    end
    roots
  end

  # The read end of the GVL's pipe, or nil when it has none.
  #: () -> value
  def zr_gvl_wake_fd
    g = Machine.static(:gvl, Gvl.size)
    Gvl[g].ready == 0 || Gvl[g].wake_r < 0 ? Machine.value(QNIL) : zr_fix(Gvl[g].wake_r)
  end

  # The scheduler has no thread to run and nothing to watch while threads
  # run C without the GVL: the GVL goes free, and this thread waits for
  # its next turn, or ends if its thread has (`exiting`). False, with the
  # GVL kept, if a thread came back first.
  #
  # A thread that ends keeps the GVL's mutex until its OS thread is off
  # the fiber's stack, and frees the GVL from its own stack
  # (zr_thread_entry): the thread that takes the GVL next can collect the
  # fiber and its state.
  #: (value) -> value
  def zr_gvl_release_idle(exiting)
    g = zr_gvl()
    cur = zr_fiber_current()
    me = zr_thread_state(RFiber[cur].home, true)
    RFiber[cur].kroots = Machine.ptr(Machine.load64(zr_kroots(), 0))
    zr_signals_mask(true)
    if exiting == QTRUE
      Libc.pthread_mutex_lock(Gvl[g].mutex)
      if Gvl[g].back == 0
        ThreadState[me].next = Machine.ptr(GVL_GOES_FREE)
        zr_switch(RFiber[cur].ctx, ThreadState[me].entry)
      end
      Libc.pthread_mutex_unlock(Gvl[g].mutex)
      zr_signals_mask(false)
      return Machine.value(QFALSE)
    end
    if !zr_gvl_free_unless_back(g)
      zr_signals_mask(false)
      return Machine.value(QFALSE)
    end
    zr_gvl_wait(me)
    zr_gvl_enter(Machine.word(cur))
    zr_gates_reload()
    Machine.value(QTRUE)
  end

  any_thread :zr_gvl_free_unless_back

  #: (ptr) -> bool
  def zr_gvl_free_unless_back(g)
    Libc.pthread_mutex_lock(Gvl[g].mutex)
    if Gvl[g].back != 0
      Libc.pthread_mutex_unlock(Gvl[g].mutex)
      return false
    end
    Gvl[g].free = 1
    Libc.pthread_mutex_unlock(Gvl[g].mutex)
    true
  end

  # The scheduler's sleep until the first sleeper's deadline, `ns` from
  # now: false when it ends early, for a signal or a thread back from a
  # region.
  #: (value) -> value
  def zr_idle_sleep(ns)
    wake = zr_gvl_wake_fd()
    if wake == QNIL
      return zr_nanosleep(ns)
    end
    fds = zr_ary_new(1)
    zr_ary_push(fds, wake)
    events = zr_ary_new(1)
    zr_ary_push(events, zr_fix(WAIT_READABLE))
    ready = zr_io_wait_fds(fds, events, zr_fix((zr_fix2long(ns) + 999999) / 1000000))
    if ready == QUNDEF
      return ready
    end
    zr_bool(zr_special_p(ready) || zr_fix2long(zr_ary_at(ready, 0)) == 0)
  end

  # Thread#raise or #kill of a thread that runs C without the GVL: the C's
  # unblocking function stops it, or a signal ends its system call.
  #: (value) -> value
  def zr_region_unblock(root)
    ts = RFiber[root].native
    if ts == 0
      return Machine.value(QNIL)
    end
    Libc.pthread_mutex_lock(ThreadState[ts].mutex)
    ubf = ThreadState[ts].region == 0 ? Machine.ptr(0) : ThreadState[ts].ubf
    if ubf == Machine.ptr(UBF_SIGNAL)
      zr_region_ask(ts)
    elsif ubf != 0
      argv = Machine.slot(64)
      Machine.store64(argv, 0, Machine.word(ThreadState[ts].ubf_data))
      zr_call_c_returned(ubf, argv, 1)
    end
    Libc.pthread_mutex_unlock(ThreadState[ts].mutex)
    Machine.value(QNIL)
  end

  # The same for a signal that waits for the main thread, from the timer
  # thread, at each of its ticks until the C has stopped. No thread with the
  # GVL does this: `ubf` can wait for a lock that C holds while it waits for
  # the GVL.
  any_thread :zr_region_stop

  #: (ptr) -> void
  def zr_region_stop(ts)
    if ThreadState[ts].ubf == Machine.ptr(UBF_SIGNAL)
      zr_region_signal(ts)
    elsif ThreadState[ts].ubf != 0
      zr_gc_call(ThreadState[ts].ubf, ThreadState[ts].ubf_data, Machine.ptr(0))
    end
  end

  # Ends the system call of the C that `ts` runs in a region. The C can be
  # on its way to that call still, so the timer thread sends the signal
  # again until the region ends, as ruby's does (ubf_wakeup_all_threads).
  # The caller holds the thread's mutex.
  any_thread :zr_region_ask

  #: (ptr) -> void
  def zr_region_ask(ts)
    g = Machine.static(:gvl, Gvl.size)
    Libc.pthread_mutex_lock(Gvl[g].mutex)
    if ThreadState[ts].asked == 0
      ThreadState[ts].asked = 1
      ThreadState[ts].link = Gvl[g].asked
      Gvl[g].asked = ts
    end
    zr_region_signal(ts)
    Libc.pthread_mutex_unlock(Gvl[g].mutex)
  end

  any_thread :zr_region_signal

  #: (ptr) -> void
  def zr_region_signal(ts)
    Libc.pthread_kill(Machine.ptr(ThreadState[ts].pthread), Machine.i32(SIGNAL_VTALRM))
  end

  # Loads the gate register from the gate word, which other threads set
  # while this one waited. Not with Machine.gates_enter: a def that enters
  # from foreign code gives its caller back the register it had.
  #: () -> void
  def zr_gates_reload
    Machine.gates_set(Machine.load64(Machine.static(:gates, 8), 0))
  end

  # The OS thread of a native thread takes a fatal signal on an
  # alternate stack of its own, since each OS thread has one. Returns
  # the stack, or 0.
  any_thread :zr_crash_thread_init

  #: () -> ptr
  def zr_crash_thread_init
    stack = zr_os_stack_map(CRASH_STACK_BYTES)
    if stack != 0
      zr_os_altstack(stack, CRASH_STACK_BYTES)
    end
    stack
  end

  # The OS thread ends: its alternate stack goes.
  any_thread :zr_crash_thread_end

  #: (ptr) -> void
  def zr_crash_thread_end(stack)
    if stack != 0
      zr_os_altstack_off()
      Libc.munmap(stack, CRASH_STACK_BYTES)
    end
  end

  # Masks the asynchronous signals of this OS thread, or unmasks them all.
  # The synchronous ones (SIGILL, SIGTRAP, SIGABRT, SIGFPE, SIGBUS and
  # SIGSEGV, which a fault raises in the thread that faults) are never
  # masked. Each OS's sigset_t is a little-endian bit set from signal 1,
  # in at most 128 bytes.
  any_thread :zr_signals_mask

  #: (bool) -> void
  def zr_signals_mask(masked)
    set = Machine.slot(128)
    Libc.memset(set, Machine.i32(masked ? 255 : 0), 128)
    if masked
      zr_sigset_clear(set, SIGNAL_ILL)
      zr_sigset_clear(set, 5)
      zr_sigset_clear(set, SIGNAL_ABRT)
      zr_sigset_clear(set, 8)
      zr_sigset_clear(set, SIGNAL_BUS)
      zr_sigset_clear(set, SIGNAL_SEGV)
    end
    Libc.pthread_sigmask(Machine.i32(SIG_SETMASK), set, Machine.ptr(0))
  end

  # A thread in a region, other than the main one, takes no asynchronous
  # signal but SIGVTALRM, which an interrupt sends to end its system call.
  any_thread :zr_signals_mask_region

  #: () -> void
  def zr_signals_mask_region
    set = Machine.slot(128)
    Libc.memset(set, Machine.i32(255), 128)
    zr_sigset_clear(set, SIGNAL_ILL)
    zr_sigset_clear(set, 5)
    zr_sigset_clear(set, SIGNAL_ABRT)
    zr_sigset_clear(set, 8)
    zr_sigset_clear(set, SIGNAL_BUS)
    zr_sigset_clear(set, SIGNAL_SEGV)
    zr_sigset_clear(set, SIGNAL_VTALRM)
    Libc.pthread_sigmask(Machine.i32(SIG_SETMASK), set, Machine.ptr(0))
  end

  any_thread :zr_sigset_clear

  #: (ptr, word) -> void
  def zr_sigset_clear(set, signo)
    at = set + ((signo - 1) >> 3)
    Machine.store8(at, 0, Machine.i8(Machine.u8(Machine.load8(at, 0)) & (255 - (1 << ((signo - 1) & 7)))))
  end
end
