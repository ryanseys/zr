# frozen_string_literal: true

module Zr
  module Backend
    module Native
      # The registers that `Regalloc` gives out on one architecture. A
      # value that crosses a call gets one of `callee`, which a callee
      # saves; a value that crosses none gets one of `caller_saved` first. Each
      # pool lists its registers in the order that they go out, and a
      # freed register goes back to its place in that order. `args` are the
      # integer argument registers in order, where the entry block's
      # parameters arrive.
      class Pools
        # @rbs @saved: Set[register]
        # @rbs @rank: Hash[register, Integer]

        attr_reader :callee #: Array[register]
        attr_reader :caller_saved #: Array[register]
        attr_reader :args #: Array[register]
        # Where a call leaves its result, or nil when no value can stay there.
        attr_reader :result #: register?
        # What the save and the restore of one callee-saved register cost, in
        # loads.
        attr_reader :open_cost #: Float
        # Whether an operation writes its result over its first operand.
        attr_reader :two_address #: bool
        # The best register for the pointer of an indirect call, or nil.
        attr_reader :pointer #: register?
        # `{ opcode => registers }`: what the backend's code for an
        # instruction writes besides its result.
        attr_reader :clobbers #: Hash[IR::op, Array[register]]

        # @rbs callee: Array[register]
        # @rbs caller_saved: Array[register]
        # @rbs args: Array[register]
        # @rbs open_cost: Float
        # @rbs result: register?
        # @rbs two_address: bool
        # @rbs pointer: register?
        # @rbs clobbers: Hash[IR::op, Array[register]]
        # @rbs return: void
        def initialize(callee:, caller_saved:, args:, open_cost:, result: nil, two_address: false, pointer: nil, clobbers: {})
          @callee = callee.freeze
          @caller_saved = caller_saved.freeze
          @args = args.freeze
          @open_cost = open_cost
          @result = result
          @two_address = two_address
          @pointer = pointer
          @clobbers = clobbers.freeze
          @saved = callee.to_set.freeze
          @rank = callee.each_with_index.to_h.merge(caller_saved.each_with_index.to_h).freeze
          freeze
        end

        # Whether the callee saves `reg`.
        #: (register reg) -> bool
        def callee?(reg) = @saved.include?(reg)

        # The place of `reg` in its pool.
        #: (register reg) -> Integer
        def rank(reg) = @rank.fetch(reg)
      end
    end
  end
end
