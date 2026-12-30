# frozen_string_literal: true

# Each thread runs on a fiber of its own. Control moves between them
# where a thread blocks (join, sleep, a Queue, a Mutex, Thread.stop,
# Thread.pass), and at a safe point of compiled code once the timer has
# fired: every 100 ms after a second thread starts
# (lib/zr/runtime/kernel/send.rb, zr_preempt). The core library's own
# Ruby has no safe points, so each of its methods runs whole. The class
# keeps the running thread, the run queue, and the sleepers with a
# deadline. Each thread has an OS thread of its own, and the switch
# hands the GVL to the next thread's OS thread
# (lib/zr/runtime/kernel/os/posix/gvl.rb). On wasi, or with
# ZR_THREADS=green, threads are green: all on one OS thread.
class Thread
  @report_on_exception = true
  @abort_on_exception = false
  @queue = []
  @sleepers = []
  @threads = []
  # The threads parked on a descriptor: `[fd, events, thread]` rows,
  # which the scheduler polls when no thread can run.
  @io_waiters = []
  # With native threads, the threads that run C without the GVL, each on
  # its own OS thread (rb_thread_call_without_gvl).
  @regions = []
  Primitive.zr_undef_alloc(self)
  # rb_uninterruptible's mask: every interrupt waits. A mask is read as
  # pairs; a Hash keyed by Object would hash the class, which gives it an
  # object id before the program asks for one.
  UNINTERRUPTIBLE = [[Object, :never]].freeze
  # A kill as a mask sees it: ruby queues an Integer for it, so a mask
  # that names Integer or Object holds it back.
  KILL = 0
  UNSET = Object.new.freeze
  # The changes of a thread's state that C's thread event hooks see
  # (ruby/thread.h's numbers; kernel/thread_hooks.rb): it started, is
  # ready to run, runs, stopped running, or ended.
  EVENT_STARTED = 1
  EVENT_READY = 2
  EVENT_RESUMED = 4
  EVENT_SUSPENDED = 8
  EVENT_EXITED = 16
  # The nanoseconds that a wait stays in one system call while no thread
  # can run. A signal that comes right before the call does not end it, so
  # the waiter looks for one after FIRST_NAP, and then each time after
  # twice as long, up to LONGEST_NAP.
  FIRST_NAP = 10_000_000
  LONGEST_NAP = 1_000_000_000
  private_constant :UNINTERRUPTIBLE, :KILL, :UNSET, :EVENT_STARTED, :EVENT_READY, :EVENT_RESUMED, :EVENT_SUSPENDED, :EVENT_EXITED,
                   :FIRST_NAP, :LONGEST_NAP

  # The scheduler's state is Thread's own: a subclass that reads it
  # reads Thread's.
  class << self
    def report_on_exception = equal?(Thread) ? @report_on_exception : Thread.report_on_exception

    # The flags read back as true or false, as RTEST stores them.
    def report_on_exception=(value)
      return Thread.report_on_exception = value unless equal?(Thread)

      @report_on_exception = value ? true : false
    end

    def abort_on_exception = equal?(Thread) ? @abort_on_exception : Thread.abort_on_exception

    def abort_on_exception=(value)
      return Thread.abort_on_exception = value unless equal?(Thread)

      @abort_on_exception = value ? true : false
    end

    def current = equal?(Thread) ? @current : Thread.current

    def main = equal?(Thread) ? @main : Thread.main

    # thread_s_new: initialize runs (a subclass's can give its own block to
    # super), and then the thread must have been set up.
    def new(*args, **kwargs, &block)
      thread = Primitive.zr_class_build(self)
      thread.send(:initialize, *args, **kwargs, &block)
      raise ThreadError, "uninitialized thread - check #{self}#initialize" unless thread.send(:initialized?)

      thread.send(:start)
      thread
    end

    # thread_start: no initialize of a subclass runs.
    def start(*args, **kwargs, &block)
      raise ArgumentError, +"tried to create Proc object without a block" unless block

      thread = Primitive.zr_class_build(self)
      Thread.instance_method(:initialize).bind_call(thread, *args, **kwargs, &block)
      thread.send(:start)
      thread
    end

    alias fork start

    # rb_thread_list: the threads of the current ractor.
    def list
      return Thread.list unless equal?(Thread)

      ractor = Primitive.zr_ractor_number_m
      @threads.select { |thread| Primitive.zr_hidden_get(thread, :ractor) == ractor }
    end

    def pass
      return Thread.pass unless equal?(Thread)

      @queue << @current
      switch
      nil
    end

    # Whether nothing else could run: no other task is waiting for a
    # turn and none is asleep.
    def alone?
      Primitive.attr! :hidden
      @queue.empty? && @sleepers.empty? && @io_waiters.empty? && @regions.empty?
    end

    # The current thread sleeps until `wakeup`. With no other thread
    # to wake it, CRuby says so before it parks.
    def stop
      return Thread.stop unless equal?(Thread)

      raise ThreadError, +"stopping only thread\n\tnote: use sleep to stop forever" if @threads.size <= 1

      @current.send(:wait, nil, true, resume: true)
      nil
    end

    def kill(thread)
      raise TypeError, "wrong argument type #{conversion_name(thread)} (expected VM/thread)" unless thread.is_a?(Thread)

      thread.kill
    end

    def exit = current.kill

    # `handle_interrupt(Class => :never) { }`: while the block runs,
    # an exception of a class the mask names waits; it arrives when
    # the mask goes.
    def handle_interrupt(mask)
      raise ArgumentError, +"block is needed." unless block_given?

      mask = Hash.try_convert(given = mask) or raise TypeError, no_implicit_conversion(given, "Hash")
      raise ArgumentError, +"unknown mask signature" unless mask.each_value.all? { |v| %i[immediate on_blocking never].include?(v) }

      current.send(:push_mask, mask)
      begin
        # An exception that waits and that the new mask lets through
        # arrives before the block runs (rb_thread_s_handle_interrupt).
        current.send(:interrupted)
        yield
      ensure
        current.send(:pop_mask)
      end
    end

    def pending_interrupt?(error = UNSET) = current.pending_interrupt?(error)

    # gc_finalize_deferred: the queued finalizers run with every interrupt
    # of this fiber held back, or the rescue around each of them would drop
    # an exception or a kill that another thread sent. That is no mask,
    # which a thread that a finalizer makes would inherit.
    def run_finalizers
      Primitive.attr! :hidden
      thread = current
      Primitive.zr_hidden_set(thread, :finalizing, Fiber.current)
      begin
        Primitive.zr_finalizers_drain_m
      ensure
        Primitive.zr_hidden_set(thread, :finalizing, nil)
      end
      thread.send(:interrupted)
    end

    # rb_uninterruptible: the block runs with every interrupt held back,
    # and after it only those that need no blocking call arrive.
    def uninterruptible
      Primitive.attr! :hidden
      return yield unless Primitive.zr_threaded

      thread = current
      thread.send(:push_mask, UNINTERRUPTIBLE)
      begin
        yield
      ensure
        thread.send(:pop_mask)
      end
    end

    # Where a call that can block starts or ends, as in rb_nogvl: a
    # signal's command runs, and an exception that waits for a blocking
    # call (:on_blocking) arrives.
    def blocking_point
      Primitive.attr! :hidden
      return if Primitive.zr_backstage_p

      Primitive.zr_trap_check
      thread = current
      thread.send(:at_blocking) if thread.pending_interrupt?
    end

    # rb_nogvl around work that touches only memory (zlib's inflate and
    # deflate runs): a thread that waits for the GVL takes it there, so
    # here each thread that can run takes its turn first, and an
    # interrupt that waits for a blocking call arrives.
    def nogvl_point
      Primitive.attr! :hidden
      return if !Primitive.zr_threaded || Primitive.zr_backstage_p

      current.send(:give_way, [], [])
    end

    # Whether a deadlock goes unreported: every thread then waits for
    # good, where a signal's handler may still wake one.
    def ignore_deadlock = equal?(Thread) ? @ignore_deadlock == true : Thread.ignore_deadlock

    def ignore_deadlock=(value)
      return Thread.ignore_deadlock = value unless equal?(Thread)

      @ignore_deadlock = value ? true : false
    end

    # Each frame outward from the caller's caller, as a Location.
    # Takes no keywords, and needs a block before it walks.
    def each_caller_location(start = 1, length = nil, **keywords)
      raise ArgumentError, "unknown keyword#{'s' if keywords.size > 1}: #{keywords.keys.map(&:inspect).join(', ')}" unless keywords.empty?
      raise LocalJumpError, +"no block given" unless block_given?

      caller_locations(start + 1, length)&.each { |location| yield location }
      nil
    end

    private

    # A timeout in seconds, as `rb_time_interval` takes one: every
    # wait converts it before it parks.
    def interval(timeout)
      Primitive.attr! :hidden
      implicit_float(IO.send(:time_interval, timeout))
    end

    # A limit in seconds, as `rb_to_float` takes one: a wait that
    # takes a limit rather than an interval reads it this way, and a
    # limit that has passed returns immediately. A String gives a
    # number that no conversion reads.
    def seconds(limit)
      Primitive.attr! :hidden
      limit = implicit_float(limit)
      # A NaN limit waits for nothing, as Queue#pop and Thread#join take it,
      # and so does a limit of minus infinity.
      limit.nan? || limit == -Float::INFINITY ? 0.0 : limit
    end

    # Wakes the waiters that still sleep, `count` of them at the most.
    # A thread that is awake already has its turn coming, and a dead
    # one takes none; so one item pushed wakes one more waiter, not
    # the same one twice. A fiber that waits through its scheduler is
    # claimed here, and its scheduler's unblock runs after, outside the
    # atomic part: unblock is the program's code, and may sleep.
    def rouse(waiters, count = waiters.size)
      Primitive.attr! :hidden
      woken = 0
      fibers = nil
      atomically do
        waiters.each do |waiter|
          break if woken >= count
          next unless waiter.send(:sleeping?)

          if waiter.is_a?(Thread)
            waiter.wakeup
          else
            waiter.claim
            (fibers ||= []) << waiter
          end
          woken += 1
        end
      end
      fibers&.each(&:unblock)
      nil
    end

    # The ids are above the process's own, and no two threads share
    # one.
    def next_native_id
      Primitive.attr! :hidden
      @native_ids = (@native_ids || Primitive.zr_process_id) + 1
    end

    # rb_thread_terminate_all: as the program ends, each other thread is
    # killed and runs the ensure clauses of its current fiber; a fiber it
    # left suspended never runs again.
    def terminate_all
      Primitive.attr! :hidden
      others = @threads.reject { |thread| thread.equal?(@current) || !thread.alive? }
      # The main thread is done, as the others' ensure clauses see it.
      Primitive.zr_hidden_set(@main, :ended, true) if @current.equal?(@main)
      others.each { |thread| thread.send(:end_with_program) }
      others.each do |thread|
        thread.join
      rescue Exception
        nil
      end
      nil
    end

    # rb_thread_sleep_deadly: Thread.stop without its check for another
    # thread. With no thread to wake this one, the wait is a deadlock.
    def sleep_deadly
      Primitive.attr! :hidden
      @current.send(:wait, nil, true, resume: true)
      nil
    end

    # rb_thread_interrupted: whether an interrupt would arrive at the next
    # safe point of `thread`: an exception that Thread#raise or #kill sent,
    # or, for the main thread, a signal whose handler has not run.
    def interrupted?(thread)
      Primitive.attr! :hidden
      thread.send(:interrupt_due?) || (thread.equal?(@main) && Primitive.zr_trap_pending(Signal.send(:quiet_signal)))
    end

    # Whether rb_nogvl's flags keep the C from running: `due`, an interrupt
    # that would arrive at the next safe point, or `pending`, also one that
    # a mask holds back.
    def interrupt_waits?(due, pending)
      Primitive.attr! :hidden
      (due && interrupted?(@current)) || (pending && @current.pending_interrupt?)
    end

    # A forked child has only the thread that forked, which is its main
    # thread after the fork; all other threads stay in the parent.
    def after_fork
      Primitive.attr! :hidden
      @forks = forks + 1
      @threads.each { |thread| Primitive.zr_hidden_set(thread, :status, :dead) unless thread.equal?(@current) }
      @threads = [@current]
      @queue = []
      @sleepers = []
      @io_waiters = []
      @regions = []
      @main = @current
      # rb_thread_atfork: the scheduler no longer runs, and is cleared with
      # no close; rb_fiber_atfork: the current fiber, now the root, blocks.
      @current.send(:scheduler=, nil)
      Primitive.zr_hidden_set(@current, :root, Fiber.current)
      Primitive.zr_hidden_set(Fiber.current, :__blocking__, true)
      Primitive.zr_fiber_after_fork
      Primitive.zr_gvl_after_fork
      Primitive.zr_autoload_after_fork
      Primitive.zr_poll_after_fork
    end

    # The forks that led to this process. A queue or condition variable
    # that saw fewer has waiters from the parent's threads, which this
    # process does not have (queue_fork_check).
    def forks
      Primitive.attr! :hidden
      @forks || 0
    end

    def boot
      Primitive.attr! :hidden
      @main = Primitive.zr_class_build(self)
      @main.send(:main!)
      @current = @main
      @threads << @main
    end

    # A safe point in compiled Ruby comes here when the kernel's poll
    # word is set (lib/zr/runtime/kernel/send.rb), so a thread that only computes
    # cannot starve its siblings. A thread with nobody waiting keeps its
    # turn. A tick that lands while the scheduler itself is choosing --
    # its polling of the waiters iterates, and every iteration is a
    # safe point -- is no turn: a switch inside a switch would queue a
    # thread that is parked, and lose it. Nor is one that lands while
    # the thread is finishing: queued, it would come back alive. Nor is
    # one that lands after a wait began and before its switch: the
    # thread sleeps already, and queued it would run with its deadline
    # still standing. The finalizers that a collection queued run here,
    # past these checks, since one may wait for another thread; one that
    # finds a check failing waits for the timer's next tick.
    def preempt
      Primitive.attr! :hidden
      return nil if @switching || @atomic || Primitive.zr_hidden_get(@current, :status) != :run

      came_back
      Primitive.zr_finalizers_due
      wake_due
      # A thread parked on a descriptor wakes when it is ready even while
      # others keep the run queue full, as ruby's timer thread checks.
      atomically { poll_waiters(0) } unless @io_waiters.empty?
      # An interrupt that came while the thread ran C without the GVL and
      # did not arrive there (region_leave) arrives here.
      @current.send(:interrupted)
      return nil if @queue.empty? || !@current.send(:quantum_spent?)

      @queue << @current
      switch
      nil
    end

    # Every sleeper whose deadline has passed joins the run queue.
    # `switch` reaches a sleeper only when the run queue empties, which
    # a thread that only computes never lets happen.
    def wake_due
      Primitive.attr! :hidden
      return nil if @sleepers.empty?

      now = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
      due = @sleepers.select { |deadline, _| deadline <= now }
      @sleepers = @sleepers.reject { |deadline, _| deadline <= now }
      due.each do |_, thread|
        thread.send(:timed_out)
        enqueue(thread)
      end
      nil
    end

    # Runs the next thread that can run: the run queue's head, else the
    # sleeper whose deadline comes first once it passes. With neither,
    # a deadly wait can be a deadlock, and a plain sleep waits forever.
    def switch(deadly = false)
      # The scheduler's own frame is the runtime's, not the program's, so
      # a thread parked here shows the line that waited, as CRuby shows.
      Primitive.attr! :hidden
      @switching = true
      from = @current
      loop do
        to = next_to_run(from, deadly)
        return to if to == :returned

        @switching = false
        unless to.equal?(from)
          handover(from, to)
          to.send(:take_over, from)
          signal_turn?(from)
        end
        # Handed the GVL while still asleep (region_enter, signal_turn?):
        # this thread waits for the others' deadlines and descriptors until
        # its own wait ends.
        break unless from.send(:sleeping?) && Primitive.zr_hidden_get(Thread, :current).equal?(from)

        @switching = true
      end
      switched(from)
    end

    # The thread that runs next: the run queue's head, else the sleeper
    # whose deadline comes first once it passes. With neither, a deadly
    # wait can be a deadlock, and a plain sleep waits forever. :returned when
    # the switch is over (a deadlock raised, or the GVL went free and came
    # back to `from`).
    def next_to_run(from, deadly)
      Primitive.attr! :hidden
      nap = FIRST_NAP
      while (to = @queue.shift).nil?
        next if came_back || signal_wakes_main
        if !@io_waiters.empty?
          poll_waiters(nap)
          wake_due
        elsif @sleepers.empty?
          stuck = deadly && deadlocked?
          @switching = false
          # Threads that run C without the GVL may come back to wake this
          # one: the GVL goes free until one does.
          unless @regions.empty?
            if Primitive.zr_gvl_release_idle(Primitive.zr_hidden_get(from, :status) == :dead) && !signal_turn?(from)
              switched(from)
              return :returned
            end

            @switching = true
            next
          end
          if stuck
            deadlock
            return :returned
          end

          @switching = true
          Primitive.zr_idle_sleep(nap)
        elsif (to = next_sleeper(nap))
          break
        end
        nap = longer_nap(nap)
      end
      to
    end

    # Whether `from`, the main thread, has the GVL for a signal that came
    # while it was free, and not from a switch: it is the running thread
    # then, asleep until signal_wakes_main.
    def signal_turn?(from)
      Primitive.attr! :hidden
      return false unless Primitive.zr_gvl_for_signal

      Primitive.zr_hidden_set(Thread, :current, from)
      true
    end

    # How long the next nap of a wait is, after one of `nap` nanoseconds.
    def longer_nap(nap)
      Primitive.attr! :hidden
      [nap * 2, LONGEST_NAP].min
    end

    # The milliseconds for one poll(2) of a wait that ends at `deadline`,
    # if at all (nil), and naps for `nap` nanoseconds.
    def nap_time(deadline, nap)
      Primitive.attr! :hidden
      nap = [nap, deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)].min if deadline
      nap > 0 ? (nap + 999_999) / 1_000_000 : 0
    end

    # rb_check_deadlock: whether every live thread waits for another one to
    # wake it. A signal can end a plain `sleep`, so the program goes on
    # with a thread in one.
    def deadlocked?
      Primitive.attr! :hidden
      !@ignore_deadlock && @threads.all? { |thread| !thread.alive? || thread.send(:stuck?) }
    end

    # Back in `from` after a switch.
    def switched(from)
      Primitive.attr! :hidden
      # A signal that came while another thread ran waits for the main
      # thread, which runs its command at its next safe point.
      Primitive.zr_trap_rearm if from.equal?(@main)
      from.send(:interrupted)
    end

    # rb_thread_call_without_gvl's start with native threads: the head of
    # the run queue takes the GVL while this thread runs the C on its own
    # OS thread. Returns the fiber to hand it to, false when it goes free
    # (no thread to run and nothing to watch), or nil when this thread
    # keeps it: it is the only one, or the scheduler is busy.
    def region_enter
      Primitive.attr! :hidden
      return nil if @threads.size == 1 || busy?

      from = @current
      to = @queue.shift
      # With no thread to run, a thread that sleeps with a deadline or on
      # a descriptor takes the GVL to watch them, still asleep (switch).
      watcher = to.nil? && (@sleepers.first&.last || @io_waiters.first&.last)
      @regions << from
      Primitive.zr_hidden_set(from, :fiber, Fiber.current)
      Primitive.zr_thread_event(EVENT_SUSPENDED, from)
      if watcher
        Primitive.zr_hidden_set(Thread, :current, watcher)
        return Primitive.zr_hidden_get(watcher, :fiber)
      end
      return false if to.nil?

      Primitive.zr_thread_event(EVENT_RESUMED, to)
      to.send(:take_turn)
      Primitive.zr_hidden_get(to, :fiber)
    end

    # The C returned and this thread, of root fiber `root`, holds the GVL
    # again: handed back by a switch, or taken while it was free (`took`).
    # A signal or an interrupt that came meanwhile arrives now with `check`,
    # as at the end of rb_nogvl, else at the next safe point.
    def region_leave(root, took, check)
      Primitive.attr! :hidden
      thread = @regions.find { |t| Primitive.zr_hidden_get(t, :root).equal?(root) }
      @regions.delete(thread)
      if took
        Primitive.zr_thread_event(EVENT_RESUMED, thread)
        thread.send(:take_turn)
      end
      if check
        Primitive.zr_trap_check
        thread.send(:at_blocking)
      elsif interrupted?(thread)
        Primitive.zr_poll_soon
      end
      nil
    end

    # Whether `thread` runs C without the GVL now.
    def in_region?(thread)
      Primitive.attr! :hidden
      @regions.include?(thread)
    end

    # The threads that came back from C without the GVL join the run
    # queue. Whether any did.
    def came_back
      Primitive.attr! :hidden
      roots = Primitive.zr_gvl_returned
      roots&.each do |root|
        thread = @regions.find { |t| Primitive.zr_hidden_get(t, :root).equal?(root) }
        enqueue(thread) if thread
      end
      !roots.nil?
    end

    # The events of a switch, in the order thread_sched_yield gives them:
    # `from` stops running (unless it ended, which told its own), is
    # ready again if it only yielded its turn, and `to` runs.
    def handover(from, to)
      Primitive.attr! :hidden
      if Primitive.zr_hidden_get(from, :status) != :dead
        Primitive.zr_thread_event(EVENT_SUSPENDED, from)
        Primitive.zr_thread_event(EVENT_READY, from) if @queue.include?(from)
      end
      Primitive.zr_thread_event(EVENT_RESUMED, to)
    end

    # A signal whose command no safe point ran wakes the main thread to run
    # it, unless that one waits inside the command of another signal.
    # Whether it did.
    def signal_wakes_main
      Primitive.attr! :hidden
      Primitive.zr_trap_pending(0) && !Primitive.zr_hidden_get(Signal, :__delivering__) && Thread.main.send(:signalled)
    end

    # The sleeper whose deadline comes first, once it passes; nil when the
    # wait ended before, for a signal, or after `nap` nanoseconds.
    def next_sleeper(nap)
      Primitive.attr! :hidden
      @sleepers.sort! { |a, b| a[0] <=> b[0] }
      deadline, thread = @sleepers.first
      left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
      return nil if left > 0 && (!Primitive.zr_idle_sleep([left, nap].min) || nap < left)

      @sleepers.shift
      thread.send(:timed_out)
      thread
    end

    # One wait on every descriptor that a thread parks on, for at most
    # `nap` nanoseconds, or as long as the first sleeper allows: each
    # thread whose descriptor became ready wakes. A wait that a signal cut
    # short wakes no thread, and the calling loop looks at the run queue
    # again.
    def poll_waiters(nap)
      Primitive.attr! :hidden
      waiters = @io_waiters.dup
      fds = waiters.map { |fd, _, _| fd }
      events = waiters.map { |_, wanted, _| wanted }
      # A thread back from C without the GVL writes to the GVL's pipe.
      if (wake = Primitive.zr_gvl_wake_fd)
        fds << wake
        events << IO::READABLE
      end
      ready = Primitive.zr_io_wait_fds(fds, events, nap_time(@sleepers.map(&:first).min, nap))
      if ready.is_a?(Integer)
        # A descriptor closed under its waiter: every waiter looks again.
        waiters.each { |_, _, thread| thread.wakeup if thread.send(:sleeping?) }
        return
      end
      waiters.zip(ready).each do |(_, _, thread), events|
        thread.wakeup if events.positive? && thread.send(:sleeping?)
      end
    end

    def watch(fd, events, thread)
      Primitive.attr! :hidden
      @io_waiters << [fd, events, thread]
    end

    def unwatch(thread)
      Primitive.attr! :hidden
      atomically { @io_waiters.reject! { |_, _, waiter| waiter.equal?(thread) } }
    end

    # A change to a list that the scheduler or a waiter list keeps runs
    # whole, as ruby's C runs under its lock. The core's own Array methods
    # are compiled Ruby, and a preemption in the middle of one would let
    # another thread change the same list.
    # Whether the scheduler chooses a thread or changes one of its lists
    # now, or the running fiber is backstage (kernel/backstage.rb): Ruby that
    # a safe point would run in the middle, a signal's command, must wait.
    def busy?
      Primitive.attr! :hidden
      @switching || @atomic || Primitive.zr_backstage_p
    end

    def atomically
      Primitive.attr! :hidden
      return yield if @atomic

      @atomic = true
      begin
        yield
      ensure
        @atomic = false
      end
    end

    # rb_notify_fd_close: each other thread that waits on `fd` gets an
    # IOError.
    def fd_closed(fd)
      Primitive.attr! :hidden
      @io_waiters.dup.each do |waited, _, thread|
        thread.raise(IOError, +"stream closed in another thread") if waited == fd && !thread.equal?(@current)
      end
    end

    def deadlock
      Primitive.attr! :hidden
      error = Primitive.zr_fatal_class.new(+"No live threads left. Deadlock?" << deadlock_report)
      raise error if @current.equal?(@main)

      @main.raise(error)
      switch
    end

    # debug_deadlock_check: each live thread, the threads that join it,
    # and where it waits.
    def deadlock_report
      Primitive.attr! :hidden
      live = @threads.select(&:alive?)
      out = +"\n#{live.size} threads, #{live.count { |t| t.send(:sleeping?) }} sleeps " \
             "current:#{address(@current)} main thread:#{address(@main)}\n"
      live.each do |thread|
        # Each thread has a native thread in ruby (th->nt), which the
        # report names by its pthread_t; green threads share one.
        native = Primitive.zr_thread_pthread(Primitive.zr_hidden_get(thread, :root))
        out << "* #{thread.inspect}\n   rb_thread_t:#{address(thread)} native:#{native ? format("0x%x", native) : address(@main)} int:0"
        # The mutex it waits for: the serial of the fiber that holds it,
        # and how many wait.
        mutex = Primitive.zr_hidden_get(thread, :__locking__)
        out << " mutex:#{Fiber.send(:serial_of, mutex.send(:owner))} cond:#{mutex.send(:waiters).size}" if mutex
        thread.send(:joiners).each { |joiner| out << "\n    depended by: tb_thread_id:#{address(joiner)}" }
        frames = Primitive.zr_fiber_backtrace_m(thread.send(:local_fiber), 0, -1)
        out << "\n   " << frames.to_a.join("\n   ") << "\n"
      end
      out
    end

    def address(thread)
      Primitive.attr! :hidden
      Primitive.zr_obj_head(thread)[/0x\h+/]
    end

    # Whether a thread other than the current one waits for its turn.
    def others_ready?
      Primitive.attr! :hidden
      !@queue.empty?
    end

    def enqueue(thread)
      Primitive.attr! :hidden
      atomically do
        unless @queue.include?(thread)
          @queue << thread
          Primitive.zr_thread_event(EVENT_READY, thread)
        end
      end
    end

    def dequeue(thread)
      Primitive.attr! :hidden
      atomically { @queue.delete(thread) }
    end

    def sleep_until(thread, deadline)
      Primitive.attr! :hidden
      @sleepers << [deadline, thread]
    end

    def awake(thread)
      Primitive.attr! :hidden
      atomically { @sleepers.reject! { |_, sleeper| sleeper.equal?(thread) } }
    end

    # A thread that ends leaves every list that could wake it.
    def forget(thread)
      Primitive.attr! :hidden
      atomically { @threads.delete(thread) }
      awake(thread)
      unwatch(thread)
    end

    # rb_thread_terminate_all, as a ractor's main thread ends: each other
    # thread of the ractor is killed, and its ensure clauses run, before
    # the ractor's end is known. No error of theirs is raised here.
    def terminate_others
      Primitive.attr! :hidden
      others = list.reject { |thread| thread.equal?(@current) }
      others.each { |thread| thread.send(:end_with_program) }
      others.each do |thread|
        @current.send(:wait_on, Primitive.zr_hidden_get(thread, :waiters), nil, true, thread) while thread.alive?
      end
    end
  end

  def initialize(*args, **kwargs, &block)
    Kernel.raise ThreadError, "already initialized thread - #{@block.source_location&.join(":")}" if @block
    Kernel.raise ThreadError, +"must be called with a block" unless block

    # thread_create_core: a thread starts in its creator's group, which
    # must not be frozen. A thread with none set is in the default group,
    # which this leaves unnamed: a program that never names ThreadGroup
    # does not have it.
    creator = Thread.current
    group = creator && Primitive.zr_hidden_get(creator, :group)
    Kernel.raise ThreadError, +"can't start a new thread (frozen ThreadGroup)" if group&.frozen?

    @group = group
    @block = block
    @args = args
    @kwargs = kwargs
    @status = :created
    @value = nil
    @exception = nil
    @locals = {}
    @variables = {}
    # A subclass's initialize may name the thread before it calls super.
    @name = nil unless defined?(@name)
    @report_on_exception = Thread.report_on_exception
    @abort_on_exception = false
    @killed = false
    @aborting = false
    @pending = nil
    # thread_create_core: the creator's handle_interrupt masks hold in the
    # new thread too, until it pushes its own.
    creator_masks = creator && Primitive.zr_hidden_get(creator, :masks)
    @masks = creator_masks.dup if creator_masks
    # ... and its priority.
    @priority = creator.priority if creator
    @kill_tag = Object.new
    @waiters = []
    # The ractor of the thread: its creator's (Ractor.start gives a
    # ractor's own task its number).
    @ractor = Primitive.zr_ractor_number_m
  end

  attr_reader :report_on_exception, :abort_on_exception

  def report_on_exception=(value)
    @report_on_exception = value ? true : false
  end

  def abort_on_exception=(value)
    @abort_on_exception = value ? true : false
  end
  attr_reader :name

  def name=(name)
    @name = name.nil? ? nil : Thread.send(:name_text, name)
    name
  end

  # The name of a thread or a ractor: StringValueCStr allows no NUL
  # character, then the name must be ASCII compatible.
  def self.name_text(name)
    Primitive.attr! :hidden
    text = Primitive.zr_str_operand(name)
    compatible = text.encoding.ascii_compatible?
    raise ArgumentError, +"string contains null byte" if compatible ? text.include?("\0") : text.codepoints.include?(0)
    raise ArgumentError, "ASCII incompatible encoding (#{text.encoding})" unless compatible

    text
  end
  private_class_method :name_text

  # The main thread that has ended its program reads as dead, though it
  # still waits for the other threads to end (`terminate_all`).
  def alive? = @status != :dead && !@ended

  def stop? = @status == :dead || @status == :sleep || @ended == true || Thread.send(:in_region?, self)

  # Whether the scheduler parks this thread, whatever `status` shows.
  def sleeping?
    Primitive.attr! :hidden
    @status == :sleep
  end

  # A killed thread that still runs its ensure clauses is aborting, unless
  # it sleeps there.
  # A kill or an exception that another thread sends changes nothing here
  # until this thread runs: one that slept still shows "sleep", and one
  # shows "aborting" only once it unwinds for the kill (th->to_kill).
  def status
    return false if @ended

    case @status
    when :dead then @exception ? nil : false
    when :sleep then +"sleep"
    else
      return +"sleep" if @interrupted_asleep || Thread.send(:in_region?, self)

      @aborting ? +"aborting" : +"run"
    end
  end

  def join(limit = nil)
    Kernel.raise ThreadError, +"Target thread must not be current thread" if equal?(Thread.current)
    Kernel.raise ThreadError, +"Target thread must not be main thread" if equal?(Thread.main) && !Thread.current.equal?(Thread.main)

    deadline = join_deadline(limit)
    # A thread is joinable once its body ends (th->value is set), before
    # its joiners wake and before it is dead.
    while alive? && !@joinable
      return nil if deadline && Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) >= deadline

      Thread.current.send(:wait_on, @waiters, deadline, true, self)
    end
    Kernel.raise @exception if @exception
    self
  end

  # thread_join_m: no limit, or one past what a timespec holds, waits
  # without end; a limit of zero or less waits for nothing.
  private def join_deadline(limit)
    Primitive.attr! :hidden
    return nil if limit.nil?

    seconds = Thread.send(:seconds, limit)
    return nil if seconds >= TIMESPEC_SECONDS_MAX

    Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) + (seconds.clamp(0.0, nil) * 1e9).to_i
  end

  TIMESPEC_SECONDS_MAX = 9.223372036854775807e18
  private_constant :TIMESPEC_SECONDS_MAX

  def value
    join
    @value
  end

  def kill
    return self if @status == :dead

    if @status == :created
      Thread.send(:dequeue, self)
      Primitive.zr_thread_cancel(@root)
      finish
    elsif equal?(Thread.current)
      Kernel.exit if equal?(Thread.main)
      kill_here
    elsif !@aborting
      @killed = true
      interrupt(KILL)
    end
    self
  end

  alias exit kill
  alias terminate kill

  # The end of the program kills a thread also where its ensure clauses
  # already run after a kill (RUBY_FATAL_THREAD_TERMINATED).
  private def end_with_program
    Primitive.attr! :hidden
    @aborting = false
    kill
  end

  # The exception is made here, with its cause from this thread's `$!`
  # (rb_exception_setup), and raised in the thread. A dead thread ignores
  # it. The value is nil, as ruby's.
  def raise(*args, **opts)
    return nil if @status == :dead

    exception = Exception.send(:setup, args, opts)
    # A thread that raises on itself queues the exception too, so a mask
    # may hold it back.
    Kernel.raise(exception) if equal?(Thread.current) && !masked?(exception)
    @raised_first = !@killed
    @pending = exception
    interrupt(exception)
    nil
  end

  def wakeup
    Kernel.raise ThreadError, +"killed thread" if @status == :dead

    if @status == :sleep
      @status = :run
      Thread.send(:awake, self)
      Thread.send(:enqueue, self)
    elsif @signalled
      # Up only for a signal's commands: the sleep they go back to ends.
      @woken = true
    end
    self
  end

  def run
    wakeup
    Thread.pass
    self
  end

  # Wakes this thread for a kill or an exception that another thread
  # sent. Until it runs, it still shows the status it had. A sleep goes on
  # when a mask holds back what was sent, as sleep_hrtime goes on.
  private def interrupt(sent)
    Primitive.attr! :hidden
    return if @status == :sleep && @sleeping && masked?(sent)

    @interrupted_asleep = true if @status == :sleep
    # A new interrupt sets ruby's flag again, so a kill that waited goes.
    @kill_waits = false
    # A thread that runs C without the GVL is stopped by the C's own
    # unblocking function, or a signal that ends its system call.
    Primitive.zr_region_unblock(@root) if Thread.send(:in_region?, self)
    wakeup
  end

  # Fiber-local storage, keyed by the fiber this thread runs, which is
  # the caller's fiber only where the caller is the thread itself.
  # The current fiber's `:__recursive_key__` is the recursion guards'
  # Hash (threadptr_local_aref), which keys and key? do not list.
  def [](key)
    key = Symbol.named(key)
    return Primitive.zr_recursive_hash if key == :__recursive_key__ && local_fiber.equal?(Fiber.current)

    @locals[local_fiber]&.[](key)
  end

  # A nil value removes the key, as rb_thread_local_aset does.
  def []=(key, value)
    key = Symbol.named(key)
    Kernel.raise FrozenError.new("can't modify frozen thread locals", receiver: self) if frozen?
    return Primitive.zr_recursive_hash_set(value) if key == :__recursive_key__ && local_fiber.equal?(Fiber.current)
    return @locals[local_fiber]&.delete(key) && nil if value.nil?

    (@locals[local_fiber] ||= {})[key] = value
  end

  def key?(key)
    key = Symbol.named(key)
    locals = @locals[local_fiber]
    locals ? locals.key?(key) : false
  end

  def keys
    @locals[local_fiber]&.keys || []
  end

  def fetch(*args)
    raise ArgumentError, wrong_arity(args.size, 1..2) unless args.size.between?(1, 2)

    key = Symbol.named(args.first)
    default = args.drop(1)
    locals = @locals[local_fiber] || {}
    # rb_thread_fetch: the KeyError's receiver is the thread.
    Kernel.raise KeyError.new("key not found: #{key.inspect}", receiver: self, key: key) unless block_given? || default.any? || locals.key?(key)
    return locals.fetch(key, *default) unless block_given?

    Primitive.zr_warn_here_m("block supersedes default value argument") unless default.empty?
    locals.fetch(key) { |k| yield k }
  end

  def thread_variable_get(key) = @variables[Symbol.named(key)]

  # rb_thread_variable_set: the frozen check comes before the key's. A nil
  # value deletes the key, so thread_variables no longer lists it.
  def thread_variable_set(key, value)
    Kernel.raise FrozenError.new("can't modify frozen thread locals", receiver: self) if frozen?

    key = Symbol.named(key)
    if value.nil?
      @variables.delete(key)
      return nil
    end

    @variables[key] = value
  end

  # True for a key whose value is not nil.
  def thread_variable?(key) = !@variables[Symbol.named(key)].nil?

  # Whether initialize set the thread up (Thread.new checks).
  def initialized?
    Primitive.attr! :hidden
    !@block.nil?
  end
  private :initialized?

  def thread_variables = @variables.keys

  # A frozen Thread still runs: CRuby keeps a thread's state in C fields,
  # which freezing leaves alone. zr keeps it in instance variables, so
  # freezing marks the thread instead, and the locals' writers check it.
  def freeze
    Primitive.attr! :hidden
    Primitive.zr_state_set(self, :__frozen__, true)
    self
  end

  def frozen?
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(self, :__frozen__) == true
  end

  # The place is that of the block (threadptr_invoke_proc_location). A
  # wait that only another thread can end, which counts toward a
  # deadlock, shows as sleep_forever (thread_status_name's detail).
  def inspect
    head = Primitive.zr_obj_head(self)
    head = "#{head}@#{@name}" if @name
    place = @block&.source_location
    head = "#{head} #{place.join(":")}" if place
    Primitive.zr_obj_form("#{head} #{stuck? && !@ended ? 'sleep_forever' : status || 'dead'}>")
  end

  # THREAD_STOPPED_FOREVER: whether only another thread can end this one's
  # wait.
  def stuck?
    Primitive.attr! :hidden
    @forever && sleeping?
  end

  # The threads that wait in a join of this one.
  def joiners
    Primitive.attr! :hidden
    @waiters.dup
  end

  alias to_s inspect

  # The priority scales a thread's turn, as CRuby's time quantum shifts by
  # it: a thread of priority n > 0 keeps its turn for 2**n timer ticks.
  # A tick is the shortest turn, so a negative priority runs as 0.
  def priority = @priority || 0

  # A safe point of this thread's turn: whether its quantum is spent.
  def quantum_spent?
    Primitive.attr! :hidden
    @ticks += 1 if Primitive.zr_turn_ticked
    @ticks >= 1 << priority.clamp(0, 3)
  end

  # The turn ends at the next safe point, as if all its ticks had come.
  def end_turn
    Primitive.attr! :hidden
    @ticks = 1 << 3
  end

  # rb_thread_priority_set: NUM2INT, clamped to -3..3.
  def priority=(value)
    @priority = Primitive.zr_index_operand_m(value).clamp(-3, 3)
  end

  def group = @group || ThreadGroup::Default

  # The frames of the thread, innermost first, and nil after it has
  # ended. The current thread returns them from the calling line, as
  # `caller` does; another thread is read where it is parked.
  # The current thread's frames start at this method's own, as ruby's
  # do. A Range selects from all of them.
  def backtrace(start = 0, length = nil)
    return length.nil? ? caller(start) : caller(start, length) if equal?(Thread.current)

    Thread::Backtrace::Location.send(:of_fiber, local_fiber, start, length, true) if alive?
  end

  def set_trace_func(hook) = TracePoint.send(:trace_func, hook, self, false, caller_locations(1, 1).first)

  def add_trace_func(hook)
    raise TypeError, +"trace_func needs to be Proc" unless hook.is_a?(Proc)

    TracePoint.send(:trace_func, hook, self, true, caller_locations(1, 1).first)
  end

  def backtrace_locations(start = 0, length = nil)
    return length.nil? ? caller_locations(start) : caller_locations(start, length) if equal?(Thread.current)

    Thread::Backtrace::Location.send(:of_fiber, local_fiber, start, length, false) if alive?
  end

  # The id of the thread's OS thread for as long as the thread lives.
  # Green threads share one OS thread, so each of those gets an id of
  # its own.
  def native_thread_id
    return nil if @status == :dead

    Primitive.zr_thread_native_id(@root) || (@native_thread_id ||= Thread.send(:next_native_id))
  end

  # Whether an exception or a kill that another thread sent waits for this
  # one.
  def pending_interrupt?(error = UNSET)
    killed = @killed && !@aborting
    return false if @pending.nil? && !killed
    return true if UNSET.equal?(error)
    Kernel.raise TypeError, +"class or module required for rescue clause" unless Module === error

    error === @pending || (killed && error === KILL)
  end

  private

  def local_fiber
    Primitive.attr! :hidden
    equal?(Thread.current) ? Fiber.current : @fiber
  end

  # Whether `fiber` is the thread's own; @fiber is where the thread
  # stopped.
  def root?(fiber)
    Primitive.attr! :hidden
    fiber.equal?(@root)
  end

  # A kill ends the thread where it runs. In a fiber that the thread
  # resumed, it ends that fiber first, each ensure on the way running,
  # and goes on in the fiber that resumed it, as ruby's kill crosses
  # fibers.
  def kill_here
    Primitive.attr! :hidden
    @killed = true
    # The unwind runs the ensure clauses, which a later switch must not
    # interrupt again.
    @aborting = true
    fiber = Fiber.current
    resumer = Primitive.zr_fiber_prev_m(fiber) unless root?(fiber)
    tag = resumer && Primitive.zr_hidden_get(fiber, :__kill__)
    throw @kill_tag unless tag

    Primitive.zr_hidden_set(resumer, :__action__, :thread_kill)
    throw tag
  end

  def at_blocking
    Primitive.attr! :hidden
    @blocking = true
    interrupted
  ensure
    @blocking = false
  end

  def push_mask(mask)
    Primitive.attr! :hidden
    (@masks ||= []) << mask
  end

  # The mask is removed, and anything it kept back arrives now.
  def pop_mask
    Primitive.attr! :hidden
    @masks.pop
    # A signal that came while this thread could run waits for its next
    # safe point, which is here (RUBY_VM_CHECK_INTS).
    Primitive.zr_trap_check
    interrupted
  end

  # Whether an exception waits rather than arrives: the innermost mask
  # that includes its class decides. `:on_blocking` lets it through while
  # the thread waits in a blocking call.
  def masked?(exception)
    Primitive.attr! :hidden
    return true if @finalizing && @finalizing.equal?(local_fiber)
    return false if @masks.nil?

    @masks.reverse_each do |mask|
      mask.each { |klass, how| return !(how == :immediate || (how == :on_blocking && @blocking)) if klass === exception }
    end
    false
  end

  def main!
    Primitive.attr! :hidden
    initialize { nil }
    @status = :run
    @root = @fiber = Fiber.current
    @armed = true
    @ticks = 0
  end

  def start
    Primitive.attr! :hidden
    # A thread's own fiber blocks, as every thread's root fiber does.
    @root = @fiber = Fiber.new(blocking: true) { body }
    # The fiber heads a thread of its own, so every fiber made on it
    # belongs to this thread.
    Primitive.zr_fiber_rehome(@fiber)
    Primitive.zr_thread_spawn(@root)
    Primitive.zr_preempt_arm(Thread, :preempt)
    Primitive.zr_thread_event(EVENT_STARTED, self)
    Thread.send(:enqueue, self)
    Primitive.zr_hidden_get(Thread, :threads) << self
  end

  # The fiber's block: the thread's block, with a kill caught and an
  # exception kept for `join`. When it ends, the joiners wake and the
  # next thread runs; this fiber never runs again.
  def body
    Primitive.attr! :hidden
    @status = :run
    TracePoint.send(:thread_event, :thread_begin, self)
    fatal = nil
    begin
      # rb_fatal's unwind, which no rescue stops, ends the thread with its
      # error, unreported (thread_start_func_2's TAG_FATAL).
      fatal = Primitive.zr_fatal_stop(proc do
        Primitive.zr_catch(@kill_tag, proc do
          # A kill or an exception that another thread sent arrives only
          # while the catch and the rescue are active. One that came before
          # waits for them here, and after them no body is left to stop.
          @armed = true
          begin
            throw @kill_tag if @killed
            # The thread raises the error again: its `exception` runs here.
            Kernel.raise @pending.exception if @pending
            begin
              Primitive.zr_task_root(@block)
              # Only keywords given go on: an empty `**` would keep a
              # lone Array whole.
              @value = @kwargs.empty? ? @block.call(*@args) : @block.call(*@args, **@kwargs)
            ensure
              close_scheduler
            end
          ensure
            @armed = false
          end
        end)
      end)
      @exception = fatal if fatal
    rescue Exception => e
      @exception = e
      # thread_start_func_2 reports no SystemExit.
      report(e) if @report_on_exception && !e.is_a?(SystemExit)
    end
    # After the scheduler is closed and before the joiners wake, which
    # is where thread_start_func_2 fires it, whether the body ended or
    # raised.
    TracePoint.send(:thread_event, :thread_end, self)
    TracePoint.send(:thread_ended, self)
    finish
    # A thread that forked is the child's main thread, so its end ends the
    # child, as the main thread's end does.
    Primitive.zr_proc_child_exit(@exception) if equal?(Thread.main)
    # thread_start_func_2: a TAG_FATAL's error goes on in the main thread.
    Thread.main.raise(fatal) if fatal
    # thread_do_start: a SystemExit, or any exception under abort_on_exception
    # or $DEBUG, goes on in the main thread.
    Thread.main.raise(@exception) if @exception && (@abort_on_exception || Thread.abort_on_exception || $DEBUG || @exception.is_a?(SystemExit))
    Thread.send(:switch)
    Primitive.zr_unimplemented(+"a finished thread that runs again")
  end

  def scheduler
    Primitive.attr! :hidden
    @scheduler
  end

  def scheduler=(scheduler)
    Primitive.attr! :hidden
    @scheduler = scheduler
  end

  # rb_fiber_scheduler_close: `scheduler_close`, else `close`, runs the
  # scheduler's fibers to their end, and the thread has none after.
  def close_scheduler
    Primitive.attr! :hidden
    scheduler = @scheduler or return
    begin
      if scheduler.respond_to?(:scheduler_close)
        scheduler.scheduler_close
      elsif scheduler.respond_to?(:close)
        scheduler.close
      end
    ensure
      @scheduler = nil
    end
  end

  # thread_sched_to_dead: the thread stops running and ends, as C's hooks
  # see.
  def finish
    Primitive.attr! :hidden
    Primitive.zr_thread_event(EVENT_SUSPENDED, self)
    Primitive.zr_thread_event(EVENT_EXITED, self)
    # The joiners wake while the thread still runs, as in
    # thread_start_func_2: a scheduler unblock that sleeps sleeps in it,
    # and a report from it shows the thread as it runs. THREAD_KILLED
    # comes after.
    @joinable = true
    wake_joiners
    Thread.send(:forget, self)
    @status = :dead
    Primitive.zr_fiber_ended_m(@root) if @root
  end

  # rb_threadptr_join_list_wakeup runs inside the thread's own tag, so an
  # error from a joiner's scheduler (its unblock) ends the thread with
  # that error, reported as one from the body is, and the rest of the
  # joiners still wake: each one that woke is left out of the next try.
  def wake_joiners
    Primitive.attr! :hidden
    Thread.send(:rouse, @waiters.dup)
  rescue Exception => e
    @exception = e
    report(e) if @report_on_exception && !e.is_a?(SystemExit)
    retry
  end

  def report(e)
    Primitive.attr! :hidden
    Primitive.zr_warn_line("#{inspect} terminated with exception (report_on_exception is true):")
    Primitive.zr_error_print_m(e)
  end

  # Control comes here from `from`: this thread's own fiber runs, from
  # wherever it stopped. With native threads, it runs on this thread's
  # OS thread, and `from`'s OS thread waits for its next turn, or ends
  # with `from`.
  def take_over(from)
    Primitive.attr! :hidden
    take_turn
    Primitive.zr_hidden_set(from, :fiber, Fiber.current)
    Primitive.zr_fiber_scheduler_switch(@fiber, Primitive.zr_hidden_get(from, :status) == :dead)
  end

  # This thread is the running one from here.
  def take_turn
    Primitive.attr! :hidden
    Primitive.zr_hidden_set(Thread, :current, self)
    @status = :run
    @interrupted_asleep = false
    @ticks = 0
    Primitive.zr_turn_ticked # one from before is not of this turn
  end

  # Back from a switch: a kill or an exception another thread sent
  # takes effect now.
  def interrupted
    Primitive.attr! :hidden
    return if !@armed || @relocking || Primitive.zr_backstage_p

    if raise_due?
      e = @pending
      @pending = nil
      # ruby clears the thread's interrupt flag as the error arrives, so a
      # kill queued behind it waits for the thread's next blocking call.
      @kill_waits = @killed
      # The thread raises the error again: its `exception` runs here, as
      # rb_threadptr_execute_interrupts calls it.
      Kernel.raise e.exception
    end
    kill_here if kill_due?
  end

  # Whether a kill or an exception that another thread sent would take
  # effect now.
  def interrupt_due?
    Primitive.attr! :hidden
    @armed && !@relocking && (raise_due? || kill_due?)
  end

  # The interrupts arrive in the order they were sent: an exception sent
  # before a kill ends the thread as that exception. One sent while the
  # kill unwinds replaces it, as an exception raised in an ensure replaces
  # the error that ran it.
  def raise_due?
    Primitive.attr! :hidden
    @pending && !masked?(@pending) && (!@killed || @raised_first || @aborting)
  end

  def kill_due?
    Primitive.attr! :hidden
    @killed && !@aborting && (@blocking || !@kill_waits) && !masked?(KILL)
  end

  # Sleep until `wakeup`, or until `deadline` nanoseconds on the
  # monotonic clock. A deadly wait counts toward a deadlock.
  # Sleeps until woken or the deadline; returns false on the deadline.
  def wait(deadline, deadly, resume: false)
    Primitive.attr! :hidden
    # Code backstage waits only for another thread's load of a library
    # that it needs. That thread runs meanwhile as at any other time.
    if Primitive.zr_backstage_p
      Primitive.zr_backstage(false)
      begin
        return wait(deadline, deadly, resume: resume)
      ensure
        Primitive.zr_backstage(true)
      end
    end
    @status = :sleep
    @forever = deadly && deadline.nil?
    @timed_out = false
    @woken = false
    @sleeping = resume
    Thread.send(:sleep_until, self, deadline) if deadline
    begin
      @blocking = true
      # An exception held for a blocking call, or a kill that waited for
      # one, arrives as the wait starts.
      interrupted if @pending || @kill_waits
      Thread.send(:switch, deadly && deadline.nil?)
    ensure
      @blocking = false
      # Still asleep: a signal's handler raised while this thread waited.
      if @status == :sleep
        @status = :run
        Thread.send(:awake, self)
      end
    end
    # Woken for a signal: its commands run here. A sleep then goes on
    # sleeping; any other wait returns, and its caller checks again what
    # it waits for.
    # A wakeup that came meanwhile ends the sleep, as it ends ruby's
    # sleep_forever loop.
    if @signalled
      begin
        Signal.send(:deliver)
      ensure
        @signalled = false
      end
      woken = @woken
      @woken = false
      return wait(deadline, deadly, resume: true) if resume && !@timed_out && !woken
    end
    # A signal that came while the scheduler chose this thread waited for
    # it (Signal.deliver); its command runs now, before the wait returns.
    Primitive.zr_trap_check
    !@timed_out
  end

  # A signal came while another thread ran: the main thread runs its
  # commands, so it wakes if it sleeps. Whether it woke. The timer thread
  # stops C that it runs without the GVL (zr_gvl_tick).
  def signalled
    Primitive.attr! :hidden
    return false unless @status == :sleep

    @signalled = true
    wakeup
    true
  end

  # rb_thread_call_without_gvl's wait: the C runs on a worker OS thread,
  # and this thread waits for the job's pipe (`fd`) as a blocking region,
  # so the others run. An interrupt (a raise, a kill, a signal) ends the
  # wait; the kernel then stops the C and waits for it before it goes on
  # (lib/zr/runtime/kernel/capi/thread.rb).
  def offload_wait(fd)
    Primitive.attr! :hidden
    wait_io(fd, IO::READABLE, nil, gives_way: true)
  end

  # rb_thread_wait_for_single_fd: the events of `events` that `fd` came
  # ready for, 0 once `deadline` (nanoseconds on the monotonic clock)
  # passes, or the negated errno.
  def wait_io(fd, events, deadline, gives_way: false)
    Primitive.attr! :hidden
    ready = wait_fds([fd], [events], deadline, gives_way:)
    ready.is_a?(Integer) ? ready : ready.first
  end

  # The events each descriptor of `fds` came ready for, from its row of
  # `events`; all zero once `deadline` passes; or the negated errno. A
  # thread alone waits in the system call itself, for one nap after the
  # other; among others it parks, and the scheduler polls for it while no
  # thread can run. A wakeup does not end the wait; a raise or a kill does.
  # A wait that the program asks for by name (IO.select, IO#wait) is a
  # blocking region, which `gives_way`; the check before a read or a write
  # is not.
  def wait_fds(fds, events, deadline, gives_way: false)
    Primitive.attr! :hidden
    give_way(fds, events) if gives_way && Primitive.zr_threaded
    nap = FIRST_NAP
    loop do
      over = deadline && deadline <= Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
      alone = !Primitive.zr_threaded || Thread.send(:alone?)
      Primitive.zr_trap_check if alone
      ready = Primitive.zr_io_wait_fds(fds, events, alone ? Thread.send(:nap_time, deadline, nap) : 0)
      return ready if ready.is_a?(Integer) || ready.any?(&:positive?) || over

      if alone
        nap = Thread.send(:longer_nap, nap)
      else
        watching(fds, events) { wait(deadline, false) }
      end
    end
  end

  # blocking_region_begin: a thread that starts a blocking call gives up
  # the GVL, so each other thread that can run takes its turn first, and
  # sees this one asleep while it does; a close of a descriptor it waits
  # on reaches it then too. Either way, an interrupt that waits for a
  # blocking call arrives here. A thread with a fiber scheduler keeps its
  # turn: its fibers move by transfer, which a switch here would cut into.
  def give_way(fds, events)
    Primitive.attr! :hidden
    return at_blocking if !@scheduler.nil? || Primitive.zr_backstage_p || !Thread.send(:others_ready?)

    Thread.send(:enqueue, self)
    watching(fds, events) { wait(nil, false) }
  end

  # The scheduler polls each descriptor for its events while the block
  # runs, and a close of one raises in this thread.
  def watching(fds, events)
    Primitive.attr! :hidden
    fds.zip(events) { |fd, wanted| Thread.send(:watch, fd, wanted, self) }
    yield
  ensure
    Thread.send(:unwatch, self)
  end

  # One park on `fd`: it ends when the scheduler finds `fd` ready, when
  # another thread wakes this one, or at `deadline` (monotonic
  # nanoseconds) if one is given. The caller checks again what it waits
  # for.
  def park_io(fd, events, deadline = nil)
    Primitive.attr! :hidden
    watching([fd], [events]) { wait(deadline, false) }
  end

  # Takes `mutex` back after Mutex#sleep or ConditionVariable#wait, as
  # mutex_lock_uninterruptible does: a kill or an exception that another
  # thread sends meanwhile waits until this thread has the lock, and then
  # takes effect.
  def relock(mutex)
    Primitive.attr! :hidden
    @relocking = true
    begin
      mutex.lock
    ensure
      @relocking = false
    end
    interrupted
  end

  # Wait on a list whose owner wakes its members. A non-blocking fiber
  # waits through its scheduler, which hears what it waits on.
  def wait_on(list, deadline, deadly, blocker = list)
    Primitive.attr! :hidden
    scheduler = Fiber.current_scheduler
    return Fiber.send(:block_on, scheduler, list, blocker, deadline) if scheduler

    list << self
    begin
      wait(deadline, deadly)
    ensure
      Thread.send(:atomically) { list.delete(self) }
    end
  end

  def timed_out
    Primitive.attr! :hidden
    @status = :run
    @timed_out = true
  end

  send(:boot)
