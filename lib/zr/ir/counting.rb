# frozen_string_literal: true

module Zr
  module IR
    # Keeps the counts of `Analysis#uses` right while a pass changes the
    # operands. The pass sets `@uses` to them, and then reports its changes
    # as ones that keep the counts (`Function#changed!`). So the counts are
    # made one time for a row of passes.
    module Counting
      # @rbs @uses: Hash[String, Integer]

      private

      #: (String v, ?Integer count) -> void
      def read_more(v, count = 1) = @uses[v] = @uses.fetch(v, 0) + count

      # A value that nothing reads has no count.
      #: (String v, ?Integer count) -> void
      def read_less(v, count = 1)
        left = @uses.fetch(v) - count
        left.zero? ? @uses.delete(v) : @uses[v] = left
      end
    end
  end
end
