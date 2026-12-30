# frozen_string_literal: true

module Zr
  module IR
    module Passes
      # Constant folding. An integer instruction on constants becomes its
      # result, with the same rules as the tests' IR interpreter
      # (test/support/ir_interp.rb): arithmetic narrower than
      # `i64` is 32 bits wide, a shift uses its amount modulo the width, a
      # division by zero gives zero, and a remainder by zero gives the
      # dividend. An identity (`x + 0`, `x * 1`, `x & 0`) becomes its operand
      # or constant. A multiply, unsigned division or remainder by a power of
      # two becomes a shift or a mask. A `select` on a constant becomes the
      # selected arm. A widened constant becomes a constant. A `brif` on a
      # constant becomes a `jump`. The pass renames uses in place. `Blocks`
      # removes blocks that become unreachable.
      #
      # Two operations with constants in a row become one: `(x + 8) + 16` is
      # `x + 24`, and `(x & 5) & 1` is `x & 1`. Then the first value does not
      # stay in a register for the second.
      #
      # A load or a store through such a sum takes the base, and adds the
      # constant to its own offset. So two accesses of one word have one
      # address, and the sum is often dead.
      #
      # The pass also keeps the bits that it knows of a value: `x | 1` has
      # its lowest bit set, so the test for a small integer that follows a
      # tagging becomes a constant.
      #
      # `(x >> 3) | (x << 61)` becomes a rotation, which makes a Float of a
      # double and a double of a Float.
      class Fold
        # The number in each constant, masked to its type, and the type.
        # @rbs @const: Hash[String, Integer]
        # @rbs @const_type: Hash[String, String?]
        # @rbs @parts: Hash[String, [op, String, Integer]]
        # @rbs @known: Hash[String, [Integer, Integer]]
        # @rbs @jumped: bool
        # @rbs @added: Array[[Integer, Inst]]
        # @rbs @at: Integer

        include Renaming

        MASK = { "i8" => 0xFF, "i32" => 0xFFFF_FFFF, "i64" => 0xFFFF_FFFF_FFFF_FFFF }.freeze
        SIGNED = %w[slt sle sgt sge].freeze

        #: (Function f) -> Function
        def self.run(f) = new(f).run

        # The pass needs only the types of constants, and it knows each type
        # where it makes the constant. So `@const` keeps the number and type of
        # each constant, and no pass calculates types for the whole function.
        #: (Function f) -> void
        def initialize(f)
          @f = f
          @const = {}
          @const_type = {}
          @parts = {}
          @known = {}
          @rename = {}
          @jumped = false
        end

        # Visits blocks in layout order. A block is settled on entry when all
        # its predecessors come before it. An edge reaches a settled block only
        # if its predecessor was reached and the folded terminator still targets
        # the block. A settled block that no edge reaches is dead, and its edges
        # do not count. If each reaching edge gives a parameter the same
        # constant, the parameter is that constant. A loop header is never
        # settled.
        #: () -> Function
        def run
          arriving = Hash.new { |h, name| h[name] = [] } #: Hash[String, Array[Array[String]]]
          laid = {} #: Hash[String, Integer]
          @f.blocks.each_with_index { |b, at| laid[b.name] = at }
          before = @f.analysis.preds
          @f.blocks.each_with_index do |b, at|
            settled = !b.equal?(@f.entry_block) && before[b.name].all? { |p| laid.fetch(p) < at }
            edges = arriving[b.name]
            next fold_insts(b) if settled && edges.empty?

            enter(b, edges) if settled
            fold_insts(b)
            b.insts.last&.targets&.each { |(name, args)| arriving[name] << args }
          end
          # A use before its definition in the layout (possible in a loop) is
          # renamed in a second pass.
          rename_uses unless @rename.empty?
          # A `brif` that became a `jump` removed an edge.
          @f.changed!(@jumped ? :cfg : :insts)
        end

        private

        #: (Block b) -> void
        def fold_insts(b)
          @added = []
          b.insts.each_with_index do |i, at|
            @at = at
            rename(i)
            fold(i)
          end
          @added.reverse_each { |at, inst| b.insts.insert(at, inst) }
        end

        # Makes a constant operand just before the instruction at `n`, when the
        # function does not have that constant.
        #: (Integer n, String? type) -> String
        def constant_before(n, type)
          v = @f.value
          @added << [@at, Inst.new(:iconst, type: type, args: [n], results: [v])]
          constant_is(v, n, type)
          v
        end

        # The pass does not follow an f64.
        #: (String v, Integer n, String? type) -> void
        def constant_is(v, n, type)
          mask = MASK[type] or return
          @const[v] = n & mask
          @const_type[v] = type
        end

        # Sets each parameter of `b` to a constant when every edge in `edges`
        # gives it that same constant. If not, the bits that every edge
        # agrees on are known.
        #: (Block b, Array[Array[String]] edges) -> void
        def enter(b, edges)
          b.params.each_with_index do |(v, type), k|
            first = constant(edges[0][k])
            if first && edges.all? { |args| constant(args[k]) == first }
              constant_is(v, first, type)
            elsif type == "i64"
              set = clear = MASK.fetch("i64")
              edges.each do |args|
                ones, zeros = bits(args[k])
                set &= ones
                clear &= zeros
                break if (set | clear).zero?
              end
              know(v, set, clear)
            end
          end
        end

        # The bits of the i64 value `v` that are known to be set, and the ones
        # that are known to be clear, as two masks.
        #: (untyped v) -> [Integer, Integer]
        def bits(v)
          if (k = constant(v))
            return [k, ~k & MASK.fetch("i64")]
          end
          @known[v] || UNKNOWN
        end

        UNKNOWN = [0, 0].freeze #: [Integer, Integer]

        #: (String v, Integer set, Integer clear) -> void
        def know(v, set, clear)
          @known[v] = [set, clear] unless (set | clear).zero?
        end

        # The number in `v`, masked to its type, or nil.
        #: (untyped v) -> Integer?
        def constant(v) = @const[v]

        # The type of the constant `v`.
        #: (untyped v) -> String?
        def constant_type(v) = @const_type.fetch(v)

        #: (Inst i) -> void
        def fold(i)
          case i.op
          when :iconst then constant_is(i.results[0], i.args[0], i.type)
          # IR::Inst::BINOPS, written out: a splat arm builds an Array for
          # each instruction (test/unit/case_lists_test.rb checks it).
          when :iadd, :isub, :imul, :udiv, :sdiv, :urem, :srem, :band, :bor, :bxor, :ishl, :ushr, :sshr, :rotr then fold_binop(i)
          # IR::Inst::BITOPS, written out.
          when :ctz, :clz, :popcnt, :bswap then fold_bitop(i)
          when :icmp then fold_compare(i)
          when :sadd_overflow, :ssub_overflow then learn(i, i.args[0], i.args[1])
          when :select then fold_select(i)
          when :uextend, :ireduce, :sextend then fold_width(i)
          when :load then fold_address(i, 0, Types::WIDTH.fetch(i.type))
          when :store then fold_address(i, 1, 1)
          when :brif then fold_branch(i)
          when :switch then fold_switch(i)
          end
        end

        # The type of a result gives the width of its arithmetic: 64 bits for
        # `i64`, 32 bits for a narrower type.
        #: (String? type) -> Integer
        def bits_of(type) = type == "i64" ? 64 : 32

        #: (Integer raw, Integer bits) -> Integer
        def signed(raw, bits)
          top = 1 << (bits - 1)
          raw >= top ? raw - (top << 1) : raw
        end

        #: (Integer a, Integer b) -> Integer
        def quotient(a, b) = (a.negative?) == (b.negative?) ? a.abs / b.abs : -(a.abs / b.abs)

        #: (Inst i, Integer n, String? type) -> void
        def become_constant(i, n, type)
          i.op = :iconst
          i.type = type
          i.args = [n & MASK.fetch(type)]
          constant_is(i.results[0], n, type)
        end

        #: (Inst i, untyped v) -> void
        def become(i, v)
          @rename[i.results[0]] = v
        end

        #: (Inst i) -> void
        def fold_binop(i)
          a, b = i.args
          ka = constant(a)
          kb = constant(b)
          # The operands and result of a binop have one type. Here, one operand
          # is a constant, so its type is known.
          type = i.type || constant_type(ka ? a : b) if ka || kb
          return become_constant(i, binop(i.op, ka, kb, bits_of(type)), type) if ka && kb

          # `x op 0`, `x op 1` and their commuted forms.
          if ka && !kb && Inst::COMMUTATIVE.include?(i.op)
            i.args = [b, a]
            kb = ka
          end
          unless kb
            rotate(i, a, b) if i.op == :bor
            return learn(i, i.args[0], i.args[1])
          end

          a, kb = joined(i, i.args[0], kb, type)
          case i.op
          when :iadd, :isub, :bor, :bxor, :ishl, :ushr, :sshr, :rotr then become(i, a) if kb.zero?
          when :imul
            become(i, a) if kb == 1
            become_constant(i, 0, type) if kb.zero?
            reduce(i, :ishl, a, kb.bit_length - 1, type) if kb > 1 && power_of_two?(kb)
          when :udiv
            become(i, a) if kb == 1
            reduce(i, :ushr, a, kb.bit_length - 1, type) if kb > 1 && power_of_two?(kb)
          when :urem then reduce(i, :band, a, kb - 1, type) if kb > 1 && power_of_two?(kb)
          when :sdiv then become(i, a) if kb == 1
          when :band
            become_constant(i, 0, type) if kb.zero?
            become(i, a) if kb == MASK.fetch(type)
          end
          learn(i, i.args[0], i.args[1]) if type == "i64" && i.op != :iconst && !@rename.key?(i.results[0])
        end

        # Makes `i`, a `bor` of two shifts of one i64 in opposite directions
        # that move 64 bits together, a rotation.
        #: (Inst i, String a, String b) -> void
        def rotate(i, a, b)
          (one, x, m), (two, y, n) = @parts[a], @parts[b]
          return unless x && x == y && m.between?(1, 63) && m + n == 64
          return unless (one == :ushr && two == :ishl) || (one == :ishl && two == :ushr)

          i.op = :rotr
          i.args = [x, constant_before(one == :ushr ? m : n, "i64")]
        end

        # The operations where two in a row, each with a constant, are one
        # with a constant that comes from both.
        JOINED = { iadd: :iadd, isub: :iadd, band: :band, bor: :bor, bxor: :bxor }.freeze #: Hash[op, op]

        # Makes `i`, an operation on `a` and the constant `k`, read the operand
        # of the operation that made `a`, when both can be one. Returns the
        # operand and the constant that `i` then has.
        #: (Inst i, String a, Integer k, String? type) -> [String, Integer]
        def joined(i, a, k, type)
          @parts[i.results[0]] = [i.op, a, k] if type == "i64" && (i.op == :ishl || i.op == :ushr)
          op = JOINED[i.op] or return [a, k]
          bits = bits_of(type)
          own = i.op == :isub ? -k & ((1 << bits) - 1) : k
          before, x, j = @parts[a]
          if before == op
            k = own = binop(op, j, own, bits)
            a = x
            i.op = op
            i.args = [a, constant_before(k, type)]
          end
          @parts[i.results[0]] = [op, a, own]
          [a, k]
        end

        # The largest offset that each target encodes in one load or store, in
        # units of the access.
        REACH = 4095

        # Operand `n` of the access `i` is its address. `width` is the size of
        # the access, or 1 when the instruction does not give it.
        #: (Inst i, Integer n, Integer width) -> void
        def fold_address(i, n, width)
          op, base, k = @parts[i.args[n]]
          return unless op == :iadd

          at = i.offset + signed(k, 64)
          return unless at.between?(0, REACH) || (at.between?(0, REACH * width) && (at % width).zero?)

          i.args[n] = base
          i.offset = at
        end

        # Notes the known bits of the first result of `i`, an i64 operation on
        # `a` and `b`. When they are all of its bits, it is a constant. The
        # known bits say that a value is an i64, so with none on either side
        # there is nothing to note.
        #: (Inst i, String a, String b) -> void
        def learn(i, a, b)
          k = constant(b)
          return unless @known.key?(a) || @known.key?(b) || (k && constant_type(b) == "i64")

          all = MASK.fetch("i64")
          set, clear = bits(a)
          other, blank = bits(b)
          case i.op
          when :band
            set &= other
            clear |= blank
          when :bor
            set |= other
            clear &= blank
          when :bxor
            set, clear = (set & blank) | (clear & other), (set & other) | (clear & blank)
          when :ishl
            return unless k

            k %= 64
            set = (set << k) & all
            clear = ((clear << k) | ((1 << k) - 1)) & all
          when :ushr
            return unless k

            k %= 64
            set >>= k
            clear = (clear >> k) | (all & ~(all >> k))
          when :rotr
            return unless k

            set = binop(:rotr, set, k, 64)
            clear = binop(:rotr, clear, k, 64)
          when :iadd, :isub, :sadd_overflow, :ssub_overflow
            # The bits below the first one that is not known on both sides.
            low = (set | clear) & (other | blank)
            low &= ~(low + 1)
            sum = i.op == :iadd || i.op == :sadd_overflow ? set + other : set - other
            set = sum & low
            clear = ~sum & low
          else return
          end
          return become_constant(i, set, "i64") if (set | clear) == all && i.results.size == 1

          know(i.results[0], set, clear)
        end

        #: (Integer n) -> bool
        def power_of_two?(n) = (n & (n - 1)).zero?

        # Replaces `i` with the cheaper `op` of `a` and the constant `n`. A
        # multiply, unsigned division or remainder by a power of two becomes a
        # shift or a mask.
        #: (Inst i, op op, untyped a, Integer n, String? type) -> void
        def reduce(i, op, a, n, type)
          i.op = op
          i.args = [a, constant_before(n, type)]
        end

        # The return is untyped: the `case` has no `else`, but each opcode in
        # `Inst::BINOPS` has a branch.
        #: (op op, Integer a, Integer b, Integer bits) -> untyped
        def binop(op, a, b, bits)
          mask = (1 << bits) - 1
          a &= mask
          b &= mask
          sa = signed(a, bits)
          sb = signed(b, bits)
          case op
          when :iadd then a + b
          when :isub then a - b
          when :imul then a * b
          when :band then a & b
          when :bor then a | b
          when :bxor then a ^ b
          when :udiv then b.zero? ? 0 : a / b
          when :sdiv then b.zero? ? 0 : quotient(sa, sb)
          when :urem then b.zero? ? a : a - (a / b) * b
          when :srem then b.zero? ? a : sa - quotient(sa, sb) * sb
          when :ishl then a << (b % bits)
          when :ushr then a >> (b % bits)
          when :sshr then sa >> (b % bits)
          when :rotr then (a >> (b % bits)) | (a << (-b % bits))
          end & mask
        end

        #: (Inst i) -> void
        def fold_compare(i)
          a = constant(i.args[0])
          b = constant(i.args[1])
          return apart(i, a || b, a ? i.args[1] : i.args[0]) unless a && b

          bits = bits_of(constant_type(i.args[0]))
          a, b = signed(a, bits), signed(b, bits) if SIGNED.include?(i.cond)
          held = case i.cond
                 when "eq" then a == b
                 when "ne" then a != b
                 when "slt", "ult" then a < b
                 when "sle", "ule" then a <= b
                 when "sgt", "ugt" then a > b
                 when "sge", "uge" then a >= b
                 end
          become_constant(i, held ? 1 : 0, "i8")
        end

        # A value with a known bit that a constant does not have is not equal
        # to the constant.
        #: (Inst i, Integer? k, untyped v) -> void
        def apart(i, k, v)
          return unless k && (i.cond == "eq" || i.cond == "ne") && (known = @known[v])

          set, clear = known
          become_constant(i, i.cond == "ne" ? 1 : 0, "i8") if set.anybits?(~k) || clear.anybits?(k)
        end

        #: (Inst i) -> void
        def fold_select(i)
          c, a, b = i.args
          return become(i, a) if a == b

          k = constant(c)
          become(i, k.zero? ? b : a) if k
        end

        # Folds the bit operations on constants, with the same rules as the
        # tests' IR interpreter.
        #: (Inst i) -> void
        def fold_bitop(i)
          k = constant(i.args[0])
          return unless k

          type = constant_type(i.args[0])
          bits = bits_of(type)
          k &= MASK.fetch(type)
          answer = case i.op
                   when :ctz then k.zero? ? bits : (k & -k).bit_length - 1
                   when :clz then bits - k.bit_length
                   when :popcnt then k.to_s(2).count("1")
                   when :bswap then [k].pack(bits == 64 ? "Q>" : "L>").unpack1(bits == 64 ? "Q<" : "L<")
                   end #: Integer
          become_constant(i, answer, type)
        end

        #: (Inst i) -> void
        def fold_width(i)
          k = constant(i.args[0])
          return unless k

          from = constant_type(i.args[0])
          k = signed(k, from == "i8" ? 8 : 32) if i.op == :sextend
          become_constant(i, k, i.type)
        end

        #: (Inst i) -> void
        def fold_branch(i)
          yes, no = i.targets #: [[String, Array[String]], [String, Array[String]]]
          k = constant(i.args[0])
          return unless k || yes[0] == no[0]

          i.op = :jump
          i.args = []
          i.targets = [k.nil? || k != 0 ? yes : no]
          @jumped = true
        end

        #: (Inst i) -> void
        def fold_switch(i)
          k = constant(i.args[0])
          return unless k

          at = (1...i.args.size).find { |n| i.args[n] == k }
          i.op = :jump
          i.targets = [i.targets[at || 0]]
          i.args = []
          @jumped = true
        end
      end
    end
  end
end
