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
        class Placement
          # @rbs @f: Function
          # @rbs @top: Integer
          # @rbs @frequency: Frequency
          # @rbs @up: Hash[String, String?]
          # @rbs @position: Hash[String, Integer]
          # @rbs @cost: Hash[String, Float]
          # @rbs @edges: Hash[[String, String], Block]
          # @rbs @places: Hash[[String, Array[String]], Array[String]]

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
            @up = f.analysis.idom.dup
            @position = {}
            @cost = {}
            f.analysis.rpo.each_with_index do |b, k|
              @position[b.name] = 2 * k
              @cost[b.name] = @frequency.of(b.name) + COPY
            end
            @edges = {}
            @places = {}
            @kept = {} #: Hash[Inst, bool]
                    .compare_by_identity
            @starts = {}
            @links = {}
          end

          # The name of a block on the edge from `b`, which has other targets
          # too, to the block `to`. `run` puts it in the function if it gets a
          # store.
          #: (Block b, String to) -> String
          def edge(b, to)
            side = @edges[[b.name, to]] ||= begin
              made = side(b, to)
              runs = @frequency.of(b.name) * (made.cold && !@frequency.cold?(b.name) ? Frequency::COLD : 1.0 / b.insts.last.targets.size)
              @up[made.name] = b.name
              @position[made.name] = @position.fetch(b.name) + 1
              @cost[made.name] = [runs, @frequency.of(to)].min + COPY
              made
            end
            side.name
          end

          # Selects the places of all writes, and adds the blocks on edges that
          # got a store.
          #: (Array[Write] writes) -> void
          def run(writes)
            writes.each do |w|
              next if w.sinks.empty?

              places(w.block, w.sinks.uniq).each do |name|
                if name == w.block && w.inst then @kept[w.inst] = true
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

          # The blocks where a store covers the readers in `sinks`, for a
          # write in the block `from`.
          #: (String from, Array[String] sinks) -> Array[String]
          def places(from, sinks)
            return [from] if sinks.include?(from)

            @places[[from, sinks]] ||= begin
              reads = sinks.to_h { |name| [name, true] } #: Hash[String, bool]
              between = {} #: Hash[String, bool]
              sinks.each do |name|
                until name == from || between.key?(name)
                  between[name] = true
                  name = @up.fetch(name) #: String
                end
              end
              cost = Hash.new(0.0) #: Hash[String, Float]
              chosen = Hash.new { |h, name| h[name] = [] } #: Hash[String, Array[String]]
              between.keys.sort_by { |name| -@position.fetch(name) }.each do |name|
                own = @cost.fetch(name)
                if reads.key?(name) || cost[name] >= own
                  cost[name] = own
                  chosen[name] = [name]
                end
                up = @up.fetch(name) #: String
                cost[up] += cost[name]
                chosen[up].concat(chosen[name])
              end
              cost[from] >= @cost.fetch(from) ? [from] : chosen[from]
            end
          end
        end
      end
    end
  end
end
