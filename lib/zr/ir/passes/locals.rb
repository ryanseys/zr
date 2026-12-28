# frozen_string_literal: true

require_relative "../record_words"
require_relative "../variables"

module Zr
  module IR
    module Passes
      # Keeps the words of a function's record in registers. The lowering
      # writes each local, and each value that must live across a call, to
      # a slot of the record, and reads it from there. This pass gives each
      # read the value that the last write left, also across blocks and
      # calls, because no other code writes the slot (`RecordWords`). The
      # writes stay: the collector, a backtrace and a binding read the
      # record. The collector does not move objects, so the value in the
      # register stays correct.
      #
      # After a call that can write the word, and at entry, the pass does
      # not know the value. A read there stays a load, and so does a read
      # after a join that such a path reaches.
      class Locals
        # @rbs @f: Function
        # @rbs @words: RecordWords
        # @rbs @rename: Hash[String, String]

        include Renaming

        #: (Function f) -> Function
        def self.run(f) = f.record ? new(f).run : f

        #: (Function f) -> void
        def initialize(f)
          @f = f
          @rename = {}
        end

        #: () -> Function
        def run
          drop_unreachable
          @words = RecordWords.new(@f)
          return @f unless @words.usable? && @words.events.any? { |_, events| events.any? { |kind,| kind == :load } }

          values = Variables.new(@f, *summaries, @rename)
          reads = walk(values)
          values.settle
          reads.each { |i, v| @rename[i.results[0]] = v if values.known?(v) }
          values.drop_trivial
          values.apply
          @f.blocks.each { |b| b.insts.reject! { |i| i.op == :load && @rename.key?(i.results[0]) } }
          rename_uses
          @f.changed!(:insts)
        end

        private

        # A block that nothing reaches has no value for a parameter of a
        # block that it jumps to.
        #: () -> void
        def drop_unreachable
          order = @f.analysis.rpo
          return if order.size == @f.blocks.size

          reached = order.to_h { |b| [b.name, true] }
          @f.blocks.select! { |b| reached.key?(b.name) }
          @f.changed!(:cfg)
        end

        # For each block, the words that it reads before it writes them, and
        # the words that it writes or lets a call write.
        #: () -> [Hash[String, Integer], Hash[String, Integer]]
        def summaries
          asked = {} #: Hash[String, Integer]
          set = {} #: Hash[String, Integer]
          @words.events.each do |name, events|
            reads = writes = 0
            events.each do |kind, _, n, clobbered|
              case kind
              when :load then reads |= (1 << n) & ~writes
              when :store then writes |= 1 << n
              else writes |= clobbered
              end
            end
            asked[name] = reads unless reads.zero?
            set[name] = writes unless writes.zero?
          end
          [asked, set]
        end

        # Each read, with the value that its word has there.
        #: (Variables values) -> Array[[Inst, String?]]
        def walk(values)
          reads = [] #: Array[[Inst, String?]]
          values.walk(@words.offsets.size) do |b, current|
            @words.events[b.name]&.each do |kind, i, n, clobbered|
              case kind
              when :load then reads << [i, current[n]]
              when :store then values.set(n, i.args[0])
              else
                k = 0
                until clobbered.zero?
                  values.set(k, nil) if clobbered.odd?
                  clobbered >>= 1
                  k += 1
                end
              end
            end
          end
          reads
        end
      end
    end
  end
end
