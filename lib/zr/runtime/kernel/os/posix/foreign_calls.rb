module Zr::Kern
  # FFI callbacks from threads that C started, which hold no GVL and can
  # take none.

  # A callback from a thread that C started, which waits in
  # zr_ffi_foreign's frame: the closure's words, 1 once the callable
  # returned, and the next one in the queue.
  class ForeignCall < Layout
    attr_accessor :ret #: ptr
    attr_accessor :args #: ptr
    attr_accessor :user #: ptr
    attr_accessor :done #: word
    attr_accessor :next #: ptr
  end

  # The callbacks from threads that C started, as the ffi gem's
  # async_cb_dispatcher: one Ruby thread waits in a region for the head of
  # the queue (`cond`) and starts a Ruby thread for it, while the C thread
  # waits for its call to end (`finished`). The mutex guards the queue and
  # each call's `done`. It is 0 until the dispatcher starts.
  class ForeignCalls < Layout
    attr_accessor :mutex #: ptr
    attr_accessor :cond #: ptr
    attr_accessor :finished #: ptr
    attr_accessor :head #: ptr
    attr_accessor :tail #: ptr
  end

  any_thread :zr_ffi_foreign

  #: (ptr, ptr, ptr) -> void
  def zr_ffi_foreign(ret, args, user)
    q = Machine.static(:foreign_calls, ForeignCalls.size)
    if ForeignCalls[q].mutex == 0
      zr_gvl_refused()
    end
    call = Machine.slot(ForeignCall.size)
    ForeignCall[call].ret = ret
    ForeignCall[call].args = args
    ForeignCall[call].user = user
    ForeignCall[call].done = 0
    ForeignCall[call].next = Machine.ptr(0)
    Libc.pthread_mutex_lock(ForeignCalls[q].mutex)
    if ForeignCalls[q].tail == 0
      ForeignCalls[q].head = call
    else
      ForeignCall[ForeignCalls[q].tail].next = call
    end
    ForeignCalls[q].tail = call
    Libc.pthread_cond_broadcast(ForeignCalls[q].cond)
    while ForeignCall[call].done == 0
      Libc.pthread_cond_wait(ForeignCalls[q].finished, ForeignCalls[q].mutex)
    end
    Libc.pthread_mutex_unlock(ForeignCalls[q].mutex)
  end

  # Makes the queue for the dispatcher thread, which the caller starts
  # next. False when there is one: another thread's first closure made it.
  #: () -> value
  def zr_ffi_foreign_init
    q = Machine.static(:foreign_calls, ForeignCalls.size)
    if ForeignCalls[q].mutex != 0
      return Machine.value(QFALSE)
    end
    ForeignCalls[q].cond = zr_xmalloc(PTHREAD_OBJECT_BYTES)
    ForeignCalls[q].finished = zr_xmalloc(PTHREAD_OBJECT_BYTES)
    ForeignCalls[q].head = Machine.ptr(0)
    ForeignCalls[q].tail = Machine.ptr(0)
    mutex = zr_xmalloc(PTHREAD_OBJECT_BYTES)
    Libc.pthread_cond_init(ForeignCalls[q].cond, Machine.ptr(0))
    Libc.pthread_cond_init(ForeignCalls[q].finished, Machine.ptr(0))
    Libc.pthread_mutex_init(mutex, Machine.ptr(0))
    ForeignCalls[q].mutex = mutex
    Machine.value(QTRUE)
  end

  # Whether this forked child had its parent's queue, which it forgets: the
  # threads of the parent that hold or wait for its mutex are not here.
  #: () -> value
  def zr_ffi_foreign_forked
    q = Machine.static(:foreign_calls, ForeignCalls.size)
    if ForeignCalls[q].mutex == 0
      return Machine.value(QFALSE)
    end
    ForeignCalls[q].mutex = Machine.ptr(0)
    Machine.value(QTRUE)
  end

  # async_cb_wait: the address of the next callback from a C thread. The
  # dispatcher waits for it without the GVL. Nil when it kept the GVL, or
  # when an interrupt ended the wait and raised nothing.
  #: () -> value
  def zr_ffi_foreign_next
    stop = Machine.slot(8)
    Machine.store64(stop, 0, 0)
    out = Machine.slot(8)
    if !zr_region_run(Machine.addr(:zr_ffi_foreign_wait), stop, Machine.addr(:zr_ffi_foreign_stop), stop, true, out)
      return Machine.value(QUNDEF)
    end
    call = Machine.load64(out, 0)
    call == 0 ? Machine.value(QNIL) : zr_ffi_addr(Machine.ptr(call))
  end

  any_thread :zr_ffi_foreign_wait

  #: (ptr, ptr) -> ptr
  def zr_ffi_foreign_wait(stop, unused)
    if zr_region_self() == 0
      return Machine.ptr(0)
    end
    q = Machine.static(:foreign_calls, ForeignCalls.size)
    Libc.pthread_mutex_lock(ForeignCalls[q].mutex)
    while ForeignCalls[q].head == 0 && Machine.load64(stop, 0) == 0
      Libc.pthread_cond_wait(ForeignCalls[q].cond, ForeignCalls[q].mutex)
    end
    call = ForeignCalls[q].head
    if call != 0
      ForeignCalls[q].head = ForeignCall[call].next
      if ForeignCalls[q].head == 0
        ForeignCalls[q].tail = Machine.ptr(0)
      end
    end
    Libc.pthread_mutex_unlock(ForeignCalls[q].mutex)
    call
  end

  # async_cb_stop: an interrupt of the dispatcher ends its wait.
  any_thread :zr_ffi_foreign_stop

  #: (ptr) -> void
  def zr_ffi_foreign_stop(stop)
    q = Machine.static(:foreign_calls, ForeignCalls.size)
    Libc.pthread_mutex_lock(ForeignCalls[q].mutex)
    Machine.store64(stop, 0, 1)
    Libc.pthread_cond_broadcast(ForeignCalls[q].cond)
    Libc.pthread_mutex_unlock(ForeignCalls[q].mutex)
  end

  # async_cb_call: runs the callable of a callback from a C thread on this
  # Ruby thread, and then the C thread goes on. No Ruby code is under that
  # C, so what the callable raised or threw goes no further.
  #: (value) -> value
  def zr_ffi_foreign_run(at)
    call = zr_ffi_ptr(at)
    zr_ffi_closure_call(ForeignCall[call].ret, ForeignCall[call].args, ForeignCall[call].user)
    Task[zr_task()].c_unwind = Machine.value(QNIL)
    q = Machine.static(:foreign_calls, ForeignCalls.size)
    Libc.pthread_mutex_lock(ForeignCalls[q].mutex)
    ForeignCall[call].done = 1
    Libc.pthread_cond_broadcast(ForeignCalls[q].finished)
    Libc.pthread_mutex_unlock(ForeignCalls[q].mutex)
    Machine.value(QNIL)
  end
end