end

# The value that `Process.detach` returns: a separate thread that waits
# for the child, so no zombie stays. Both are defined here, where Thread
# exists; CRuby gives the class no `new` of its own.
class Process::Waiter < Thread
  attr_reader :pid

  class << self
    undef_method :new
  end
end

module Process
  def detach(pid)
    pid = Primitive.zr_int_operand_m(pid)
    waiter = Primitive.zr_class_build(Waiter)
    Primitive.zr_hidden_set(waiter, :pid, pid)
    # detach_process_watcher: a pid that is no child ends the thread
    # with nil, and the thread keeps the pid as its :pid thread-local.
    waiter.send(:initialize) do
      Process.wait2(pid)&.last
    rescue Errno::ECHILD
      nil
    end
    waiter.send(:start)
    waiter[:pid] = pid
    waiter
  end
  module_function :detach
end

# Every thread is in one group; a group lists the threads of its own
# that still live, and an enclosed group takes no more.
class ThreadGroup
  def add(thread)
    raise TypeError, "wrong argument type #{conversion_name(thread)} (expected VM/thread)" unless thread.is_a?(Thread)
    raise ThreadError, +"can't move to the frozen thread group" if frozen?
    raise ThreadError, +"can't move to the enclosed thread group" if enclosed?
    raise ThreadError, +"can't move from the frozen thread group" if thread.group.frozen?
    raise ThreadError, +"can't move from the enclosed thread group" if thread.group.enclosed?

    Primitive.zr_hidden_set(thread, :group, self)
    self
  end

  def list = Thread.list.select { |thread| thread.group.equal?(self) }

  def enclose
    @enclosed = true
    self
  end

  def enclosed? = @enclosed ? true : false

  Default = new
