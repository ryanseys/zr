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

        # One write of a word: its number, the block that it is in, and the
        # value that it leaves. `inst` is the store, or nil for a write at
        # the start of a block where equal writes meet. `sinks` are the
        # blocks that need the value in memory.
        # @rbs skip
        Write = Struct.new(:word, :block, :inst, :value, :sinks)
        # The state of a word that is in memory already: a call wrote it, or
        # each way to a join stores it.
        STORED = Write.new.freeze
        # The state of a word that nothing wrote.
        BLANK = Write.new.freeze
        # The state of a word where different writes meet: one for each block
        # before the join (`from`). `found` is what it comes to (`settle`):
        # one of the writes, a write at the start of the join, or STORED.
        # `known` has the answers of `holds?`, and `users` the answers that
        # need one of them to be yes.
        # @rbs skip
        Meet = Struct.new(:word, :block, :from, :found, :known, :users)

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
          find_free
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

        # Finds the words that are free on each way to a block, and those that
        # are still: the value there is not a cell, so no collector needs it.
        #: () -> void
        def find_free
          @free_at = on_each_way do |steps, mask|
            steps.reduce(mask) { |free, (kind, i, n)| kind == :store ? put(free, n, frees?(i, n)) : free }
          end
          @still_at = on_each_way do |steps, mask, name|
            free = @free_at.fetch(name)
            steps.reduce(mask) do |still, (kind, i, n, writes)|
              case kind
              when :store
                free = put(free, n, frees?(i, n))
                put(still, n, still?(i))
              when :call then still & ~(writes & ~free)
              else still
              end
            end
          end
        end

        # The bits that are set on each way to a block, for all blocks. The
        # caller tells what the steps of a block make of a mask; each bit is
        # set there, or cleared, or stays.
        #: () { (Array[untyped] steps, Integer mask, String name) -> Integer } -> Hash[String, Integer]
        def on_each_way
          all = (2 << @top) - 1
          out = @steps.to_h { |name, steps| [name, [yield(steps, 0, name), yield(steps, all, name)]] }
          into = { @f.entry_block.name => 0 }
          loop do
            changed = false
            @f.analysis.rpo.each do |b|
              mask = into.fetch(b.name)
              set, kept = out[b.name]
              mask = (mask & kept) | set if set && kept
              b.insts.last.targets&.each do |to, _|
                was = into[to]
                now = was ? was & mask : mask
                next if now == was

                into[to] = now
                changed = true
              end
            end
            return into unless changed
          end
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
            steps.each do |kind, i, a, clobbered, sees|
              case kind
              when :load then reads |= (1 << a) & ~writes
              when :store
                writes |= 1 << a
                free = put(free, a, frees?(i, a))
              when :call
                reads |= (sees ? a | seen : a) & ~free & ~writes
                writes |= clobbered & ~free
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

        # Visits each block after its immediate dominator. `@current` and the
        # masks have the state of the words there, and the block changes them.
        #: () { (Block) -> void } -> void
        def descend
          work = [[@f.entry_block.name, Array.new(@top + 1, BLANK), 0, (2 << @top) - 1]] #: Array[untyped]
          while (name, current, @pending, @blank = work.pop)
            @current = current.dup
            @free = @free_at.fetch(name)
            @still = @still_at.fetch(name)
            yield @blocks.fetch(name)
            @children[name].reverse_each { |child| work << [child, @current, @pending, @blank] }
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
            @meets[b.name] = words.map { |n| @current[n] = Meet.new(n, b.name, {}, nil, {}, {}) } unless words.empty?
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
            @free = put(@free, n, frees?(i, n))
            was = @current[n]
            # A write of what the word has already is not needed.
            return @writes[i] = nil if was.is_a?(Write) && was.value == i.args[0]

            @current[n] = @writes[i] = Write.new(n, b.name, i, i.args[0], [])
          when :link, :unlink then @current[@top] = @writes[i] = Write.new(@top, b.name, i, i, [])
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
          @f.analysis.rpo.each do |b|
            @meets[b.name]&.each do |m|
              m.found = STORED
              from, state = m.from.find { |_, s| !s.is_a?(Meet) || s.found } #: [String, untyped]
              write = state.is_a?(Meet) ? state.found : state #: Write
              next if write.equal?(STORED) || write.equal?(BLANK)
              next m.found = write if holds?(m, write.object_id)

              names = [write.value]
              given = @blocks.fetch(from).insts.last.targets[0][1]
              b.params.each_with_index { |(v, _), k| names << v if given[k] == write.value }
              value = names.find { |v| holds?(m, v) } or next
              m.found = Write.new(m.word, m.block, nil, value, [])
            end
          end
        end

        # Whether each way to the Meet `m` brings the same: the write with the
        # object id `what`, or the value `what`. A parameter of the block
        # stands for what each way gives it.
        #
        # An answer needs the ones of the Meets before it, and in a loop
        # itself. So each is yes until a way says no, which takes back the
        # answers that need it.
        #: (Meet m, untyped what) -> bool
        def holds?(m, what)
          return m.known.fetch(what) if m.known.key?(what)

          m.known[what] = true
          work = [[m, what]] #: Array[[Meet, untyped]]
          wrong = [] #: Array[[Meet, untyped]]
          while (question = work.pop)
            at, asked = question
            k = @blocks.fetch(at.block).params.index { |v, _| v == asked }
            yes = at.from.all? do |name, state|
              part = k ? @blocks.fetch(name).insts.last.targets[0][1][k] : asked
              state.is_a?(Meet) ? assume?(state, part, question, work) : brings?(state, part)
            end
            wrong << question unless yes
          end
          while (denied = wrong.pop)
            meet, value = denied
            next unless meet.known.fetch(value)

            meet.known[value] = false
            wrong.concat(meet.users.fetch(value, []))
          end
          m.known.fetch(what)
        end

        # The same for the Meet `m` before the one of `question`: what is known
        # of it, or yes for now. Then `work` gets the new question.
        #: (Meet m, untyped what, [Meet, untyped] question, Array[[Meet, untyped]] work) -> bool
        def assume?(m, what, question, work)
          return true if brings?(m.found || STORED, what)

          unless m.known.key?(what)
            m.known[what] = true
            work << [m, what]
          end
          (m.users[what] ||= []) << question
          m.known.fetch(what)
        end

        #: (Write write, untyped what) -> bool
        def brings?(write, what) = what.is_a?(Integer) ? write.object_id == what : write.value == what

        # The second walk: finds the readers of each write, then puts the
        # stores in their places.
        #: () -> void
        def place
          @placement = Placement.new(@f, @top)
          @wants = {}
          stored = @meets.transform_values { |meets| meets.sum { |m| m.found.equal?(STORED) ? 1 << m.word : 0 } }
          descend do |b|
            @meets[b.name]&.each do |m|
              found = m.found #: Write
              # A write before the join is the state here already.
              write(m.word, found) unless found.inst
            end
            @steps[b.name]&.each { |step| pass(b, step) }
            targets = b.insts.last.targets
            targets&.each do |to, _|
              words = stored.fetch(to, 0)
              next if words.zero?

              targets.size == 1 ? read(b.name, words) : sink(@placement.edge(b, to), words)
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
          when :load then read(b.name, 1 << n)
          when :store
            @free = put(@free, n, frees?(i, n))
            @still = put(@still, n, still?(i))
            w = @writes.fetch(i)
            write(n, w) if w
          when :call
            in_use = n & ~@free
            read(b.name, in_use | (sees ? @header | (1 << @top) | seen(b, i, in_use) : 0))
            writes &= ~@free
            @still &= ~writes
            Variables.bits(writes).each { |w| write(w, STORED) }
          else
            read(b.name, 1 << @top) if n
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
