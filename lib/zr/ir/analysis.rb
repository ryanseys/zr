# frozen_string_literal: true

require_relative "inst"

module Zr
  module IR
    # Facts about the shape of a function, calculated one time and kept:
    # the predecessors of each block, the blocks in reverse postorder, the
    # dominator tree with pre- and post-numbers (so `dominates?` is two
    # compares), the number of reads of each value, and the natural loops.
    # `Function#analysis` keeps one until a pass reports a change.
    #
    # A pass that adds, removes or retargets a block or an edge calls
    # `f.changed!(:cfg)`, and the next `analysis` is calculated again. A
    # pass that changes only instructions calls `f.changed!(:insts)`: the
    # graph facts stay and the use counts are cleared. A pass that changes
    # the graph and changes the use counts to agree calls
    # `f.changed!(:edges)`. `Verify::Strict` calculates the facts again and
    # rejects a kept analysis that is different, so a missing `changed!`
    # fails the tests.
    #
    # Each fact is calculated at its first use, so a pass that needs only
    # the predecessors does not calculate the dominators. Facts refer to
    # blocks by name, because passes use names. `rpo` contains the blocks
    # themselves, because a walk needs their instructions.
    class Analysis
      # @rbs @f: Function
      # @rbs @preds: Hash[String, Array[String]]?
      # @rbs @rpo: Array[Block]
      # @rbs @idom: Hash[String, String?]?
      # @rbs @at: Hash[String, Integer]
      # @rbs @doms: Array[Integer]
      # @rbs @cyclic: bool
      # @rbs @first: Hash[String, Integer]
      # @rbs @last: Hash[String, Integer]
      # @rbs @uses: Hash[String, Integer]?
      # @rbs @loops: Array[Loop]

      # A natural loop: its header, all its blocks (header first), the
      # blocks whose back edge closes it, and its depth (the number of loops
      # that contain it, itself included).
      class Loop
        # @rbs @members: Hash[String, true]

        attr_reader :header #: String
        attr_reader :body #: Array[String]
        attr_reader :latches #: Array[String]
        attr_accessor :depth #: Integer

        #: (String header) -> void
        def initialize(header)
          @header = header
          @body = [header]
          @members = { header => true }
          @latches = []
          @depth = 1
        end

        # Whether the block `name` is in the loop.
        #: (String name) -> bool
        def include?(name) = @members.key?(name)

        # Adds the block `name` to the loop's body.
        #: (String name) -> void
        def add(name)
          @members[name] = true
          @body << name
        end
      end

      # `@rpo`, `@first` and `@loops` are nil until their first use sets
      # them, so their types do not include nil.
      #: (Function f) -> void
      def initialize(f)
        @f = f
        @uses = nil
        edges_changed!
      end

      # `{ block name => [predecessor name, ...] }`, one entry for each edge.
      # A block that a `brif` reaches on both arms lists that predecessor two
      # times. Each block has an entry; an unreachable block has an empty list.
      #: () -> Hash[String, Array[String]]
      def preds
        @preds ||= begin
          into = {} #: Hash[String, Array[String]]
          @f.blocks.each { |b| into[b.name] = [] }
          @f.blocks.each { |b| b.insts.last&.targets&.each { |(name, _)| into[name] << b.name } }
          into
        end
      end

      # The blocks that the entry reaches, in reverse postorder: a block
      # comes before each block that it dominates, and a loop header comes
      # before its body. Unreachable blocks are not included.
      #: () -> Array[Block]
      def rpo
        @rpo ||= postorder.reverse
      end

      # `{ block name => immediate dominator name }` for the reachable
      # blocks; nil for the entry. This is the iterative algorithm of Cooper,
      # Harvey and Kennedy over the reverse postorder.
      #: () -> Hash[String, String?]
      def idom
        @idom ||= dominators
      end

      # `{ block name => its index in rpo }`.
      #: () -> Hash[String, Integer]
      def positions
        idom
        @at
      end

      # The index in `rpo` of the immediate dominator of the block at each
      # index. The entry has 0, its own.
      #: () -> Array[Integer]
      def dominator_positions
        idom
        @doms
      end

      # Whether some way leads from a block back to it. If none does, each
      # block comes after all its predecessors in `rpo`. Then facts that go
      # forward need one pass over `rpo`, and facts that go back one pass
      # over its reverse.
      #: () -> bool
      def cyclic?
        idom
        @cyclic
      end

      # Whether `a` dominates `b` (a block dominates itself): two compares of
      # numbers of the dominator tree. An unreachable block dominates
      # nothing, and nothing dominates it.
      #: (String a, String b) -> bool
      def dominates?(a, b)
        number unless @first
        from = @first[a]
        at = @first[b]
        return false unless from && at

        from <= at && at <= @last[a]
      end

      # `{ value => number of operands that read it }`, jump arguments
      # included. A value that nothing reads has no entry: use
      # `uses.fetch(v, 0)`.
      #: () -> Hash[String, Integer]
      def uses
        @uses ||= begin
          # The values are untyped only so that `default = nil` checks.
          counts = Hash.new(0) #: Hash[String, untyped]
          @f.blocks.each do |b|
            b.insts.each do |i|
              i.args.each { |a| counts[a] += 1 if IR.value?(a) }
              i.targets&.each { |(_, args)| args.each { |a| counts[a] += 1 if IR.value?(a) } }
            end
          end
          counts.default = nil
          counts
        end
      end

      # The natural loops, outermost first, one for each header. Each back
      # edge (an edge to a block that dominates its source) adds to a loop.
      # The body is each block that reaches a latch without the header. Two
      # back edges to one header make one loop.
      #: () -> Array[Loop]
      def loops
        @loops ||= cyclic? ? natural_loops : []
      end

      # What `changed!(:insts)` keeps: the graph facts stay, and the use
      # counts are cleared.
      #: () -> self
      def insts_changed!
        @uses = nil
        self
      end

      # What `changed!(:edges)` keeps: the use counts.
      #: () -> self
      def edges_changed!
        @preds = nil
        @rpo = nil #: untyped
        @idom = nil
        @first = nil #: untyped
        @loops = nil #: untyped
        self
      end

      # Whether `other`, calculated again from the function, gives the same
      # values for the facts that this one calculated. The strict check uses
      # this on a kept analysis.
      #: (Analysis other) -> bool
      def same_as?(other)
        (@preds.nil? || @preds == other.preds) &&
          (@rpo.nil? || @rpo.map(&:name) == other.rpo.map(&:name)) &&
          (@idom.nil? || @idom == other.idom) &&
          (@uses.nil? || @uses == other.uses) &&
          (@loops.nil? || @loops.map { |l| [l.header, l.body, l.latches] } == other.loops.map { |l| [l.header, l.body, l.latches] })
      end

      private

      # `work` has the blocks to visit, the next one last. A nil in it stands
      # after a block whose ways out are all in `work` too: when it comes up,
      # they are done.
      #: () -> Array[Block]
      def postorder
        seen = {} #: Hash[String, bool]
        out = [] #: Array[Block]
        work = [@f.entry_block] #: Array[Block?]
        until work.empty?
          b = work.pop
          if b.nil?
            out << (work.pop || raise("no block before a nil"))
            next
          end
          next if seen.key?(b.name)

          seen[b.name] = true
          work << b << nil
          b.insts.last&.targets&.reverse_each { |name, _| work << @f.block_named(name) unless seen.key?(name) }
        end
        out
      end

      # On the positions in the reverse postorder, not the names: a step of
      # `intersect` is then two array reads (0.17 s to 0.05 s for a function
      # of 23,000 blocks). The first round goes over the blocks in the reverse
      # postorder, and each one is a predecessor of its targets. So a block
      # has its dominator when the round comes to it, but for the back edges.
      # When each back edge goes to a block that dominates its source, another
      # round changes nothing, so only an irreducible graph needs one.
      #: () -> Hash[String, String?]
      def dominators
        order = rpo
        @at = at = {} #: Hash[String, Integer]
        order.each { |b| at[b.name] = at.size }
        doms = Array.new(order.size) #: Array[Integer]
        doms[0] = 0
        back = [] #: Array[untyped]
        order.each_with_index do |b, n|
          b.insts.last&.targets&.each do |name, _|
            to = at.fetch(name)
            if to <= n
              back.push(n, to)
            else
              was = doms[to]
              doms[to] = was ? intersect(was, n, doms) : n
            end
          end
        end
        settle_dominators(doms) unless back.each_slice(2).all? { |p, to| to == intersect(p, to, doms) }
        @doms = doms
        @cyclic = !back.empty?
        idom = {} #: Hash[String, String?]
        order.each_with_index { |b, n| idom[b.name] = n.zero? ? nil : order[doms[n]].name }
        idom
      end

      # Repeats the rounds until nothing changes.
      #: (Array[Integer] doms) -> void
      def settle_dominators(doms)
        from = rpo.map { |b| preds.fetch(b.name).filter_map { |p| @at[p] } }
        loop do
          changed = false
          (1...doms.size).each do |n|
            new = from[n].reduce { |a, p| intersect(a, p, doms) }
            next if doms[n] == new

            doms[n] = new
            changed = true
          end
          break unless changed
        end
      end

      #: (Integer a, Integer b, Array[Integer] doms) -> Integer
      def intersect(a, b, doms)
        until a == b
          a = doms[a] while a > b
          b = doms[b] while b > a
        end
        a
      end

      # Numbers the blocks in a preorder of the dominator tree: a block has
      # the number `@first`, and the blocks that it dominates have the ones
      # after it, to `@last`. A block has a higher position in the reverse
      # postorder than its dominator, so one pass back over the positions
      # gives the size of each subtree, and one pass forward the numbers.
      #: () -> void
      def number
        names = idom.keys
        size = Array.new(names.size, 1)
        (names.size - 1).downto(1) { |n| size[@doms[n]] += size[n] }
        first = {} #: Hash[String, Integer]
        @last = {}
        free = [0] # the next number for a child of each block
        names.each_with_index do |name, n|
          at = free[n.zero? ? 0 : @doms[n]]
          free[@doms[n]] += size[n] unless n.zero?
          free[n] = at + 1
          first[name] = at
          @last[name] = at + size[n] - 1
        end
        @first = first
      end

      #: () -> Array[Loop]
      def natural_loops
        by_header = {} #: Hash[String, Loop]
        number unless @first
        rpo.each_with_index do |b, n|
          b.insts.last&.targets&.each do |h, _|
            # A header comes before its latches in the reverse postorder.
            next if @at.fetch(h) > n || !dominates?(h, b.name)

            loop = by_header[h] ||= Loop.new(h)
            loop.latches << b.name
            collect(loop, b.name)
          end
        end
        loops = by_header.values
        # The depth of a loop is the number of loops that contain its header.
        loops.each { |l| l.depth = loops.count { |o| o.include?(l.header) } }
        loops.sort_by!(&:depth)
        loops
      end

      # Adds to the body each block that reaches `from` backwards without the
      # loop header.
      #: (Loop loop, String from) -> void
      def collect(loop, from)
        work = [from]
        until work.empty?
          b = work.pop #: String
          next if loop.include?(b)

          loop.add(b)
          preds.fetch(b).each { |p| work << p unless loop.include?(p) }
        end
      end
    end
  end
end
