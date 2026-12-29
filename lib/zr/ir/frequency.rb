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
    # sends half of its runs to each side, with three exceptions: a cold
    # block (`Block#cold`) gets nearly none, a block for less common operands
    # (`Block#aside`) gets few, and the way out of a loop gets the one run in
    # LOOP that ends it.
    #
    # Where a slow path comes back to a copy of the common path
    # (`Block#rejoined`), the copy counts more than the slow path: a program
    # that takes a slow path once often takes it each time, and then the copy
    # is what runs. But no block runs more often than the ones that all its
    # runs come through.
    class Frequency
      # @rbs @f: Function
      # @rbs @runs: Hash[String, Float]
      # @rbs @cold: Hash[String, bool]
      # The blocks that a common path leads to.
      # @rbs @warm: Hash[String, bool]
      # @rbs @inner: Hash[String, Analysis::Loop]

      LOOP = 8.0
      COLD = 1.0 / 256 #: Float
      ASIDE = 1.0 / 8 #: Float
      REJOINED = 8.0
      # A deeper loop counts no more than this.
      MOST = LOOP**6 #: Float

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
      # paths lead to it and it is no copy of a common path.
      #: (String name) -> bool
      def cold?(name) = @cold.fetch(name, true)

      # The innermost loop that contains the block `name`, or nil.
      #: (String name) -> Analysis::Loop?
      def loop_of(name) = @inner[name]

      # The part of the runs of the block `b` that goes to each target of its
      # last instruction.
      #: (Block b) -> Array[Float]
      def shares(b)
        targets = b.insts.last&.targets || []
        return [1.0] if targets.size == 1

        inside = @inner[b.name]
        weights = targets.map { |to, _| weight(to, inside) }
        total = weights.sum #: Float
        weights.map { |w| w / total }
      end

      private

      # How often a branch in the loop `inside` goes to the block `to`, beside
      # its other targets.
      #: (String to, Analysis::Loop? inside) -> Float
      def weight(to, inside)
        block = @f.block_named(to)
        if block.cold then COLD
        elsif inside && !inside.include?(to) then 1.0 / LOOP
        else block.aside ? ASIDE : 1.0
        end
      end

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
        idom = analysis.idom
        positions = analysis.positions if analysis.cyclic?
        @runs[entry] = 1.0
        @warm = { entry => true }
        analysis.rpo.each_with_index do |b, n|
          name = b.name
          cold = @cold[name] = !@warm.key?(name) || (b.cold == true && name != entry)
          up = idom[name]
          runs = @runs[name]
          runs = @runs[up] if up && @runs[up] < runs
          runs = [runs * LOOP, MOST].min if heads.key?(name)
          @runs[name] = runs
          targets = b.insts.last&.targets or next
          parts = shares(b) if targets.size > 1
          targets.each_with_index do |(to, _), k|
            next if positions && positions[to] <= n

            pass(to, parts ? runs * parts[k] : runs, cold)
          end
        end
      end

      # One edge to the block `to` gives it `runs`. `cold`: the block before is
      # a slow path.
      #: (String to, Float runs, bool cold) -> void
      def pass(to, runs, cold)
        back = cold && @f.block_named(to).rejoined
        @runs[to] += back ? runs * REJOINED : runs
        @warm[to] = true if back || !cold
      end
    end
  end
end
