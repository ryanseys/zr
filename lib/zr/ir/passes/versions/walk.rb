# frozen_string_literal: true

require_relative "facts"

module Zr
  module IR
    module Passes
      class Versions
        # A version of a block, and what its facts decide in it.
        class Version
          attr_reader :block #: Block
          # `:fast`, or `:general` for the way of the slow paths.
          attr_reader :kind #: Symbol
          # The version that each target of its last branch goes to, nil for a
          # target that it never takes.
          attr_accessor :out #: Array[Version?]
          # The results that are a known number.
          attr_reader :known #: Hash[String, Integer]
          # The operands of a mask that tests less than it did, by its result.
          attr_reader :narrowed #: Hash[String, Array[String]]
          # What the last branch tests, when a part of its condition is known.
          attr_accessor :condition #: String?

          #: (Block block, Symbol kind) -> void
          def initialize(block, kind)
            @block = block
            @kind = kind
            reset
          end

          #: () -> void
          def reset
            @out = []
            @known = {}
            @narrowed = {}
            @condition = nil
          end
        end

        # Follows the ways through some blocks of a function, in their
        # reverse postorder, and finds what is known on each of them. A block
        # that a fast way and a slow one come to gets a version for each.
        class Walk
          # @rbs @f: Function
          # @rbs @terms: Terms
          # @rbs @slow: Hash[String, Array[bool]]
          # @rbs @versions: Hash[Symbol, Hash[String, Version]]
          # @rbs @arrived: Hash[Symbol, Hash[String, Array[Facts]]]
          # @rbs @general: bool
          # @rbs @twice: Hash[String, bool]
          # @rbs @inside: Hash[String, bool]

          # What a fact says of a value that goes to a block parameter: its
          # tag.
          TAG = 7 | Facts::NONZERO

          # The number of compares that the last walk decided on the fast
          # ways of each block.
          attr_reader :gains #: Hash[String, Integer]

          # `slow`: for each block with more than one target, whether the way
          # to each of them is a slow one.
          #: (Function f, Terms terms, Hash[String, Array[bool]] slow) -> void
          def initialize(f, terms, slow)
            @f = f
            @terms = terms
            @slow = slow
            @versions = { fast: {}, general: {} }
            @gains = {}
          end

          # Whether the last walk gave the block `name` two versions.
          #: (String name) -> bool
          def twice?(name) = @twice.key?(name)

          # The version of the block `name` for the ways of `kind`.
          #: (String name, Symbol kind) -> Version
          def version(name, kind) = @versions.fetch(kind)[name] ||= Version.new(@f.block_named(name), kind)

          # Walks through `blocks`. `starts` has the facts that come from the
          # blocks before them, as `[name, kind, facts]`. A block of `single`
          # has one version for all its ways. Yields each way that leaves
          # `blocks`, or that goes back to the first one: the version that it
          # comes from, the number of the target, and the facts. The block of
          # the caller gives the version that it goes to. Without `general`, it
          # follows only the fast ways.
          # @rbs blocks: Array[Block]
          # @rbs starts: Array[[String, Symbol, Facts]]
          # @rbs single: Hash[String, bool]
          # @rbs general: bool
          # @rbs &block: (Version, Integer, Facts) -> Version?
          # @rbs return: void
          def run(blocks, starts, single, general: true)
            @gains = {}
            @twice = {}
            @general = general
            inside = blocks.to_h { |b| [b.name, true] }
            @inside = inside.dup
            inside.delete(blocks.fetch(0).name)
            @arrived = { fast: {}, general: {} }
            starts.each { |name, kind, facts| arrive(name, kind, facts) }
            blocks.each do |b|
              @twice[b.name] = true if @arrived.each_value.all? { |lists| lists.key?(b.name) }
              @arrived.each do |kind, lists|
                list = lists.delete(b.name) or next
                visit(version(b.name, kind), Facts.join(@terms, list)) do |from, k, to, args, facts|
                  if inside.key?(to)
                    slow = !single.key?(to) && (kind == :general || @slow[b.name]&.[](k))
                    pass(facts, to, args)
                    arrive(to, slow ? :general : :fast, facts)
                    from.out[k] = version(to, slow ? :general : :fast)
                  else
                    from.out[k] = yield from, k, facts
                  end
                end
              end
            end
          end

          # Gives the parameters of the block `to` what is known of `args`.
          #: (Facts facts, String to, Array[String] args) -> void
          def pass(facts, to, args)
            return if args.empty?

            found = args.map { |a| tag_of(facts.known(facts.term(a))) }
            @f.block_named(to).params.each_with_index do |(v, _), k|
              fact = found[k]
              facts.hold(@terms.leaf(v), fact) if fact
            end
          end

          private

          #: (String name, Symbol kind, Facts facts) -> void
          def arrive(name, kind, facts)
            (@arrived.fetch(kind)[name] ||= []) << facts if @general || kind == :fast
          end

          #: (fact? fact) -> fact?
          def tag_of(fact)
            return unless fact
            return fact if fact[2] && SPECIAL.include?(fact[2])

            set = fact[0] & TAG
            clear = fact[1] & TAG
            [set, clear, nil] unless (set | clear).zero?
          end

          # Finds what `here` decides in `version`, and yields each way out.
          #: (Version version, Facts here) { (Version, Integer, String, Array[String], Facts) -> void } -> void
          def visit(version, here)
            version.reset
            b = version.block
            here.shown&.place = b.name
            b.insts.each do |i|
              here.pass(i)
              case i.op
              when :icmp, :fcmp
                number = here.known(here.term(i.results[0]))&.[](2)
                version.known[i.results[0]] = number if number
              when :band then narrow(version, here, i)
              end
            end
            @gains[b.name] = version.known.size if version.kind == :fast
            last = b.insts.last
            targets = last.targets or return
            sides = ways(version, here, last)
            version.out = Array.new(targets.size)
            targets.each_with_index { |(to, args), k| (side = sides[k]) && yield(version, k, to, args, side) }
          end

          # The facts on each way out of a block that ends with `last`, nil for
          # a way that it never takes.
          #: (Version version, Facts here, Inst last) -> Array[Facts?]
          def ways(version, here, last)
            return [here] if last.targets.size == 1
            return last.targets.map { here.copy } unless last.op == :brif

            condition = simpler(here, last.args[0])
            version.condition = condition unless condition == last.args[0]
            t = here.term(condition)
            case here.truth(t)
            when true then [here, nil]
            when false then [nil, here]
            else
              other = here.copy
              [here, other].each_with_index do |side, k|
                side.shown = nil if version.kind == :general || @slow[version.block.name]&.[](k) || !@inside.key?(last.targets[k][0])
                side.learn(t, k.zero?)
              end
            end
          end

          # Notes the operands of the `band` `i` when the mask of two values
          # needs to test only one of them, because the other is known to have
          # the bits.
          #: (Version version, Facts here, Inst i) -> void
          def narrow(version, here, i)
            a, b = i.args
            both = @terms.maker(a)
            return unless both && both.op == :band && (mask = @terms.number(here.term(b))) && mask <= Facts::LOW

            x, y = both.args
            if has?(here, x, mask) then version.narrowed[i.results[0]] = [y, b]
            elsif has?(here, y, mask) then version.narrowed[i.results[0]] = [x, b]
            end
          end

          #: (Facts here, String v, Integer mask) -> bool
          def has?(here, v, mask)
            fact = here.known(here.term(v))
            !fact.nil? && (mask & ~fact[0]).zero?
          end

          # The part of the condition `v` that is not known.
          #: (Facts here, String v) -> String
          def simpler(here, v)
            while (i = @terms.maker(v)) && (i.op == :band || i.op == :bor) && i.args.all? { |a| @terms.flags[here.term(a)] }
              a, b = i.args
              if here.truth(here.term(a)) == (i.op == :band) then v = b
              elsif here.truth(here.term(b)) == (i.op == :band) then v = a
              else break
              end
            end
            v
          end
        end
      end
    end
  end
end
