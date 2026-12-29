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

          # What most versions decide.
          NOTHING = Hash.new.freeze #: Hash[String, untyped]

          #: (Block block, Symbol kind) -> void
          def initialize(block, kind)
            @block = block
            @kind = kind
            reset
          end

          #: () -> void
          def reset
            @out = []
            @known = @narrowed = NOTHING
            @condition = nil
          end

          # Notes that the result `v` is `number`.
          #: (String v, Integer number) -> void
          def know(v, number)
            @known = {} if @known.frozen?
            @known[v] = number
          end

          # Notes that the mask that makes `v` tests only `args`.
          #: (String v, Array[String] args) -> void
          def narrow(v, args)
            @narrowed = {} if @narrowed.frozen?
            @narrowed[v] = args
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

          # Whether a fast way and a slow one came to the block `name` in the
          # last walk.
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
          # follows only the fast ways, and only notes where the slow ones come.
          # @rbs blocks: Array[Block]
          # @rbs starts: Array[[String, Symbol, Facts]]
          # @rbs single: Hash[String, bool]
          # @rbs general: bool
          # @rbs &block: (Version, Integer, Facts) -> Version?
          # @rbs return: void
          def run(blocks, starts, single, general: true, &)
            @gains = {}
            @twice = {}
            @general = general
            @inside = blocks.to_h { |b| [b.name, true] }
            first = blocks.fetch(0).name
            @arrived = { fast: {}, general: {} }
            starts.each { |name, kind, facts| arrive(name, kind, facts) }
            blocks.each do |b|
              fast = @arrived.fetch(:fast).delete(b.name)
              slow = @arrived.fetch(:general).delete(b.name)
              @twice[b.name] = true if fast && slow
              enter(b, :fast, fast, first, single, &) if fast
              enter(b, :general, slow, first, single, &) if slow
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

          # Follows the ways of `kind` through the block `b`, which bring the facts
          # `list`. `first` is the first block of the walk. The rest is as for
          # `run`.
          # @rbs b: Block
          # @rbs kind: Symbol
          # @rbs list: Array[Facts]
          # @rbs first: String
          # @rbs single: Hash[String, bool]
          # @rbs &block: (Version, Integer, Facts) -> Version?
          # @rbs return: void
          def enter(b, kind, list, first, single)
            return b.insts.last.targets&.each { |to, _| arrive(to, kind) } if list.empty?

            visit(version(b.name, kind), Facts.join(@terms, list)) do |from, k, to, args, facts|
              if to == first || !@inside.key?(to)
                from.out[k] = yield from, k, facts
              else
                way = !single.key?(to) && (kind == :general || @slow[b.name]&.[](k)) ? :general : :fast
                follow(facts, way, to, args)
                from.out[k] = version(to, way)
              end
            end
          end

          # Goes on with `facts` in the block `to`, unless this walk leaves out the
          # slow ways.
          #: (Facts facts, Symbol kind, String to, Array[String] args) -> void
          def follow(facts, kind, to, args)
            return arrive(to, kind) unless @general || kind == :fast

            pass(facts, to, args)
            arrive(to, kind, facts)
          end

          # Notes a way of `kind` to the block `name`. One with no `facts` is not
          # followed.
          #: (String name, Symbol kind, ?Facts? facts) -> void
          def arrive(name, kind, facts = nil)
            list = @arrived.fetch(kind)[name] ||= []
            list << facts if facts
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
            @terms.telling.fetch(b.name).each do |i|
              case i.op
              when :icmp, :fcmp
                number = here.known(here.term(i.results[0]))&.[](2)
                version.know(i.results[0], number) if number
              when :band then narrow(version, here, i)
              else here.pass(i)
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
              slow = @slow[version.block.name]
              # A way that is not followed needs no facts of its own.
              left = @general ? nil : slow&.index(true)
              [here, left ? here : here.copy].each_with_index do |side, k|
                next if k == left

                side.shown = nil if version.kind == :general || slow&.[](k) || !@inside.key?(last.targets[k][0])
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
            if has?(here, x, mask) then version.narrow(i.results[0], [y, b])
            elsif has?(here, y, mask) then version.narrow(i.results[0], [x, b])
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
