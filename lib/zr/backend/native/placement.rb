# frozen_string_literal: true

require_relative "../../ir/frequency"
require_relative "../../ir/function"

module Zr
  module Backend
    module Native
      # The order of the blocks in the code of a function.
      #
      # A jump to the block that comes next is no instruction, and a branch
      # to it is one that the processor does not take. So the blocks join
      # into chains, and the edges that save the most work join first (Pettis
      # and Hansen, "Profile Guided Code Positioning", 1990). The end of a
      # loop's body then comes before the test at its start, and each round
      # takes one branch.
      #
      # The chain of the entry comes first. The blocks of the slow paths come
      # last, so that they are not between the blocks that run. The registers
      # do not depend on this order: each value keeps one register or one
      # home for its whole life.
      class Placement
        # @rbs @f: IR::Function
        # @rbs @frequency: IR::Frequency
        # @rbs @onward: Hash[String, String]
        # @rbs @saves: Hash[String, Hash[String, Float]]
        # @rbs @after: Hash[String, String]
        # @rbs @follows: Hash[String, bool]
        # @rbs @ends: Hash[String, String]

        # `onward` gives the blocks without code of their own, each with the
        # block that a jump to it goes to. They have no place in the order.
        #: (IR::Function f, IR::Frequency frequency, Hash[String, String] onward) -> Array[IR::Block]
        def self.of(f, frequency, onward) = new(f, frequency, onward).order

        #: (IR::Function f, IR::Frequency frequency, Hash[String, String] onward) -> void
        def initialize(f, frequency, onward)
          @f = f
          @frequency = frequency
          @onward = onward
          @saves = {}
          @after = {}
          @follows = { f.entry_block.name => true }
          # The last block of the chain that starts with a block, and the
          # first of the one that ends with it.
          @ends = {}
        end

        #: () -> Array[IR::Block]
        def order
          edges = self.edges
          # A loop that opens at another edge (`turn`) can make a place for an
          # edge that had none, so all edges come two times.
          2.times { edges.each { |from, to| join(from, to) } }
          heads = @f.blocks.filter_map { |b| b.name unless @follows.key?(b.name) || @onward.key?(b.name) }
          warm, cold = heads.partition { |name| !@frequency.cold?(name) }
          order = [] #: Array[IR::Block]
          [@f.entry_block.name, *warm, *cold].each do |name|
            while name
              order << @f.block_named(name)
              name = @after[name]
            end
          end
          order
        end

        private

        # The edges as `[from, to]`, those that save most first. `@saves` gets
        # what each one saves.
        #
        # The unit is one instruction or one taken branch, for each run. A
        # jump to the next block saves both. A branch with the likely side
        # next saves the jump that otherwise follows it in some runs, and is
        # not taken in the others: one for each run. The other side saves two
        # in the runs that go there.
        #: () -> Array[[String, String]]
        def edges
          edges = [] #: Array[[String, String]]
          keys = [] #: Array[Integer]
          @f.blocks.each do |b|
            from = b.name
            next if @onward.key?(from)

            targets = b.insts.last&.targets or next
            runs = @frequency.of(from)
            shares = @frequency.shares(b)
            saves = @saves[from] = {} #: Hash[String, Float]
            targets.each_with_index do |(name, _), k|
              to = @onward.fetch(name, name)
              saves[to] = runs * (targets.size == 1 ? 2.0 : [2.0 * shares[k], 1.0].min)
              edges << [from, to]
              keys << (saves[to] * 4096).to_i
            end
          end
          # The place in the code is the second key, so that the same function
          # always gives the same order.
          count = edges.size
          Array.new(count) { |k| (-keys[k] * count) + k }.sort!.map { |key| edges.fetch(key % count) }
        end

        # Places `to` directly after `from`, when nothing else is there and
        # both are on the common path, or both are not.
        #: (String from, String to) -> void
        def join(from, to)
          return if @after.key?(from) || !free?(from, to)

          first = @ends.fetch(from, from)
          return if first == to && !turn(from, to)

          last = @ends.fetch(to, to)
          link(from, to)
          chain(first, last) unless first == to
        end

        # Whether `to` can come after `from`: it follows no other block.
        #: (String from, String to) -> bool
        def free?(from, to) = !@follows.key?(to) && @frequency.cold?(from) == @frequency.cold?(to)

        #: (String from, String to) -> void
        def link(from, to)
          @after[from] = to
          @follows[to] = true
        end

        # Notes that a chain goes from `first` to `last`.
        #: (String first, String last) -> void
        def chain(first, last)
          @ends[first] = last
          @ends[last] = first
        end

        # The chain that starts with `to` ends with `from`, so this edge closes
        # a ring, which must be open at one edge. Opens it where that costs
        # least, when this is at another edge: often after the test of a
        # loop, because the block after the loop can come there. Returns the
        # block that the chain then starts with, or nil.
        #: (String from, String to) -> String?
        def turn(from, to)
          at = nil #: String?
          least = @saves[from][to] - spare(from, to)
          b = to
          while (onward = @after[b])
            cost = @saves[b][onward] - spare(b, to)
            at, least = b, cost if cost < least
            b = onward
          end
          return if at.nil?

          first = @after.delete(at) #: String
          @follows.delete(first)
          chain(first, at)
          first
        end

        # What the best block after `from` saves, without `taken`.
        #: (String from, String taken) -> Float
        def spare(from, taken)
          @saves[from].filter_map { |to, saved| saved if to != taken && free?(from, to) }.max || 0.0
        end
      end
    end
  end
end
