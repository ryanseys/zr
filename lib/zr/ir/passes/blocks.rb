# frozen_string_literal: true

require_relative "../counting"
require_relative "renaming"

module Zr
  module IR
    module Passes
      # Simplifies the blocks. The pass skips a block that only jumps and has
      # no parameters. It removes a block that the entry does not reach. It
      # joins a block to its single predecessor when the block is the only
      # successor of that predecessor; the block parameters become the jump
      # arguments. A join can leave a block that only jumps, and then the
      # pass does all of it again. The entry block stays first and is never
      # joined.
      #
      # The pass keeps the counts of `Analysis#uses` right.
      class Blocks
        include Counting
        include Renaming

        #: (Function f) -> Function
        def self.run(f) = new(f).run

        #: (Function f) -> void
        def initialize(f)
          @f = f
          @uses = f.analysis.uses
          @rename = {}
        end

        #: () -> Function
        def run
          loop do
            bypass
            prune
            break unless join
          end
          rename_uses unless @rename.empty?
          @f.changed!(:edges)
          dominance_order unless in_order? || defined_first?
          @f
        end

        private

        # Points each edge to a block that only jumps at the block after it.
        # Only a `jump` passes arguments, so another edge skips such a block
        # when it passes none.
        #: () -> void
        def bypass
          onward = {} #: Hash[String, [String, Array[String]]]
          @f.blocks.each do |b|
            i = b.insts[0]
            onward[b.name] = i.targets[0] if i.op == :jump && b.params.empty? && !b.equal?(@f.entry_block)
          end
          return if onward.empty?

          moved = false
          @f.blocks.each do |b|
            t = b.insts.last
            t.targets&.each_with_index do |(name, args), k|
              to = nil #: [String, Array[String]]?
              # A cycle of such blocks (`loop {}`) has no end.
              onward.size.times do
                step = onward[to ? to[0] : name]
                break unless step && (t.op == :jump || step[1].empty?)

                to = step
              end
              next if to.nil?

              args.each { |a| read_less(a) }
              to[1].each { |a| read_more(a) }
              t.targets[k] = [to[0], to[1].dup]
              moved = true
            end
          end
          @f.changed!(:edges) if moved
        end

        # Drops the unreachable blocks. The blocks in reverse postorder are
        # the reachable blocks.
        #: () -> void
        def prune
          reached = @f.analysis.rpo
          return if reached.size == @f.blocks.size

          gone = @f.blocks - reached
          gone.each do |b|
            b.insts.each do |i|
              i.args.each { |a| read_less(a) if IR.value?(a) }
              i.targets&.each { |_, args| args.each { |a| read_less(a) } }
            end
          end
          @f.blocks.replace(@f.blocks & reached)
          @f.changed!(:edges)
        end

        # Joins all such blocks in one round, in layout order. A block that
        # takes the instructions of another block also takes its outgoing
        # edges. So a later block whose predecessor was joined joins the block
        # that took it. A predecessor after its successor in the layout moves up
        # to the successor's position. Thus each definition stays before the
        # blocks that it dominates, which `Types` needs.
        #
        # Returns whether a block now only jumps.
        #: () -> bool
        def join
          from = {} #: Hash[String, Block?]
          laid = {} #: Hash[String, Integer]
          @f.blocks.each_with_index do |b, at|
            laid[b.name] = at
            # The one predecessor, or nil when there are more.
            b.insts.last&.targets&.each { |name, _| from[name] = from.key?(name) ? nil : b }
          end
          joined = {} #: Hash[Block, bool]
                   .compare_by_identity
          bare = false
          @f.blocks.each do |b|
            next if b.nil? || b.equal?(@f.entry_block)

            p = from[b.name]
            next if p.nil? || p.equal?(b) || p.insts.last.op != :jump

            take(p, b)
            b.insts.last&.targets&.each { |name, _| from[name] = p if from[name].equal?(b) }
            joined[b] = true
            bare ||= p.insts.size == 1 && p.insts[0].op == :jump && p.params.empty?
            at = laid.fetch(b.name)
            old = laid.fetch(p.name)
            next if old < at

            # The hole stays until the `reject!` below.
            holes = @f.blocks #: Array[Block?]
            holes[at] = p
            holes[old] = nil
            laid[p.name] = at
          end
          return false if joined.empty?

          @f.blocks.reject! { |b| b.nil? || joined.key?(b) }
          @f.changed!(:edges)
          bare
        end

        # Moves the instructions of `b` to the end of `p`, which jumps to it.
        # The readers of a parameter then read the argument.
        #: (Block p, Block b) -> void
        def take(p, b)
          args = p.insts.last.targets[0][1]
          p.insts.pop
          b.params.each_with_index do |(v, _), k|
            a = resolve(args[k])
            @rename[v] = a
            read_less(a)
            count = @uses.delete(v)
            read_more(a, count) if count
          end
          p.insts.concat(b.insts)
        end

        # Whether each block comes after its immediate dominator in the
        # layout. Then each value comes before its readers.
        #: () -> bool
        def in_order?
          idom = @f.analysis.idom
          seen = {} #: Hash[String?, bool]
          @f.blocks.all? do |b|
            seen[b.name] = true
            dom = idom[b.name]
            dom.nil? || seen.key?(dom)
          end
        end

        # Whether each value comes before its readers in the layout, as
        # `Types` needs. A join can break this: a predecessor that moves up
        # to its successor's position can move above a block that dominates
        # it, when the lowering laid the successor out before that block
        # (the exit of a `begin ... end while` loop).
        #: () -> bool
        def defined_first?
          seen = {} #: Hash[String, bool]
          @f.blocks.each { |b| b.params.each { |v, _| seen[v] = true } }
          @f.blocks.all? do |b|
            b.insts.all? do |i|
              ok = i.args.all? { |a| !IR.value?(a) || seen.key?(a) }
              i.results.each { |v| seen[v] = true }
              ok
            end
          end
        end

        # Puts each block after its immediate dominator, and keeps the order
        # of the others. A definition dominates its readers, so it then comes
        # before them. A block whose dominator comes later waits, and goes
        # just after it.
        #: () -> void
        def dominance_order
          idom = @f.analysis.idom
          waiting = Hash.new { |h, k| h[k] = [] } #: Hash[String, Array[Block]]
          placed = {} #: Hash[String, bool]
          out = [] #: Array[Block]
          @f.blocks.each do |b|
            dom = idom[b.name]
            next waiting[dom] << b if dom && !placed.key?(dom)

            ready = [b]
            while (r = ready.shift)
              out << r
              placed[r.name] = true
              children = waiting.delete(r.name)
              ready.unshift(*children) if children
            end
          end
          @f.blocks.replace(out)
          @f.changed!(:edges)
        end
      end
    end
  end
end
