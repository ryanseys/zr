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
        # @rbs @doubles: Integer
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
        # The blocks before each join, in the order of `Meet#from`.
        # @rbs @before: Hash[String, Array[String]]
        # The index of the block of a walk in `Analysis#rpo`.
        # @rbs @here: Integer
        # @rbs @wants: Hash[String, Array[[Inst, Integer]]]
        # @rbs @placement: Placement
        # The free words and the still ones at the start of each block.
        # @rbs @free_at: Hash[String, Integer]
        # @rbs @still_at: Hash[String, Integer]
        # The state of each word at a point of a walk, and masks of the words
        # that are free, that are still, that only a Write has, and that
        # nothing wrote.
        # @rbs @current: Array[untyped]
        # @rbs @free: Integer
        # @rbs @still: Integer
        # @rbs @pending: Integer
        # @rbs @blank: Integer

        # One write of a word. A write is equal only to itself.
        class Write
          # The number of the word.
          attr_reader :word #: Integer
          # The index in `Analysis#rpo` of the block that it is in.
          attr_reader :block #: Integer
          # The store, or nil for a write at the start of a block where equal
          # writes meet.
          attr_reader :inst #: Inst?
          # What it leaves in the word: a value, or the instruction for the
          # top of the chain.
          attr_reader :value #: untyped
          # The blocks that need the value in memory, in the order of the walk
          # (`Placement#run`).
          attr_reader :sinks #: Array[Integer]

          #: (Integer word, Integer block, Inst? inst, untyped value) -> void
          def initialize(word, block, inst, value)
            @word = word
            @block = block
            @inst = inst
            @value = value
            @sinks = []
          end
        end

        # The state of a word where different writes meet.
        class Meet
          # The number of the word, and the block that is the join.
          attr_reader :word #: Integer
          attr_reader :block #: String
          # The state that each block before the join leaves, in the order of
          # `@before`.
          attr_reader :from #: Array[Write | Meet]
          # What it comes to (`settle`): one of the writes, a write at the
          # start of the join, or STORED.
          attr_accessor :found #: Write?
          # The answers of `holds?`, and the ones that need them to be yes.
          attr_reader :known #: Hash[Write | String, bool]
          attr_reader :users #: Hash[Write | String, Array[[Meet, Write | String]]]

          #: (Integer word, String block) -> void
          def initialize(word, block)
            @word = word
            @block = block
            @from = []
            @found = nil
            @known = {}
            @users = {}
          end
        end

        # The state of a word that is in memory already: a call wrote it, or
        # each way to a join stores it.
        STORED = Write.new(-1, 0, nil, nil).freeze
        # The state of a word that nothing wrote.
        BLANK = Write.new(-1, 0, nil, nil).freeze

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

          @children = {}
          @blocks = {}
          @f.analysis.rpo.each do |b|
            @blocks[b.name] = b
            up = @f.analysis.idom[b.name]
            (@children[up] ||= []) << b.name if up
          end
          find_free
          find_joins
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

          @doubles = @words.doubles
          @first = offsets.index { |at| at >= @record.values } || offsets.size
          slots = offsets.drop(@first).reject { |at| @record.doubles.cover?(at) }
          return unless slots.each_with_index.all? { |at, i| at == slots[0] + (8 * i) }

          @slots = @words.all & ~@doubles & (-1 << @first)
          @shift = slots.empty? ? 0 : (slots[0] - @record.values) / 8
          @fixed = @record.shared.sum { |r| r.step(8).sum { |at| 1 << ((at.to_int - @record.values) / 8) } }
          @counted = @shift + slots.size > LAST + 1 || @fixed >= 2 << LAST
          @header = @words.all & ~@slots & ~@doubles & ~1
          @header &= ~(1 << @words.index.fetch(@record.live)) unless @counted
          @named = offsets.each_with_index.sum { |at, n| @record.named.any? { |r| r.cover?(at) } ? 1 << n : 0 }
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
          @constants = @words.constants
          @steps = {}
          relinks = @f.callees.filter_map { |c| c.fn if @record.relinks.include?(c.symbol) }
          dropped = [0, (@words.index.fetch(@record.live) unless @counted)]
          link = nil #: Inst?
          @f.analysis.rpo.each do |b|
            steps = @words.events[b.name] || []
            links = @words.links[b.name]
            if links
              steps.concat(links.map { |i, at| [i.flags == Inst::LINK ? :link : :unlink, i, nil, 0, at] })
              steps.sort_by! { |step| step[4] }
            end
            next if steps.empty?

            @steps[b.name] = steps
            steps.each do |step|
              kind, i, n = step
              case kind
              when :load then return false if dropped.include?(n)
              when :store then @empty ||= @constants[i.args[0]] if i.flags == Inst::CLEAR
              when :call then called(step, relinks)
              when :link then link = i
              end
            end
          end
          return false unless link

          @rec = link.args[0]
          Chain.linked(@f, @steps)
        end

        # Turns the event of a call (`RecordWords#events`) into its step.
        #: (untyped event, Array[String] relinks) -> void
        def called(event, relinks)
          _, i, reads, writes = event
          argv = writes & ~@words.written
          sees = reads == @words.all
          writes |= 1 << @top if relinks.include?(i.callee)
          event[2] = argv
          event[3] = sees ? writes : argv
          event[4] = sees
          event[5] = i.args.any? { |a| (offset = @words.at[a]) && offset < @record.values }
        end

        # Finds the words that are free on each way to a block, and those that
        # are still: the value there is not a cell, so no collector needs it.
        #: () -> void
        def find_free
          entry = @f.entry_block.name
          @free_at = { entry => 0 }
          @still_at = { entry => 0 }
          loop do
            changed = false
            @f.analysis.rpo.each do |b|
              free = @free_at.fetch(b.name)
              still = @still_at.fetch(b.name)
              @steps[b.name]&.each do |kind, i, n, writes|
                if kind == :store
                  free = put(free, n, frees?(i, n))
                  still = put(still, n, still?(i))
                elsif kind == :call then still &= ~(writes & ~free)
                end
              end
              b.insts.last.targets&.each do |to, _|
                changed = true if narrow(@free_at, to, free)
                changed = true if narrow(@still_at, to, still)
              end
            end
            return unless changed && @f.analysis.cyclic?
          end
        end

        # One more way to the block `name` has the bits of `mask`. The bits that
        # each way to it has, or nil when this changes nothing.
        #: (Hash[String, Integer] into, String name, Integer mask) -> Integer?
        def narrow(into, name, mask)
          was = into[name]
          mask &= was if was
          into[name] = mask unless mask == was
        end

        # `mask` with the bit `n` as `on` says.
        #: (Integer mask, Integer n, bool on) -> Integer
        def put(mask, n, on) = on ? mask | (1 << n) : mask & ~(1 << n)

        # Whether the word `n` holds nothing after the store `i`. In a record
        # with a count of its slots, each call reads all of them.
        #: (Inst i, Integer n) -> bool
        def frees?(i, n) = i.flags == Inst::CLEAR && (!@counted || @doubles[n] == 1)

        #: (Inst i) -> bool
        def still?(i) = i.flags == Inst::PLAIN || @constants.key?(i.args[0])

        # Finds the blocks where different writes of a word can meet: `@lost`
        # has the words, and `@joins` those that something reads later.
        #: () -> void
        def find_joins
          asked, set = summaries
          ways = Variables.new(@f, asked, set, {})
          live = ways.live
          @lost = ways.meets((2 << @top) - 1)
          @joins = {}
          @lost.each do |name, words|
            words &= live.fetch(name)
            @joins[name] = words unless words.zero?
          end
        end

        # For each block, the words that it reads before it writes them, and
        # the words that it writes. A call that sees the record reads all
        # words that are not free.
        #: () -> [Hash[String, Integer], Hash[String, Integer]]
        def summaries
          seen = @header | @slots | (@doubles & @named) | (1 << @top)
          asked = {} #: Hash[String, Integer]
          set = {} #: Hash[String, Integer]
          @steps.each do |name, steps|
            reads = writes = 0
            free = @free_at.fetch(name)
            steps.each do |kind, i, n, clobbered, sees|
              case kind
              when :load then reads |= (1 << n) & ~writes
              when :store
                writes |= 1 << n
                free = put(free, n, frees?(i, n))
              when :call
                reads |= (sees ? n | seen : n) & ~free & ~writes
                writes |= clobbered & ~free
              else
                reads |= (1 << @top) & ~writes if n
                writes |= 1 << @top
              end
            end
            asked[name] = reads unless reads.zero?
            set[name] = writes unless writes.zero?
          end
          [asked, set]
        end

        # Visits each block after its immediate dominator. `@current` and the
        # masks have the state of the words there, and the block changes them.
        #: () { (Block) -> void } -> void
        def descend
          positions = @f.analysis.positions
          work = [[@f.entry_block.name, Array.new(@top + 1, BLANK), 0, (2 << @top) - 1]] #: Array[untyped]
          while (name, current, @pending, @blank = work.pop)
            # Most blocks do nothing to the record.
            @current = @steps.key?(name) || @lost.key?(name) ? current.dup : current
            @here = positions.fetch(name)
            @free = @free_at.fetch(name)
            @still = @still_at.fetch(name)
            yield @blocks.fetch(name)
            @children[name]&.reverse_each { |child| work << [child, @current, @pending, @blank] }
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
          @before = {}
          passed = {} #: Hash[String, Array[untyped]]
          descend do |b|
            joins = @joins.fetch(b.name, 0)
            # Nothing reads one of the other words before the next write of it.
            # So it needs no Meet, but its state is not known.
            Variables.bits(@lost.fetch(b.name, 0) & ~joins).each { |n| @current[n] = BLANK }
            @meets[b.name] = Variables.bits(joins).map { |n| @current[n] = Meet.new(n, b.name) } unless joins.zero?
            @steps[b.name]&.each { |step| note(step) }
            b.insts.last.targets&.each do |to, _|
              next unless @joins.key?(to)

              (@before[to] ||= []) << b.name
              (passed[to] ||= []) << @current
            end
          end
          @meets.each do |name, meets|
            passed.fetch(name).each { |current| meets.each { |m| m.from << current[m.word] } }
          end
        end

        # The state after one step, in the first walk.
        #: (untyped step) -> void
        def note(step)
          kind, i, n, writes, = step
          case kind
          when :store
            @free = put(@free, n, frees?(i, n))
            was = @current[n]
            # A write of what the word has already is not needed.
            return @writes[i] = nil if was.is_a?(Write) && was.value == i.args[0]

            @current[n] = @writes[i] = Write.new(n, @here, i, i.args[0])
          when :link, :unlink then @current[@top] = @writes[i] = Write.new(@top, @here, i, i)
          # A call writes only the slots that are in use.
          when :call then Variables.bits(writes & ~@free).each { |w| @current[w] = STORED }
          end
        end

        # Finds what each Meet comes to: the one write that reaches it, else a
        # value that the word has on each way, else a parameter of the block
        # that gets what the word has. When there is none, the word must be in
        # memory.
        #
        # In reverse postorder, one of the blocks before a Meet comes earlier,
        # and so do the Meets before it. The answer agrees with that way.
        #: () -> void
        def settle
          @f.analysis.rpo.each_with_index do |b, position|
            @meets[b.name]&.each do |m|
              m.found = STORED
              from = m.from.index { |state| !state.is_a?(Meet) || state.found } #: Integer
              state = m.from[from]
              write = state.is_a?(Meet) ? state.found : state #: Write
              next if write.equal?(STORED) || write.equal?(BLANK)
              next m.found = write if holds?(m, write)

              names = [write.value]
              given = arguments(m, from)
              b.params.each_with_index { |(v, _), k| names << v if given[k] == write.value }
              value = names.find { |v| holds?(m, v) } or next
              m.found = Write.new(m.word, position, nil, value)
            end
          end
        end

        # The arguments that the block of the Meet `m` gets on its way `from`.
        #: (Meet m, Integer from) -> Array[untyped]
        def arguments(m, from) = @blocks.fetch(@before.fetch(m.block).fetch(from)).insts.last.targets[0][1]

        # Whether each way to the Meet `m` brings the write or the value `what`.
        # A parameter of the block stands for what each way gives it.
        #
        # An answer needs the ones of the Meets before it, and in a loop
        # itself. So each is yes until a way says no, which takes back the
        # answers that need it.
        #: (Meet m, Write | String what) -> bool
        def holds?(m, what)
          known = m.known[what]
          return known unless known.nil?

          m.known[what] = true
          work = [[m, what]] #: Array[[Meet, Write | String]]
          wrong = [] #: Array[[Meet, Write | String]]
          while (question = work.pop)
            wrong << question unless agreed?(question, work)
          end
          while (denied = wrong.pop)
            meet, value = denied
            next unless meet.known.fetch(value)

            meet.known[value] = false
            users = meet.users[value]
            wrong.concat(users) if users
          end
          m.known.fetch(what)
        end

        # Whether no way says no to `question`, as far as is known now. `work`
        # gets the questions about the Meets before it.
        #: ([Meet, Write | String] question, Array[[Meet, Write | String]] work) -> bool
        def agreed?(question, work)
          m, what = question
          k = @blocks.fetch(m.block).params.index { |v, _| v == what }
          m.from.each_with_index do |state, from|
            part = k ? arguments(m, from)[k] : what
            return false unless state.is_a?(Meet) ? assume?(state, part, question, work) : brings?(state, part)
          end
          true
        end

        # What is known of `what` at the Meet `m` before the one of `question`,
        # or yes for now. Then `work` gets the new question.
        #: (Meet m, Write | String what, [Meet, Write | String] question, Array[[Meet, Write | String]] work) -> bool
        def assume?(m, what, question, work)
          return true if brings?(m.found || STORED, what)

          unless m.known.key?(what)
            m.known[what] = true
            work << [m, what]
          end
          (m.users[what] ||= []) << question
          m.known.fetch(what)
        end

        #: (Write write, Write | String what) -> bool
        def brings?(write, what) = what.is_a?(Write) ? write.equal?(what) : write.value == what

        # The second walk: finds the readers of each write, then puts the
        # stores in their places.
        #: () -> void
        def place
          @placement = Placement.new(@f, @top)
          @wants = {}
          stored = @meets.transform_values { |meets| meets.sum { |m| m.found.equal?(STORED) ? 1 << m.word : 0 } }
          stored.delete_if { |_, words| words.zero? }
          descend do |b|
            @meets[b.name]&.each do |m|
              found = m.found #: Write
              # A write before the join is the state here already.
              write(m.word, found) unless found.inst
            end
            @steps[b.name]&.each { |step| pass(b, step) }
            targets = b.insts.last.targets
            targets&.each do |to, _|
              words = stored[to] or next
              targets.size == 1 ? read(words) : sink(@placement.edge(b, to), words)
            end
          end
          joined = @meets.values.flatten(1).filter_map(&:found).reject { |w| w.inst || w.equal?(STORED) }
          @placement.run(@writes.values.compact + joined)
          rewrite(Chain.new(@f, @steps, @placement, @top).run)
        end

        # One step of the second walk: notes what it reads, then its writes.
        #: (Block b, untyped step) -> void
        def pass(b, step)
          kind, i, n, writes, sees = step
          case kind
          when :load then read(1 << n)
          when :store
            @free = put(@free, n, frees?(i, n))
            @still = put(@still, n, still?(i))
            w = @writes.fetch(i)
            write(n, w) if w
          when :call
            in_use = n & ~@free
            read(in_use | (sees ? @header | (1 << @top) | seen(b, i, in_use) : 0))
            writes &= ~@free
            @still &= ~writes
            Variables.bits(writes).each { |w| write(w, STORED) }
          else
            read(1 << @top) if n
            w = @writes.fetch(i) #: Write
            write(@top, w)
          end
        end

        # The slots that the call `i` finds through the mask of the record,
        # and the doubles that it can read, as a mask of words. A constant is
        # not a cell, and one slot is enough for a cell that more than one
        # word has. There are two exceptions:
        # - The callee can put a new cell in a slot of `argv`, the ones that
        #   it gets the address of (`zr_kw_tab_in` does). So each of them is
        #   there, and it does not stand for another slot.
        # - A slot in `Record#named` is there, because its reader wants the
        #   value itself. But the reader takes the empty value for a slot
        #   that is not there.
        #: (Block b, Inst i, Integer argv) -> Integer
        def seen(b, i, argv)
          doubles = @doubles & @named & ~@free
          return @slots | doubles if @counted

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
          found | doubles
        end

        # Whether `value` is the constant that a free slot has.
        #: (String? value) -> bool
        def empty?(value) = !value.nil? && @constants.key?(value) && @constants[value] == @empty

        # The word `n` has the state `state` from here.
        #: (Integer n, Write state) -> void
        def write(n, state)
          @current[n] = state
          @pending = put(@pending, n, !state.equal?(STORED))
          @blank = put(@blank, n, false)
        end

        # The block of the walk needs the words of the mask in memory, and so
        # has them for the blocks that it dominates.
        #: (Integer words) -> void
        def read(words)
          sink(@here, words)
          @pending &= ~words
        end

        # `at` is the index of a block, or the number of an edge
        # (`Placement#edge`).
        #: (Integer at, Integer words) -> void
        def sink(at, words)
          raise "#{@f.name}: a block reads a word of the record that nothing wrote" if words.anybits?(@blank)

          Variables.bits(words & @pending).each do |n|
            sinks = @current[n].sinks
            sinks << at unless sinks.last == at
          end
        end

        # Takes out the stores that are not in their place, and puts in the
        # others, with the mask of each call.
        #: (Chain chain) -> void
        def rewrite(chain)
          live = live_stores
          @f.analysis.rpo.each do |b|
            steps = @steps[b.name]
            next unless steps || @placement.starts.key?(b.name) || chain.starts.key?(b.name) || chain.ends.key?(b.name)

            out = stores(@placement.starts[b.name]).concat(chain.starts.fetch(b.name, []))
            n = 0
            b.insts.each do |i|
              step = steps && steps[n]
              if step && step[1].equal?(i)
                n += 1
                replacement(step[0], i, live, chain, out)
              else
                out << i
              end
            end
            out.insert(-2, *chain.ends.fetch(b.name, []))
            b.insts.replace(out)
          end
          @f.changed!(:insts)
          @placement.split(chain.edges)
        end

        # Adds to `out` what stands in the place of the instruction `i` of a
        # step.
        #: (Symbol kind, Inst i, Hash[Inst, Inst] live, Chain chain, Array[Inst] out) -> void
        def replacement(kind, i, live, chain, out)
          case kind
          when :store then out << i if @placement.kept.key?(i)
          when :link, :unlink then out.concat(chain.replaced.fetch(i))
          when :call
            store = live[i]
            out << store if store
            out << i
          else out << i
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
            return into unless changed && @f.analysis.cyclic?
          end
        end
      end
    end
  end
end
