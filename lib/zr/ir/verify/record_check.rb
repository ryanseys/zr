# frozen_string_literal: true

require_relative "../function"
require_relative "../record_words"

module Zr
  module IR
    module Verify
      class Error < StandardError; end

      # Checks a function's record (`Function#record`) in the finished code,
      # with nothing from the pass that placed its stores
      # (`Passes::Records`). On each way to a call that sees the record, or
      # that gets its address:
      # - each word of the header has a value,
      # - the word at `live` has a constant that the check knows, and each
      #   slot that it names has a value, and none is a double,
      # - the record is in its chain on all ways, or on none.
      # A load reads a word that has a value, and a return leaves the
      # record out of the chain.
      class RecordCheck
        # @rbs @f: Function
        # @rbs @record: Record
        # @rbs @at: Hash[String, Integer]
        # @rbs @effects: Hash[String, Integer]
        # @rbs @constants: Hash[String, Integer]
        # @rbs @changed: bool

        # What is known at a point: the words that have a value, as a mask;
        # the constant in the word at `live`, or nil; and whether the record
        # is in the chain, `:out`, `:in`, or `:mixed`.
        # @rbs skip
        State = Struct.new(:stored, :live, :chain)

        #: (Function f) -> void
        def initialize(f)
          @f = f
          @record = f.record #: Record
          @effects = f.callees.to_h { |c| [c.fn, c.effects] }
          @constants = {}
          f.blocks.each { |b| b.insts.each { |i| @constants[i.results[0]] = i.args[0] if i.op == :iconst } }
        end

        #: () -> void
        def check
          words = RecordWords.new(@f)
          return unless words.usable?

          @at = words.at
          into = { @f.entry_block.name => State.new(0, nil, :out) }
          order = @f.analysis.rpo
          loop do
            @changed = false
            order.each do |b|
              state = into.fetch(b.name).dup
              b.insts.each { |i| step(i, state) }
              b.insts.last.targets&.each { |to, _| meet(into, to, state) }
            end
            break unless @changed
          end
          order.each do |b|
            state = into.fetch(b.name)
            b.insts.each do |i|
              examine(b, i, state)
              step(i, state)
            end
          end
        end

        private

        # Adds a way to the block `to`: only what each way knows is known
        # there.
        #: (Hash[String, State] into, String to, State state) -> void
        def meet(into, to, state)
          was = into[to]
          now = if was
                  State.new(was.stored & state.stored, was.live == state.live ? was.live : nil, was.chain == state.chain ? was.chain : :mixed)
                else
                  state.dup
                end
          return if now == was

          into[to] = now
          @changed = true
        end

        #: (Inst i, State state) -> void
        def step(i, state)
          return unless i.op == :store

          if (at = @at[i.args[1]])
            state.stored |= 1 << ((at + i.offset) / 8)
            state.live = @constants[i.args[0]] if at + i.offset == @record.live
          elsif i.flags == Inst::LINK then state.chain = :in
          elsif i.flags == Inst::UNLINK then state.chain = :out
          end
        end

        #: (Block b, Inst i, State state) -> void
        def examine(b, i, state)
          case i.op
          when :load
            at = @at[i.args[0]]
            stored(b, i, state, [at + i.offset]) if at
          when :store
            stored(b, i, state, [0]) if i.flags == Inst::LINK && !@at.key?(i.args[1])
          when :return
            wrong(b, i, "returns with its record in the chain") unless state.chain == :out
          when :call, :call_indirect
            unless i.args.any? { |a| (at = @at[a]) && at < @record.values }
              effects = i.op == :call ? @effects.fetch(i.callee) : Effects::ALL
              return if state.chain == :out || !effects.anybits?(@record.sees)

              wrong(b, i, "is called with the record in the chain on some ways only") if state.chain == :mixed
            end
            live = state.live or wrong(b, i, "is called, but the slots in use are not known")
            slots = slots(live)
            wrong(b, i, "takes a double for a Value") if slots.any? { |offset| @record.doubles.cover?(offset) }
            stored(b, i, state, Array.new(@record.values / 8) { |n| 8 * n } + slots)
          end
        end

        # The offsets of the slots that the word `live` names (`zr_live_slot`).
        #: (Integer live) -> Array[Integer]
        def slots(live)
          named = live.even? ? (0...(live >> 1)) : (0..live.bit_length).select { |n| live[n + 1] == 1 }
          named.map { |n| @record.values + (8 * n) }
        end

        # Fails unless each of the words at `offsets` has a value. Code with
        # an Env writes the shared slots through another address.
        #: (Block b, Inst i, State state, Array[Integer] offsets) -> void
        def stored(b, i, state, offsets)
          at = offsets.find { |offset| state.stored[offset / 8].zero? && @record.shared.none? { |r| r.cover?(offset) } }
          wrong(b, i, "reads the word at #{at} of the record, which has no value on some way") if at
        end

        #: (Block b, Inst i, String what) -> bot
        def wrong(b, i, what)
          raise Error, "#{@f.name}: #{b.name}: #{i.op} #{i.callee} #{what}"
        end
      end
    end
  end
end
