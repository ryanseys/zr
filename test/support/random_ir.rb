# frozen_string_literal: true

require_relative "../../lib/zr/ir/passes"
require_relative "../../lib/zr/obj/model"
require_relative "ir_interp"

module Zr
  module Test
    # Random functions that use every instruction of the IR, for the machine
    # backends. The same functions run in the interpreter and as machine
    # code, and both must give the same answer.
    #
    # `main` makes a function with branches, joins, loops, switches and early
    # returns. It keeps values of each type in play, and it reads and writes
    # a slot and a static through each form of address that the lowering
    # makes: a base, a base plus a constant, and an index. The helpers take
    # integers past the register arguments, doubles, narrow values and
    # addresses. A call can be on a cold path, so that values live across it
    # in registers.
    #
    # An answer never depends on an address or on the bits of a NaN: these
    # are not the same in the interpreter and in the process.
    class RandomIR
      WORDS = 8
      GATE_WORD = 0b1010_0110
      I64_OPS = %i[iadd isub imul band bor bxor ishl ushr sshr rotr udiv sdiv urem srem].freeze
      BYTE_OPS = %i[band bor bxor].freeze
      CONSTANTS = [0, 1, 2, 3, 4, 5, 7, 8, 10, 16, 36, 63, 64, 127, 128, 255, 256, 4095, 4096, 0x7FFF_FFFF, 0x8000_0000,
                   0xFFFF_FFFF, 1 << 32, 0x1234_5678_9ABC, (1 << 63) - 1, 1 << 63, (1 << 64) - 1, (1 << 64) - 2,
                   (1 << 64) - 128, (1 << 64) - 4096].freeze
      FLOATS = [0.0, -0.0, 1.0, -1.5, 0.1, 1e300, -1e-300, 3.0, Float::INFINITY].freeze
      DATA = %w[words zr_static_gates zr_static_fma].freeze

      # The arguments that `answers` calls a function with.
      ARGS = [[3, 5, -7, 1 << 40, 1.5], [0, 0, 0, 0, 0.0], [-1, 1, 2, -3, -2.25], [(1 << 62) + 1, -(1 << 63), 9, 6, 1e18]].freeze

      # One function for each seed, `main_1` for the seed 1, and the helpers
      # that they call.
      def self.functions(seeds, size: 24)
        seeds.map { |seed| new(seed, size: size).main } + new(0).helpers
      end

      # The statics of the functions, for the interpreter and for a unit.
      def self.data
        [Obj::Datum.new("words", :data, Array.new(WORDS) { |n| (n * 0x0101_0101_0101) + n }.pack("Q<*")),
         Obj::Datum.new("zr_static_gates", :data, [GATE_WORD].pack("Q<")),
         Obj::Datum.new("zr_static_fma", :data, [1].pack("Q<"))]
      end

      # What the function `name` returns for each of ARGS, in the
      # interpreter. Each call starts from the first contents of the statics.
      def self.answers(functions, name)
        ARGS.map do |args|
          IR::Interp.new(functions, data: data).answer(name, args.map { |a| a.is_a?(Float) ? [a].pack("E").unpack1("Q<") : a })
        end
      end

      def initialize(seed, size: 24)
        @seed = seed
        @rng = Random.new(seed)
        @size = size
      end

      def helpers = [sum8, blend, poke, narrow, fma]

      def main
        @f = IR::Function.new("main_#{@seed}", %w[i64 i64 i64 i64 f64], "i64")
        # The passes for the code of Ruby run too.
        @f.tagged = true
        @pool = { "i64" => @f.args.first(4), "f64" => [@f.args[4]], "i32" => [], "i8" => [] }
        @gates = @f.symbol("zr_static_gates")
        @f.gates_enter(@f.fetch("i64", @f.symbol_addr(@gates)))
        @slot = @f.slot(8 * WORDS)
        @words = @f.symbol("words")
        base = @f.stack_addr(@slot)
        WORDS.times { |n| @f.store(n < 4 ? @f.args[n] : @f.iconst("i64", (n * 77) + 1), base, 8 * n) }
        @pool["i32"] << @f.ireduce("i32", @f.args[1])
        @pool["i8"] << @f.icmp("slt", @f.args[0], @f.args[1])
        @pointer = @f.func_addr(callee("sum8")) if chance?(0.5)
        body(@size, 0)
        finish
        @f
      end

      private

      def pick(list) = list.fetch(@rng.rand(list.size))
      def chance?(part) = @rng.rand < part

      # --- helpers --------------------------------------------------------

      # Eight integers: two are past the register arguments of x86-64.
      def sum8
        f = IR::Function.new("sum8", %w[i64] * 8, "i64")
        f.ret(f.args.each_with_index.inject(f.iconst("i64", 17)) { |acc, (a, n)| f.iadd(acc, f.imul(a, f.iconst("i64", (2 * n) + 3))) })
        f
      end

      # Integers and doubles in turn.
      def blend
        f = IR::Function.new("blend", %w[i64 f64 i64 f64 f64], "f64")
        a, x, b, y, z = f.args
        n = f.fcvt_from_sint(f.band(f.iadd(a, b), f.iconst("i64", 0xFFFF)))
        f.ret(f.fbinop(:fadd, f.fbinop(:fadd, n, f.fbinop(:fmul, x, y)), z))
        f
      end

      # A store through an address of the caller, and to the static.
      def poke
        f = IR::Function.new("poke", %w[i64 i64], nil)
        addr, v = f.args
        f.store(v, addr)
        f.store(f.bxor(v, f.iconst("i64", 0x55)), f.symbol_addr(f.symbol("words")), 16)
        f.ret
        f
      end

      # Narrow arguments and a narrow result.
      def narrow
        f = IR::Function.new("narrow", %w[i32 i8 i64], "i8")
        a, b, c = f.args
        f.ret(f.binop(:bxor, f.ireduce("i8", f.binop(:iadd, a, f.ireduce("i32", c), type: "i32")), b, type: "i8"))
        f
      end

      # What an `ffma` names for a processor with no such instruction. The
      # static `fma` says that this one has it, so nothing calls the helper.
      def fma
        f = IR::Function.new("zr_fma", %w[f64 f64 f64], "f64")
        x, y, z = f.args
        f.ret(f.fbinop(:fadd, f.fbinop(:fmul, x, y), z))
        f
      end

      # --- the statements -------------------------------------------------

      def callee(name)
        case name
        when "sum8" then @f.callee("sum8", %w[i64] * 8, "i64")
        when "zr_fma" then @f.callee("zr_fma", %w[f64 f64 f64], "f64")
        when "blend" then @f.callee("blend", %w[i64 f64 i64 f64 f64], "f64")
        when "poke" then @f.callee("poke", %w[i64 i64], nil)
        else @f.callee("narrow", %w[i32 i8 i64], "i8")
        end
      end

      # Returns a mix of the values in play and of the memory.
      def finish
        sum = @f.iconst("i64", 1)
        @pool.each { |type, values| values.last(6).each { |v| sum = mix(sum, plain(type, v)) } }
        base = @f.stack_addr(@slot)
        WORDS.times { |n| sum = mix(sum, @f.fetch("i64", base, 8 * n)) }
        WORDS.times { |n| sum = mix(sum, @f.fetch("i64", @f.symbol_addr(@words), 8 * n)) }
        @f.ret(sum)
      end

      def mix(a, b) = @f.iadd(@f.imul(a, @f.iconst("i64", 31)), b)

      # A value of any type as an i64 that has no bits of a NaN.
      def plain(type, v)
        case type
        when "i64" then v
        when "f64" then @f.csel(@f.fcmp("eq", v, v), @f.bitcast("i64", v), @f.iconst("i64", 99))
        else @f.uextend("i64", v)
        end
      end

      # `count` statements, some of which contain others.
      def body(count, depth)
        while count.positive?
          count -= 1
          case @rng.rand(depth < 3 ? 40 : 30)
          when 0...15 then add(*integer)
          when 15...18 then add(*narrower)
          when 18...21 then add(*double)
          when 21...24 then add(*load)
          when 24...27 then store
          when 27...30 then call
          when 30...35 then count -= branch(count / 2, depth)
          when 35...37 then count -= around(count / 2, depth)
          when 37 then count -= table(count / 2, depth)
          else leave(depth)
          end
        end
      end

      def add(type, v) = @pool.fetch(type) << v

      # A value of `type`: one in play, or a constant.
      def value(type)
        return constant(type) if @pool.fetch(type).empty? || chance?(type == "f64" ? 0.1 : 0.25)

        near = @pool.fetch(type)
        chance?(0.6) ? near.last(4).sample(random: @rng) : pick(near)
      end

      def constant(type)
        case type
        when "f64" then @f.bitcast("f64", @f.iconst("i64", [pick(FLOATS)].pack("E").unpack1("Q<")))
        when "i8" then @f.iconst("i8", @rng.rand(256))
        else @f.iconst(type, chance?(0.5) ? @rng.rand(-20..20) & IR::Passes::Fold::MASK.fetch(type) : pick(CONSTANTS) & IR::Passes::Fold::MASK.fetch(type))
        end
      end

      # An i64 value from one instruction or a short run of them.
      def integer
        a = value("i64")
        case @rng.rand(17)
        when 0..8 then ["i64", @f.binop(pick(I64_OPS), a, value("i64"))]
        when 9 then ["i64", @f.csel(condition, a, value("i64"))]
        when 10 then ["i64", @f.bitop(pick(%i[ctz clz popcnt bswap]), a)]
        when 11 then checked(a)
        when 12 then ["i64", @f.uextend("i64", value(pick(%w[i8 i32])))]
        when 13 then ["i64", @f.sextend("i64", value(pick(%w[i8 i32])))]
        when 14 then ["i64", @f.fcvt_to_sint_sat(value("f64"))]
        when 15
          low, high = @f.umul_add(a, value("i64"), value("i64"), chance?(0.3) ? @f.iconst("i64", @rng.rand(2)) : value("i64"))
          add("i64", low)
          ["i64", high]
        else ["i64", @f.band(@f.gates, @f.iconst("i64", 1 << @rng.rand(10)))]
        end
      end

      # An operation with its overflow flag: the flag as a value, for a
      # select, or for a branch to a cold path.
      def checked(a)
        op = pick(%i[sadd_overflow ssub_overflow smul_overflow])
        v, flag = @f.public_send(op, a, value("i64"))
        case @rng.rand(3)
        when 0 then add("i8", flag)
        when 1 then return ["i64", @f.csel(flag, a, v)]
        else
          slow = @f.cold(@f.label)
          out, (r,) = @f.block(%w[i64])
          fast = @f.label
          @f.brif(flag, slow, fast)
          @f.switch(slow)
          @f.jump(out, [chance?(0.5) ? @f.call_val(callee("sum8"), Array.new(8) { a }) : a])
          @f.switch(fast)
          @f.jump(out, [v])
          @f.switch(out)
          return ["i64", r]
        end
        ["i64", v]
      end

      def narrower
        case @rng.rand(7)
        when 0 then ["i32", @f.ireduce("i32", value("i64"))]
        when 1 then ["i8", @f.ireduce("i8", value("i64"))]
        when 2, 3 then ["i32", @f.binop(pick(I64_OPS), value("i32"), value("i32"), type: "i32")]
        when 4 then ["i8", @f.binop(pick(BYTE_OPS), value("i8"), value("i8"), type: "i8")]
        when 5 then ["i32", @f.csel(condition, value("i32"), value("i32"))]
        else ["i8", condition]
        end
      end

      def double
        a = value("f64")
        case @rng.rand(9)
        when 8 then ["f64", @f.ffma(callee("zr_fma"), a, value("f64"), value("f64"))]
        when 0..3 then ["f64", @f.fbinop(pick(%i[fadd fsub fmul fdiv]), a, value("f64"))]
        when 4 then ["f64", @f.funop(pick(%i[fneg fabs floor ceil trunc nearest]), a)]
        when 5 then ["f64", @f.funop(:sqrt, @f.funop(:fabs, a))]
        when 6 then ["f64", @f.fcvt_from_sint(value(pick(%w[i64 i32])))]
        else ["f64", @f.csel(condition, a, value("f64"))]
        end
      end

      # An i8 that is 0 or 1. The compares are the forms that a backend
      # joins with their reader: a mask test, a bit test, a test of a word of
      # memory.
      def condition
        case @rng.rand(10)
        when 0..3 then @f.icmp(pick(IR::Inst::CONDS), value("i64"), value("i64"))
        when 4 then @f.icmp(pick(IR::Inst::CONDS), value("i32"), value("i32"))
        when 5 then @f.fcmp(pick(IR::Inst::FCONDS), value("f64"), value("f64"))
        when 6 then @f.icmp(pick(%w[eq ne]), @f.band(value("i64"), @f.iconst("i64", 1 << @rng.rand(64))), @f.iconst("i64", 0))
        when 7 then @f.icmp(pick(%w[eq ne]), @f.band(fetch("i64"), value("i64")), @f.iconst("i64", 0))
        when 8 then @f.icmp(pick(IR::Inst::CONDS), value("i8"), value("i8"))
        else @f.icmp(pick(IR::Inst::CONDS), fetch("i64"), value("i64"))
        end
      end

      # `[address, offset]` of a word of the slot or of the static, for an
      # access of `width` bytes.
      def place(width)
        base = chance?(0.6) ? @f.stack_addr(@slot) : @f.symbol_addr(@words)
        at = @rng.rand((8 * WORDS / width)) * width
        case @rng.rand(5)
        when 0, 1 then [base, at]
        when 2
          k = @rng.rand(at + 1) / width * width
          [@f.iadd(base, @f.iconst("i64", k)), at - k]
        when 3
          k = @rng.rand(at + 1) / width * width
          j = @rng.rand(k + 1)
          [@f.iadd(@f.iadd(base, @f.iconst("i64", j)), @f.iconst("i64", k - j)), at - k]
        else
          index = @f.band(value("i64"), @f.iconst("i64", (WORDS / 2) - 1))
          [@f.iadd(base, @f.ishl(index, @f.iconst("i64", 3))), @rng.rand(WORDS / 2 * 8 / width) * width]
        end
      end

      def fetch(type)
        addr, at = place(IR::Types::WIDTH.fetch(type))
        @f.fetch(type, addr, at)
      end

      # A double from memory can be a NaN of any bits, so it is made from
      # an integer.
      def load
        type = pick(%w[i64 i64 i64 i32 i8])
        [type, fetch(type)]
      end

      def store
        type = pick(%w[i64 i64 i64 i32 i8])
        addr, at = place(IR::Types::WIDTH.fetch(type))
        @f.store(value(type), addr, at)
      end

      def call
        case @rng.rand(6)
        when 0, 1 then add("i64", @f.call_val(callee("sum8"), Array.new(8) { value("i64") }))
        when 2 then add("f64", @f.call_val(callee("blend"), %w[i64 f64 i64 f64 f64].map { |t| value(t) }))
        when 3 then @f.call(callee("poke"), [@f.iadd(@f.stack_addr(@slot), @f.iconst("i64", 8 * @rng.rand(WORDS))), value("i64")])
        when 4 then add("i8", @f.call_val(callee("narrow"), %w[i32 i8 i64].map { |t| value(t) }))
        else
          pointer = @pointer || @f.func_addr(callee("sum8"))
          add("i64", @f.call_indirect_val(@f.sig(%w[i64] * 8, "i64"), pointer, Array.new(8) { value("i64") }))
        end
      end

      # Runs the block with a copy of the values in play. The values that it
      # adds are gone after it: they do not dominate what follows.
      def scoped
        was = @pool
        @pool = was.transform_values(&:dup)
        yield
      ensure
        @pool = was
      end

      # Two arms and a join with up to two parameters. One arm can be cold.
      def branch(count, depth)
        types = Array.new(@rng.rand(3)) { pick(%w[i64 i64 i32 i8 f64]) }
        a = @f.label
        b = @f.label
        out, params = @f.block(types)
        @f.cold(b) if chance?(0.3)
        @f.brif(condition, a, b)
        [a, b].each_with_index do |arm, n|
          @f.switch(arm)
          scoped do
            body((count / 2) + n, depth + 1)
            @f.jump(out, types.map { |t| value(t) })
          end
        end
        @f.switch(out)
        types.each_with_index { |t, n| add(t, params[n]) }
        count
      end

      # A loop of a few rounds with two values that it carries.
      def around(count, depth)
        types = [pick(%w[i64 i32 f64]), "i64"]
        head, (v, w, i) = @f.block([*types, "i64"])
        inside = @f.label
        out = @f.label
        @f.jump(head, [value(types[0]), value("i64"), @f.iconst("i64", 0)])
        @f.switch(head)
        @f.brif(@f.icmp("slt", i, @f.iconst("i64", @rng.rand(1..3))), inside, out)
        @f.switch(inside)
        scoped do
          add(types[0], v)
          add("i64", w)
          add("i64", i)
          body(count, depth + 1)
          @f.jump(head, [value(types[0]), value("i64"), @f.iadd(i, @f.iconst("i64", 1))])
        end
        @f.switch(out)
        add(types[0], v)
        add("i64", w)
        count
      end

      # A jump table on a few keys, and a join.
      def table(count, depth)
        out, (r,) = @f.block(%w[i64])
        keys = (0..9).to_a.sample(@rng.rand(2..5), random: @rng)
        arms = keys.to_h { |k| [k, @f.label] }
        other = @f.label
        @f.table(@f.band(value("i64"), @f.iconst("i64", 15)), arms, other)
        [*arms.values, other].each do |arm|
          @f.switch(arm)
          scoped do
            body(count / (arms.size + 1), depth + 1)
            @f.jump(out, [value("i64")])
          end
        end
        @f.switch(out)
        add("i64", r)
        count
      end

      # A return that some runs take.
      def leave(_depth)
        gone = @f.label
        on = @f.label
        @f.brif(condition, gone, on)
        @f.switch(gone)
        @f.ret(mix(value("i64"), plain("i32", value("i32"))))
        @f.switch(on)
      end
    end
  end
end
