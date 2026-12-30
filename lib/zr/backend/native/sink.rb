# frozen_string_literal: true

require_relative "../../ir/counting"
require_relative "../../ir/frequency"

module Zr
  module Backend
    module Native
      # Makes a cheap value where it is read, when that costs less than to
      # keep the value from where the passes left it. This runs before
      # `Split`.
      #
      # `IR::Passes::GVN` makes each value one time, and keeps the first. So
      # the type test at the start of a method gives a boolean that later
      # branches read too, and a word that only slow paths use is loaded
      # before the first of them. Three rules undo that:
      #
      # - A branch gets a compare with a constant of its own, just before it.
      #   The compare sets the flags that the branch reads, so it costs no
      #   more than the test of a boolean, and nothing keeps the boolean. A
      #   `band` that the compare tests comes with it, because one
      #   instruction does both.
      # - A value that is read only in blocks that run less is made there.
      # - A slow path loads a word that does not change again, when the
      #   address is a symbol: that needs no other value.
      class Sink
        # @rbs @f: IR::Function
        # @rbs @frequency: IR::Frequency
        # @rbs @values: Hash[String, Value]
        # @rbs @constants: Hash[String, IR::Inst]
        # @rbs @symbols: Hash[String, IR::Inst]
        # @rbs @block_of: Hash[IR::Inst, String]
        # @rbs @added: Hash[String, Hash[IR::Inst, Array[IR::Inst]]]
        # @rbs @gone: Hash[IR::Inst, String]

        include IR::Counting

        # A value that this pass can make at another place: its instruction,
        # the block that defines it, and its reads in other blocks. A read is
        # the block, the instruction that the new one goes before, and the
        # instruction that reads the value: the two are different for a read
        # by a new instruction. An operand that reads the value is one read.
        # @rbs skip -- in sig/zr/backend/native/regalloc.rbs
        Value = Struct.new(:inst, :block, :reads)

        # The instructions that give the same value at each place that their
        # operands reach. The backend and `Split` make a constant or an
        # address where it is read.
        AGAIN = (%i[icmp fcmp select ireduce uextend sextend bitcast fcvt_from_sint fcvt_to_sint_sat] +
                 IR::Inst::BINOPS + IR::Inst::BITOPS + IR::Inst::FBINOPS + IR::Inst::FMAS + IR::Inst::FUNOPS).to_h { |op| [op, true] }.freeze
        # More than this number of slow paths share one value.
        COPIES = 8

        #: (IR::Function f, IR::Frequency frequency) -> IR::Function
        def self.run(f, frequency) = new(f, frequency).run

        #: (IR::Function f, IR::Frequency frequency) -> void
        def initialize(f, frequency)
          @f = f
          @frequency = frequency
          @added = {}
          @gone = {} #: Hash[IR::Inst, String]
                  .compare_by_identity
        end

        #: () -> IR::Function
        def run
          return @f if @f.blocks.size == 1

          survey
          # The readers of a value come after it, so its operands come after
          # the value here, and have the reads of the new instructions.
          @values.reverse_each { |v, value| visit(v, value) unless value.reads.empty? && @uses.key?(v) }
          insert unless @gone.empty? && @added.empty?
          @f
        end

        private

        # Finds the values, and their reads in other blocks. A branch that
        # does not come just after its compare counts as one too.
        #: () -> void
        def survey
          @uses = @f.analysis.uses
          @values = {}
          @constants = {}
          @symbols = {}
          @block_of = {} #: Hash[IR::Inst, String]
                      .compare_by_identity
          @f.analysis.rpo.each do |b|
            name = b.name
            before = nil #: IR::Inst?
            b.insts.each do |i|
              i.args.each do |a|
                next unless (value = @values[a])

                apart = value.block != name || (branch?(i, a) && comparison?(value.inst) && !value.inst.equal?(before))
                value.reads << [name, i, i] if apart
              end
              i.targets&.each { |_, args| args.each { |a| (value = @values[a]) && found(value, name, i, i) } }
              before = i
              case i.op
              when :iconst
                @constants[i.results[0]] = i
                @block_of[i] = name
              when :symbol_value
                @symbols[i.results[0]] = i
                @block_of[i] = name
              when :load then @values[i.results[0]] = Value.new(i, name, []) if i.region == :fixed
              else @values[i.results[0]] = Value.new(i, name, []) if AGAIN.key?(i.op)
              end
            end
          end
        end

        # Notes a read of `value` in the block `name`, unless it is its own.
        #: (Value value, String name, IR::Inst at, IR::Inst reader) -> void
        def found(value, name, at, reader)
          value.reads << [name, at, reader] unless value.block == name
        end

        # Whether `i` branches on `v` or selects by it.
        #: (IR::Inst i, String v) -> bool
        def branch?(i, v) = (i.op == :brif || i.op == :select) && i.args[0] == v

        #: (IR::Inst i) -> bool
        def comparison?(i) = i.op == :icmp && @constants.key?(i.args[1])

        # Whether `i` compares `v` with zero.
        #: (IR::Inst i, String v) -> bool
        def tests?(i, v) = i.op == :icmp && i.args[0] == v && @constants[i.args[1]]&.args == [0]

        #: (String v, Value value) -> void
        def visit(v, value)
          i = value.inst
          reads = value.reads
          reads = reads.reject { |_, _, reader| @gone.key?(reader) } unless @gone.empty?
          if comparison?(i) || (i.op == :band && @constants.key?(i.args[1]))
            own, reads = reads.partition { |_, _, reader| i.op == :icmp ? branch?(reader, v) : tests?(reader, v) }
            own.each { |name, at, reader| again(v, i, name, at, [reader]) }
          end
          move(v, value, reads) unless reads.empty?
          drop(i, value.block) unless @uses.key?(v)
        end

        # Takes out the instruction `i` of the block `name`, which nothing
        # reads any more.
        #: (IR::Inst i, String name) -> void
        def drop(i, name)
          @gone[i] = name
          i.args.each do |a|
            next unless IR.value?(a)

            read_less(a)
            made = @constants[a] || @symbols[a]
            @gone[made] = @block_of.fetch(made) if made && !@uses.key?(a)
          end
        end

        # Makes `v` in the blocks of `reads`, when they run less than its own.
        #: (String v, Value value, Array[untyped] reads) -> void
        def move(v, value, reads)
          i = value.inst
          blocks = reads.group_by(&:first)
          runs = @frequency.of(value.block)
          slow = blocks.select { |name, _| slow?(name, runs) }
          only = @uses.fetch(v) == reads.size
          if (only && slow.size == blocks.size && slow.size <= COPIES) || (i.op == :load && @symbols.key?(i.args[0]))
            blocks = slow
          else
            # With two operands, the move would keep both in place of one value.
            return unless only && blocks.size == 1 && i.args.count { |a| IR.value?(a) && !@constants.key?(a) } == 1
            return unless @frequency.of(blocks.each_key.first) < runs
          end
          blocks.each { |name, list| again(v, i, name, first(name, list), list.map(&:last)) }
        end

        # Whether the block `name` is a slow path for one that runs `runs` times.
        #: (String name, Float runs) -> bool
        def slow?(name, runs) = @frequency.cold?(name) && @frequency.of(name) * COPIES < runs

        # The first place of `reads`, all in the block `name`.
        #: (String name, Array[untyped] reads) -> IR::Inst
        def first(name, reads)
          places = reads.map { |_, at,| at }
          return places[0] if places.all? { |at| at.equal?(places[0]) }

          @f.block_named(name).insts.find { |i| places.any? { |at| at.equal?(i) } } #: IR::Inst
        end

        # Makes `v` again in the block `name`, before `at`, for these readers.
        # A compare comes just before its branch: nothing changes the flags
        # between the two.
        #: (String v, IR::Inst i, String name, IR::Inst at, Array[IR::Inst] readers) -> void
        def again(v, i, name, at, readers)
          copy = @f.value
          made = IR::Inst.new(i.op, type: i.type, args: i.args.dup, results: [copy], cond: i.cond, offset: i.offset, flags: i.flags, region: i.region)
          made.args.each do |a|
            next unless IR.value?(a)

            read_more(a)
            (value = @values[a]) && found(value, name, at, made)
          end
          into = added(name)[at] ||= []
          if branch?(readers.fetch(0), v) && comparison?(i)
            into.insert(into.index(readers[0]) || into.size, made)
          else
            into.unshift(made)
          end
          readers.each { |reader| read_instead(reader, v, copy) }
        end

        # The new instructions of the block `name`, each group with the
        # instruction that it goes before.
        #: (String name) -> Hash[IR::Inst, Array[IR::Inst]]
        def added(name)
          @added[name] ||= begin
            groups = {} #: Hash[IR::Inst, Array[IR::Inst]]
            groups.compare_by_identity
          end
        end

        # Puts the new instructions in their places, and takes out the ones
        # that nothing reads any more.
        #: () -> void
        def insert
          (@added.keys | @gone.values).each do |name|
            b = @f.block_named(name)
            before = @added[name]
            insts = [] #: Array[IR::Inst]
            b.insts.each do |i|
              if before && (made = before[i])
                insts.concat(made)
              end
              insts << i unless @gone.key?(i)
            end
            b.insts.replace(insts)
          end
        end
      end
    end
  end
end
