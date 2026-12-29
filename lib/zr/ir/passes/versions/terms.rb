# frozen_string_literal: true

require_relative "../../effects"
require_relative "../../regions"
require_relative "../../types"

module Zr
  module IR
    module Passes
      class Versions
        # The values of a function as expressions, for the facts that
        # `Versions` keeps. A term is a number: two values with the same
        # term are equal where both terms hold.
        #
        # A term is made of constants, of leaves (a block parameter, the
        # result of a call) and of the words of the memory. A load gives the
        # word at its address as a term as long as nothing writes that word.
        # After a write, the term means the new word, and the value of the
        # load is a leaf.
        class Terms
          # @rbs @f: Function
          # @rbs @effects: Hash[String, Integer]
          # @rbs @placed: Hash[String, [:slot | String, Integer]]
          # @rbs @ids: Hash[untyped, Integer]
          # @rbs @made: Hash[String, Inst]
          # @rbs @still: Hash[String, Integer]
          # @rbs @moving: Hash[String, bool]
          # @rbs @level: Integer
          # @rbs @types: Hash[String, String?]

          include Regions

          # The terms that `of` makes from the operands' terms.
          PURE = (%i[icmp fcmp select ireduce uextend sextend bitcast fcvt_from_sint fcvt_to_sint_sat stack_addr
                     symbol_value func_addr sadd_overflow ssub_overflow smul_overflow] +
                  Inst::BINOPS + Inst::BITOPS + Inst::FBINOPS + Inst::FUNOPS).to_h { |op| [op, true] }.freeze
          ORDERLESS = (Inst::COMMUTATIVE.to_a + %i[sadd_overflow smul_overflow]).to_h { |op| [op, true] }.freeze
          # A deeper expression is a leaf, so that a long calculation costs
          # no more than its length.
          DEPTH = 12
          # `of` goes no further back than this.
          LEVELS = 100
          MASK = { "i8" => 0xFF, "i32" => 0xFFFF_FFFF, "i64" => 0xFFFF_FFFF_FFFF_FFFF }.freeze

          attr_reader :ops #: Array[Symbol]
          # The operands of each term, which are terms.
          attr_reader :operands #: Array[untyped]
          # The number of a constant, the name of a leaf, the condition of a
          # compare, else what tells two instructions apart.
          attr_reader :data #: Array[untyped]
          # The regions of the words in each term.
          attr_reader :regions #: Array[Integer]
          # The leaves of each term.
          attr_reader :leaves #: Array[Array[Integer]]
          # The operations between each term and its leaves.
          attr_reader :depth #: Array[Integer]
          # Whether each term is 0 or 1 by the operations that make it.
          attr_reader :flags #: Array[bool]
          # The type of each value of the function.
          attr_reader :types #: Hash[String, String?]
          # The block that makes each value.
          attr_reader :home #: Hash[String, String]

          #: (Function f) -> void
          def initialize(f)
            @f = f
            @effects = f.callees.to_h { |c| [c.fn, c.effects || Effects::ALL] }
            @placed = placements
            @types = Types.of(f)
            @ids = {}
            @ops = []
            @operands = []
            @data = []
            @regions = []
            @leaves = []
            @flags = []
            @depth = []
            @still = {}
            @moving = {}
            @made = {}
            @home = {}
            @level = 0
            f.analysis.rpo.each { |b| read(b) }
          end

          # Adds the values of the new block `b`. `types` has their types.
          #: (Block b, Hash[String, String] types) -> void
          def add(b, types)
            @types.update(types)
            read(b)
          end

          # The term of `v`. `now` has the terms of the values that depend on
          # words of the memory, for as long as the words stay.
          #: (String v, Hash[String, Integer] now) -> Integer
          def of(v, now)
            now[v] || @still[v] || begin
              @level += 1
              i = @made[v]
              t = i && @level < LEVELS ? made_by(i, v, now) : leaf(v)
              @level -= 1
              (@moving.key?(v) ? now : @still)[v] = t
            end
          end

          # The word that the load (or `gates`) `i` reads, or nil when other
          # code can write it at any time.
          #: (Inst i, Hash[String, Integer] now) -> Integer?
          def word(i, now)
            return intern(:load, [], :gates, Effects.bit(:gates)) if i.op == :gates

            region = region_of(i, i.args[0])
            return if region == :volatile || region == :slot

            word_at(i.type, i.args[0], i.offset, region, now)
          end

          # The word that the store `i` writes, or nil.
          #: (Inst i, Hash[String, Integer] now) -> Integer?
          def written(i, now)
            region = region_of(i, i.args[1])
            return if region == :volatile || region == :slot

            word_at(@types.fetch(i.args[0]), i.args[1], i.offset, region, now)
          end

          # The instruction that makes `v`, or nil.
          #: (String v) -> Inst?
          def maker(v) = @made[v]

          # The regions that `i` can write.
          #: (Inst i) -> Integer
          def writes(i)
            case i.op
            when :store then write_bits(i)
            when :call then @effects.fetch(i.callee) & Effects::REGIONS
            when :call_indirect then Effects::REGIONS
            when :gates_set, :gates_enter then Effects.bit(:gates)
            else 0
            end
          end

          #: (String v) -> Integer
          def leaf(v) = intern(:leaf, [], v, 0)

          #: (Integer n) -> Integer
          def const(n) = intern(:const, [], n, 0)

          # `t` with the leaves that are keys of `map` replaced. Nil when one
          # of them has no term there.
          #: (Integer t, Hash[Integer, Integer?] map) -> Integer?
          def replace(t, map)
            return t if @leaves[t].none? { |l| map.key?(l) }
            return map[t] if @ops[t] == :leaf

            args = @operands[t].map { |a| replace(a, map) || return }
            intern(@ops[t], args, @data[t], @ops[t] == :load ? own_region(t) : 0)
          end

          #: (Integer t) -> Integer?
          def number(t) = @ops[t] == :const ? @data[t] : nil

          # The bits that the type of `t` has. A constant has no type.
          #: (Integer t) -> Integer
          def bits(t)
            type = case @ops[t]
                   when :icmp, :fcmp then "i8"
                   when :leaf then @types[@data[t]]
                   when :const then nil
                   else @data[t] == :gates ? nil : @data[t][0]
                   end
            MASK.fetch(type, MASK.fetch("i64"))
          end

          private

          #: (Block b) -> void
          def read(b)
            b.params.each { |v, _| @home[v] = b.name }
            b.insts.each do |i|
              i.results.each { |v| @home[v] = b.name }
              note(i.results[0], i) unless i.results.empty?
            end
          end

          # Notes the instruction `i` that makes `v`, and whether `v` depends
          # on a word of the memory that can change.
          #: (String v, Inst i) -> void
          def note(v, i)
            @made[v] = i
            word = i.op == :gates || (i.op == :load && region_of(i, i.args[0]) != :fixed)
            @moving[v] = true if word || ((i.op == :load || PURE.key?(i.op)) && i.args.any? { |a| @moving.key?(a) })
          end

          #: (Inst i, String v, Hash[String, Integer] now) -> Integer
          def made_by(i, v, now)
            return const(i.args[0] & MASK.fetch(i.type)) if i.op == :iconst && i.type != "f64"
            return word_at(i.type, i.args[0], i.offset, :fixed, now) if i.op == :load && region_of(i, i.args[0]) == :fixed
            return leaf(v) unless PURE.key?(i.op)

            own = [] #: Array[untyped]
            args = [] #: Array[Integer]
            i.args.each { |a| IR.value?(a) ? args << of(a, now) : own << a }
            return leaf(v) if args.any? { |a| @depth[a] >= DEPTH }

            orderless = ORDERLESS.key?(i.op) || (i.op == :icmp && (i.cond == "eq" || i.cond == "ne"))
            args = [args[1], args[0]] if orderless && order(args[1]) < order(args[0])
            intern(i.op, args, i.op == :icmp || i.op == :fcmp ? i.cond : [@types.fetch(v), *own], 0)
          end

          # A constant comes last.
          #: (Integer t) -> Integer
          def order(t) = @ops[t] == :const ? 1 << 40 : t

          #: (String? type, String addr, Integer offset, region? region, Hash[String, Integer] now) -> Integer
          def word_at(type, addr, offset, region, now)
            intern(:load, [of(addr, now)], [type, offset, region], region ? Effects.bit(region) : Effects::REGIONS)
          end

          # The region of the word of `t` itself, without its address.
          #: (Integer t) -> Integer
          def own_region(t)
            return Effects.bit(:gates) if @data[t] == :gates

            region = @data[t][2]
            region ? Effects.bit(region) : Effects::REGIONS
          end

          #: (Symbol op, Array[Integer] args, untyped data, Integer region) -> Integer
          def intern(op, args, data, region)
            key = [op, data, args]
            @ids[key] ||= begin
              t = @ops.size
              @ops << op
              @operands << args
              @data << data
              @regions << args.reduce(region) { |bits, a| bits | @regions[a] }
              @leaves << (op == :leaf ? [t] : args.flat_map { |a| @leaves[a] }.uniq)
              @flags << flag?(op, args, data)
              @depth << args.map { |a| @depth[a] }.max.to_i + 1
              t
            end
          end

          #: (Symbol op, Array[Integer] args, untyped data) -> bool
          def flag?(op, args, data)
            case op
            when :icmp, :fcmp then true
            when :const then data == 0 || data == 1
            when :band, :bor, :bxor, :uextend, :ireduce then args.all? { |a| @flags[a] }
            when :select then @flags[args[1]] && @flags[args[2]]
            else false
            end
          end
        end
      end
    end
  end
end