end

class Fiber
  # A fiber that waits through its scheduler, as a thread waits in a
  # waiter list: waking it tells the scheduler to unblock it, once.
  class Blocked
    def initialize(scheduler, blocker, fiber)
      @scheduler = scheduler
      @blocker = blocker
      @fiber = fiber
      @woken = false
    end

    def status = @woken ? +"run" : +"sleep"

    # As Thread#sleeping?, which the lists that wake their waiters ask.
    def sleeping? = !@woken

    def woken? = @woken

    def wakeup
      Primitive.attr! :hidden
      return self if @woken

      claim
      unblock
      self
    end

    # The two halves of a wakeup: the claim marks the fiber woken, once;
    # unblock tells its scheduler.
    def claim
      Primitive.attr! :hidden
      @woken = true
    end

    def unblock
      Primitive.attr! :hidden
      @scheduler.unblock(@blocker, @fiber)
    end
  end
  private_constant :Blocked

  # A fiber starts with a copy of its maker's storage, its own copy of
  # the Hash it is given, or none yet for nil. Its block runs inside a
  # catch, so a kill throws to that tag: every ensure on the way runs
  # and no rescue sees it. rb_fiber_initialize_kw checks the storage,
  # then the block, then whether the fiber was made already.
  def initialize(blocking: false, pool: nil, storage: true, &block)
    table = storage.equal?(true) ? Fiber.current.storage : Fiber.send(:checked_storage, storage)&.dup
    Kernel.raise ArgumentError, +"tried to create Proc object without a block" unless block

    tag = Object.new
    # The first resume's keywords reach the block as keywords.
    # Only keywords given go on: an empty `**` would keep a lone Array
    # whole.
    __make__ do |*args, **kw|
      Primitive.zr_task_root(block)
      Primitive.zr_catch(tag, proc { kw.empty? ? block.call(*args) : block.call(*args, **kw) })
    end
    Primitive.zr_hidden_set(self, :__kill__, tag)
    Primitive.zr_hidden_set(self, :__block__, block)
    Primitive.zr_hidden_set(self, :__storage__, table)
    Primitive.zr_hidden_set(self, :__blocking__, blocking ? true : false)
    Primitive.zr_hidden_set(self, :__serial__, Fiber.send(:next_serial))
  end

  class << self
    # rb_ec_serial: each execution context's number, in the order they are
    # made. The main fiber's is 1.
    def next_serial
      Primitive.attr! :hidden
      serial = (Primitive.zr_hidden_get(Fiber, :__serials__) || 1) + 1
      Primitive.zr_hidden_set(Fiber, :__serials__, serial)
      serial
    end

    def serial_of(fiber)
      Primitive.attr! :hidden
      Primitive.zr_hidden_get(fiber, :__serial__) || 1
    end

    private :next_serial, :serial_of

    # rb_fiber_scheduler_interrupt_target_new: what a close gives the
    # scheduler's fiber_interrupt for a fiber that waits on the IO.
    def interrupt_target(fiber, exception)
      Primitive.attr! :hidden
      target = Primitive.zr_obj_alloc(Primitive.zr_hidden_get(Fiber, :__interrupt_target__))
      Primitive.zr_hidden_set(target, :__fiber__, fiber)
      Primitive.zr_hidden_set(target, :__exception__, exception)
      target
    end

    # The exception of a target whose operation still runs, else nil.
    def target_exception(target)
      Primitive.attr! :hidden
      Primitive.zr_hidden_get(target, :__exception__)
    end

    # rb_fiber_scheduler_interrupt_target_invalidate: the operation ended,
    # so the target interrupts nothing more.
    def invalidate_target(target)
      Primitive.attr! :hidden
      Primitive.zr_hidden_set(target, :__fiber__, nil)
      Primitive.zr_hidden_set(target, :__exception__, nil)
    end

    private :interrupt_target, :target_exception, :invalidate_target

    # 1 while the current fiber blocks, as CRuby counts the thread's
    # blocking fibers, and false while it does not.
    def blocking? = current.blocking? ? 1 : false

    # The block runs with the current fiber blocking.
    def blocking
      fiber = current
      return yield(fiber) if fiber.blocking?

      Primitive.zr_hidden_set(fiber, :__blocking__, true)
      begin
        yield fiber
      ensure
        Primitive.zr_hidden_set(fiber, :__blocking__, false)
      end
    end

    # The current thread's scheduler, which its non-blocking fibers hand
    # their blocking operations to.
    def scheduler = Thread.current.send(:scheduler)

    # The scheduler, while the current fiber does not block.
    def current_scheduler = current.blocking? || Primitive.zr_backstage_p ? nil : scheduler

    # rb_fiber_scheduler_set: the hooks every scheduler needs, checked
    # (fiber_interrupt too since ruby 4.1); the previous scheduler closed,
    # so its fibers finish under it.
    def set_scheduler(scheduler)
      unless scheduler.nil?
        %i[block unblock kernel_sleep io_wait fiber_interrupt].each do |hook|
          raise ArgumentError, "Scheduler must implement ##{hook}" unless scheduler.respond_to?(hook)
        end
      end
      Thread.current.send(:close_scheduler)
      Thread.current.send(:scheduler=, scheduler)
    end

    def schedule(...)
      scheduler = Thread.current.send(:scheduler) or raise RuntimeError, +"No scheduler is available!"

      scheduler.fiber(...)
    end

    # rb_nogvl with RB_NOGVL_OFFLOAD_SAFE: a call that may block, such as
    # open(2) or close(2), which a non-blocking fiber's scheduler runs on
    # its own terms through blocking_operation_wait. The call runs here
    # where the scheduler has no such hook or never runs the operation.
    def offloaded(&work)
      Primitive.attr! :hidden
      scheduler = current_scheduler
      return work.call unless scheduler.respond_to?(:blocking_operation_wait)

      operation = blocking_operation.new
      operation.send(:queue, work)
      scheduler.blocking_operation_wait(operation)
      operation.send(:finish) { work.call }
    end

    # Fiber::Scheduler::BlockingOperation, a class CRuby keeps unnamed:
    # `call` runs the operation once.
    def blocking_operation
      Primitive.attr! :hidden
      Primitive.zr_hidden_get(self, :__blocking_operation__) ||
        Primitive.zr_hidden_set(self, :__blocking_operation__, Class.new do
          def call
            raise RuntimeError, +"Blocking operation has already been executed!" unless @status == :queued
            raise RuntimeError, +"Blocking operation has no function to execute!" if @work.nil?

            @status = :executing
            @result = @work.call
            @status = :completed
            nil
          end

          private

          def queue(work)
            @work = work
            @status = :queued
          end

          # The operation's result, or the block's return value when the
          # operation never ran. In both cases it does not run again.
          def finish
            queued = @status == :queued
            @work = nil
            queued ? yield : @result
          end
        end)
    end
    private :offloaded, :blocking_operation

    # `Fiber.yield`: back to the resumer. What comes back is the next
    # resume's value, or the kill or the exception left for the fiber.
    def yield(*args) = take_action(__yield__(*args))

    # A read makes no storage.
    def [](key)
      key = Symbol.named(key)
      Primitive.zr_hidden_get(current, :__storage__)&.[](key)
    end

    # A nil value removes the key, as fiber_storage_set does.
    def []=(key, value)
      key = Symbol.named(key)
      return Primitive.zr_hidden_get(current, :__storage__)&.delete(key) && nil if value.nil?

      current.send(:storage_table)[key] = value
    end

    private

    # fiber_storage_validate: nil, or an unfrozen Hash keyed by Symbols.
    def checked_storage(storage)
      Primitive.attr! :hidden
      return nil if storage.nil?
      raise TypeError, +"storage must be a hash" unless storage.is_a?(Hash)
      raise FrozenError, +"storage must not be frozen" if storage.frozen?

      storage.each_key do |key|
        raise TypeError, "wrong argument type #{conversion_name(key)} (expected Symbol)" unless key.is_a?(Symbol)
      end
      storage
    end

    # A non-blocking fiber waits through its scheduler: it joins `list`
    # as a waiter the list's owner wakes with the scheduler's `unblock`.
    # Whether it was woken before `deadline`.
    def block_on(scheduler, list, blocker, deadline)
      Primitive.attr! :hidden
      waiter = Blocked.new(scheduler, blocker, current)
      list << waiter
      begin
        timeout = deadline && [(deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)) / 1e9, 0.0].max
        scheduler.block(blocker, timeout)
      ensure
        Thread.send(:atomically) { list.delete(waiter) }
      end
      waiter.woken?
    end

    # The main thread's scheduler runs its fibers to their end before
    # the program's exit handlers, as rb_ec_teardown closes it.
    def finalize_scheduler
      Primitive.attr! :hidden
      Thread.main.send(:close_scheduler)
    end

    # Back in the current fiber after it yielded or transferred away:
    # the value it was handed, or the kill or the exception left for it.
    def take_action(value)
      Primitive.attr! :hidden
      # fiber_check_killed: a killed main fiber ends the program as soon
      # as control comes back to it.
      return Primitive.zr_fiber_kill_main if Primitive.zr_hidden_get(current, :__killed__)

      action = Primitive.zr_hidden_get(current, :__action__)
      return value if action.nil?

      Primitive.zr_hidden_set(current, :__action__, nil)
      Thread.current.send(:kill_here) if action == :thread_kill
      Kernel.throw(Primitive.zr_hidden_get(current, :__kill__)) if action == :kill
      Kernel.raise(action)
    end
  end

  # `kill`: the fiber leaves where it yielded, running every ensure on
  # the way. A fiber that never ran ends where it is.
  def kill
    return self unless alive?
    return self if Primitive.zr_fiber_unborn_p(self) && Primitive.zr_fiber_terminate(self)

    # The root fiber of a thread other than the main one: the kill ends
    # the thread.
    thread = Thread.current
    thread.send(:kill_here) if thread.send(:root?, self) && !thread.equal?(Thread.main)
    return kill_main if Thread.main.send(:root?, self)

    tag = Primitive.zr_hidden_get(self, :__kill__)
    if equal?(Fiber.current)
      Kernel.throw(tag)
    else
      deliver(:kill)
    end
    self
  end

  # `resume`: runs the fiber until it yields or ends. A kill of the
  # thread that ended the fiber goes on here.
  def resume(...) = Fiber.send(:take_action, __resume__(...))

  # `transfer`: control moves to the fiber, which comes back with the
  # kill or the exception left for it, if any.
  def transfer(...) = Fiber.send(:take_action, __transfer__(...))

  # `raise`: the exception arrives in the fiber where it yielded, and
  # the return value is what the fiber does next.
  def raise(*args, **opts)
    exception = Exception.send(:setup, args, opts)
    Kernel.raise FiberError, +"cannot raise exception on unborn fiber" if Primitive.zr_fiber_unborn_p(self)
    return Kernel.raise(exception) if equal?(Fiber.current)

    deliver(exception)
  end

  # The frame records where the fiber is: none before it starts or after
  # it ends.
  def backtrace(start = 0, length = nil)
    return length.nil? ? caller(start) : caller(start, length) if equal?(Fiber.current)

    Thread::Backtrace::Location.send(:of_fiber, self, start, length, true)
  end

  def backtrace_locations(start = 0, length = nil)
    return caller_locations(start, length) if equal?(Fiber.current)

    Thread::Backtrace::Location.send(:of_fiber, self, start, length, false)
  end

  def inspect = Primitive.zr_fiber_inspect_m(self, Primitive.zr_hidden_get(self, :__block__))

  alias to_s inspect

  # A fiber that Fiber.new made blocks when it was told to; a thread's
  # own fiber always blocks.
  def blocking? = Primitive.zr_hidden_get(self, :__blocking__) != false

  def storage
    Kernel.raise ArgumentError, +"Fiber storage can only be accessed from the Fiber it belongs to" unless equal?(Fiber.current)

    # nil until a key is set.
    Primitive.zr_hidden_get(self, :__storage__)&.dup
  end

  def storage=(hash)
    Primitive.zr_warn_here_m("Fiber#storage= is experimental and may be removed in the future!")
    Kernel.raise ArgumentError, +"Fiber storage can only be accessed from the Fiber it belongs to" unless equal?(Fiber.current)

    Primitive.zr_hidden_set(self, :__storage__, Fiber.send(:checked_storage, hash)&.dup)
  end

  private

  # fiber_raise: the action reaches the fiber this one resumed, if any;
  # the current fiber raises it, a fiber that transferred away is
  # transferred to, and one that yielded is resumed.
  # The kill of the program's main fiber marks it first, as
  # rb_fiber_m_kill does, so a second kill does nothing. Killing itself
  # ends the program. A fiber it resumed raises an empty RuntimeError (the
  # kill's nil error, raised into the fiber that runs), and another
  # thread's kill is refused, as a resume of it is; either way the
  # program ends as control comes back to the main fiber.
  def kill_main
    Primitive.attr! :hidden
    return false if Primitive.zr_hidden_get(self, :__killed__)

    Primitive.zr_hidden_set(self, :__killed__, true)
    return Primitive.zr_fiber_kill_main if equal?(Fiber.current)
    raise FiberError, +"attempt to resume a transferring fiber" unless Thread.current.equal?(Thread.main)

    Kernel.raise RuntimeError, +""
  end

  def deliver(action)
    Primitive.attr! :hidden
    return Kernel.raise(action) if equal?(Fiber.current)

    resumed = Primitive.zr_fiber_resuming_m(self)
    # A kill of a fiber that resumed another ends that one first; this one
    # ends as control comes back to it.
    if resumed && action == :kill
      Primitive.zr_hidden_set(self, :__action__, :kill)
      return resumed.kill
    end
    return resumed.send(:deliver, action) if resumed

    Primitive.zr_hidden_set(self, :__action__, action)
    begin
      Primitive.zr_fiber_transferred_away_p(self) ? transfer : resume
    rescue FiberError
      # The fiber did not run, so the action is not left for it.
      Primitive.zr_hidden_set(self, :__action__, nil)
      Kernel.raise
    end
  end

  def storage_table
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(self, :__storage__) || Primitive.zr_hidden_set(self, :__storage__, {})
  end
