# frozen_string_literal: true

require_relative "../../ir/function"

module Zr
  module Backend
    module Native
      # The points of a function (`Ranges`) as bits, to test whether a
      # register is free where a value is live. A block has one word for each
      # BITS of its points. So each word is a small Integer, also for a block
      # with thousands of instructions, and no test makes an object.
      class Grid
        # @rbs @first: Array[Integer]
        # @rbs @size: Integer

        BITS = 60
        FULL = (1 << BITS) - 1

        #: (IR::Function f) -> void
        def initialize(f)
          @first = []
          @size = 0
          f.blocks.each do |b|
            @first << @size
            @size += (2 * b.insts.size / BITS) + 1
          end
        end

        # The words of one register, which nothing takes yet.
        #: () -> Array[Integer]
        def words = Array.new(@size, 0)

        # The bits of `[block, first point, last point, block, ...]`, as
        # `[word, bits, word, bits, ...]`.
        #: (Array[Integer] pieces) -> Array[Integer]
        def cells(pieces)
          cells = [] #: Array[Integer]
          k = 0
          while k < pieces.size
            word = @first[pieces[k]]
            from = pieces[k + 1]
            to = pieces[k + 2]
            if from >= BITS
              word += from / BITS
              to -= from - (from %= BITS)
            end
            while to >= BITS
              cells.push(word, FULL & (FULL << from))
              word += 1
              to -= BITS
              from = 0
            end
            cells.push(word, ((2 << (to - from)) - 1) << from)
            k += 3
          end
          cells
        end

        # Whether nothing took one of these cells.
        #: (Array[Integer] words, Array[Integer] cells) -> bool
        def self.free?(words, cells)
          k = 0
          while k < cells.size
            return false if words[cells[k]].anybits?(cells[k + 1])

            k += 2
          end
          true
        end

        #: (Array[Integer] words, Array[Integer] cells) -> void
        def self.take(words, cells)
          k = 0
          while k < cells.size
            words[cells[k]] |= cells[k + 1]
            k += 2
          end
        end
      end
    end
  end
end
