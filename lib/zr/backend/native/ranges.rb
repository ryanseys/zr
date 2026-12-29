# frozen_string_literal: true

require_relative "../../ir/frequency"
require_relative "../../ir/function"

module Zr
  module Backend
    module Native
      # Where each value of a function is live, and what it is worth to keep
      # it in a register. `Split` and `Regalloc` read this.
      #
      # Every value, block and point has a number, and the code indexes
      # Arrays by these numbers: a String key hashes its bytes at each use.
      #
      # Each block counts its own points from 0. Point 0 is its start, where
      # its parameters arrive. Instruction n reads its operands at point
      # 2n + 1 and writes its results at point 2n + 2. So a value that an
      # instruction reads last and a value that it makes are not live at the
      # same point, and can use one register.
      #
      # A definition dominates its reads, so a value is live in one piece of
      # each block: from its definition or the start of the block, to its
      # last read there or the end of the block. `pieces` gives these.
      class Ranges
        # @rbs @f: IR::Function
        # @rbs @skip: Set[String]?
        # @rbs @via: Hash[String, String]?
        # @rbs @id: Hash[String, Integer]
        # @rbs @def_block: Array[Integer]
        # @rbs @def_at: Array[Integer]
        # @rbs @read_in: Array[Array[Integer]?]
        # @rbs @read_at: Array[Array[Integer]?]
        # @rbs @runs: Array[Float]
        # @rbs @slow: Array[bool]
        # @rbs @call_at: Array[Array[Integer]?]
        # @rbs @calls: Array[Array[IR::Inst]?]
        # @rbs @frequency: IR::Frequency

        # Walks a value from the blocks that read it back to its definition.
        # The cost is the size of the results, not values times blocks: a set
        # of live values for each block is large for a long function.
        class Walk
          # @rbs @before: Array[Array[Integer]]
          # @rbs @ends: Array[Integer]
          # @rbs @seen: Array[Integer]
          # @rbs @beyond: Array[Integer]
          # @rbs @last: Array[Integer]
          # @rbs @stamp: Integer

          # `{ block name => block number }`.
          attr_reader :order #: Hash[String, Integer]

          # `@seen` and `@beyond` contain the walk that last marked each block
          # as one that the value is live into and out of, so no walk clears
          # them.
          #: (IR::Function f) -> void
          def initialize(f)
            @order = {}
            f.blocks.each { |b| @order[b.name] = @order.size }
            @before = Array.new(f.blocks.size) { [] }
            f.blocks.each_with_index { |b, n| b.insts.last&.targets&.each { |to, _| @before[@order.fetch(to)] << n } }
            @ends = f.blocks.map { |b| 2 * b.insts.size }
            @seen = Array.new(f.blocks.size, 0)
            @beyond = Array.new(f.blocks.size, 0)
            @last = Array.new(f.blocks.size, 0)
            @stamp = 0
          end

          # `[block, first point, last point, block, ...]` of a value that
          # `home` defines at the point `at`. `points` has its last read in
          # each of `blocks`, or both are nil.
          #: (Integer home, Integer at, Array[Integer]? blocks, Array[Integer] points) -> Array[Integer]
          def pieces(home, at, blocks, points)
            return [home, at, at] if blocks.nil?
            return [home, at, points[0]] if blocks.size == 1 && blocks[0] == home

            stamp = @stamp += 1
            into = [] #: Array[Integer]
            ends = at
            blocks.each_with_index do |b, k|
              if b == home
                ends = points[k]
              else
                @seen[b] = stamp
                @last[b] = points[k]
                into << b
              end
            end
            back(home, into, stamp)
            pieces = [home, at, @beyond[home] == stamp ? @ends[home] : ends]
            into.each { |b| pieces.push(b, 0, @beyond[b] == stamp ? @ends[b] : @last[b]) }
            pieces
          end

          private

          # Adds to `into` each block that the value passes through.
          #: (Integer home, Array[Integer] into, Integer stamp) -> void
          def back(home, into, stamp)
            k = 0
            while (b = into[k])
              k += 1
              @before[b].each do |p|
                @beyond[p] = stamp
                next if p == home || @seen[p] == stamp

                @seen[p] = stamp
                into << p
              end
            end
          end
        end

        # The names of the values, by number.
        attr_reader :names #: Array[String]
        # `{ name => number }`, with a name for each value that is not in
        # `skip`.
        attr_reader :numbers #: Hash[String, Integer]
        # For each value, `[block, first point, last point, block, ...]`.
        attr_reader :pieces #: Array[Array[Integer]]
        # For each value, the estimated number of its reads and writes.
        attr_reader :weights #: Array[Float]
        # For each value, whether it is live across a call that is not on a
        # slow path, and across one that is.
        attr_reader :hot #: Array[bool]
        attr_reader :cold #: Array[bool]

        # `skip` gives the values that need no register: the backend makes
        # them at each read. `via` maps a value that the backend reads
        # through another one to that one, which is then live at every read of
        # the first.
        #: (IR::Function f, IR::Frequency frequency, ?skip: Set[String]?, ?via: Hash[String, String]?) -> void
        def initialize(f, frequency, skip: nil, via: nil)
          @f = f
          @frequency = frequency
          @skip = skip
          @via = via
          number
          trace
          cross
        end

        # The estimated runs of block `n`.
        #: (Integer n) -> Float
        def runs(n) = @runs.fetch(n)

        # Yields each call that the value is live across.
        #: (Integer v) { (IR::Inst) -> void } -> void
        def across(v)
          pieces = @pieces[v]
          n = -3
          while (n += 3) < pieces.size
            points = @call_at[pieces[n]]
            calls = @calls[pieces[n]]
            next unless points && calls

            from = pieces[n + 1]
            to = pieces[n + 2]
            k = points.bsearch_index { |at| at >= from } || points.size
            while k < points.size && points[k] < to
              yield calls[k]
              k += 1
            end
          end
        end

        private

        #: () -> void
        def number
          @runs = @f.blocks.map { |b| @frequency.of(b.name) }
          @slow = @f.blocks.map { |b| @frequency.cold?(b.name) }
          # A Hash that numbers each new key does one lookup.
          @id = Hash.new { |h, name| h[name] = h.size }
          @def_block = []
          @def_at = []
          @read_in = []
          @read_at = []
          @weights = []
          @calls = Array.new(@f.blocks.size)
          @call_at = Array.new(@f.blocks.size)
          @f.blocks.each_with_index { |b, n| scan(b, n) }
          @numbers = @id
          @names = @id.keys
        end

        #: (IR::Block b, Integer n) -> void
        def scan(b, n)
          runs = @runs[n]
          b.params.each { |v, _| defined(v, n, 0, runs) }
          at = 1
          b.insts.each do |i|
            i.args.each { |a| read(a, n, at, runs) if IR.value?(a) }
            i.targets&.each { |_, args| args.each { |a| read(a, n, at, runs) } }
            i.results.each { |v| defined(v, n, at + 1, runs) }
            if i.op == :call || i.op == :call_indirect
              (@calls[n] ||= []) << i
              (@call_at[n] ||= []) << at
            end
            at += 2
          end
        end

        #: (String name, Integer block, Integer at, Float runs) -> void
        def defined(name, block, at, runs)
          return if @skip&.include?(name)

          v = @id[name]
          @def_block[v] = block
          @def_at[v] = at
          @weights[v] = (@weights[v] || 0.0) + runs
        end

        # Keeps the last read in each block. The reads of one block come
        # together, in order.
        #: (String name, Integer block, Integer at, Float runs) -> void
        def read(name, block, at, runs)
          name = @via&.[](name) || name
          return if @skip&.include?(name)

          v = @id[name]
          @weights[v] = (@weights[v] || 0.0) + runs
          blocks = @read_in[v] ||= []
          points = @read_at[v] ||= []
          if blocks.last == block
            points[-1] = at
          else
            blocks << block
            points << at
          end
        end

        #: () -> void
        def trace
          walk = Walk.new(@f)
          @pieces = Array.new(@names.size) { |v| walk.pieces(@def_block[v], @def_at[v], @read_in[v], @read_at[v] || []) }
        end

        # A value crosses a call when it is live both where the call reads
        # and where it writes.
        #: () -> void
        def cross
          @hot = Array.new(@names.size, false)
          @cold = Array.new(@names.size, false)
          return if @calls.none?

          @pieces.each_with_index do |pieces, v|
            k = 0
            while k < pieces.size
              if (points = @call_at[pieces[k]]) && crossed?(points, pieces[k + 1], pieces[k + 2])
                (@slow[pieces[k]] ? @cold : @hot)[v] = true
              end
              k += 3
            end
          end
        end

        #: (Array[Integer] points, Integer from, Integer to) -> bool
        def crossed?(points, from, to)
          at = points.bsearch { |x| x >= from }
          !at.nil? && at < to
        end
      end
    end
  end
end