end

# A mutex keeps its owner and its waiters in core-only state, which
# `freeze` does not freeze: a frozen Mutex still locks, as CRuby's
# C fields let it.
# scheduler.c's InterruptTarget: an anonymous class with no allocator. A
# target stands for a fiber that a close interrupts until its operation
# ends; after that it is not alive?, and raise and transfer do nothing.
Primitive.zr_hidden_set(Fiber, :__interrupt_target__, Class.new do
  Primitive.zr_undef_allocator(self)

  def alive?
    fiber = Primitive.zr_hidden_get(self, :__fiber__)
    fiber ? fiber.alive? : false
  end

  def raise(*args)
    fiber = Primitive.zr_hidden_get(self, :__fiber__)
    fiber&.raise(*args)
  end

  # interrupt_target_transfer: the fiber gets the close's exception.
  def transfer
    fiber = Primitive.zr_hidden_get(self, :__fiber__)
    return unless fiber&.alive?

    fiber.raise(Primitive.zr_hidden_get(self, :__exception__))
  end
end)

class Thread::Mutex
  def initialize
    Primitive.zr_state_set(self, :__owner__, nil)
    Primitive.zr_state_set(self, :__waiters__, [])
    nil
  end

  # A copy is a lock of its own, which nothing holds.
  def initialize_copy(_other)
    Primitive.attr! :hidden
    Primitive.zr_state_set(self, :__owner__, nil)
    Primitive.zr_state_set(self, :__waiters__, [])
  end

  def locked? = !owner.nil?

  def owned? = owner.equal?(Fiber.current)

  def try_lock
    return false if locked?

    Primitive.zr_state_set(self, :__owner__, Fiber.current)
    Primitive.zr_state_set(self, :__thread__, Thread.current)
    true
  end

  # rb_mutex_allow_trap: a lock of the runtime's own that a trap handler
  # may take (MUTEX_ALLOW_TRAP), such as the lock of the eval compiler's
  # load.
  def self.allow_trap(mutex, allow = true)
    Primitive.attr! :hidden
    Primitive.zr_hidden_set(mutex, :__allow_trap__, allow)
    mutex
  end
  private_class_method :allow_trap

  def lock
    # do_mutex_lock: the code that a trap interrupted may hold the lock.
    raise ThreadError, +"can't be called from trap context" if Signal.send(:trap_context?) && !Primitive.zr_hidden_get(self, :__allow_trap__)
    raise ThreadError, +"deadlock; recursive locking" if owned?

    while locked?
      # Without a scheduler, nothing can run the other fiber of this
      # thread that has the lock while this one waits (do_mutex_lock).
      if Fiber.current_scheduler.nil? && !Thread.ignore_deadlock && Primitive.zr_hidden_get(self, :__thread__).equal?(Thread.current)
        raise ThreadError, +"deadlock; lock already owned by another fiber belonging to the same thread"
      end

      # th->locking_mutex, which the deadlock report names.
      Primitive.zr_hidden_set(Thread.current, :__locking__, self)
      begin
        Thread.current.send(:wait_on, waiters, nil, true, self)
      ensure
        Primitive.zr_hidden_set(Thread.current, :__locking__, nil)
      end
    end
    Primitive.zr_state_set(self, :__owner__, Fiber.current)
    Primitive.zr_state_set(self, :__thread__, Thread.current)
    self
  end

  def unlock
    raise ThreadError, +"Attempt to unlock a mutex which is not locked" unless locked?
    raise ThreadError, +"Attempt to unlock a mutex which is locked by another thread/fiber" unless owned?

    Primitive.zr_state_set(self, :__owner__, nil)
    # A forked child keeps the parent's waiters, which are dead in it.
    waiters.reject! { |waiter| waiter.is_a?(Thread) && !waiter.alive? }
    waiters.first&.wakeup
    self
  end

  def synchronize
    lock
    begin
      yield
    ensure
      unlock
    end
  end

  # Release the lock, sleep, and take it back: the seconds slept, or
  # nil when the timeout ran out.
  def sleep(timeout = nil)
    Primitive.attr! :ruby
    # The duration is checked before the lock is released.
    Thread.send(:interval, timeout) unless timeout.nil?
    unlock
    begin
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
      deadline = timeout.nil? ? nil : started + (Thread.send(:interval, timeout) * 1e9).to_i
      scheduler = Fiber.current_scheduler
      woken = scheduler ? (scheduler.kernel_sleep(timeout); true) : Thread.current.send(:wait, deadline, true)
      woken ? ((Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - started) / 1e9).round : nil
    ensure
      Thread.current.send(:relock, self)
    end
  end

  private

  # The fiber that has the lock, or nil. A thread that ends releases
  # every lock it had (rb_threadptr_unlock_all_locking_mutexes), so a
  # lock whose thread has ended is free. The thread that is ending is
  # still the current one while it wakes its waiters, and a lock it
  # takes then is its own.
  def owner
    Primitive.attr! :hidden
    fiber = Primitive.zr_hidden_get(self, :__owner__)
    thread = Primitive.zr_hidden_get(self, :__thread__)
    return fiber if fiber.nil? || thread.nil? || thread.equal?(Thread.current) || thread.alive?

    Primitive.zr_state_set(self, :__owner__, nil)
    nil
  end

  # The threads waiting for the lock; an allocated mutex locks as a new
  # one does.
  def waiters
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(self, :__waiters__) || Primitive.zr_state_set(self, :__waiters__, [])
  end
