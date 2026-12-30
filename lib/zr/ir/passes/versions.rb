# frozen_string_literal: true

require_relative "../frequency"
require_relative "versions/copies"
require_relative "versions/facts"
require_relative "versions/guards"
require_relative "versions/terms"
require_relative "versions/walk"
require_relative "versions/ways"

module Zr
  module IR
    module Passes
      # Gives a block two versions, one for the fast ways and one for the
      # slow ways, and takes out of the fast one the tests that are decided
      # there.
      #
      # Each operator tests its operands: is it a small Integer, is the
      # method redefined, is it an Array. The slow path of the test joins the
      # fast one again, so after the join nothing is known, and the next
      # operator tests the same values again. This pass keeps the two ways
      # apart. On the fast way, each test that passed stays known. A slow path
      # goes on in the general version of the later blocks, which has all the
      # tests.
      #
      # An innermost loop starts with one test of all that its iterations
      # need (`Guards`). Then its fast version runs without these tests, until
      # a slow path leaves it for the general one. Each iteration there starts
      # with the test, so the loop comes back to the fast version.
      #
      # The versions meet again at the start of a region: a loop header, the
      # first block after a loop, and each block where nothing later is worth
      # two versions. So each loop has one way in, and `Analysis` finds it as
      # a loop for the passes after this one.
      #
      # The pass reads only the code of Ruby (`Function#tagged`). There, a word
      # that a test shows to be a pointer to a cell is one. Code that runs one
      # time (`Function#once`) keeps its tests, unless it has a loop: the pass
      # would cost more than they do.
      class Versions
        # @rbs @f: Function
        # @rbs @terms: Terms
        # @rbs @frequency: Frequency
        # @rbs @guarded: Hash[String, Guards::Guarded]
        # @rbs @walk: Walk
        # @rbs @arrived: Hash[String, Array[[Symbol, Facts]]]
        # @rbs @headers: Hash[String, Analysis::Loop]
        # @rbs @ways: Ways

        # The pass leaves a longer function as it is.
        BLOCKS = 4000
        # The new instructions that one compare less is worth, in a loop or in
        # a function that runs often (`Function#often`), and in all other code.
        PAYS = 24
        PAYS_ONCE = 16
        # The numbers that a fact keeps: false, nil, true and undef.
        SPECIAL = [0, 4, 20, 36].freeze

        #: (Function f) -> Function
        def self.run(f) = new(f).run

        #: (Function f) -> void
        def initialize(f)
          @f = f
        end

        #: () -> Function
        def run
          return @f if !@f.tagged || @f.blocks.size < 4 || @f.blocks.size > BLOCKS

          @f.drop_unreachable
          return @f if @f.once && @f.analysis.loops.empty?
          return @f unless @f.analysis.preds.fetch(@f.entry_block.name).empty?

          @terms = Terms.new(@f)
          @frequency = Frequency.new(@f)
          @guarded = Guards.new(@f, @terms, @frequency).run
          @frequency = Frequency.new(@f) unless @guarded.empty?
          @headers = @f.analysis.loops.to_h { |l| [l.header, l] }
          @ways = Ways.new(@f, @frequency)
          @arrived = { @f.entry_block.name => [[:fast, Facts.new(@terms)]] }
          @walk = Walk.new(@f, @terms, slow = {}) #: Walk
          regions.each do |blocks|
            back = @guarded[blocks.fetch(0).name]&.back
            slow.update(@ways.slow(blocks, back))
            back ? steady(blocks, back) : region(blocks)
          end
          return @f if idle?

          Copies.new(@f, @terms, @walk.version(@f.entry_block.name, :fast), loops).run
        end

        private

        # Whether the fast ways decide no test, in a function without a loop.
        # Such a function stays as it is.
        #: () -> bool
        def idle? = @headers.empty? && @walk.gains.each_value.all?(&:zero?)

        # The loops with two versions, as the blocks of each.
        #: () -> Array[Array[String]]
        def loops
          @headers.each_value.filter_map do |l|
            l.body if l.body.any? { |name| @guarded.key?(name) } && l.body.none? { |name| name != l.header && @headers.key?(name) }
          end
        end

        # The blocks in groups, in reverse postorder. Each way into a group
        # goes to its first block.
        #: () -> Array[Array[Block]]
        def regions
          preds = @f.analysis.preds
          first = {} #: Hash[String, String]
          inner = {} #: Hash[String, Analysis::Loop]
          @headers.each_value { |l| l.body.each { |name| inner[name] = l } }
          groups = {} #: Hash[String, Array[Block]]
          @f.analysis.rpo.each do |b|
            from = preds.fetch(b.name)
            # A way back, or out of a loop, starts a group.
            starts = @guarded.key?(b.name) || from.any? { |name| !first.key?(name) || inner[name]&.include?(b.name) == false }
            heads = starts ? [] : from.map { |name| first.fetch(name) }.uniq #: Array[String]
            head = first[b.name] = heads.size == 1 ? heads.fetch(0) : b.name
            (groups[head] ||= []) << b
          end
          groups.values
        end

        # Follows the ways through a loop with a test before it.
        #: (Array[Block] blocks, String back) -> void
        def steady(blocks, back)
          header = blocks.fetch(0).name
          starts = @arrived.fetch(header, []).map do |kind, facts|
            [header, kind, kind == :fast ? tested(header, facts) : facts]
          end #: Array[[String, Symbol, Facts]]
          @walk.run(blocks, starts, {}) do |from, k, facts|
            to = from.block.insts.last.targets[k][0]
            next @walk.version(header, :fast) if to == back && from.kind == :fast

            leave(from, k, facts)
          end
        end

        # What holds in the loop `header` after its test: of the `facts` before
        # it, the ones of values stay.
        #: (String header, Facts facts) -> Facts
        def tested(header, facts)
          facts.settle
          start = Facts.new(@terms, facts.values.dup) # sorbet:ignore
          @guarded.fetch(header).facts.each { |t, fact| start.hold(t, fact) }
          start
        end

        # Follows the ways through the group `blocks`. The first walk, along
        # the fast ways only, tells where two versions are worth their size.
        #: (Array[Block] blocks) -> void
        def region(blocks)
          name = blocks.fetch(0).name
          arrived = @arrived.delete(name) or return
          start = Facts.join(@terms, arrived.map(&:last))
          if @headers.key?(name)
            # The later iterations of a loop bring only what no code changes.
            start.settle
            start = Facts.new(@terms, start.values) # sorbet:ignore
          end
          single = {} #: Hash[String, bool]
          if blocks.size > 1
            @walk.run(blocks, [[name, :fast, start.copy]], single, general: false) { |_, _, _| nil }
            return if idle?

            single = meeting(blocks)
          end
          @walk.run(blocks, [[name, :fast, start]], single) { |from, k, facts| leave(from, k, facts) }
        end

        # The blocks where the two versions meet again, because what the fast
        # one saves from there on is not worth its size.
        #: (Array[Block] blocks) -> Hash[String, bool]
        def meeting(blocks)
          pays = @f.often || @frequency.loop_of(blocks.fetch(0).name) ? PAYS : PAYS_ONCE
          single = {} #: Hash[String, bool]
          saved = {} #: Hash[String, Integer]
          added = {} #: Hash[String, Integer]
          blocks.reverse_each do |b|
            next unless @walk.gains.key?(b.name)

            next_ones = b.insts.last.targets&.map(&:first) || []
            less = @walk.gains.fetch(b.name) + (next_ones.filter_map { |to| saved[to] }.max || 0)
            more = (@walk.twice?(b.name) ? b.insts.size : 0) + (next_ones.filter_map { |to| added[to] }.max || 0)
            if less * pays < more
              single[b.name] = true
              less = more = 0
            end
            saved[b.name] = less
            added[b.name] = more
          end
          single
        end

        # A way to another group: the version that it goes to.
        #: (Version from, Integer k, Facts facts) -> Version
        def leave(from, k, facts)
          to, args = from.block.insts.last.targets[k]
          kind = @guarded.key?(to) && @guarded.fetch(to).enter != from.block.name ? :general : :fast
          back = @headers[to]&.include?(from.block.name)
          unless back
            @walk.pass(facts, to, args) unless @headers.key?(to) || @guarded.key?(to)
            (@arrived[to] ||= []) << [kind, facts]
          end
          @walk.version(to, kind)
        end
      end
    end
  end
end
