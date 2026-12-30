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
          # @rbs @leaf: Hash[String, Integer]
          # @rbs @const: Hash[Integer, Integer]
          # @rbs @gates: Integer?
          # @rbs @shapes: Hash[untyped, Shape]
          # @rbs @shape_of: Hash[Inst, Shape]
          # @rbs @shape_at: Array[Shape?]
          # @rbs @ids: Hash[Integer, Integer]
          # @rbs @leaves: Array[Array[Integer]?]
          # @rbs @made: Hash[String, Inst]
          # @rbs @still: Hash[String, Integer]
          # @rbs @moving: Hash[String, bool]
          # @rbs @home: Hash[String, String]?
          # @rbs @level: Integer
          # @rbs @types: Hash[String, String?]

          include Regions

          # What two instructions share that make one term of the same operands:
          # the operation and `data`. `region` has the region bits of the word
          # that a load reads. `orderless`: whether the operands can change
          # places.
          # @rbs skip
          Shape = Data.define(:number, :op, :data, :region, :orderless)

          # The terms that `of` makes from the operands' terms.
          PURE = (%i[icmp fcmp select ireduce uextend sextend bitcast fcvt_from_sint fcvt_to_sint_sat stack_addr
                     symbol_value func_addr sadd_overflow ssub_overflow smul_overflow] +
                  Inst::BINOPS + Inst::BITOPS + Inst::FBINOPS + Inst::FMAS + Inst::FUNOPS).to_h { |op| [op, true] }.freeze
          ORDERLESS = (Inst::COMMUTATIVE.to_a + %i[sadd_overflow smul_overflow]).to_h { |op| [op, true] }.freeze
          # A deeper expression is a leaf, so that a long calculation costs
          # no more than its length.
          DEPTH = 12
          # `of` goes no further back than this.
          LEVELS = 100
          # The bits of a term's number in a key of `@ids`.
          BITS = 24
          MASK = { "i8" => 0xFF, "i32" => 0xFFFF_FFFF, "i64" => 0xFFFF_FFFF_FFFF_FFFF }.freeze

          attr_reader :ops #: Array[Symbol]
          # The operands of each term, which are terms.
          attr_reader :operands #: Array[untyped]
          # The number of a constant, the name of a leaf, the condition of a
          # compare, else what tells two instructions apart.
          attr_reader :data #: Array[untyped]
          # The regions of the words in each term.
          attr_reader :regions #: Array[Integer]
          # The operations between each term and its leaves.
          attr_reader :depth #: Array[Integer]
          # Whether each term is 0 or 1 by the operations that make it.
          attr_reader :flags #: Array[bool]
          # The type of each value of the function.
          attr_reader :types #: Hash[String, String?]
          # The instructions of each block that change what is known, or that
          # the facts can decide. Most instructions do neither.
          attr_reader :telling #: Hash[String, Array[Inst]]

          #: (Function f) -> void
          def initialize(f)
            @f = f
            @effects = f.callees.to_h { |c| [c.fn, c.effects || Effects::ALL] }
            @placed = placements
            @types = Types.of(f)
            @leaf = {}
            @const = {}
            @shapes = {}
            @shape_of = {} #: Hash[Inst, Shape]
                        .compare_by_identity
            @shape_at = []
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
            @telling = {}
            @level = 0
            f.analysis.rpo.each { |b| read(b) }
          end

          # Adds the values of the new block `b`. `types` has their types.
          #: (Block b, Hash[String, String] types) -> void
          def add(b, types)
            @types.update(types)
            @home = nil
            read(b)
          end

          # The block that makes each value.
          #: () -> Hash[String, String]
          def home
            @home ||= @f.analysis.rpo.each_with_object({}) do |b, home| #$ Hash[String, String]
              b.params.each { |v, _| home[v] = b.name }
              b.insts.each { |i| i.results.each { |v| home[v] = b.name } }
            end
          end

          # The leaves of the term `t`.
          #: (Integer t) -> Array[Integer]
          def leaves(t) = @leaves[t] ||= @ops[t] == :leaf ? [t] : @operands[t].flat_map { |a| leaves(a) }.uniq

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
            return @gates ||= make(:load, [], :gates, Effects.bit(:gates)) if i.op == :gates

            shape = @shape_of[i] or return
            intern(shape, [of(i.args[0], now)])
          end

          # The word that the store `i` writes, or nil.
          #: (Inst i, Hash[String, Integer] now) -> Integer?
          def written(i, now)
            shape = @shape_of[i] or return
            intern(shape, [of(i.args[1], now)])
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
          def leaf(v) = @leaf[v] ||= make(:leaf, [], v, 0)

          #: (Integer n) -> Integer
          def const(n) = @const[n] ||= make(:const, [], n, 0)

          # `t` with the leaves that are keys of `map` replaced. Nil when one
          # of them has no term there.
          #: (Integer t, Hash[Integer, Integer?] map) -> Integer?
          def replace(t, map)
            return t if leaves(t).none? { |l| map.key?(l) }
            return map[t] if @ops[t] == :leaf

            shape = @shape_at[t] or return
            intern(shape, @operands[t].map { |a| replace(a, map) || return })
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

          # Notes the instructions of `b`.
          #: (Block b) -> void
          def read(b)
            @telling[b.name] = b.insts.select do |i|
              v = i.results[0]
              @made[v] = i if v
              case i.op
              when :load then loads(i, v)
              when :gates then @moving[v] = true
              when :store
                region = region_of(i, i.args[1])
                @shape_of[i] = word_shape(@types.fetch(i.args[0]), i.offset, region) unless region == :volatile || region == :slot
                region != :slot
              when :call, :call_indirect, :gates_set, :gates_enter then writes(i).nonzero?
              else PURE.key?(i.op) && calculates(i, v)
              end
            end
          end

          # Notes that the load `i` makes `v`. The shape of the word that it
          # reads, or nil when no fact is about the word, or when the word
          # never changes.
          #: (Inst i, String v) -> Shape?
          def loads(i, v)
            region = region_of(i, i.args[0])
            still = region == :fixed && !@moving.key?(i.args[0])
            @moving[v] = true unless still
            return if region == :volatile || region == :slot

            shape = @shape_of[i] = word_shape(i.type, i.offset, region)
            still ? nil : shape
          end

          # Notes that `i` makes `v` of its operands only. Whether facts can
          # decide it.
          #: (Inst i, String v) -> bool
          def calculates(i, v)
            @moving[v] = true if i.args.any? { |a| @moving.key?(a) }
            i.op == :icmp || i.op == :fcmp || (i.op == :band && @made[i.args[0]]&.op == :band)
          end

          # The shape of `i`, which makes `v` of its operands only.
          #: (Inst i, String v) -> Shape
          def shape_of(i, v)
            @shape_of[i] ||= shape(i.op, i.cond || [@types.fetch(v), *i.args.reject { |a| IR.value?(a) }], 0)
          end

          # The shape of the word with this offset and region.
          #: (String? type, Integer offset, region? region) -> Shape
          def word_shape(type, offset, region)
            shape(:load, [type, offset, region], region ? Effects.bit(region) : Effects::REGIONS)
          end

          #: (Symbol op, untyped data, Integer region) -> Shape
          def shape(op, data, region)
            @shapes[[op, data]] ||= begin
              orderless = ORDERLESS.key?(op) || (op == :icmp && (data == "eq" || data == "ne"))
              Shape.new(@shapes.size + 1, op, data, region, orderless)
            end
          end

          #: (Inst i, String v, Hash[String, Integer] now) -> Integer
          def made_by(i, v, now)
            return const(i.args[0] & MASK.fetch(i.type)) if i.op == :iconst && i.type != "f64"

            if i.op == :load
              shape = @shape_of[i]
              # A word that can change is in `now`, or its value is all that is
              # known.
              return shape&.region&.zero? ? intern(shape, [of(i.args[0], now)]) : leaf(v)
            end
            return leaf(v) unless PURE.key?(i.op)

            shape = shape_of(i, v)
            args = i.args.filter_map { |a| of(a, now) if IR.value?(a) }
            return leaf(v) if args.any? { |a| @depth[a] >= DEPTH }

            args.reverse! if shape.orderless && order(args[1]) < order(args[0])
            intern(shape, args)
          end

          # A constant comes last.
          #: (Integer t) -> Integer
          def order(t) = @ops[t] == :const ? 1 << 40 : t

          # The term of `shape` with the operands `args`. The number of a shape
          # is not zero, so two keys with different numbers of operands differ.
          #: (Shape shape, Array[Integer] args) -> Integer
          def intern(shape, args)
            key = shape.number
            args.each { |a| key = (key << BITS) | a }
            @ids[key] ||= make(shape.op, args, shape.data, shape.region, shape)
          end

          #: (Symbol op, Array[Integer] args, untyped data, Integer region, ?Shape? shape) -> Integer
          def make(op, args, data, region, shape = nil)
            t = @ops.size
            raise "#{@f.name}: too many terms" if t >> BITS != 0

            deepest = 0
            args.each do |a|
              region |= @regions[a]
              deepest = @depth[a] if @depth[a] > deepest
            end
            @ops << op
            @operands << args
            @data << data
            @regions << region
            @flags << flag?(op, args, data)
            @depth << deepest + 1
            @shape_at << shape
            t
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
