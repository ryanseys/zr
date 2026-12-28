# frozen_string_literal: true

require_relative "terms"

module Zr
  module IR
    module Passes
      class Versions
        # Tells the slow ways of a function from the fast ones: the lowering
        # marks them. The way to a cold block is slow (`Block#cold`), and so is
        # one to a block for operands that are less common than those of the
        # path beside it (`Block#aside`).
        class Ways
          # @rbs @f: Function
          # @rbs @frequency: Frequency

          # The distance of a cold block.
          NEVER = 1 << 30

          #: (Function f, Frequency frequency) -> void
          def initialize(f, frequency)
            @f = f
            @frequency = frequency
          end

          # For each of `blocks` (a region, in reverse postorder) with more
          # than one target, whether the way to each of them is a slow one.
          # `back` is the header of the loop that `blocks` are the body of, or
          # nil. The ways out of that loop are not slow and not fast.
          #: (Array[Block] blocks, String? back) -> Hash[String, Array[bool]]
          def slow(blocks, back)
            inside = blocks.to_h { |b| [b.name, true] }
            far = {} #: Hash[String, Integer]
            found = {} #: Hash[String, Array[bool]]
            blocks.reverse_each do |b|
              at = b.insts.last.targets&.map { |to, _| distance(to, inside, far, back) }
              best = at&.compact&.min || 0
              far[b.name] = best
              found[b.name] = at.map { |d| !d.nil? && d > best } if at && at.size > 1
            end
            found
          end

          private

          # The number of less common blocks on the best way from `to` to the end
          # of the region.
          #: (String to, Hash[String, bool] inside, Hash[String, Integer] far, String? back) -> Integer?
          def distance(to, inside, far, back)
            return 0 if to == back
            return NEVER if @frequency.cold?(to)

            return if back && !inside.key?(to)

            # A target that is not in `far` starts the region again.
            rest = far.fetch(to, 0)
            @f.block_named(to).aside ? rest + 1 : rest
          end
        end
      end
    end
  end
end