end

class Thread::ConditionVariable
  def initialize
    @waiters = []
    nil
  end

  # The value that Mutex#sleep returns: the seconds slept, or nil on the timeout.
  def wait(mutex, timeout = nil)
    Primitive.attr! :ruby
    # rb_condvar_wait sends sleep(timeout) to what it is given, with the
    # thread in the list that signal wakes; a Mutex of the core is waited
    # on here.
    return duck_wait(mutex, timeout) unless mutex.is_a?(Thread::Mutex)

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    deadline = timeout.nil? ? nil : started + (Thread.send(:interval, timeout) * 1e9).to_i
    mutex.unlock
    begin
      woken = Thread.current.send(:wait_on, waiters, deadline, true)
    ensure
      Thread.current.send(:relock, mutex)
    end
    woken ? ((Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) - started) / 1e9).round : nil
  end

  def signal
    Thread.send(:rouse, waiters, 1)
    self
  end

  def broadcast
    Thread.send(:rouse, waiters.dup)
    self
  end

  private

  # A wait on what is no Mutex (Mutex_m's object): its sleep, while the
  # thread is listed, so signal and broadcast wake it as they wake a
  # thread in Mutex#sleep.
  def duck_wait(mutex, timeout)
    Primitive.attr! :hidden
    list = waiters
    me = Thread.current
    Thread.send(:atomically) { list << me }
    begin
      mutex.__send__(:sleep, timeout)
    ensure
      Thread.send(:atomically) { list.delete(me) }
    end
  end

  # The threads that wait, none in a forked child. A frozen condition
  # variable still waits, so the list is state that freeze does not lock.
  def waiters
    Primitive.attr! :hidden
    forks = Thread.send(:forks)
    unless Primitive.zr_hidden_get(self, :forks) == forks
      Primitive.zr_state_set(self, :forks, forks)
      Primitive.zr_state_set(self, :waiters, [])
    end
    @waiters
  end
