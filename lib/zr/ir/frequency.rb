# frozen_string_literal: true

require_relative "function"

module Zr
  module IR
    # How often each block of a function runs, as an estimate for one call.
    # The backend reads it to select what stays in a register: a read in a
    # loop counts more than one outside, and a slow path counts nearly
    # nothing.
    #
    # The entry runs one time. A loop runs its body LOOP times. A branch
    # sends half of its runs to each side, with two exceptions: a cold
    # block (`Block#cold`) gets nearly none, and the way out of a loop gets
    # the one run in LOOP that ends it.
    class Frequency
      # @rbs @f: Function
      # @rbs @runs: Hash[String, Float]
      # @rbs @cold: Hash[String, bool]
      # @rbs @inner: Hash[String, Analysis::Loop]
      # @rbs @blocks: Hash[String, Block]?

      LOOP = 8.0
      COLD = 1.0 / 256
      # A deeper loop counts no more than this.
      MOST = LOOP**6

      #: (Function f) -> void
      def initialize(f)
        @f = f
        @runs = Hash.new(0.0)
        @cold = {}
        @inner = {}
        estimate
      end

      # The runs of the block `name`: 0.0 for one that nothing reaches.
      #: (String name) -> Float
      def of(name) = @runs[name]

      # Whether the block `name` is a slow path: it is marked, or only slow
      # paths lead to it.
      #: (String name) -> bool
      def cold?(name) = @cold.fetch(name, true)

      # The innermost loop that contains the block `name`, or nil.
      #: (String name) -> Analysis::Loop?
      def loop_of(name) = @inner[name]

      private

      # One pass in reverse postorder: a block has the runs of each edge into
      # it, but for the back edges of a loop, before the pass comes to it.
      #: () -> void
      def estimate
        analysis = @f.analysis
        heads = {} #: Hash[String, bool]
        # The loops come outermost first, so the innermost one is left.
        analysis.loops.each do |l|
          heads[l.header] = true
          l.body.each { |name| @inner[name] = l }
        end
        entry = @f.entry_block.name
        @runs[entry] = 1.0
        warm = { entry => true }
        done = {} #: Hash[String, bool]
        analysis.rpo.each do |b|
          name = b.name
          done[name] = true
          cold = @cold[name] = !warm.key?(name) || (b.cold == true && name != entry)
          runs = @runs[name]
          runs = @runs[name] = [runs * LOOP, MOST].min if heads.key?(name)
          targets = b.insts.last&.targets or next
          shares(b, targets).each_with_index do |share, k|
            to = targets[k][0]
            next if done.key?(to)

            @runs[to] += runs * share
            warm[to] = true unless cold
          end
        end
      end

      # The part of the runs of `b` that each of its targets gets.
      #: (Block b, Array[[String, Array[String]]] targets) -> Array[Float]
      def shares(b, targets)
        return [1.0] if targets.size == 1

        block_of = @blocks ||= @f.blocks.to_h { |x| [x.name, x] }
        inside = @inner[b.name]
        weights = targets.map do |to, _|
          if block_of.fetch(to).cold then COLD
          elsif inside && !inside.include?(to) then 1.0 / LOOP
          else 1.0
          end
        end
        total = weights.sum
        weights.map { |w| w / total }
      end
    end
  end
end
