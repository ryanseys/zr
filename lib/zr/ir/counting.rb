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

      # Makes `i` read `to` in place of `from`.
      #: (Inst i, String from, String to) -> void
      def read_instead(i, from, to)
        count = replace(i.args, from, to)
        i.targets&.each_with_index do |(name, args), k|
          next unless args.include?(from)

          # Two jumps can share the pair, so this makes a new one.
          args = args.dup
          count += replace(args, from, to)
          i.targets[k] = [name, args]
        end
        return if count.zero?

        read_more(to, count)
        read_less(from, count)
      end

      # Returns how many it replaced.
      #: (Array[untyped] args, String from, String to) -> Integer
      def replace(args, from, to)
        count = 0
        args.each_with_index do |a, k|
          next unless a == from

          args[k] = to
          count += 1
        end
        count
      end
    end
  end
end
