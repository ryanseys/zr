# frozen_string_literal: true

require_relative "../frequency"
require_relative "../record_words"
require_relative "../variables"
require_relative "records/chain"
require_relative "records/placement"

module Zr
  module IR
    module Passes
      # Puts the stores of a function's record (`Function#record`) where the
      # fewest runs pay for them.
      #
      # The lowering writes the record as if a store cost nothing: the full
      # header at entry, each local when it is assigned, each value that a
      # call stages, and an empty word in each slot that is free again. But
      # only other code reads the record from memory, in three ways:
      #
      # - A call that sees the record (`Record#sees`) reads the header. It
      #   reads the value slots that the word at `Record#live` names, so a
      #   slot that is free, or that holds a constant, is not read. It
      #   finds the record from the top of the chain.
      # - A call that gets the address of a slot reads that slot and the
      #   ones after it that are in use.
      # - A load that `Locals` left reads its word.
      #
      # So a store is needed at its readers only. The pass takes all stores
      # out, and puts each back in the blocks that cover its readers for the
      # fewest runs (`Placement`). A function that returns before its first
      # call then writes no record, and a slow path writes the record that
      # it needs.
      #
      # `Record#live` gets a mask: the low bit is 1, and the bit n + 1 is
      # set when the slot n holds a Value. Each call finds the mask of its
      # own there. A record with more slots than a mask has bits keeps the
      # count of its slots (two times the count, so the low bit is 0). Then
      # each call reads all slots, and a free slot gets its empty word.
      #
      # The lowering marks four kinds of stores (`Inst#flags`): `CLEAR`, a
      # slot is free from here; `PLAIN`, the value is not a cell; `LINK`, the
      # record becomes the top of its chain; and `UNLINK`, the frame before
      # it does.
      class Records
        # @rbs @f: Function
        # @rbs @record: Record
        # @rbs @words: RecordWords
        # @rbs @rec: String
        # @rbs @header: Integer
        # @rbs @slots: Integer
        # @rbs @named: Integer
        # @rbs @held: Array[Integer]
        # @rbs @first: Integer
        # @rbs @shift: Integer
        # @rbs @fixed: Integer
        # @rbs @counted: bool
        # @rbs @top: Integer
        # @rbs @steps: Hash[String, Array[untyped]]
        # @rbs @constants: Hash[String, Integer]
        # @rbs @empty: Integer?
        # @rbs @joins: Hash[String, Integer]
        # @rbs @lost: Hash[String, Integer]
        # @rbs @children: Hash[String, Array[String]]
        # @rbs @blocks: Hash[String, Block]
        # @rbs @writes: Hash[Inst, Write?]
        # @rbs @meets: Hash[String, Array[Meet]]
        # @rbs @wants: Hash[String, Array[[Inst, Integer]]]
        # @rbs @placement: Placement
        # The state of each word, and the words that are free, that need no
        # collector, that only a Write has, and that nothing wrote.
        # @rbs @current: Array[untyped]
        # @rbs @free: Integer
        # @rbs @still: Integer
        # @rbs @pending: Integer
        # @rbs @blank: Integer
        # @rbs @changed: bool

        # One write of a word: its number, the block that it is in, and the
        # value that it leaves. `inst` is the store, or nil for a write at
        # the start of a block where equal writes meet. `free` says that the
        # slot holds nothing from there, and `still` that the value is not a
        # cell, so the collector does not need it. `sinks` are the blocks that
        # need the value in memory.
        # @rbs skip
        Write = Struct.new(:word, :block, :inst, :value, :free, :still, :sinks)
        # The state of a word that is in memory already: a call wrote it, or
        # each way to a join stores it.
        STORED = Write.new.freeze
        # The state of a word that nothing wrote.
        BLANK = Write.new.freeze
        # The state of a word where different writes meet: one for each block
        # before the join (`from`). `found` is what it comes to (`settle`):
        # one of the writes, `own` (a write at the start of the join), or
        # STORED. `rank` counts the answers that `settle` has ruled out.
        # @rbs skip
        Meet = Struct.new(:word, :block, :from, :own, :rank, :found)
        # The state of a slot after a call that can write it, when a Meet
        # came to the call: free if that was free, else STORED.
        # @rbs skip
        After = Struct.new(:meet)

        # The highest slot that a mask has a bit for: the bit above the mask
        # stays 0, so the word is not negative.
        LAST = 61

        #: (Function f) -> Function
        def self.run(f) = f.record&.live ? new(f).run : f

        #: (Function f) -> void
        def initialize(f)
          @f = f
          @record = f.record #: Record
        end

        #: () -> Function
        def run
          @f.drop_unreachable
          @words = RecordWords.new(@f)
          return @f unless @words.usable? && number && read_steps

          @children = Hash.new { |h, name| h[name] = [] }
          @blocks = {}
          @f.analysis.rpo.each do |b|
            @blocks[b.name] = b
            up = @f.analysis.idom[b.name]
            @children[up] << b.name if up
          end
          asked, set = summaries
          ways = Variables.new(@f, asked, set, {})
          @joins = ways.joins
          @lost = ways.meets((2 << @top) - 1)
          gather
          settle
          place
          @f
        end

        private

        # Gives each word of the record its number (`RecordWords#index`), and
        # the top of the chain the next one, which it returns. Returns nil for
        # a record that this pass does not know the layout of.
        #: () -> Integer?
        def number
          offsets = @words.offsets
          return unless offsets[0] == 0 && @words.index.key?(@record.live)

          @first = offsets.index { |at| at >= @record.values } || offsets.size
          slots = offsets.drop(@first)
          return unless slots.each_with_index.all? { |at, i| at == slots[0] + (8 * i) }

          @slots = @words.all & (-1 << @first)
          @shift = slots.empty? ? 0 : (slots[0] - @record.values) / 8
          @fixed = @record.shared.sum { |r| r.step(8).sum { |at| 1 << ((at.to_int - @record.values) / 8) } }
          @counted = @shift + slots.size > LAST + 1 || @fixed >= 2 << LAST
          @header = @words.all & ~@slots & ~1
          @header &= ~(1 << @words.index.fetch(@record.live)) unless @counted
          @named = offsets.each_with_index.sum { |at, n| @record.named&.cover?(at) ? 1 << n : 0 }
          @held = @record.held.filter_map { |at| @words.index[at] }
          @top = offsets.size
        end

        # What each block does to the record, in order:
        #   [:load, inst, word]
        #   [:store, inst, word]
        #   [:call, inst, argv, writes, sees, given]
        #                         the masks of the words that it gets the
        #                         address of and that it can write, whether it
        #                         sees the record, and whether it gets the
        #                         address of the record itself
        #   [:link, inst, again]  `again`: the record is in the chain, under
        #                         another one
        #   [:unlink, inst]
        # Answers false when the lowering does something else.
        #: () -> bool
        def read_steps
          relinks = @f.callees.filter_map { |c| c.fn if @record.relinks.include?(c.symbol) }
          dropped = [0, (@words.index.fetch(@record.live) unless @counted)]
          @constants = {}
          @steps = {}
          linked = false
          @f.analysis.rpo.each do |b|
            events = @words.events[b.name] || []
            k = 0
            steps = [] #: Array[untyped]
            b.insts.each_with_index do |i, at|
              if (kind, _, n, writes, = events[k]) && events[k][4] == at
                k += 1
                case kind
                when :load
                  return false if dropped.include?(n)

                  steps << [:load, i, n]
                when :store
                  @empty ||= @constants[i.args[0]] if i.flags == Inst::CLEAR
                  steps << [:store, i, n]
                else
                  argv = writes & ~@words.written
                  sees = n == @words.all
                  writes |= 1 << @top if relinks.include?(i.callee)
                  given = i.args.any? { |a| (offset = @words.at[a]) && offset < @record.values }
                  steps << [:call, i, argv, sees ? writes : argv, sees, given]
                end
              elsif i.op == :store && i.flags == Inst::LINK
                @rec = i.args[0]
                linked = true
                steps << [:link, i, false]
              elsif i.op == :store && i.flags == Inst::UNLINK then steps << [:unlink, i]
              elsif i.op == :iconst then @constants[i.results[0]] = i.args[0]
              end
            end
            @steps[b.name] = steps unless steps.empty?
          end
          linked && Chain.linked(@f, @steps)
        end

        # For each block, the words that it reads before it writes them, and
        # the words that it writes. A call that sees the record reads all of
        # them here: which slots are free is not known yet.
        #: () -> [Hash[String, Integer], Hash[String, Integer]]
        def summaries
          seen = @header | @slots | (1 << @top)
          asked = {} #: Hash[String, Integer]
          set = {} #: Hash[String, Integer]
          @steps.each do |name, steps|
            reads = writes = 0
            steps.each do |kind, _, a, clobbered, sees|
              case kind
              when :load then reads |= (1 << a) & ~writes
              when :store then writes |= 1 << a
              when :call
                reads |= (sees ? a | seen : a) & ~writes
                writes |= clobbered
              else
                reads |= (1 << @top) & ~writes if a
                writes |= 1 << @top
              end
            end
            asked[name] = reads unless reads.zero?
            set[name] = writes unless writes.zero?
          end
          [asked, set]
        end

        # Visits each block after its immediate dominator. `@current` has the
        # state of each word there, and the block changes it.
        #: (?Array[Integer] masks) { (Block) -> void } -> void
        def descend(masks = [0, 0, 0, 0])
          work = [[@f.entry_block.name, Array.new(@top + 1, BLANK), masks]] #: Array[untyped]
          while (name, current, masks = work.pop)
            @current = current.dup
            @free, @still, @pending, @blank = masks
            yield @blocks.fetch(name)
            masks = [@free, @still, @pending, @blank]
            @children[name].reverse_each { |child| work << [child, @current, masks] }
          end
        end

        # The first walk: makes a Write for each store, and a Meet for each
        # word whose writes meet at a join, with the state that each block
        # before the join leaves.
        #: () -> void
        def gather
          @writes = {} #: Hash[Inst, Write?]
                    .compare_by_identity
          @meets = {}
          passed = Hash.new { |h, name| h[name] = [] } #: Hash[String, Array[untyped]]
          descend do |b|
            joins = @joins.fetch(b.name, 0)
            words = Variables.bits(joins)
            # Nothing reads one of these words before the next write of it.
            # So it needs no Meet, but its state is not known.
            Variables.bits(@lost.fetch(b.name, 0) & ~joins).each { |n| @current[n] = BLANK }
            @meets[b.name] = words.map { |n| @current[n] = Meet.new(n, b.name, {}, nil, 0, nil) } unless words.empty?
            @steps[b.name]&.each { |step| note(b, step) }
            b.insts.last.targets&.each { |to, _| passed[to] << [b.name, @current] if @joins.key?(to) }
          end
          @meets.each do |name, meets|
            passed.fetch(name).each { |from, current| meets.each { |m| m.from[from] = current[m.word] } }
          end
        end

        # The state after one step, in the first walk.
        #: (Block b, untyped step) -> void
        def note(b, step)
          kind, i, n, writes, = step
          case kind
          when :store
            was = @current[n]
            free = i.flags == Inst::CLEAR && !@counted
            # A write of what the word has already is not needed.
            return @writes[i] = nil if was.is_a?(Write) && was.value == i.args[0] && was.free == free

            still = i.flags == Inst::PLAIN || @constants.key?(i.args[0])
            @current[n] = @writes[i] = Write.new(n, b.name, i, i.args[0], free, still, [])
          when :link, :unlink then @current[@top] = @writes[i] = Write.new(@top, b.name, i, i, false, false, [])
          when :call then Variables.bits(writes).each { |w| @current[w] = after(w) }
          end
        end

        # The state of the word `n` after a call that can write it. A call
        # that gets the address of a row of slots writes only the ones in use.
        #: (Integer n) -> (Write | After)
        def after(n)
          state = @current[n]
          return STORED if @slots[n].zero?

          case state
          when Write then state.free ? state : STORED
          when Meet then After.new(state)
          else state
          end
        end

        # Finds what each Meet comes to. The first answer that agrees with
        # all known ways to the join holds until a round shows that it does
        # not, so a loop that does not write a word does not end its state.
        #: () -> void
        def settle
          meets = @meets.values.flatten(1)
          loop do
            @changed = false
            meets.each { |m| decide(m) }
            break unless @changed
          end
        end

        # The answers for `m`, by rank: 0, one write reaches the join on each
        # way. 1, the writes that reach it leave one value. From 2 on, a
        # parameter of the block has the value of each way. After these, the
        # word must be in memory.
        #: (Meet m) -> void
        def decide(m)
          found, was = m.found, m.own&.dup
          known = m.from.filter_map { |name, state| (s = state_of(state)) && [name, s] } #: Array[[String, Write]]
          return if known.empty?

          b = @blocks.fetch(m.block)
          m.rank += 1 until answers?(m, known, b)
          @changed = true unless m.found.equal?(found) && m.own == was
        end

        #: (Meet m, Array[[String, Write]] known, Block b) -> bool
        def answers?(m, known, b)
          states = known.map(&:last).reject { |s| s.equal?(m.own) }
          if m.rank.zero?
            m.found = states[0]
            return states.all? { |s| s.equal?(m.found) }
          end
          if m.rank == 2 + b.params.size || states.any? { |s| s.equal?(STORED) || s.equal?(BLANK) }
            m.rank = 2 + b.params.size
            m.found = STORED
            return true
          end
          own = m.own ||= Write.new(m.word, m.block, nil, nil, false, false, [])
          m.found = own
          own.free = states.all?(&:free)
          own.still = states.all?(&:still)
          own.value = m.rank == 1 ? states[0]&.value : b.params[m.rank - 2][0]
          return states.all? { |s| s.value == own.value } if m.rank == 1

          known.all? { |name, s| @blocks.fetch(name).insts.last.targets[0][1][m.rank - 2] == s.value }
        end

        # What a state comes to as far as it is known, or nil.
        #: (Write | Meet | After state) -> Write?
        def state_of(state)
          case state
          when Meet then state.found
          when After
            found = state.meet.found
            found && !found.free ? STORED : found
          else state
          end
        end

        # The second walk: finds the readers of each write, then puts the
        # stores in their places.
        #: () -> void
        def place
          @placement = Placement.new(@f, @top)
          @wants = {}
          stored = @meets.transform_values { |meets| meets.sum { |m| m.found.equal?(STORED) ? 1 << m.word : 0 } }
          all = (2 << @top) - 1
          descend([0, 0, 0, all]) do |b|
            @meets[b.name]&.each do |m|
              found = m.found #: Write
              write(m.word, found) unless m.rank.zero? && !found.equal?(STORED)
            end
            @steps[b.name]&.each { |step| pass(b, step) }
            targets = b.insts.last.targets
            targets&.each do |to, _|
              words = stored.fetch(to, 0)
              next if words.zero?

              targets.size == 1 ? read(b.name, words) : sink(@placement.edge(b, to), words)
            end
          end
          @placement.run(@writes.values.compact + @meets.values.flatten(1).filter_map(&:own))
          rewrite(Chain.new(@f, @steps, @placement, @top).run)
        end

        # One step of the second walk: notes what it reads, then its writes.
        #: (Block b, untyped step) -> void
        def pass(b, step)
          kind, i, n, writes, sees = step
          case kind
          when :load then read(b.name, 1 << n)
          when :store
            w = @writes.fetch(i)
            write(n, w) if w
          when :call
            in_use = n & ~@free
            read(b.name, in_use | (sees ? @header | (1 << @top) | seen(b, i, in_use) : 0))
            Variables.bits((writes & ~@slots) | (writes & in_use)).each { |w| write(w, STORED) }
          else
            read(b.name, 1 << @top) if n
            w = @writes.fetch(i) #: Write
            write(@top, w)
          end
        end

        # The slots that the call `i` finds through the mask of the record,
        # as a mask of words. A constant is not a cell, and one slot is
        # enough for a cell that more than one word has. There are two
        # exceptions:
        # - The callee can put a new cell in a slot of `argv`, the ones that
        #   it gets the address of (`zr_kw_tab_in` does). So each of them is
        #   there, and it does not stand for another slot.
        # - A slot in `Record#named` is there, because its reader wants the
        #   value itself. But the reader takes the empty value for a slot
        #   that is not there.
        #: (Block b, Inst i, Integer argv) -> Integer
        def seen(b, i, argv)
          return @slots if @counted

          used = @slots & ~@free & ~argv
          found = Variables.bits(used & @named).sum { |n| empty?(@current[n].value) ? 0 : 1 << n }
          rest = used & ~@named & ~@still
          unless rest.zero?
            have = {} #: Hash[untyped, bool]
            @held.each { |n| have[@current[n].value] = true }
            Variables.bits(found).each { |n| have[@current[n].value] = true }
            Variables.bits(rest).each do |n|
              v = @current[n].value
              next if v && have.key?(v)

              have[v] = true
              found |= 1 << n
            end
          end
          found |= argv
          live = @fixed | ((found >> @first) << @shift)
          (@wants[b.name] ||= []) << [i, (live << 1) | 1]
          found
        end

        # Whether `value` is the constant that a free slot has.
        #: (String? value) -> bool
        def empty?(value) = !value.nil? && @constants.key?(value) && @constants[value] == @empty

        # The word `n` has the state `state` from here.
        #: (Integer n, Write state) -> void
        def write(n, state)
          bit = 1 << n
          @current[n] = state
          state.free ? @free |= bit : @free &= ~bit
          state.still ? @still |= bit : @still &= ~bit
          state.equal?(STORED) ? @pending &= ~bit : @pending |= bit
          @blank &= ~bit
        end

        # The block `name` needs the words of the mask in memory, and so has
        # them for the blocks that it dominates.
        #: (String name, Integer words) -> void
        def read(name, words)
          sink(name, words)
          @pending &= ~words
        end

        #: (String name, Integer words) -> void
        def sink(name, words)
          raise "#{@f.name}: #{name} reads a word of the record that nothing wrote" if words.anybits?(@blank)

          Variables.bits(words & @pending).each { |n| @current[n].sinks << name }
        end

        # Takes out the stores that are not in their place, and puts in the
        # others, with the mask of each call.
        #: (Chain chain) -> void
        def rewrite(chain)
          live = live_stores
          @f.analysis.rpo.each do |b|
            out = stores(@placement.starts[b.name]).concat(chain.starts.fetch(b.name, []))
            steps = @steps[b.name]
            if steps
              put = steps.to_h { |kind, i,| [i, replacement(kind, i, live, chain)] }.compare_by_identity
              b.insts.each { |i| put.key?(i) ? out.concat(put.fetch(i)) : out << i }
            else
              next if out.empty? && !chain.ends.key?(b.name)

              out.concat(b.insts)
            end
            out.insert(-2, *chain.ends.fetch(b.name, []))
            b.insts.replace(out)
          end
          @f.changed!(:insts)
          @placement.split(chain.edges)
        end

        # What stands in the place of the instruction `i` of a step.
        #: (Symbol kind, Inst i, Hash[Inst, Inst] live, Chain chain) -> Array[Inst]
        def replacement(kind, i, live, chain)
          case kind
          when :store then @placement.kept.key?(i) ? [i] : []
          when :link, :unlink then chain.replaced.fetch(i)
          when :call then [live[i], i].compact
          else [i]
          end
        end

        # The stores of `writes`, in the order of their words.
        #: (Array[Write]? writes) -> Array[Inst]
        def stores(writes)
          return [] unless writes

          writes.sort_by(&:word).map do |w|
            Inst.new(:store, args: [w.value, @rec], offset: @words.offsets[w.word], flags: Inst::ACCESS)
          end
        end

        # The store of its mask before each call that sees the record, where
        # the word does not have it already: `{ call => store }`.
        #: () -> Hash[Inst, Inst]
        def live_stores
          into = known_masks
          values = {} #: Hash[Integer, String]
          found = {} #: Hash[Inst, Inst]
                  .compare_by_identity
          @wants.each do |name, wants|
            have = into[name]
            wants.each do |i, mask|
              next if mask == have

              have = mask
              v = values[mask] ||= @f.value
              found[i] = Inst.new(:store, args: [v, @rec], offset: @record.live, flags: Inst::ACCESS)
            end
          end
          @f.entry_block.insts.unshift(*values.map { |mask, v| Inst.new(:iconst, type: "i64", args: [mask], results: [v]) })
          found
        end

        # The mask that the word has at the start of each block, when each
        # way to the block leaves the same one.
        #: () -> Hash[String, Integer]
        def known_masks
          into = { @f.entry_block.name => 0 }
          loop do
            changed = false
            @f.analysis.rpo.each do |b|
              mask = @wants[b.name]&.last&.last || into.fetch(b.name)
              b.insts.last.targets&.each do |to, _|
                was = into[to]
                next if was == mask || was == 0

                into[to] = was ? 0 : mask
                changed = true
              end
            end
            return into unless changed
          end
        end
      end
    end
  end
end
