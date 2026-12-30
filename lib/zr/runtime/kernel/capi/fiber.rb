module Zr::Kern
  # The C API of Fibers and of the fiber scheduler: each one the Fiber
  # method of its name.

  # rb_fiber_new: a Fiber whose block is the C block function `fn` with
  # the data word `obj` (rb_block_call's form).
  #: (ptr, word) -> value
  def rb_fiber_new(fn, obj)
    Machine.gates_enter
    zr_c_entered()
    body = zr_capi_cblock_new(fn, obj)
    zr_c_result(zr_core_send_blk(zr_capi_fiber_class(), Machine.id(:new), 0, Machine.ptr(0), body))
  end

  # rb_fiber_current: Fiber.current.
  #: () -> value
  def rb_fiber_current
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_capi_fiber_class(), Machine.id(:current), 0, Machine.ptr(0)))
  end

  # rb_fiber_alive_p: Fiber#alive?.
  #: (value) -> value
  def rb_fiber_alive_p(fiber)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(fiber, Machine.id(:alive?), 0, Machine.ptr(0)))
  end

  # rb_obj_is_fiber: whether `obj` is a Fiber.
  #: (value) -> value
  def rb_obj_is_fiber(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_bool(zr_is_a(obj, zr_capi_fiber_class()))
  end

  # rb_fiber_resume, rb_fiber_transfer and rb_fiber_raise: Fiber#resume,
  # #transfer and #raise with the `argc` arguments at `argv`.
  #: (value, i32, ptr) -> value
  def rb_fiber_resume(fiber, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(fiber, Machine.id(:resume), Machine.sword(argc), argv))
  end

  #: (value, i32, ptr, i32) -> value
  def rb_fiber_resume_kw(fiber, argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_fiber_send(fiber, Machine.id(:resume), argc, argv, kw_splat)
  end

  #: (value, i32, ptr) -> value
  def rb_fiber_transfer(fiber, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(fiber, Machine.id(:transfer), Machine.sword(argc), argv))
  end

  #: (value, i32, ptr) -> value
  def rb_fiber_raise(fiber, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(fiber, Machine.id(:raise), Machine.sword(argc), argv))
  end

  # rb_fiber_yield: Fiber.yield with the `argc` values at `argv`.
  #: (i32, ptr) -> value
  def rb_fiber_yield(argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_capi_fiber_class(), Machine.id(:yield), Machine.sword(argc), argv))
  end

  # rb_fiber_scheduler_get and rb_fiber_scheduler_current: the thread's
  # scheduler, and the one that the current fiber uses (nil for a
  # blocking fiber).
  #: () -> value
  def rb_fiber_scheduler_get
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_capi_fiber_class(), Machine.id(:scheduler), 0, Machine.ptr(0)))
  end

  #: () -> value
  def rb_fiber_scheduler_current
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_capi_fiber_class(), Machine.id(:current_scheduler), 0, Machine.ptr(0)))
  end

  # rb_fiber_scheduler_block and rb_fiber_scheduler_unblock: the
  # scheduler's `block(blocker, timeout)` and `unblock(blocker, fiber)`.
  #: (value, value, value) -> value
  def rb_fiber_scheduler_block(scheduler, blocker, timeout)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(blocker))
    Machine.store64(args, 8, Machine.word(timeout))
    zr_c_result(zr_send(scheduler, Machine.id(:block), 2, args))
  end

  #: (value, value, value) -> value
  def rb_fiber_scheduler_unblock(scheduler, blocker, fiber)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(blocker))
    Machine.store64(args, 8, Machine.word(fiber))
    zr_c_result(zr_send(scheduler, Machine.id(:unblock), 2, args))
  end

  # rb_fiber_scheduler_blocking_operation_extract, _execute and _cancel:
  # the C struct of a blocking operation that the VM gives a scheduler's
  # blocking_operation_wait, which a C worker thread runs. zr's blocking
  # operations are Ruby objects that only a Ruby thread can run
  # (`Fiber.offloaded` in core/thread.rb), so none has such a struct:
  # extract gives NULL, and the other two say -1, as for an operation
  # that is not queued.
  #: (value) -> ptr
  def rb_fiber_scheduler_blocking_operation_extract(operation)
    Machine.gates_enter
    zr_c_entered()
    Machine.ptr(0)
  end

  #: (ptr) -> i32
  def rb_fiber_scheduler_blocking_operation_execute(operation)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(0 - 1)
  end

  #: (ptr) -> i32
  def rb_fiber_scheduler_blocking_operation_cancel(operation)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(0 - 1)
  end

  #: () -> value
  def zr_capi_fiber_class
    zr_core_class(Machine.id(:Fiber))
  end

  # rb_fiber_scheduler_io_wait, rb_fiber_scheduler_io_select and
  # rb_fiber_scheduler_kernel_sleep: the scheduler's hooks of those names.
  #: (value, value, value, value) -> value
  def rb_fiber_scheduler_io_wait(scheduler, io, events, timeout)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(24)
    Machine.store64(args, 0, Machine.word(io))
    Machine.store64(args, 8, Machine.word(events))
    Machine.store64(args, 16, Machine.word(timeout))
    zr_c_result(zr_send(scheduler, Machine.id(:io_wait), 3, args))
  end

  #: (value, value, value, value, value) -> value
  def rb_fiber_scheduler_io_select(scheduler, readables, writables, exceptables, timeout)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(32)
    Machine.store64(args, 0, Machine.word(readables))
    Machine.store64(args, 8, Machine.word(writables))
    Machine.store64(args, 16, Machine.word(exceptables))
    Machine.store64(args, 24, Machine.word(timeout))
    zr_c_result(zr_send(scheduler, Machine.id(:io_select), 4, args))
  end

  #: (value, value) -> value
  def rb_fiber_scheduler_kernel_sleep(scheduler, duration)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_funcall1(scheduler, Machine.id(:kernel_sleep), duration)
  end

  #: (value, i32, ptr, i32) -> value
  def rb_fiber_transfer_kw(fiber, argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_fiber_send(fiber, Machine.id(:transfer), argc, argv, kw_splat)
  end

  #: (i32, ptr, i32) -> value
  def rb_fiber_yield_kw(argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_fiber_send(zr_capi_fiber_class(), Machine.id(:yield), argc, argv, kw_splat)
  end

  #: (value, word, i32, ptr, i32) -> value
  def zr_capi_fiber_send(recv, mid, argc, argv, kw_splat)
    list = zr_capi_kw_list(Machine.sword(argc), argv, kw_splat)
    zr_c_result(zr_core_send(recv, mid, zr_capi_kw_argc(list, Machine.sword(argc)), zr_capi_kw_argv(list, argv)))
  end
end
