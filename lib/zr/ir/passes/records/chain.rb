# frozen_string_literal: true

require_relative "../../function"

module Zr
  module IR
    module Passes
      class Records
        # The place of a record in its chain, which starts at a word in
        # memory (`top`). The lowering links the record at entry and unlinks
        # it before each return. `Placement` moves the link to the paths
        # that need it. This class then finds which paths come to a return
        # with the record still linked: only those unlink it.
        class Chain
          # @rbs @f: Function
          # @rbs @steps: Hash[String, Array[untyped]]
          # @rbs @placement: Placement
          # @rbs @top: Integer
          # @rbs @link: Inst
          # @rbs @in: Hash[String, Symbol]

          class << self
            # Marks each link in `steps` that puts the record back at the top
            # of a chain that contains it, and each call that comes before the
            # record is linked: that call does not see it. Answers false when a
            # call can come both with and without the record in the chain, or
            # when one gets its address before.
            #: (Function f, Hash[String, Array[untyped]] steps) -> bool
            def linked(f, steps)
              into = flow(f, :below, ->(a, b) { a == b ? a : :mixed }) do |name|
                last = steps[name]&.reverse_each&.find { |kind,| kind == :link || kind == :unlink }
                last && (last[0] == :link ? :linked : :below)
              end
              steps.all? do |name, list|
                state = into.fetch(name)
                list.all? do |step|
                  case step[0]
                  when :call
                    known = state == :linked || !(step[4] && state == :mixed) && !step[5]
                    step[3], step[4] = step[2], false if state == :below
                    known
                  when :link
                    known = state != :mixed
                    step[2] = state == :linked
                    state = :linked
                    known
                  when :unlink
                    state = :below
                  else true
                  end
                end
              end
            end

            # The state at the start of each block. The block gives the state
            # that a block of the function leaves, or nil for one that leaves
            # the state it got. `meet` joins two states.
            #: (Function f, Symbol start, ^(Symbol, Symbol) -> Symbol meet) { (String) -> Symbol? } -> Hash[String, Symbol]
            def flow(f, start, meet)
              into = { f.entry_block.name => start }
              order = f.analysis.rpo
              left = order.to_h { |b| [b.name, yield(b.name)] } #: Hash[String, Symbol?]
              loop do
                changed = false
                order.each do |b|
                  state = left[b.name] || into.fetch(b.name)
                  b.insts.last.targets&.each do |to, _|
                    was = into[to]
                    now = was ? meet.call(was, state) : state
                    next if now == was

                    into[to] = now
                    changed = true
                  end
                end
                return into unless changed
              end
            end
          end

          # The states of the chain's top while the function runs:
          #   :out   the frame before the record
          #   :in    the record
          #   :over  a frame that a call linked on the record
          #   :any   more than one of these
          # A path with the record linked can meet one without. No call
          # relies on the link there, because its own link dominates it. So
          # the first path unlinks the record before the join.
          MEET = lambda do |a, b|
            next a if a == b

            %i[in out].include?(a) && %i[in out].include?(b) ? :out : :any
          end

          #: (Function f, Hash[String, Array[untyped]] steps, Placement placement, Integer top) -> void
          def initialize(f, steps, placement, top)
            @f = f
            @steps = steps
            @placement = placement
            @top = top
            @link = steps.values.flatten(1).find { |kind,| kind == :link }[1]
          end

          # What stands in the place of each link and unlink, what goes at the
          # start of a block and before its last instruction, and the blocks
          # for edges that unlink the record (`Placement#split`).
          attr_reader :replaced #: Hash[Inst, Array[Inst]]
          attr_reader :starts #: Hash[String, Array[Inst]]
          attr_reader :ends #: Hash[String, Array[Inst]]
          attr_reader :edges #: Hash[[String, String], Block]

          #: () -> self
          def run
            @replaced = {}.compare_by_identity
            @starts = {}
            @ends = {}
            @edges = {}
            into = Chain.flow(@f, :out, MEET) do |name|
              state = @placement.links.key?(name) ? :in : nil
              @steps[name]&.each { |step| state = after(step) || state }
              state
            end
            @f.analysis.rpo.each do |b|
              state = into.fetch(b.name)
              if @placement.links.key?(b.name)
                @starts[b.name] = link(state)
                state = :in
              end
              @steps[b.name]&.each do |step|
                kind, i, = step
                case kind
                when :link then @replaced[i] = @placement.kept.key?(i) ? link(state) : []
                when :unlink then @replaced[i] = unlink(state, i)
                end
                state = after(step) || state
              end
              leave(b, into) if state == :in
            end
            self
          end

          private

          # The state that a step leaves, or nil when it leaves the chain
          # alone.
          #: (untyped step) -> Symbol?
          def after(step)
            case step[0]
            when :link then :in if @placement.kept.key?(step[1])
            when :unlink then :out
            when :call then :over if step[3][@top] == 1
            end
          end

          # `b` leaves the record linked. A target that comes without it on
          # another path gets it unlinked.
          #: (Block b, Hash[String, Symbol] into) -> void
          def leave(b, into)
            targets = b.insts.last.targets or return
            return @ends[b.name] = unlink(:in) if targets.size == 1 && into[targets[0][0]] == :out

            targets.each do |to, _|
              next unless into[to] == :out

              @edges[[b.name, to]] ||= @placement.side(b, to).tap { |side| side.insts.unshift(*unlink(:in)) }
            end
          end

          # Links the record: first the word that leads to the frame before
          # it, which is the top now.
          #: (Symbol state) -> Array[Inst]
          def link(state)
            return [] if state == :in

            made = Inst.new(:store, args: @link.args.dup, offset: @link.offset, flags: Inst::LINK, region: :task)
            return [made] unless state == :out

            prev = @f.value
            [Inst.new(:load, type: "i64", results: [prev], args: [@link.args[1]], offset: @link.offset, flags: Inst::ACCESS, region: :task),
             Inst.new(:store, args: [prev, @link.args[0]], flags: Inst::ACCESS), made]
          end

          # Makes the frame before the record the top again. `i` is the store
          # of the lowering, whose value is right on each path.
          #: (Symbol state, ?Inst? i) -> Array[Inst]
          def unlink(state, i = nil)
            return [] if state == :out
            return [i] if i && state == :any

            prev = @f.value
            [Inst.new(:load, type: "i64", results: [prev], args: [@link.args[0]], flags: Inst::ACCESS),
             Inst.new(:store, args: [prev, @link.args[1]], offset: @link.offset, flags: Inst::UNLINK, region: :task)]
          end
        end
      end
    end
  end
end