end

class Thread::Queue
  # An allocated queue has waiters but no items, as struct rb_queue does.
  def self.allocate
    Primitive.attr! :hidden
    Primitive.zr_class_allocate(self).tap { |queue| queue.send(:waiters) }
  end

  # The first items convert through to_a, as rb_to_array takes them.
  def initialize(items = nil)
    unless items.nil? || items.is_a?(Array)
      raise TypeError, "can't convert #{conversion_name(items)} into Array" unless items.respond_to?(:to_a)

      converted = items.to_a
      raise TypeError, cant_convert_gives(items, "Array", :to_a, converted) unless converted.is_a?(Array)

      items = converted
    end
    # ring_buffer_init
    raise "cannot initialize twice" if @items

    @items = items ? items.dup : []
    @waiters = []
    nil
  end

  # queue_do_push: an allocated queue refuses before a closed one.
  def push(value)
    list = items
    raise ClosedQueueError, +"queue closed" if closed?

    list << value
    Thread.send(:rouse, waiters, 1)
    self
  end

  alias << push
  alias enq push

  def pop(non_block = false, timeout: nil)
    Primitive.attr! :ruby
    raise ArgumentError, +"can't set a timeout if non_block is enabled" if non_block && timeout

    deadline = timeout.nil? ? nil : Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) + (Thread.send(:seconds, timeout) * 1e9).to_i
    while items.empty?
      # queue_do_pop: a pop that may not wait fails before a closed queue's nil.
      raise ThreadError, +"queue empty" if non_block
      return nil if closed?
      return nil if deadline && Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) >= deadline

      Thread.current.send(:wait_on, waiters, deadline, true)
    end
    items.shift
  end

  alias shift pop
  alias deq pop

  # The flag is set before the queue is checked, so a queue that was only
  # allocated is closed although its close raises.
  def close
    unless @closed == true
      @closed = true
      items
      Thread.send(:rouse, waiters.dup)
    end
    self
  end

  def closed? = @closed == true

  def empty? = items.empty?

  def size = items.size

  alias length size

  def clear
    items.clear
    self
  end

  def num_waiting = items && waiters.size

  # A queue takes messages and gives them away, so a frozen one could do
  # neither: ruby refuses to freeze one at all. A SizedQueue is a queue,
  # and the refusal names whichever class it is.
  def freeze
    raise TypeError, "cannot freeze #{self}"
  end

  private

  # check_array: an allocated queue has no items until initialize.
  def items
    Primitive.attr! :hidden
    @items or raise TypeError, "#{inspect} not initialized"
  end

  # The threads that wait to pop, none in a forked child.
  def waiters
    Primitive.attr! :hidden
    if @forks != Thread.send(:forks)
      @forks = Thread.send(:forks)
      @waiters = []
    end
    @waiters
  end
