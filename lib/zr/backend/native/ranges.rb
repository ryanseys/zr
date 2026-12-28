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
        # @rbs @ends: Array[Integer]

        CALLS = %i[call call_indirect].freeze #: Array[IR::op]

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
        # For each block, its calls as `[point, instruction, ...]`, or nil.
        attr_reader :calls #: Array[Array[untyped]?]
        # `{ block name => block number }`.
        attr_reader :order #: Hash[String, Integer]
        attr_reader :frequency #: IR::Frequency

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
        def runs(n) = @runs[n]

        # Whether block `n` is on a slow path.
        #: (Integer n) -> bool
        def slow?(n) = @slow[n]

        # The block that defines the value.
        #: (Integer v) -> Integer
        def home_block(v) = @def_block[v]

        private

        #: () -> void
        def number
          @order = {}
          @f.blocks.each_with_index { |b, n| @order[b.name] = n }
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
          @ends = Array.new(@f.blocks.size, 0)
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
            (@calls[n] ||= []).push(at, i) if CALLS.include?(i.op)
            at += 2
          end
          @ends[n] = at - 1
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
          name = @via.fetch(name, name) if @via
          return if @skip&.include?(name)

          v = @id[name]
          @weights[v] = (@weights[v] || 0.0) + runs
          blocks = @read_in[v]
          if blocks.nil?
            @read_in[v] = [block]
            @read_at[v] = [at]
          elsif blocks.last == block
            @read_at[v][-1] = at
          else
            blocks << block
            @read_at[v] << at
          end
        end

        # The predecessors of each block, by number.
        #: () -> Array[Array[Integer]]
        def predecessors
          into = Array.new(@f.blocks.size) { [] } #: Array[Array[Integer]]
          @f.blocks.each_with_index { |b, n| b.insts.last&.targets&.each { |to, _| into[@order.fetch(to)] << n } }
          into
        end

        # Walks each value from the blocks that read it back to its
        # definition. The cost is the sum of the sizes of the results, not
        # values times blocks: a set of live values for each block is large
        # for a long function. `seen` and `beyond` contain the value that
        # last marked each block as live into and live out of, so no value
        # clears them.
        #: () -> void
        def trace
          before = predecessors
          size = @f.blocks.size
          seen = Array.new(size, -1)
          beyond = Array.new(size, -1)
          last = Array.new(size, 0)
          @pieces = Array.new(@names.size) do |v|
            home = @def_block[v]
            at = @def_at[v]
            blocks = @read_in[v]
            next [home, at, at] if blocks.nil?
            next [home, at, @read_at[v][0]] if blocks.size == 1 && blocks[0] == home

            points = @read_at[v]
            into = [] #: Array[Integer]
            ends = at
            blocks.each_with_index do |b, k|
              if b == home
                ends = points[k]
              else
                seen[b] = v
                last[b] = points[k]
                into << b
              end
            end
            work = into.dup
            while (b = work.pop)
              before[b].each do |p|
                beyond[p] = v
                next if p == home || seen[p] == v

                seen[p] = v
                into << p
                work << p
              end
            end
            pieces = [home, at, beyond[home] == v ? @ends[home] : ends]
            into.each { |b| pieces.push(b, 0, beyond[b] == v ? @ends[b] : last[b]) }
            pieces
          end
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
              if (calls = @calls[pieces[k]]) && crossed?(calls, pieces[k + 1], pieces[k + 2])
                (@slow[pieces[k]] ? @cold : @hot)[v] = true
              end
              k += 3
            end
          end
        end

        #: (Array[untyped] calls, Integer from, Integer to) -> bool
        def crossed?(calls, from, to)
          k = 0
          while k < calls.size
            at = calls[k]
            return true if from <= at && to > at

            k += 2
          end
          false
        end
      end
    end
  end
end
