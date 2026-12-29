# frozen_string_literal: true

require_relative "../../frequency"
require_relative "../../function"

module Zr
  module IR
    module Passes
      class Records
        # Finds the blocks to put a store in, so that each reader finds the
        # value in memory and the store runs as few times as it can.
        #
        # A store covers the readers in the blocks that its own block
        # dominates: no other write of the word comes between, because the
        # state at a block that is not a join is the state that its immediate
        # dominator leaves. So for one write, a reader has a choice of each
        # block from its own up to the block of the write. A walk from the
        # readers up the dominator tree selects: one store in this block, or
        # the ones already selected below it, whichever runs less.
        #
        # A block is its index in `Analysis#rpo` here, and an edge that can get
        # a block has a number after the ones of all blocks. So a block has a
        # higher number than each one that dominates it.
        class Placement
          # @rbs @f: Function
          # @rbs @top: Integer
          # @rbs @frequency: Frequency
          # The name, the immediate dominator, and the cost of a store, for
          # each number.
          # @rbs @names: Array[String]
          # @rbs @up: Array[Integer]
          # @rbs @cost: Array[Float]
          # @rbs @edges: Hash[[String, String], Block]
          # @rbs @numbers: Hash[Block, Integer]
          # @rbs @places: Hash[[Integer, Array[Integer]], Array[Integer]]
          # What `choose` knows of a number: the cost of the stores in it and
          # below it, or nil, and whether one store there is the best.
          # @rbs @below: Array[untyped]
          # @rbs @taken: Array[bool?]

          # What one more copy of a store costs, in runs of it for one call of
          # the function. Without it, a function with many slow paths gets a
          # copy of its header in each one.
          COPY = 1.0 / 32 #: Float

          # `{ store => true }`: the stores that stay where they are.
          attr_reader :kept #: Hash[Inst, bool]
          # `{ block name => writes }`: the writes that get a store at the
          # start of the block, and the ones of the chain's top.
          attr_reader :starts #: Hash[String, Array[Write]]
          attr_reader :links #: Hash[String, Write]

          # `top` is the number of the word that is the top of the chain.
          #: (Function f, Integer top) -> void
          def initialize(f, top)
            @f = f
            @top = top
            @frequency = Frequency.new(f)
            @names = f.analysis.rpo.map(&:name)
            @up = f.analysis.dominator_positions.dup
            @cost = @names.map { |name| @frequency.of(name) + COPY }
            @edges = {}
            @numbers = {} #: Hash[Block, Integer]
                       .compare_by_identity
            @places = {}
            @below = []
            @taken = []
            @kept = {} #: Hash[Inst, bool]
                    .compare_by_identity
            @starts = {}
            @links = {}
          end

          # The number of a block on the edge from `b`, which has other targets
          # too, to the block `to`. `run` puts it in the function if it gets a
          # store.
          #: (Block b, String to) -> Integer
          def edge(b, to)
            @numbers.fetch(@edges[[b.name, to]] ||= begin
              made = side(b, to)
              runs = @frequency.of(b.name) * (made.cold && !@frequency.cold?(b.name) ? Frequency::COLD : 1.0 / b.insts.last.targets.size)
              @numbers[made] = @names.size
              @names << made.name
              @up << @f.analysis.positions.fetch(b.name)
              @cost << ([runs, @frequency.of(to)].min + COPY)
              made
            end)
          end

          # Selects the places of all writes, and adds the blocks on edges that
          # got a store.
          #: (Array[Write] writes) -> void
          def run(writes)
            writes.each do |w|
              next if w.sinks.empty?

              places(w.block, w.sinks).each do |n|
                name = @names.fetch(n)
                store = w.inst if n == w.block
                if store then @kept[store] = true
                elsif w.word == @top then @links[name] = w
                else (@starts[name] ||= []) << w
                end
              end
            end
            split(@edges.select { |_, side| @starts.key?(side.name) || @links.key?(side.name) })
          end

          # A new block for the edge from `b` to the block `to`.
          #: (Block b, String to) -> Block
          def side(b, to)
            made = @f.unplaced_block
            made.insts << Inst.new(:jump, targets: [[to, []]])
            made.cold = b.cold || @f.block_named(to).cold
            made
          end

          # Puts each block of `edges` on its edge: `{ [from, to] => block }`.
          #: (Hash[[String, String], Block] edges) -> void
          def split(edges)
            return if edges.empty?

            before = Hash.new { |h, name| h[name] = [] } #: Hash[String, Array[Block]]
            edges.each do |(from, to), side|
              before[to] << side
              @f.block_named(from).insts.last.targets.map! { |name, args| [name == to ? side.name : name, args] }
            end
            @f.place_before(before)
            @f.changed!(:cfg)
          end

          private

          # The numbers of the blocks where a store covers the readers in
          # `sinks`, for a write in the block `from`. The walk that finds the
          # readers comes to `from` first.
          #: (Integer from, Array[Integer] sinks) -> Array[Integer]
          def places(from, sinks)
            sinks[0] == from ? [from] : @places[[from, sinks]] ||= choose(from, sinks)
          end

          #: (Integer from, Array[Integer] sinks) -> Array[Integer]
          def choose(from, sinks)
            between = [] #: Array[Integer]
            sinks.each do |n|
              until n == from || @below[n]
                @below[n] = 0.0
                between << n
                n = @up.fetch(n)
              end
            end
            # A reader needs the store in its own block or above it.
            sinks.each { |n| @below[n] = Float::INFINITY }
            between.sort!
            @below[from] = 0.0
            between.reverse_each do |n|
              own = @cost.fetch(n)
              below = @below.fetch(n)
              if below >= own
                @taken[n] = true
                below = own
              end
              @below[@up.fetch(n)] += below
            end
            found = @below.fetch(from) >= @cost.fetch(from) ? [from] : highest(from, between)
            between.each { |n| @below[n] = @taken[n] = nil }
            @below[from] = nil
            found
          end

          # The numbers of `between` that are taken and have no other one above
          # them, which covers them.
          #: (Integer from, Array[Integer] between) -> Array[Integer]
          def highest(from, between)
            between.select do |n|
              up = @up.fetch(n)
              next @taken[n] unless up != from && @taken[up]

              @taken[n] = true
              false
            end
          end
        end
      end
    end
  end
end