end

class Thread::Queue
  # A queue's waiters belong to the queue, so ruby takes copying away.
  undef_method :initialize_copy

  def marshal_dump = raise(TypeError, "can't dump #{send(:class)}")
end

class Thread::ConditionVariable
  # Its waiters belong to it too, so ruby takes copying away.
  undef_method :initialize_copy

  def marshal_dump = raise(TypeError, "can't dump #{send(:class)}")
end

class Thread::SizedQueue < Thread::Queue
  def initialize(max)
    max = Primitive.zr_index_operand_m(max)
    raise ArgumentError, +"queue size must be positive" unless max > 0

    super()
    @max = max
    @pushers = []
    nil
  end

  # szqueue_ptr: each of these checks that the queue was initialized.
  def max = items && @max

  def max=(value)
    value = Primitive.zr_index_operand_m(value)
    raise ArgumentError, +"queue size must be positive" unless value > 0

    items
    @max = value
    Thread.send(:rouse, pushers.dup)
    value
  end

  def push(object, non_block = false, timeout: nil)
    Primitive.attr! :ruby
    value = object
    raise ArgumentError, +"can't set a timeout if non_block is enabled" if non_block && timeout

    deadline = timeout.nil? ? nil : Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) + (Thread.send(:seconds, timeout) * 1e9).to_i
    while items.size >= max
      raise ClosedQueueError, +"queue closed" if closed?
      raise ThreadError, +"queue full" if non_block
      return nil if deadline && Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) >= deadline

      Thread.current.send(:wait_on, pushers, deadline, true)
    end
    super(value)
  end

  alias << push
  alias enq push

  def pop(non_block = false, timeout: nil)
    Primitive.attr! :ruby
    value = super
    Thread.send(:rouse, pushers, 1)
    value
  end

  alias shift pop
  alias deq pop

  def close
    return self if closed?

    items
    super
    Thread.send(:rouse, pushers.dup)
    self
  end

  # Room for every pusher, so each one waiting wakes, as rb_szqueue_clear
  # wakes them.
  def clear
    super
    Thread.send(:rouse, pushers.dup)
    self
  end

  def num_waiting = items && (waiters.size + pushers.size)

  private

  # The threads that wait to push, none in a forked child.
  def pushers
    Primitive.attr! :hidden
    if @pusher_forks != Thread.send(:forks)
      @pusher_forks = Thread.send(:forks)
      @pushers = []
    end
    @pushers
  end
end

Mutex = Thread::Mutex
ConditionVariable = Thread::ConditionVariable
Queue = Thread::Queue
SizedQueue = Thread::SizedQueue
