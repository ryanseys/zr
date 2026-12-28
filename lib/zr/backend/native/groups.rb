# frozen_string_literal: true

require_relative "grid"
require_relative "ranges"

module Zr
  module Backend
    module Native
      # Groups of values that take one register together (`Regalloc`). A move
      # connects them, and no two of them are live at the same point, so in
      # one register the move is no instruction.
      #
      # A group has the name of one of its values, its leader. At first each
      # value is a group of its own.
      class Groups
        # @rbs @ranges: Ranges
        # @rbs @grid: Grid
        # @rbs @leader: Array[Integer]
        # @rbs @members: Array[Array[Integer]?]
        # @rbs @cells: Array[Array[Integer]?]
        # @rbs @index: Array[Hash[Integer, Integer]?]
        # @rbs @weights: Array[Float]
        # @rbs @sizes: Array[Integer?]
        # @rbs @cold: Array[bool]

        # Two groups with fewer cells than this are compared one by one.
        FEW = 8

        #: (Ranges ranges, Grid grid) -> void
        def initialize(ranges, grid)
          @ranges = ranges
          @grid = grid
          @leader = Array.new(ranges.weights.size) { |v| v }
          @members = []
          @cells = []
          @index = []
          @weights = ranges.weights.dup
          @sizes = []
          @cold = ranges.cold.dup
        end

        #: () -> Array[Integer]
        def leaders = @leader.each_index.select { |v| @leader[v] == v }

        # The leader of the group of `v`.
        #: (Integer v) -> Integer
        def leader(v)
          v = @leader[v] = @leader[@leader[v]] until @leader[v] == v
          v
        end

        # The values of the group `v`.
        #: (Integer v) -> Array[Integer]
        def members(v) = @members[v] || [v]

        # Where a value of the group is live, for `Grid`.
        #: (Integer v) -> Array[Integer]
        def cells(v) = @cells[v] ||= @grid.cells(@ranges.pieces[v])

        # The estimated number of reads and writes.
        #: (Integer v) -> Float
        def weight(v) = @weights[v]

        # The number of points where a value of the group is live, and a
        # little more, so that a short life is not worth everything.
        #: (Integer v) -> Integer
        def size(v)
          @sizes[v] ||= begin
            size = 4
            pieces = @ranges.pieces[v]
            k = 0
            while k < pieces.size
              size += pieces[k + 2] - pieces[k + 1] + 1
              k += 3
            end
            size
          end
        end

        # Whether a value of the group lives across a call on a slow path.
        #: (Integer v) -> bool
        def cold?(v) = @cold[v]

        # Joins the values of `[value, value, runs, ...]`, the moves with
        # their estimated runs. The moves that run most come first. A value
        # that lives across a call can use few registers, so it joins only its
        # own kind.
        #: (Array[untyped] moves) -> void
        def join(moves)
          count = moves.size / 3
          keys = Array.new(count) { |k| ((moves[(3 * k) + 2] * -4096.0).to_i * count) + k }
          keys.sort!
          hot = @ranges.hot
          keys.each do |key|
            at = 3 * (key % count)
            a = leader(moves[at])
            b = leader(moves[at + 1])
            next if a == b || hot[a] != hot[b]

            a, b = b, a if cells(a).size < cells(b).size
            merge(a, b) unless meet?(a, b)
          end
        end

        # Takes the group `v` apart. Returns its values, or nothing for a
        # value that was alone.
        #: (Integer v) -> Array[Integer]
        def part(v)
          members = @members[v] or return []
          members.each do |w|
            @leader[w] = w
            @members[w] = nil
            @cells[w] = nil
            @index[w] = nil
            @sizes[w] = nil
            @weights[w] = @ranges.weights[w]
            @cold[w] = @ranges.cold[w]
          end
        end

        private

        # Whether a value of each of the two groups is live at one point. `a`
        # has at least as many cells as `b`.
        #: (Integer a, Integer b) -> bool
        def meet?(a, b)
          one = @cells[a] #: Array[Integer]
          two = @cells[b] #: Array[Integer]
          return few_meet?(one, two) if one.size <= FEW && @index[a].nil?

          index = @index[a] ||= add({}, one)
          k = 0
          while k < two.size
            bits = index[two[k]]
            return true if bits&.anybits?(two[k + 1])

            k += 2
          end
          false
        end

        #: (Array[Integer] one, Array[Integer] two) -> bool
        def few_meet?(one, two)
          k = 0
          while k < one.size
            n = 0
            while n < two.size
              return true if one[k] == two[n] && one[k + 1].anybits?(two[n + 1])

              n += 2
            end
            k += 2
          end
          false
        end

        #: (Hash[Integer, Integer] index, Array[Integer] cells) -> Hash[Integer, Integer]
        def add(index, cells)
          k = 0
          while k < cells.size
            word = cells[k]
            index[word] = (index[word] || 0) | cells[k + 1]
            k += 2
          end
          index
        end

        # Adds the values of the group `b` to the group `a`.
        #: (Integer a, Integer b) -> void
        def merge(a, b)
          size = size(a) + size(b) - 4
          @leader[b] = a
          (@members[a] ||= [a]).concat(@members[b] || [b])
          more = cells(b)
          cells(a).concat(more)
          index = @index[a]
          add(index, more) if index
          @weights[a] += @weights[b]
          @sizes[a] = size
          @cold[a] ||= @cold[b]
          @members[b] = @cells[b] = @index[b] = nil
        end
      end
    end
  end
end
