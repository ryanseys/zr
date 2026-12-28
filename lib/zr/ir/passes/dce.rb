# frozen_string_literal: true

module Zr
  module IR
    module Passes
      # Dead code elimination. The pass removes an instruction with no
      # effect whose result nothing reads, and a block parameter that nothing
      # reads, with the arguments for it. A call, a store and a terminator
      # always stay.
      #
      # One walk from the last instruction to the first finds a full chain,
      # because the layout has each definition before its readers. The
      # argument of a back edge is the exception: when one goes, the walk
      # starts again.
      #
      # The pass keeps the counts of `Analysis#uses` right as it goes, so the
      # next reader of the analysis does not count again.
      class DCE
        # @rbs @f: Function
        # @rbs @uses: Hash[String, Integer]
        # @rbs @block: Hash[String, Block]?
        # @rbs @again: bool

        PURE = (%i[iconst stack_addr symbol_value func_addr gates icmp fcmp select ireduce uextend sextend bitcast load
                   fcvt_from_sint fcvt_to_sint_sat] +
                Inst::BINOPS + Inst::BITOPS + Inst::FBINOPS + Inst::FUNOPS + Inst::PAIRS).to_set.freeze

        #: (Function f) -> Function
        def self.run(f) = new(f).run

        #: (Function f) -> void
        def initialize(f)
          @f = f
          @uses = f.analysis.uses
        end

        #: () -> Function
        def run
          loop do
            @again = false
            @f.blocks.reverse_each do |b|
              sweep(b)
              drop_params(b) unless b.params.empty? || b.equal?(@f.entry_block)
            end
            break unless @again
          end
          @f
        end

        private

        # Removes the dead instructions of `b`.
        #: (Block b) -> void
        def sweep(b)
          insts = b.insts
          dead = false
          n = insts.size - 1
          while n >= 0
            i = insts[n]
            v = i.results[0]
            if v && !@uses.key?(v) && PURE.include?(i.op) && (i.results.size == 1 || !@uses.key?(i.results[1]))
              i.args.each { |a| read_less(a) if IR.value?(a) }
              insts[n] = nil #: untyped
              dead = true
            end
            n -= 1
          end
          insts.compact! if dead
        end

        #: (String v) -> void
        def read_less(v)
          count = @uses.fetch(v)
          count == 1 ? @uses.delete(v) : @uses[v] = count - 1
        end

        # Removes the parameters of `b` that nothing reads.
        #: (Block b) -> void
        def drop_params(b)
          k = b.params.size
          while (k -= 1) >= 0
            next if @uses.key?(b.params[k][0])

            b.params.delete_at(k)
            # Only a jump passes arguments, so each edge has its own block.
            @f.analysis.preds.fetch(b.name).each do |p|
              targets = named(p).insts.last.targets
              # Two jumps can share the pair, so this makes a new one.
              args = targets[0][1].dup
              a = args.delete_at(k) #: String
              targets[0] = [b.name, args]
              read_less(a)
              @again ||= !@uses.key?(a) && @f.analysis.dominates?(b.name, p)
            end
          end
        end

        #: (String name) -> Block
        def named(name) = (@block ||= @f.blocks.to_h { |b| [b.name, b] }).fetch(name)
      end
    end
  end
end
