# frozen_string_literal: true

# Ractor: a separate task with a boundary around it. Every value that
# crosses the boundary is shareable or a copy of its whole graph, so two
# ractors never share a mutable object. The tasks are green, as every
# task in this runtime is. A program that measures results, not
# parallelism, gets the same results as ruby.
class Ractor
  class Error < RuntimeError
    # The message, then what the refusal went through to get to the object
    # that is not shareable (ractor_error_detailed_message).
    def detailed_message(*, **)
      message = super
      chain = Primitive.zr_hidden_get(self, :__reference_chain__)
      chain ? "#{message}#{chain}" : message
    end
  end
  class IsolationError < Error; end
  class ClosedError < StopIteration; end
  class MovedError < Error; end
  class RemoteError < Error
    # The ractor whose failure this represents.
    def ractor = Primitive.zr_hidden_get(self, :__ractor__)
  end
  class UnsafeError < Error; end

  # What a moved object becomes. CRuby swaps the class of the graph it
  # gave away, so the sender still has the cell and every message to it
  # is refused. These are all the methods of a husk.
  class MovedObject < BasicObject
    def !
      ::Ractor.__send__(:moved!)
    end

    def !=(_other)
      ::Ractor.__send__(:moved!)
    end

    def ==(_other)
      ::Ractor.__send__(:moved!)
    end

    def __id__
      ::Ractor.__send__(:moved!)
    end

    def __send__(*)
      ::Ractor.__send__(:moved!)
    end

    def equal?(_other)
      ::Ractor.__send__(:moved!)
    end

    def instance_eval(*)
      ::Ractor.__send__(:moved!)
    end

    def instance_exec(*)
      ::Ractor.__send__(:moved!)
    end

    def method_missing(*)
      ::Ractor.__send__(:moved!)
    end
  end

  # A port: one end of a message queue, which belongs to the ractor that
  # made it. Any ractor can send to a port; only its owner receives. A
  # port is shareable, so it is frozen. Its queue is state kept next to
  # the object, not an instance variable of it.
  class Port
    Primitive.zr_undef_alloc(self)

    # A new port of the current ractor. No `initialize` runs. A thread of
    # an ended ractor, which still runs its ensure clauses, gets no port.
    def self.new
      ractor = Ractor.current
      raise ClosedError, "The ractor has terminated" if Primitive.zr_hidden_get(ractor, :__ended__)

      of(ractor)
    end

    # A port of `ractor`. Its setup makes the default port here before
    # the ractor is current anywhere.
    def self.of(ractor)
      Primitive.attr! :hidden
      port = Primitive.zr_class_build(self)
      port.__send__(:seat, ractor)
      port
    end
    private_class_method :of

    # A message for the owner, copied over the boundary, or handed over
    # when the sender gives the graph up.
    def send(obj, move: false)
      raise ClosedError, "The port was already closed" if closed?

      queue << (move ? Ractor.__send__(:hand_over, obj) : Ractor.__send__(:copy, obj))
      Thread.__send__(:rouse, waiters.dup)
      self
    end

    alias << send

    # The next message, waited for. A port with nothing left to give and
    # no sender that can reach it any more is closed, and says so. A
    # `timeout` (seconds) that passes with no message gives nil.
    def receive(timeout: nil)
      mine!
      deadline = Ractor.__send__(:deadline, timeout)
      while queue.empty?
        raise ClosedError, "The port was already closed" if closed?
        return nil if Ractor.__send__(:passed?, deadline)

        Thread.current.__send__(:wait_on, waiters, deadline, true)
      end
      queue.shift
    end

    def close
      Primitive.zr_state_set(self, :__closed__, true)
      Thread.__send__(:rouse, waiters.dup)
      nil
    end

    # A port is also closed once the ractor that made it has ended
    # (ractor_notify_exit frees its ports).
    def closed? = Primitive.zr_hidden_get(self, :__closed__) || Primitive.zr_hidden_get(owner, :__ended__) ? true : false

    def inspect = "#<Ractor::Port to:##{Primitive.zr_hidden_get(owner, :__number__)} id:#{Primitive.zr_hidden_get(self, :__id__)}>"

    private

    # The port's state: its owner, and the owner's next port number (the
    # default port is 0, as ractor_genid_for_port counts them).
    def seat(ractor)
      Primitive.attr! :hidden
      Primitive.zr_state_set(self, :__queue__, [])
      Primitive.zr_state_set(self, :__waiters__, [])
      Primitive.zr_state_set(self, :__owner__, ractor)
      Primitive.zr_state_set(self, :__id__, Ractor.__send__(:next_port_id, ractor))
      Primitive.zr_state_set(self, :__closed__, false)
      freeze
    end

    def queue
      Primitive.attr! :hidden
      Primitive.zr_hidden_get(self, :__queue__)
    end

    def waiters
      Primitive.attr! :hidden
      Primitive.zr_hidden_get(self, :__waiters__)
    end

    # The ractor that made the port.
    def owner
      Primitive.attr! :hidden
      Primitive.zr_hidden_get(self, :__owner__)
    end

    def mine!
      Primitive.attr! :hidden
      return self if owner.equal?(Ractor.current)

      raise Error, "only allowed from the creator Ractor of this port"
    end

    # Whether a message waits, and the message: `Ractor.select` checks
    # its own ports this way, so it never parks on a full one.
    def waiting?
      Primitive.attr! :hidden
      !queue.empty?
    end

    def take_now
      Primitive.attr! :hidden
      queue.shift
    end
  end

  # The classes that hold a task or a lock, which no ractor can share.
  UNSHAREABLE = [Thread, Thread::Mutex, Thread::Queue, Thread::SizedQueue, Thread::ConditionVariable].freeze
  private_constant :UNSHAREABLE

  # Every ractor of this process but the main one, by number.
  RACTORS = {}
  private_constant :RACTORS

  # ractor_create's order: the shareable copy of the block, the name, the
  # ractor's number, then each argument as a message of its own.
  def self.new(*args, name: nil, &block)
    raise ArgumentError, "must be called with a block" unless block

    block = shareable_copy(block, nil)
    # The name is a String before anything starts, as ractor_init reads it.
    name = Primitive.zr_str_operand(name) unless name.nil?
    number = next_number
    ractor = Primitive.zr_class_build(self)
    start(ractor, number, args.map { |arg| copy(arg) }, block, caller(1, 1)&.first)
    name!(ractor, name) unless name.nil?
    ractor
  end

  # The number of a new ractor: one more than the last one, as
  # ractor_next_id counts them. A Ractor.new that fails on an argument
  # takes one too.
  def self.next_number
    Primitive.attr! :hidden
    number = (Primitive.zr_hidden_get(self, :__numbers__) || 1) + 1
    Primitive.zr_hidden_set(self, :__numbers__, number)
    number
  end
  private_class_method :next_number

  # rb_proc_ractor_make_shareable on a copy of the block, with `receiver`
  # as its self: what a ractor runs, and what a trap handler of a ractor
  # other than the main one becomes. The block itself does not change.
  def self.shareable_copy(block, receiver, lambda: false)
    Primitive.attr! :hidden
    walk = Walk.new(true)
    copy = Primitive.zr_proc_copy_m(block, lambda)
    walk.refuse! unless walk.share_proc(copy, receiver, block)
    copy
  end
  private_class_method :shareable_copy

  # A copy of the block that any ractor can call: frozen, with `self:`
  # as its self (nil unless given), and no Binding to reach its scope.
  def self.shareable_proc(**options, &block)
    raise ArgumentError, "tried to create Proc object without a block" unless block

    shareable(block, options, lambda: false)
  end

  # The same, and a literal block becomes a lambda.
  def self.shareable_lambda(**options, &block)
    raise ArgumentError, "tried to create Proc object without a block" unless block

    shareable(block, options, lambda: true)
  end

  # ractor_shareable_proc: the self must be shareable, and a Method's
  # Proc has no self to replace.
  def self.shareable(block, options, lambda:)
    Primitive.attr! :hidden
    unknown = options.keys - [:self]
    raise ArgumentError, "unknown keyword#{"s" if unknown.size > 1}: #{unknown.map(&:inspect).join(", ")}" unless unknown.empty?
    raise ArgumentError, "can not replace self of a Proc made by Method#to_proc" if options.key?(:self) && Primitive.zr_proc_method_m(block)

    receiver = options[:self]
    walk = Walk.new(false)
    walk.refuse!(IsolationError.new("self should be shareable: #{receiver}")) if walk.stop?(receiver)
    shareable_copy(block, receiver, lambda: lambda)
  end
  private_class_method :shareable

  # rb_obj_traverse: a walk over a graph that ends at the first object
  # that is not shareable. A walk that makes the graph shareable freezes
  # each object when it enters it. Every object of a graph that passes is
  # then marked shareable, the parts before what holds them.
  #
  # The walk keeps the way from the refused object to the root, one line
  # for each step, for the message of the error (rb_ractor_error_chain).
  class Walk
    # The most lines that a message shows whole, and what a longer way
    # shows of its two ends.
    WHOLE = 18
    HEAD = 9
    TAIL = 4

    attr_reader :chain, :looped

    # `outer` has the objects that a walk around this one is inside of.
    # `plain` escapes what is not ASCII, as a walk under the VM lock does.
    def initialize(making, outer: nil, plain: false)
      Primitive.attr! :hidden
      @making = making
      @outer = outer
      @plain = plain
      @seen = {}.compare_by_identity
      @passed = []
      @chain = []
      @looped = false
      @failure = nil
      @cause = nil
    end

    # Whether the whole graph passed; its objects are then shareable.
    def pass?(obj)
      Primitive.attr! :hidden
      return false if stop?(obj)

      @passed.each { |node| Primitive.zr_set_shareable_m(node) }
      true
    end

    # Raises the refusal, with the way to the object that caused it.
    def refuse!(error = @failure)
      Primitive.attr! :hidden
      Primitive.zr_hidden_set(error, :__reference_chain__, text) unless @chain.empty?
      raise error, cause: @cause if @cause

      raise error
    end

    def text
      Primitive.attr! :hidden
      return nil if @chain.empty?

      lines = @chain
      lines = [*lines.first(HEAD), "... #{lines.size - HEAD - TAIL} levels...", *lines.last(TAIL)] if lines.size > WHOLE
      lines.map { |line| "\n  #{line}" }.join
    end

    # obj_traverse_i
    def stop?(obj)
      Primitive.attr! :hidden
      return false if Ractor.__send__(:shared?, obj) || !stopped?(obj)

      @looped = true if @outer&.key?(obj)
      true
    end

    # rb_proc_ractor_make_shareable_continue: Ruby's rules for a shareable
    # Proc, in ruby's order. Its self must be shareable. It cannot write a
    # local outside itself, nor use `yield`. Every local that it reads
    # there must be bound once in its own scope, so the value that the
    # Proc copies is the only value of the local. That value must be
    # shareable. A Method's Proc needs a shareable receiver, and no other
    # Proc of the core can be shared but a Symbol's. A `receiver` replaces
    # the self. `shown` is the Proc that the error names.
    #
    # Ruby lists the locals in the order of its symbol table, which no
    # other ruby can know; here they are in the order of their first
    # declaration, and the read locals are checked from the last one.
    def share_proc(proc, receiver = (kept = true), shown = proc)
      Primitive.attr! :hidden
      return share_core_proc(proc, shown) if Primitive.zr_proc_core_m(proc)

      Primitive.zr_proc_rebind_m(proc, receiver) unless kept
      receiver = Primitive.zr_proc_self_m(proc)
      unless nested?(receiver) { note("from block's self (an instance of #{class_name(receiver)})") }
        return fail!(IsolationError.new("Proc's self is not shareable: #{shown}"))
      end

      share_locals(proc, shown) && Primitive.zr_proc_isolate_m(proc) && true
    end

    private

    def note(line)
      Primitive.attr! :hidden
      @chain << line
    end

    def fail!(error, cause = nil)
      Primitive.attr! :hidden
      @failure = error
      @cause = cause
      false
    end

    # Whether `obj` is shareable, as a walk of its own sees it. If it is
    # not, this walk takes the lines and the block adds one, unless the
    # way comes back to an object that this walk is inside of.
    def nested?(obj)
      Primitive.attr! :hidden
      walk = Walk.new(false, outer: @making ? @seen : @outer, plain: @plain)
      return true if walk.pass?(obj)

      unless walk.looped
        @chain.concat(walk.chain)
        yield
      end
      false
    end

    # The locals outside the Proc that it uses (env_copy).
    def share_locals(proc, shown)
      Primitive.attr! :hidden
      rows = Primitive.zr_proc_capture_rows_m(proc)
      written = rows.select { |_, write, _| write }.map(&:first)
      yields = Primitive.zr_proc_yields_m(proc)
      if yields || !written.empty?
        note("from #{shown_value(shown)}")
        return fail!(IsolationError.new("can not make a Proc shareable because it uses 'yield'.")) if written.empty?

        return fail!(IsolationError.new("can not make a Proc shareable because it accesses outer variables " \
                                        "(#{written.join(", ")})#{" and uses 'yield'" if yields}."))
      end
      return true if rows.empty?

      scope = Primitive.zr_proc_scope(proc)
      rows.reverse_each do |name, _, rebound|
        if rebound
          note("from #{shown_value(shown)}")
          return fail!(IsolationError.new("cannot make a shareable Proc because the outer variable '#{name}' may be reassigned."))
        end

        # An anonymous parameter (`*`, `**`, `&`) is a local that no
        # Binding names, so its slot is read by place.
        at = scope.send(:place, name.to_sym)
        value = Primitive.zr_binding_get(scope, at[0], at[1])
        walk = Walk.new(false, outer: @making ? @seen : @outer, plain: @plain)
        next if walk.pass?(value)

        @chain.concat(walk.chain) unless walk.looped
        note("from variable '#{name}' captured by #{shown_value(shown)}")
        return fail!(IsolationError.new("cannot make a shareable Proc because it can refer to an unshareable instance of " \
                                        "#{class_name(value)} from variable '#{name}'"))
      end
      true
    end

    # A Proc that the core makes, which CRuby writes in C: a Symbol's has
    # nothing to share, and a Method's keeps a shareable Method.
    def share_core_proc(proc, shown)
      Primitive.attr! :hidden
      method = Primitive.zr_proc_method_m(proc)
      if method
        receiver = method.receiver
        unless nested?(receiver) { note("from Method receiver (an instance of #{class_name(receiver)})") }
          return fail!(IsolationError.new("can not make a shareable Proc because the receiver of #{method.inspect} is not shareable"))
        end

        Primitive.zr_proc_rebind_m(proc, Primitive.zr_set_shareable_m(Primitive.zr_obj_clone(method, true)))
      elsif Primitive.zr_proc_c_level_m(proc)
        return fail!(IsolationError.new("can not make a shareable Proc from #{shown.inspect}"))
      end
      Primitive.zr_proc_isolate_m(proc)
      true
    end

    # obj_traverse_body
    def stopped?(obj)
      Primitive.attr! :hidden
      return true unless enter?(obj)
      # A Method is shared or refused whole, and so is what #freeze shared.
      # share_proc has just shared a Proc, but not its instance variables.
      return false if @seen.key?(obj) || Method === obj || (!(Proc === obj) && Ractor.__send__(:shared?, obj))

      @seen[obj] = true
      return true if state_stopped?(obj) || parts_stopped?(obj)

      @passed << obj
      false
    end

    # The instance variables, and what CRuby keeps as variables that have
    # no name: an Exception's message, cause and backtrace.
    def state_stopped?(obj)
      Primitive.attr! :hidden
      if Exception === obj
        message, cause, backtrace = Primitive.zr_exc_refs_m(obj)
        backtrace = Primitive.zr_class_build(Thread::Backtrace) if Primitive.zr_exc_rows_p_m(obj)
        if stop?(message) || stop?(cause) || stop?(backtrace)
          note("from an instance of #{class_name(obj)}")
          return true
        end
      end
      Primitive.zr_ivar_names_m(obj).each do |name|
        next unless stop?(Primitive.zr_hidden_get(obj, name))

        note("from #{plain(name.name)} on an instance of #{class_name(obj)}")
        return true
      end
      false
    end

    # What the class of the object itself stores, read as the C reads it,
    # with no `each` of a subclass.
    def parts_stopped?(obj)
      Primitive.attr! :hidden
      case obj
      when Array then array_stopped?(obj)
      when Hash then hash_stopped?(obj)
      when Range then members_stopped?(obj, %i[begin end], [obj.begin, obj.end], "")
      when Struct then members_stopped?(obj, STRUCT_MEMBERS.bind_call(obj), Ractor.__send__(:struct_values, obj), " (a Struct)")
      when Data then members_stopped?(obj, DATA_MEMBERS.bind_call(obj), Ractor.__send__(:struct_values, obj), "")
      # A Set's members are in its hidden table, as set.c's are in its struct.
      when Set
        obj.send(:table).each_key { |member| return true if stop?(member) }
        false
      when MatchData then stop?(obj.regexp)
      else false
      end
    end

    STRUCT_MEMBERS = Struct.instance_method(:members)
    DATA_MEMBERS = Data.instance_method(:members)

    def array_stopped?(obj)
      Primitive.attr! :hidden
      i = 0
      while i < Primitive.zr_ary_len_m(obj)
        if stop?(Primitive.zr_ary_at_m(obj, i))
          note("from Array element at index #{i}")
          return true
        end
        i += 1
      end
      false
    end

    def hash_stopped?(obj)
      Primitive.attr! :hidden
      if stop?(obj.default_proc || Primitive.zr_hash_default_value(obj))
        note(obj.default_proc ? "from Hash default proc" : "from Hash default value")
        return true
      end
      Primitive.zr_hash_foreach(obj) do |key, value|
        if stop?(key)
          note("from Hash key #{shown_value(key)}")
          return true
        end
        if stop?(value)
          note("from Hash value at key #{shown_value(key)}")
          return true
        end
      end
      false
    end

    def members_stopped?(obj, names, values, suffix)
      Primitive.attr! :hidden
      values.each_with_index do |value, i|
        next unless stop?(value)

        note("from member #{shown_value(names[i])} on an instance of #{class_name(obj)}#{suffix}")
        return true
      end
      false
    end

    # Whether the walk may go on into `obj`: it is frozen (now, for a walk
    # that makes the graph shareable), and of a kind that is shareable
    # when frozen.
    def enter?(obj)
      Primitive.attr! :hidden
      return Primitive.zr_frozen_p_m(obj) && (Method === obj ? nested?(obj.receiver) {} : !Ractor.unshareable?(obj)) unless @making
      return share_method(obj) if Method === obj
      return share_proc(obj) if Proc === obj
      return fail!(Error.new("can not make shareable object for #{obj.inspect}")) if Ractor.unshareable?(obj)

      frozen!(obj)
    end

    # make_shareable_check_shareable_freeze: the program's #freeze runs,
    # and one that raises or leaves the object unfrozen is an error.
    def frozen!(obj)
      Primitive.attr! :hidden
      return true if Primitive.zr_frozen_p_m(obj)

      begin
        obj.__send__(:freeze)
      rescue StandardError => e
        return fail!(Error.new("raised calling #freeze"), e)
      end
      Primitive.zr_frozen_p_m(obj) || fail!(Error.new("#freeze does not freeze object correctly"))
    end

    # A Method refers to its receiver but does not make it shareable
    # (RUBY_TYPED_FROZEN_SHAREABLE_NO_REC): the receiver must be shareable
    # already, and only the Method is frozen.
    def share_method(obj)
      Primitive.attr! :hidden
      return fail!(Error.new("can not make shareable object for #{obj.inspect} because it refers unshareable objects")) unless Ractor.shareable?(obj.receiver)
      return false unless frozen!(obj)

      Primitive.zr_set_shareable_m(obj)
      true
    end

    # rb_ractor_error_chain_class_name
    def class_name(obj)
      Primitive.attr! :hidden
      plain(MODULE_TO_S.bind_call(Primitive.zr_real_class(obj)))
    end

    # chain_inspect_obj: a value in a line, with no method of the program.
    def shown_value(obj)
      Primitive.attr! :hidden
      case obj
      when Symbol, NilClass, TrueClass, FalseClass then plain(obj.inspect)
      when Integer then obj.bit_length < 63 ? obj.to_s : ANY_TO_S.bind_call(obj)
      when String then plain(STRING_INSPECT.bind_call(obj))
      when Module then plain(MODULE_TO_S.bind_call(obj))
      when Proc then plain(PROC_TO_S.bind_call(obj))
      else plain(ANY_TO_S.bind_call(obj))
      end
    end

    def plain(text)
      Primitive.attr! :hidden
      @plain && !text.ascii_only? ? text.dump[1..-2] : text
    end

    ANY_TO_S = Kernel.instance_method(:to_s)
    MODULE_TO_S = Module.instance_method(:to_s)
    STRING_INSPECT = String.instance_method(:inspect)
    PROC_TO_S = Proc.instance_method(:to_s)
  end
  private_constant :Walk

  # The main ractor, which is the one the program starts in.
  def self.main
    @main ||= begin
      seat(Primitive.zr_class_build(self), 1, Thread.main)
    end
  end

  # The ractor this task belongs to: the main one until a task of a
  # ractor's own says otherwise.
  def self.current
    number = Primitive.zr_ractor_number_m
    number.zero? ? main : RACTORS[number]
  end

  def self.count = RACTORS.each_value.count { |ractor| live?(ractor) } + 1

  # rb_multi_ractor_p: once a second ractor has been made, the process
  # stays multi-ractor.
  def self.multi?
    Primitive.attr! :hidden
    !RACTORS.empty?
  end

  def self.main? = current.equal?(main)

  # ractor_unsafe_check: a method that CRuby defines while
  # RB_EXT_RACTOR_SAFE is false raises in any Ractor but main.
  def self.main_only!
    Primitive.attr! :hidden
    return if Primitive.zr_ractor_number_m.zero?

    raise UnsafeError, "ractor unsafe method called from not main ractor"
  end
  private_class_method :main_only!

  # rb_ractor_require: a non-main ractor's require runs on the main ractor,
  # which may read what the ractor cannot; its value or its error comes
  # back to the ractor.
  def self.on_main
    Primitive.attr! :hidden
    number = Primitive.zr_ractor_leave_m
    begin
      yield
    ensure
      Primitive.zr_ractor_enter_m(number) unless number.zero?
    end
  end
  private_class_method :on_main

  # A message from this ractor's own port.
  def self.receive(timeout: nil) = current.default_port.receive(timeout: timeout)

  class << self
    alias recv receive
  end

  # The first message in any of the ports, or the value of the first
  # ractor to end, with what gave it. The ractors are watched through one
  # port of their own (made in the current ractor, as ractor.rb makes it),
  # which gets each one's exit token. A `timeout` that passes gives nil.
  # Every port must belong to the current ractor.
  def self.select(*ports, timeout: nil)
    Primitive.attr! :sends_each
    raise ArgumentError, "specify at least one Ractor::Port or Ractor" if ports.empty?

    monitored = []
    others = []
    watch = nil
    begin
      ports.each do |arg|
        case arg
        when Ractor then monitored << arg
        when Port
          raise Error, "only allowed from the creating ractor" unless arg.__send__(:owner).equal?(current)

          others << arg
        else raise ArgumentError, "should be Ractor::Port or Ractor"
        end
      end
      unless monitored.empty?
        watch = Port.new
        monitored.each { |ractor| ractor.monitor(watch) }
      end
      port, message = first_message(watch ? [watch, *others] : others, deadline(timeout))
      return nil if port.nil?
      return [port, message] unless port.equal?(watch)

      ractor = message[0]
      [ractor, ractor.value]
    ensure
      if watch
        monitored.each { |ractor| ractor.unmonitor(watch) }
        watch.close
      end
    end
  end

  # The first message of `ports`, with the port it came from, or nil when
  # the deadline passes first. A closed port ends the wait, also when
  # another port has a message (ractor_selector_try_receive).
  def self.first_message(ports, deadline)
    Primitive.attr! :hidden
    loop do
      raise ClosedError, "The port was already closed" if ports.any?(&:closed?)

      port = ports.find { |one| one.__send__(:waiting?) }
      return [port, port.__send__(:take_now)] if port
      return nil if passed?(deadline)

      parked(ports, deadline)
    end
  end
  private_class_method :first_message

  # Sleeps until a send to any of the ports wakes this task, or the
  # deadline passes. Nothing else runs between the test above and the
  # park, so no message is missed.
  def self.parked(ports, deadline)
    Primitive.attr! :hidden
    me = Thread.current
    ports.each { |port| port.__send__(:waiters) << me }
    begin
      me.__send__(:wait, deadline, true)
    ensure
      ports.each { |port| port.__send__(:waiters).delete(me) }
    end
  end
  private_class_method :parked

  # The monotonic time in nanoseconds when a wait of `timeout` seconds
  # ends, read as rb_time_interval reads it, or nil to wait for good.
  def self.deadline(timeout)
    Primitive.attr! :hidden
    return nil if timeout.nil?

    Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) + (Thread.__send__(:interval, timeout) * 1e9).to_i
  end
  private_class_method :deadline

  def self.passed?(deadline)
    Primitive.attr! :hidden
    !deadline.nil? && Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond) >= deadline
  end
  private_class_method :passed?

  def self.[](key) = locals(current)[key.to_sym]

  # rb_ractor_local_storage_value_lookup: whether the current Ractor
  # holds `key` (a value of nil counts), and its value.
  def self.c_local(key)
    Primitive.attr! :hidden
    locals = locals(current)
    [locals.key?(key), locals[key]]
  end

  def self.[]=(key, value)
    locals(current)[key.to_sym] = value
  end

  def self.store_if_absent(key)
    locals = locals(current)
    key = key.to_sym
    locals.key?(key) ? locals[key] : (locals[key] = yield)
  end

  def self.make_shareable(obj, copy: false)
    return make_shareable(copy(obj, true)) if copy

    walk = Walk.new(true)
    walk.refuse! unless walk.pass?(obj)
    obj
  end

  # Whether every object reachable from `obj` is frozen. A number, a
  # symbol, a class and the three singletons are shareable as they are,
  # and so is an object that the runtime marked shareable (a Ractor, ENV,
  # an isolated Proc). A husk left by a move accepts no message, so it is
  # shareable. C data that holds a task, a lock or a handle on the system
  # is never shareable. A frozen Method is shareable when its receiver is
  # (RUBY_TYPED_FROZEN_SHAREABLE_NO_REC).
  def self.shareable?(obj)
    return true if shared?(obj)

    Primitive.zr_frozen_p_m(obj) && Walk.new(false).pass?(obj)
  end

  # Whether `obj` is shareable with no look at what it refers to.
  def self.shared?(obj)
    Primitive.attr! :hidden
    moved?(obj) || immutable?(obj) || Primitive.zr_shareable_mark_p_m(obj)
  end
  private_class_method :shared?

  # rb_ractor_raise_isolation_error_with_chain, for a value that another
  # ractor reads from a class: the error names the way to what is not
  # shareable in it.
  def self.unreadable!(value, message)
    Primitive.attr! :hidden
    walk = Walk.new(false, plain: true)
    return value if walk.pass?(value)

    walk.refuse!(IsolationError.new(message))
  end
  private_class_method :unreadable!

  # The value a shareable constant takes, when the compiler cannot see
  # that the value is a literal. Ruby demands a value that is already
  # shareable there.
  def self.ensure_shareable(value, name)
    Primitive.attr! :hidden
    raise IsolationError, "cannot assign unshareable object to #{name}" unless shareable?(value)

    value
  end

  # rb_check_ivar_modifiable's refusal, for an object that is shareable
  # but not frozen. The runtime calls this because the words are here.
  def self.isolation!(obj)
    Primitive.attr! :hidden
    raise IsolationError, "can't modify instance variables of a shareable #{Primitive.zr_real_class(obj)}"
  end

  # What a ractor cannot reach in a class that another ractor created,
  # in CRuby's words (class ownership). The runtime calls these, with the
  # class, a name and a value, because the words are here; a read gives
  # the value back when it is shareable.
  def self.foreign_class!(klass, _name, _value)
    Primitive.attr! :hidden
    # A singleton class is named by its object, with no dispatch.
    named = klass.singleton_class? ? klass.attached_object : klass
    raise IsolationError, "can not modify #{Module === named ? path(named) : ANY_TO_S.bind_call(named)} because it is created by another Ractor"
  end

  def self.const_read(owner, name, value)
    Primitive.attr! :hidden
    return value if shareable?(value)

    unreadable!(value, "can not access non-shareable objects in constant #{path(owner)}::#{name} of a class/module created by another Ractor.")
  end

  def self.const_write!(_owner, _name, _value)
    Primitive.attr! :hidden
    raise IsolationError, "can not set constants of classes/modules created by another Ractor"
  end

  def self.class_ivar_read(owner, name, value)
    Primitive.attr! :hidden
    return value if shareable?(value)

    unreadable!(value, "can not get unshareable values from instance variables of classes/modules created by another Ractor (#{name} from #{path(owner)})")
  end

  def self.class_ivar_write!(owner, name, _value)
    Primitive.attr! :hidden
    raise IsolationError, "can not set instance variables of classes/modules created by another Ractor (#{name} from #{path(owner)})"
  end

  def self.cvar_read(owner, name, value)
    Primitive.attr! :hidden
    return value if shareable?(value)

    unreadable!(value, "can not read non-shareable class variable #{name} of #{owner}, which was created by another Ractor")
  end

  def self.cvar_write!(owner, name, _value)
    Primitive.attr! :hidden
    raise IsolationError, "can not set class variable #{name} of #{owner}, which was created by another Ractor"
  end

  # init_copy_owner_check. A clone copies the singleton class first, so a
  # variable of that class that this ractor cannot read is the error.
  def self.foreign_copy!(klass, clone, _value)
    Primitive.attr! :hidden
    if clone
      meta = SINGLETON_CLASS.bind_call(klass)
      IVARS.bind_call(meta).each { |name| IVAR_GET.bind_call(meta, name) }
      CVARS.bind_call(meta, false).each { |name| CVAR_GET.bind_call(meta, name) }
    end
    raise IsolationError, +"can not copy a class/module created by another Ractor"
  end

  # A global that only the main ractor uses, or with nil, the table of them.
  def self.gvar_isolation!(name)
    Primitive.attr! :hidden
    raise IsolationError, +"can not access global variables from non-main Ractors" if name.nil?

    raise IsolationError, "can not access global variable #{name} from non-main Ractor"
  end

  # rb_class_path: a module's name as its constant gives it, which no
  # `to_s` of the program changes; rb_any_to_s for any other object.
  MODULE_TO_S = Module.instance_method(:to_s)
  # A singleton class has no such name, and shows its address.
  ANY_TO_S = Kernel.instance_method(:to_s)
  SINGLETON = Module.instance_method(:singleton_class?)
  SINGLETON_CLASS = Kernel.instance_method(:singleton_class)
  IVARS = Kernel.instance_method(:instance_variables)
  IVAR_GET = Kernel.instance_method(:instance_variable_get)
  CVARS = Module.instance_method(:class_variables)
  CVAR_GET = Module.instance_method(:class_variable_get)
  private_constant :MODULE_TO_S, :ANY_TO_S, :SINGLETON, :SINGLETON_CLASS, :IVARS, :IVAR_GET, :CVARS, :CVAR_GET

  def self.path(mod)
    Primitive.attr! :hidden
    (SINGLETON.bind_call(mod) ? ANY_TO_S : MODULE_TO_S).bind_call(mod)
  end
  private_class_method :path

  # The refusal a husk gives every message it still gets.
  def self.moved!
    Primitive.attr! :hidden
    raise MovedError, "can not send any methods to a moved object"
  end
  private_class_method :moved!

  # Whether `obj` is a husk a move left behind.
  def self.moved?(obj)
    Primitive.attr! :hidden
    !Primitive.zr_special_p_m(obj) && Primitive.zr_class_of(obj) == MovedObject
  end
  private_class_method :moved?

  def self.immutable?(obj)
    Primitive.attr! :hidden
    case obj
    when Integer, Float, Symbol, Module, Encoding, NilClass, TrueClass, FalseClass then true
    else false
    end
  end

  # The objects that CRuby keeps as C data that is not shareable when
  # frozen: a task, a lock, a handle on the system, or a scope.
  def self.unshareable?(obj)
    Primitive.attr! :hidden
    case obj
    when Thread, Thread::Mutex, Thread::Queue, Thread::SizedQueue, Thread::ConditionVariable, ThreadGroup, Monitor,
         Enumerator, Binding, Fiber, Random, TracePoint, Thread::Backtrace::Location, ObjectSpace::WeakMap,
         ObjectSpace::WeakKeyMap, IO::Buffer, IO, Dir, File::Stat, Encoding::Converter
      true
    else Primitive.zr_data_unshareable_p_m(obj) || unshareable_data?(Primitive.zr_real_class(obj))
    end
  end

  # A class whose objects CRuby keeps as T_DATA of a type that does not
  # set RUBY_TYPED_FROZEN_SHAREABLE, which make_shareable refuses frozen
  # or not. A port marks each such class of its C (StringIO, a psych
  # Parser, OpenSSL's types but BN and Config).
  def self.data_class!(klass)
    Primitive.attr! :hidden
    Primitive.zr_hidden_set(klass, :__unshareable_data__, true)
  end
  private_class_method :data_class!

  def self.unshareable_data?(klass)
    Primitive.attr! :hidden
    while klass
      return true if Primitive.zr_hidden_get(klass, :__unshareable_data__)

      klass = klass.superclass
    end
    false
  end
  private_class_method :unshareable_data?

  # Whether ruby keeps `obj` as C data (a T_DATA, or an IO's T_FILE).
  # ractor.c's courier copies such an object only through a dump hook,
  # and moves none of them but an IO.
  def self.c_data?(obj)
    Primitive.attr! :hidden
    case obj
    when IO, Set, Thread::Backtrace, TracePoint, ThreadGroup, Monitor, Dir, File::Stat, IO::Buffer, Enumerator::Yielder,
         Enumerator::Generator, ObjectSpace::WeakKeyMap, Binding, Encoding::Converter
      true
    else Marshal.__send__(:data_kind?, Primitive.zr_real_class(obj))
    end
  end
  private_class_method :c_data?

  # A value crossing the boundary (ractor_prepare_payload): a shareable
  # one by reference, any other as a copy of its whole graph. The whole
  # graph is checked first, so a refusal copies nothing and runs no hook;
  # it names the class of the value that was sent. `deeply` also copies a
  # shareable value, as `make_shareable(copy: true)` requires.
  def self.copy(value, deeply = false)
    Primitive.attr! :hidden
    return value if immutable?(value) || (!deeply && shareable?(value))
    raise Error, "can not copy #{Primitive.zr_class_of(value)} object." unless copyable?(value, {}.compare_by_identity, deeply)

    cross(value, {}.compare_by_identity, deeply)
  end
  private_class_method :copy

  # copy_courier_supported_p: whether the courier can carry the graph. C
  # data goes only through a dump hook, whose result is not walked here.
  def self.copyable?(value, seen, deeply)
    Primitive.attr! :hidden
    return true if immutable?(value) || (!deeply && shareable?(value)) || seen.key?(value) || location?(value)

    seen[value] = true
    if c_data?(value)
      return false unless hook(value)
    else
      each_ref(value) { |ref| return false unless copyable?(ref, seen, deeply) }
    end
    instance_refs(value) { |ref| return false unless copyable?(ref, seen, deeply) }
    true
  end
  private_class_method :copyable?

  # A backtrace's location: ruby copies a backtrace natively, so an
  # Exception's locations go with it as they are.
  def self.location?(value)
    Primitive.attr! :hidden
    Thread::Backtrace::Location === value
  end
  private_class_method :location?

  # The dump hook of C data, in Marshal's order (courier_hook_of). A Set
  # takes Marshal's compat path, which comes to the same as a copy of its
  # table.
  def self.hook(value)
    Primitive.attr! :hidden
    if value.respond_to?(:marshal_dump, true) then :marshal_dump
    elsif value.respond_to?(:_dump, true) then :_dump
    elsif Set === value then :compat
    elsif value.respond_to?(:_dump_data, true) then :_dump_data
    end
  end
  private_class_method :hook

  # The references of `value` that its kind keeps outside its instance
  # variables: an Array's elements, a Hash's keys, values and default
  # (a default proc is a Proc, which no courier carries), an Exception's
  # message, cause and backtrace.
  def self.each_ref(value)
    Primitive.attr! :hidden
    case value
    when Array then Primitive.zr_ary_len_m(value).times { |i| yield Primitive.zr_ary_at_m(value, i) }
    when Hash
      Primitive.zr_hash_foreach(value) do |key, part|
        yield key
        yield part
      end
      yield value.default_proc || value.default
    when Exception then Primitive.zr_exc_refs_m(value).each { |ref| yield ref }
    end
    nil
  end
  private_class_method :each_ref

  # The values of every instance variable of `value`, the runtime's
  # hidden ones too: a Struct's values, a Range's bounds, a MatchData's
  # String are kept there.
  def self.instance_refs(value)
    Primitive.attr! :hidden
    Primitive.zr_ivar_all_names_m(value).each { |name| yield Primitive.zr_hidden_get(value, name) }
    nil
  end
  private_class_method :instance_refs

  # The copy of a graph that `copyable?` passed. An object that appears
  # twice in the graph is copied once, so a cycle comes out a cycle. A
  # move (`given`) collects the nodes that the sender gives up.
  def self.cross(value, seen, deeply, given = nil)
    Primitive.attr! :hidden
    return value if immutable?(value) || (!deeply && shareable?(value)) || location?(value)
    return seen[value] if seen.key?(value)
    return hooked(value, seen, deeply) if !given && c_data?(value)
    # ractor.c copies a C extension's T_DATA with rb_obj_clone, so the
    # extension's initialize_copy copies its struct (date's).
    return seen[value] = value.clone if !given && Primitive.zr_data_p_m(value)

    copy = Primitive.zr_copy_cell(value)
    seen[value] = copy
    given << value if given
    fill(value, copy, seen, deeply, given)
    Primitive.zr_ivar_all_names_m(value).each do |name|
      Primitive.zr_state_set(copy, name, cross(Primitive.zr_hidden_get(value, name), seen, deeply, given))
    end
    copy.freeze if Primitive.zr_frozen_p_m(value)
    copy
  end
  private_class_method :cross

  # The parts of a copy that are not instance variables: the contents
  # that the class itself stores, which `zr_copy_cell` leaves empty.
  def self.fill(value, copy, seen, deeply, given)
    Primitive.attr! :hidden
    case value
    when String then copy.replace(value)
    when Array then Primitive.zr_ary_len_m(value).times { |i| copy << cross(Primitive.zr_ary_at_m(value, i), seen, deeply, given) }
    when Hash
      copy.compare_by_identity if value.compare_by_identity?
      Primitive.zr_hash_foreach(value) { |key, part| copy[cross(key, seen, deeply, given)] = cross(part, seen, deeply, given) }
      copy.default = cross(value.default, seen, deeply, given) unless value.default.nil?
    when Regexp then Primitive.zr_regexp_copy_from(copy, value)
    when Exception then Primitive.zr_exc_set_refs_m(copy, Primitive.zr_exc_refs_m(value).map { |ref| cross(ref, seen, deeply, given) })
    end
    nil
  end
  private_class_method :fill

  # C data, copied through its dump hook, as Marshal would carry it. The
  # receiving side's load runs here, at the send.
  def self.hooked(value, seen, deeply)
    Primitive.attr! :hidden
    klass = Primitive.zr_real_class(value)
    case hook(value)
    when :marshal_dump
      copy = seen[value] = Primitive.zr_class_allocate(klass)
      copy.__send__(:marshal_load, cross(value.__send__(:marshal_dump), seen, deeply))
    when :_dump then copy = seen[value] = klass.__send__(:_load, value.__send__(:_dump, -1))
    when :compat
      copy = seen[value] = Primitive.zr_copy_cell(value)
      Primitive.zr_ivar_all_names_m(value).each do |name|
        Primitive.zr_state_set(copy, name, cross(Primitive.zr_hidden_get(value, name), seen, deeply))
      end
    else
      copy = seen[value] = Primitive.zr_class_allocate(klass)
      copy.__send__(:_load_data, cross(value.__send__(:_dump_data), seen, deeply))
    end
    copy.freeze if Primitive.zr_frozen_p_m(value)
    copy
  end
  private_class_method :hooked

  # The values of a Struct or a Data, as the object stores them: none
  # yet for one that was only allocated.
  def self.struct_values(obj)
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(obj, :__values__) || []
  end
  private_class_method :struct_values

  # A value that the sender gives up to `receiver`: the receiver gets the
  # graph, with no singleton class in it, and every node that the sender
  # still points at becomes a husk. A graph with an
  # unmovable object in it is refused before anything moves, so the
  # sender keeps what it had.
  def self.hand_over(value)
    Primitive.attr! :hidden
    return value if immutable?(value) || shareable?(value)

    unmovable!(value, {}.compare_by_identity)
    given = []
    seen = {}.compare_by_identity
    copy = cross(value, seen, false, given)
    given.each do |node|
      node.__send__(:moved_into, seen[node]) if IO === node
      Primitive.zr_moved_m(node, MovedObject)
    end
    copy
  end
  private_class_method :hand_over

  # move_preflight: C data moves only when it is an IO.
  def self.unmovable!(value, seen)
    Primitive.attr! :hidden
    return if immutable?(value) || shareable?(value) || seen.key?(value) || location?(value)

    seen[value] = true
    raise Error, "can not move a #{Primitive.zr_real_class(value)} object" if c_data?(value) && !(IO === value)

    each_ref(value) { |ref| unmovable!(ref, seen) }
    instance_refs(value) { |ref| unmovable!(ref, seen) }
  end
  private_class_method :unmovable!

  def name = Primitive.zr_hidden_get(self, :__name__)

  def [](key) = Ractor.__send__(:locals, self)[key.to_sym]

  def []=(key, value)
    Ractor.__send__(:locals, self)[key.to_sym] = value
  end

  # The port every message to the ractor goes through, which the ractor
  # itself receives from.
  def default_port = Primitive.zr_hidden_get(self, :__port__)

  # A message for the ractor: its default port keeps it until the ractor
  # takes it, in the order it arrived.
  def send(...)
    Primitive.attr! :ruby
    default_port.send(...)
    self
  end

  alias << send

  # The return value of the ractor's block, after it ends, as it is: the
  # ractor that takes it owns it from then on. A failure in the block
  # arrives here wrapped, with the original as its cause. Only the first
  # ractor to ask (the successor) takes it, and only once.
  def value
    join
    Ractor.__send__(:take, self)
  end

  # Whether the ractor's block still runs.
  def alive? = !Primitive.zr_hidden_get(self, :__ended__) && Ractor.__send__(:live?, self)

  # Waits for the ractor to end, through the reply port of the current
  # ractor. A ractor that failed raises its failure here, which takes the
  # value.
  def join
    waiting = Ractor.current
    port = Ractor.__send__(:reply_port, waiting)
    begin
      Ractor.__send__(:watch, self, port)
      token = port.receive
    ensure
      Ractor.__send__(:release, waiting, port, token.nil?)
    end
    Ractor.__send__(:take, self) if token[1] == :aborted
    self
  end

  # Sends `[ractor, :exited]` on `port` when the ractor ends and its
  # block returned, `[ractor, :aborted]` when something was raised out of
  # it. A ractor that has already ended sends it immediately and returns
  # false. A ractor whose end has sent its tokens counts as ended, also
  # while its task still reports the error that ended it.
  def monitor(port)
    Ractor.__send__(:port!, port)
    Ractor.__send__(:watch, self, port)
  end

  def unmonitor(port)
    Ractor.__send__(:port!, port)
    Primitive.zr_hidden_get(self, :__monitors__).delete(port)
    self
  end

  # Closes the default port, which only the ractor that owns it may do.
  def close = default_port.close

  # What Object#require calls in a ractor that is not the main one. The
  # main ractor then calls `require` on nil with the path, as
  # rb_ractor_require does, so a require that the program redefines runs
  # there.
  def self._require(feature)
    return require(feature) if main?

    path = File.path(feature)
    on_main { nil.send(:require, path) }
  end

  class << self
    private

    # When the first ractor starts, Object gets a require of its own,
    # ahead of Kernel's and of any that a gem puts in Kernel: in a ractor
    # that is not the main one it calls Ractor._require.
    # The flag is a plain instance variable of Ractor, as in ruby, and
    # the call to Ractor._require is a send, so a program that redefines
    # it is heard.
    def _activated
      return if instance_variable_defined?(:@__ractor_require_alias_activated)

      Object.module_eval do
        alias_method :__ractor_original_require, :require
        def require(feature)
          if Ractor.main?
            super
          else
            Ractor.__send__(:_require, feature)
          end
        end
        private :require
      end
      instance_variable_set(:@__ractor_require_alias_activated, true)
    end
  end

  private def receive(timeout: nil) = default_port.receive(timeout: timeout)
  alias recv receive

  def inspect
    site = Primitive.zr_hidden_get(self, :__site__)
    text = +"#<Ractor:##{Primitive.zr_hidden_get(self, :__number__)}"
    text << " " << name if name
    text << " " << site if site
    "#{text} #{Ractor.__send__(:live?, self) ? 'running' : 'terminated'}>"
  end

  alias to_s inspect

  # A ractor's own state is in hidden slots, as CRuby keeps it in C
  # fields: a program sees no instance variable on a Ractor, and cannot
  # give it one (a Ractor is shareable). The class reads the state, so a
  # program that reopens Ractor and defines a method of the same name
  # (bootstraptest's `setup`) changes nothing here.

  def self.name!(ractor, text)
    Primitive.attr! :hidden
    Primitive.zr_hidden_set(ractor, :__name__, text.to_str.dup.freeze)
  end
  private_class_method :name!

  # The storage of `ractor`, which only the ractor itself may read.
  def self.locals(ractor)
    Primitive.attr! :hidden
    raise RuntimeError, "Cannot get ractor local storage for non-current ractor" unless ractor.equal?(current)

    Primitive.zr_hidden_get(ractor, :__locals__)
  end
  private_class_method :locals

  # How the ractor's block ended: :exited, or :aborted when something was
  # raised out of it.
  def self.token(ractor)
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(ractor, :__token__) || :exited
  end
  private_class_method :token

  # The number of the next port that `ractor` makes.
  def self.next_port_id(ractor)
    Primitive.attr! :hidden
    id = Primitive.zr_hidden_get(ractor, :__ports__) || 0
    Primitive.zr_hidden_set(ractor, :__ports__, id + 1)
    id
  end
  private_class_method :next_port_id

  # The state that every ractor has, the main one too: its number, its
  # task, its storage, its watchers and its port 0.
  def self.seat(ractor, number, task)
    Primitive.attr! :hidden
    Primitive.zr_set_shareable_m(ractor)
    Primitive.zr_hidden_set(ractor, :__locals__, {})
    Primitive.zr_hidden_set(ractor, :__monitors__, [])
    Primitive.zr_hidden_set(ractor, :__number__, number)
    Primitive.zr_hidden_set(ractor, :__thread__, task)
    Primitive.zr_hidden_set(ractor, :__port__, Port.__send__(:of, ractor))
    ractor
  end
  private_class_method :seat

  # Starts `ractor`'s task, which runs the block with the arguments.
  def self.start(ractor, number, args, block, where)
    Primitive.attr! :hidden
    seat(ractor, number, nil)
    # The first ractor ends single-ractor mode (cancel_single_ractor_mode).
    _activated unless multi?
    RACTORS[number] = ractor
    Primitive.zr_hidden_set(ractor, :__site__, where && where[0, where.index(":in ") || where.size])
    # The block's self is the ractor, as with ruby's isolated block. Its
    # own copy is rebound, so a block that the program still has keeps the
    # self it was written with.
    body = Primitive.zr_proc_rebind_m(block.dup, ractor)
    task = Thread.new do
      Primitive.zr_ractor_enter_m(number)
      # A ractor starts with no fiber storage of its creator's.
      Primitive.zr_hidden_set(Fiber.current, :__storage__, nil)
      # The ractor has a default thread group of its own, which its
      # threads start in.
      Primitive.zr_hidden_set(Thread.current, :group, ThreadGroup.new)
      begin
        answer = body.call(*args)
        Primitive.zr_hidden_set(ractor, :__token__, :exited)
        answer
      rescue Exception
        Primitive.zr_hidden_set(ractor, :__token__, :aborted)
        raise
      ensure
        ended(ractor)
      end
    end
    # The task is the ractor's, not a thread that the program requested,
    # so a report shows no line of its own for it.
    Primitive.zr_hidden_set(task, :site, nil)
    Primitive.zr_hidden_set(task, :ractor, number)
    Primitive.zr_hidden_set(ractor, :__thread__, task)
    ractor
  end
  private_class_method :start

  # The end of the ractor's task, in thread_start_func_2's order: the
  # ractor makes no more ports and its port closes (ractor_notify_exit),
  # its other threads are killed and run their ensure clauses
  # (rb_thread_terminate_all), and then everything watching it gets its
  # token.
  def self.ended(ractor)
    Primitive.attr! :hidden
    Primitive.zr_hidden_set(ractor, :__ended__, true)
    Primitive.zr_hidden_get(ractor, :__port__).close
    Thread.send(:terminate_others)
    monitors = Primitive.zr_hidden_get(ractor, :__monitors__)
    monitors.each { |port| port.send([ractor, token(ractor)]) unless port.closed? }
    monitors.clear
  end
  private_class_method :ended

  # ractor_monitor_check_port
  def self.port!(port)
    Primitive.attr! :hidden
    raise TypeError, "wrong argument type #{path(Primitive.zr_real_class(port))} (expected Ractor::Port)" unless Port === port
  end
  private_class_method :port!

  # ractor_monitor_port
  def self.watch(ractor, port)
    Primitive.attr! :hidden
    unless ractor.alive?
      port.send([ractor, token(ractor)])
      return false
    end
    Primitive.zr_hidden_get(ractor, :__monitors__) << port
    true
  end
  private_class_method :watch

  # ractor_reply_port_acquire: the port that `ractor` waits on in `join`,
  # which it makes once. Another thread that waits at the same time gets
  # a port of its own.
  def self.reply_port(ractor)
    Primitive.attr! :hidden
    return Port.new if Primitive.zr_hidden_get(ractor, :__reply_busy__)

    port = Primitive.zr_hidden_get(ractor, :__reply__) || Primitive.zr_hidden_set(ractor, :__reply__, Port.new)
    Primitive.zr_hidden_set(ractor, :__reply_busy__, true)
    port
  end
  private_class_method :reply_port

  # ractor_reply_port_release: a port that may still get a token is not
  # used again.
  def self.release(ractor, port, pending)
    Primitive.attr! :hidden
    return port.close unless port.equal?(Primitive.zr_hidden_get(ractor, :__reply__))

    Primitive.zr_hidden_set(ractor, :__reply_busy__, false)
    return unless pending

    Primitive.zr_hidden_set(ractor, :__reply__, nil)
    port.close
  end
  private_class_method :release

  def self.live?(ractor)
    Primitive.attr! :hidden
    Primitive.zr_hidden_get(ractor, :__thread__).alive?
  end
  private_class_method :live?

  # ractor_value: the value of the ended ractor, which the first ractor
  # to ask for it (the successor) takes once. A failure in the ractor is
  # ruby's RemoteError here, with the failure as its cause.
  def self.take(ractor)
    Primitive.attr! :hidden
    successor = Primitive.zr_hidden_get(ractor, :__successor__)
    if successor.nil?
      successor = current
      Primitive.zr_hidden_set(ractor, :__successor__, successor)
    end
    raise Error, "Only the successor ractor can take a value" unless successor.equal?(current)
    raise Error, "The value was already taken" if Primitive.zr_hidden_get(ractor, :__taken__)

    Primitive.zr_hidden_set(ractor, :__taken__, true)
    begin
      Primitive.zr_hidden_get(ractor, :__thread__).value
    rescue Exception
      error = RemoteError.new("thrown by remote Ractor.")
      Primitive.zr_hidden_set(error, :__ractor__, ractor)
      raise error
    end
  end
  private_class_method :take
end
