# frozen_string_literal: true

require_relative "effects"
require_relative "function"

module Zr
  module IR
    # The words of a function's record (`Function#record`), and what each
    # instruction does to them. The passes that move values between the
    # record and registers read this (`Passes::Locals`, `Passes::Records`), and
    # so does the backend, which keeps a spilled value there.
    #
    # Other code reaches a record in two ways only. A call that sees frames
    # (`Record#sees` in its effects) can read each word, and can write the
    # words in `Record#written`. A call that gets the address of a value
    # slot (`argv`) can read and write that slot and the ones after it.
    # All other code cannot tell what is in the record, so between two such
    # calls a word is a variable of the function.
    #
    # A word is eight bytes at a multiple of eight, and each access to it
    # is a whole i64 at a constant offset, or a whole f64 for a word in
    # `Record#doubles`. (`Verify::Strict` checks that each store is one.) No
    # call writes a double, and only one that sees frames can read it. A slot
    # in `Record#shared` is not a word here: code with an Env reads and
    # writes it at any time.
    #
    # `usable?` is false when the address of the record, or of a slot, goes
    # somewhere that this analysis does not follow (a computed offset, a block
    # argument, or for a slot, other memory). Then nothing is known about any
    # word.
    class RecordWords
      # @rbs @f: Function
      # @rbs @record: Record
      # @rbs @at: Hash[String, Integer]
      # @rbs @events: Hash[String, Array[untyped]]
      # @rbs @usable: bool
      # @rbs @from: Hash[Integer, Integer]
      # @rbs @effects: Hash[String, Integer]

      # The byte offsets of the words, in rising order: bit n of a mask is
      # the word `offsets[n]`.
      attr_reader :offsets #: Array[Integer]
      # `{ offset => n }`.
      attr_reader :index #: Hash[Integer, Integer]
      # `{ block name => events }`, in the order of the instructions. An
      # event is one of these, where `at` is the index of the instruction:
      #   [:load, inst, n, 0, at]             a read of word n
      #   [:store, inst, n, 0, at]            a write of word n
      #   [:call, inst, reads, writes, at]    what a call can read and write, as masks
      attr_reader :events #: Hash[String, Array[untyped]]
      # `{ value => offset }` for each value that is an address in the record.
      attr_reader :at #: Hash[String, Integer]
      # `{ value => number }` for each constant of the function.
      attr_reader :constants #: Hash[String, Integer]
      # `{ block name => [[inst, at], ...] }`: the stores that put the record
      # in its chain, or take it out (`Inst::LINK`, `Inst::UNLINK`).
      attr_reader :links #: Hash[String, Array[[Inst, Integer]]]
      # The words that a call which sees frames can write, as a mask.
      attr_reader :written #: Integer
      # The words that have a double each, as a mask.
      attr_reader :doubles #: Integer

      #: (Function f) -> void
      def initialize(f)
        @f = f
        # A caller asks only about a function that has a record.
        @record = f.record #: Record
        @usable = true
        @effects = f.callees.to_h { |c| [c.fn, c.effects] }
        @constants = {}
        @links = {}
        @at = addresses
        @events = {}
        @offsets = []
        @index = {}
        @written = 0
        @doubles = 0
        scan
      end

      #: () -> bool
      def usable? = @usable

      # The mask of all words.
      #: () -> Integer
      def all = (1 << @offsets.size) - 1

      # The type of each word.
      #: () -> Array[String]
      def types = @offsets.map { |at| type(at) }

      # The type of the word at `offset`.
      #: (Integer offset) -> String
      def type(offset) = @record.doubles.cover?(offset) ? "f64" : "i64"

      private

      # The values that are the record's address plus a constant.
      #: () -> Hash[String, Integer]
      def addresses
        const = @constants
        at = {} #: Hash[String, Integer]
        sums = [] #: Array[Inst]
        @f.blocks.each do |b|
          b.insts.each do |i|
            case i.op
            when :iconst then const[i.results[0]] = i.args[0]
            when :stack_addr then at[i.results[0]] = 0 if i.args[0] == @record.slot
            when :iadd then sums << i
            end
          end
        end
        return at if at.empty?

        # A sum can come before its base in the layout, so this repeats
        # until it finds no more.
        loop do
          before = at.size
          sums.reject! do |i|
            a, b = i.args
            a, b = b, a if at.key?(b)
            next false unless at.key?(a) && const.key?(b)

            at[i.results[0]] = at.fetch(a) + const.fetch(b)
            true
          end
          break if at.size == before
        end
        at
      end

      # Finds the accesses, then the words, then the events.
      #: () -> void
      def scan
        return @usable = false if @at.empty?

        words = {} #: Hash[Integer, true]
        refused = {} #: Hash[Integer, true]
        @f.blocks.each do |b|
          into = [] #: Array[untyped]
          b.insts.each_with_index do |i, k|
            case i.op
            when :load
              at = @at[i.args[0]] or next
              note(at + i.offset, i.type, words, refused)
              into << [:load, i, at + i.offset, 0, k]
            when :store
              keeps(i.args[0])
              at = @at[i.args[1]]
              if at.nil?
                (@links[b.name] ||= []) << [i, k] if i.flags == Inst::LINK || i.flags == Inst::UNLINK
                next
              end
              note(at + i.offset, type(at + i.offset), words, refused)
              into << [:store, i, at + i.offset, 0, k]
            when :call, :call_indirect
              given = i.args.filter_map { |a| @at[a] }
              lowest = given.select { |at| at >= @record.values }.min
              # A call that gets the record itself reads it as one that sees
              # frames does.
              sees = (i.op == :call ? @effects.fetch(i.callee) : Effects::ALL).anybits?(@record.sees) || given.any? { |at| at < @record.values }
              into << [:call, i, lowest, sees, k] if lowest || sees
            when :iadd
              strays(i.args) unless @at.key?(i.results[0])
            when :icmp, :stack_addr, :iconst
              # A compare reads the address, not the record.
            else
              strays(i.args)
            end
            i.targets&.each { |_, args| strays(args) }
          end
          @events[b.name] = into unless into.empty?
        end
        number(words, refused) if @usable
      end

      # An address that goes where this analysis does not follow it.
      #: (Array[untyped] args) -> void
      def strays(args)
        @usable = false if args.any? { |a| @at.key?(a) }
      end

      # The value `v` goes to memory. As the address of a slot, it lets any
      # code get at that slot, as an Env does at the shared ones. The address
      # of the record itself says only which frame it is.
      #: (String v) -> void
      def keeps(v)
        at = @at[v] or return
        return if at < @record.values || @record.shared.any? { |r| r.begin <= at && at <= r.end }

        @usable = false
      end

      # One access of `type` at `offset`. Each word that it touches in part
      # is refused.
      #: (Integer offset, String? type, Hash[Integer, true] words, Hash[Integer, true] refused) -> void
      def note(offset, type, words, refused)
        if type == type(offset) && (offset % 8).zero?
          words[offset] = true
        else
          ((offset / 8)..((offset + 7) / 8)).each { |n| refused[n * 8] = true }
        end
      end

      # Numbers the words, and turns each event's offsets into them.
      #: (Hash[Integer, true] words, Hash[Integer, true] refused) -> void
      def number(words, refused)
        @offsets = words.keys.reject { |at| refused.key?(at) || @record.shared.any? { |r| r.cover?(at) } }.sort
        @offsets.each_with_index { |at, n| @index[at] = n }
        @written = @record.written.sum { |at| (n = @index[at]) ? 1 << n : 0 }
        @doubles = @offsets.each_with_index.sum { |at, n| @record.doubles.cover?(at) ? 1 << n : 0 }
        @from = {}
        @events.each_value do |events|
          events.reject! do |e|
            if e[0] == :call
              reads, writes = touched(e[2], e[3])
              e[2] = reads
              e[3] = writes
              (reads | writes).zero?
            else
              (e[2] = @index[e[2]]).nil?
            end
          end
        end
      end

      # What a call can read and write: `lowest` is the lowest slot whose
      # address it gets, or nil, and `sees` whether it sees the record.
      #: (Integer? lowest, bool sees) -> [Integer, Integer]
      def touched(lowest, sees)
        slots = lowest ? from(lowest) : 0
        sees ? [all, slots | @written] : [slots, slots]
      end

      # The mask of the slots at `offset` and after it.
      #: (Integer offset) -> Integer
      def from(offset)
        @from[offset] ||= all & ~@doubles & ~((1 << (@offsets.bsearch_index { |at| at >= offset } || @offsets.size)) - 1)
      end
    end
  end
end
