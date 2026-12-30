# Threads, fibers and ractors

This page explains how zr runs concurrent Ruby code, and why all kinds
of concurrency run on one kind of task.

## One building block: the task

A *task* is a machine stack with its own Ruby state: the frame chain,
the pending unwind, the thread and fiber locals. A switch between two
tasks is a small stub, `zr_switch`, that saves the callee-saved
registers and the stack pointer of one task and loads those of the
other. It is machine code that zr's own assembler writes.

Ruby frames are native frames in zr, so a task's stack must be large:
zr maps 64 MiB for each one (`MAIN_STACK_BYTES`, `FIBER_STACK_BYTES`),
about 300,000 frames of a plain method. zr reserves the whole stack,
and the OS gives it pages only when it grows.

## Fibers

A `Fiber` is a task. `resume` and `yield` switch to it and back. This
is the direct mapping, and it is fast: zr does not copy stacks.

## Threads

A `Thread` runs on an OS thread of its own, and one thread runs at a
time: the one that holds the GVL. A scheduler in the core library
(`lib/zr/runtime/core/thread.rb`) keeps the run queue, the sleeping
threads, and the threads that wait on a descriptor, and it chooses the
next thread. A switch hands the GVL to that thread's OS thread
(`lib/zr/runtime/kernel/os/posix/gvl.rb`). A thread gives the GVL up
when it blocks: on `join`, `sleep`, a `Queue`, a `Mutex`, or a read
that must wait.

A thread that never blocks is preempted. When a program starts its
second thread, the runtime starts a timer thread that sets the *poll
word* every 100 ms, which is also CRuby's quantum. Compiled code reads
the word at safe points and yields to the scheduler. A signal and a
finalizer set the word too, but they do not end the thread's turn
(`zr_turn_tick`, `lib/zr/runtime/kernel/send.rb`).

C that runs without the GVL (`rb_thread_call_without_gvl`, an FFI
function with `blocking: true`, a Fiddle call) runs on its thread's
own OS thread while the others run. When it returns, the thread waits
for the GVL again.

Such C may call only the parts of the C API that touch no Ruby state,
such as `xfree` and `errno`. So may C on a thread that C started, and the
destructors of thread-local keys, which run once a thread has ended and
given the GVL away. zr marks each OS thread that runs Ruby with a key of
its own, and `ruby_native_thread_p` reads that mark. An FFI callback from
a thread without the mark waits in a queue for a Ruby thread that runs
it.

### POSIX signals

The main thread runs the commands of `trap`, as in ruby. The OS thread that
holds the GVL takes the signals: its handler counts one and sets the poll
word, and the next safe point runs the command, or wakes the main thread
when that one sleeps.

The other threads mask the signals, but not the main thread while it runs C
without the GVL: a signal ends the system call of that C, as in ruby. While
such C is all that runs, nobody holds the GVL, and a signal can also come
just as one thread hands the GVL to another. Linux keeps such a signal for
the first thread that unmasks it, and macOS for the main thread alone. So
the timer thread wakes a main thread that waits, every 100 ms, to look for
signals. When a command waits for a main thread that runs C, the timer stops
that C, with the function that the C gave for this or with a `SIGVTALRM`
that ends its system call. `Thread#raise` and `Thread#kill` stop C the same
way.

### Why a GVL

CRuby also runs one thread at a time, under its GVL. A program that
runs on CRuby does not depend on parallel threads, so a GVL gives it
the same results. It also makes every kernel operation atomic without
locks, and it keeps the collector simple: only the GVL holder runs
Ruby, so the collector stops nothing. Only three words are each
thread's own: the current fiber, the current task and the kernel's
roots. A handoff saves them and the next thread loads its own.

On wasm32-wasi, and with `ZR_THREADS=green`, threads are green: each
runs on a fiber of its own, all on one OS thread, and the same
scheduler switches fibers where it would hand the GVL on.

## Ractors

A `Ractor` is a task with a boundary around it. Every value that goes
across the boundary is shareable or a deep copy, and a moved object is
not usable in the sender, as in CRuby. The isolation rules are CRuby's:
a non-main ractor that uses a global or a class variable that CRuby
forbids gets `Ractor::IsolationError`. Each class and module belongs to
the ractor that made it: another ractor that changes it gets
`Ractor::IsolationError` too.

All ractors share one heap. Thus `ObjectSpace.each_object` in a ractor
also finds the objects of the others, and `GC.stat` counts the whole
heap ([Differences from ruby](../reference/differences-from-ruby.md#details-that-zr-does-not-copy)).

Ractors run under the one GVL, as threads do. A program gets ruby's
results, but not parallel speed.

## On WebAssembly

A WASI module has one stack, which the engine keeps, and no call can
switch it. Thus on `wasm32-wasi`, `Fiber.new` raises `FiberError`, and
threads and ractors, which run on fibers, are not available. There is
no timer thread either: the safe points count down a word.
