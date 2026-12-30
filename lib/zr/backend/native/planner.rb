# frozen_string_literal: true

require_relative "placement"
require_relative "regalloc"
require_relative "sink"
require_relative "split"
require_relative "../../bytes"
require_relative "../../ir/frequency"
require_relative "../../ir/inst"
require_relative "../../ir/types"
require_relative "../../ir/verify"

module Zr
  module Backend
    module Native
      # The layout of a function that every machine backend shares: its
      # types, the plans that pick the instruction forms, the frame slots
      # and the home of each value. A backend's Codegen includes it and
      # answers the hooks:
      #
      # - `flag_neutral?(op)`: the lowering of `op` leaves the flags as
      #   they are, so a compare's flags stay valid across it;
      # - `logical_immediate?(mask, bits)`: one flag-setting `and` takes
      #   `mask` as an immediate;
      # - `materialized(n)`: the instructions that make the constant `n`;
      # - `immediate?(off, width)`: one load or store of `width` bytes
      #   encodes `off` past its base;
      # - `slot_address?(off)`: one instruction makes `sp + off`;
      # - `frame_reach?(off)`: the backend's frame address makes `sp + off`
      #   with no register but the result;
      # - `frame_base`: the bytes below the first slot;
      # - `callee_saves(used)`: the callee-saved registers that the
      #   frame saves, in their order, given the registers the function uses;
      # - `place_saves(bytes, saved)`: sets `@frame`, the size of the frame,
      #   from the bytes below the saved registers and those registers;
      # - `symbol_register?`: a symbol's address that is read more than once
      #   is worth a register;
      # - `wide?(v)`: `v` is 64 bits wide.
      #
      # It also reads `@pinned`, the values that the backend reads from a
      # fixed register and that have no code at their definition. The
      # backend's registers and its `Refused` have its own types, which a
      # shared module cannot name: the registers are untyped here, and a
      # line that raises `self.class::Refused` has `sorbet:ignore`.
      # @rbs module-self: _Layout
      module Planner
        # @rbs @f: IR::Function
        # @rbs @types: IR::Types
        # @rbs @fused: Hash[IR::Inst, untyped]
        # @rbs @bit_tests: Hash[IR::Inst, [String, Integer, Symbol]]
        # @rbs @mask_tests: Hash[IR::Inst, [String, Integer | String]]
        # @rbs @uses: Hash[String, Integer]
        # @rbs @def_of: Hash[String, IR::Inst]
        # @rbs @enters: bool
        # @rbs @gated: bool
        # @rbs @pinned: Set[String]
        # @rbs @slot_at: Array[Integer]
        # @rbs @slots_end: Integer
        # @rbs @stack: Hash[String, Integer]
        # @rbs @va_list: IR::Inst?
        # @rbs @const: Hash[String, Integer]
        # @rbs @symbol: Hash[String, [String, bool]]
        # @rbs @remade: Set[String]
        # @rbs @derived: Hash[String, [String, Integer]]
        # @rbs @via: Hash[String, String]
        # @rbs @silent: Set[String]
        # @rbs @from_sp: Hash[String, Integer]
        # The `i8` and `i32` values whose register has zeros above the value.
        # An operation can read such a byte directly from its home, and a copy
        # is one plain move, or none.
        #
        # A register home contains a whole word, and most bytes have unknown
        # bits above them (a narrowing keeps the old word, and a call returns
        # only its low bits), so a read needs a zero extension. A flag set, a
        # byte load and a small constant write zeros above the byte, and so
        # do `band`, `bor` and `bxor` of two such bytes. Most bytes in a
        # kernel function are of this kind: every `&&` and `||` of tests
        # joins two of them. A write of a 32-bit register clears the rest of
        # it, so this holds for each `i32` that an operation or a load makes.
        # @rbs @clean: Set[String]
        # The additions of a constant, as `[value, base, root, k]`: the own
        # base of each, and the first base of its chain with the sum of the
        # constants.
        # @rbs @sums: Array[[String, String, String, Integer]]
        # @rbs @chain: Hash[String, [String, Integer]]
        # The offset and the width of each load and store through an address,
        # one after the other.
        # @rbs @accesses: Hash[String, Array[untyped]]
        # @rbs @home: Hash[String, Integer]
        # @rbs @frame: Integer
        # The backend's own registers.
        # @rbs @reg: Hash[String, untyped]
        # @rbs @saves: Hash[IR::Inst, Array[String]]
        # @rbs @frequency: IR::Frequency
        # The label of each block, and the one of the block that comes next.
        # @rbs @labels: Hash[String, untyped]
        # @rbs @next: untyped

        # The bits that an operand of each type gives to an instruction:
        # the width that its load gives it.
        WIDTH_MASK = { "i8" => 0xFF, "i32" => 0xFFFF_FFFF, "i64" => 0xFFFF_FFFF_FFFF_FFFF }.freeze #: Hash[String, Integer]
        # The types that do not fill a register.
        NARROW = %w[i8 i32].freeze #: Array[String]
        # The number of bytes that a load or store of each type moves.
        WIDTHS = { "i8" => 1, "i32" => 4, "i64" => 8, "f64" => 8 }.freeze #: Hash[String, Integer]
        # The instructions whose second result is a flag that they also set
        # in the flags: the overflow checks. Their branch reads the overflow
        # flag directly when nothing is between them.
        FLAG_SETTERS = Set.new(%i[sadd_overflow ssub_overflow smul_overflow]).freeze #: Set[IR::op]

        private

        # Splits the values that live across calls (`Native::Split`). This
        # changes the instructions, so it comes before every plan.
        #: (Pools pools) -> void
        def split_values(pools)
          @frequency = IR::Frequency.new(@f)
          Sink.run(@f, @frequency)
          Split.run(@f, pools, @frequency, short: ->(k) { materialized(k) == 1 }, symbols: symbol_register?)
          IR::Verify.check(@f, strict: true) if Config.current.verify?
        end

        # The constant that `i` divides a 64-bit word by, when `Division` has a
        # form for it, or nil. An unsigned division by a power of two is a shift
        # since the passes.
        #: (IR::Inst i) -> Integer?
        def divisor(i)
          case i.op
          when :sdiv, :srem then signed = true
          when :udiv, :urem then signed = false
          else return
          end
          c = constant(i.args[1], "i64")
          return unless c && c > 1 && type_of(i.args[0]) == "i64"

          c if signed ? c < 1 << 63 : (c & (c - 1)).positive?
        end

        # The register of each value (`@reg`), and the values that a call on
        # a slow path must save (`@saves`). `floats` are the registers of the
        # f64 values.
        #: (Pools pools, Pools floats, Hash[String, String?] types) -> void
        def give_registers(pools, floats, types)
          @reg = {}
          @saves = {}.compare_by_identity
          skip = @silent
          if types.value?("f64")
            others = types.filter_map { |v, type| v if type != "f64" }
            take(Regalloc.of(@f, floats, @frequency, types: types, skip: @silent | others, via: @via))
            skip |= @reg.keys
          end
          take(Regalloc.of(@f, pools, @frequency, types: types, skip: skip, via: @via, opened: @enters))
        end

        #: (Regalloc::Plan plan) -> void
        def take(plan)
          @reg.update(plan.registers)
          plan.saves.each { |i, values| (@saves[i] ||= []).concat(values) }
        end

        # A label for each block, and the blocks in the order of their code
        # (`Placement`). A block without code has the label of the block that
        # it jumps to.
        #: (untyped assembler) -> Array[IR::Block]
        def place_blocks(assembler)
          onward = passed
          @f.blocks.each { |b| @labels[b.name] = assembler.make_label(b.name) unless onward.key?(b.name) }
          onward.each { |name, to| @labels[name] = @labels.fetch(to) }
          @frequency ||= IR::Frequency.new(@f)
          Placement.of(@f, @frequency, onward)
        end

        # `{ name => name }`: the blocks that only jump, and the first block
        # with code that each leads to. Every argument of such a jump is
        # already in its parameter's place.
        #: () -> Hash[String, String]
        def passed
          onward = {} #: Hash[String, String]
          entry = @f.entry_block
          @f.blocks.each do |b|
            i = b.insts.last
            next if i.op != :jump || b.equal?(entry)
            next unless b.insts.size == 1 || b.insts.all? { |x| x.equal?(i) || @silent.include?(x.results[0]) }

            to, args = i.targets[0]
            onward[b.name] = to if in_place?(block_named(to).params, args)
          end
          onward.keys.each do |name|
            to = onward[name] or next
            steps = onward.size
            to = onward[to] while onward.key?(to) && (steps -= 1) >= 0
            # Such blocks can be a loop (`loop {}`), and then one of them
            # keeps its jump.
            onward.delete(to)
            onward[name] = to unless to == name
          end
          onward
        end

        # Whether the code of the block `name` comes next.
        #: (String name) -> bool
        def follows?(name) = @labels.fetch(name).equal?(@next)

        # Whether a branch tests the opposite condition, and goes to `no`: when
        # `yes` comes next, or when neither does and `no` is the likely one, so
        # that few runs take the jump after the branch.
        #: (String yes, String no) -> bool
        def turned?(yes, no)
          follows?(yes) || (!follows?(no) && @frequency.of(no) > @frequency.of(yes))
        end

        # Whether the block runs in many of the calls. Its code can be longer
        # when that saves a jump.
        #: (IR::Block b) -> bool
        def common?(b) = @frequency.of(b.name) >= 0.25

        #: () -> Hash[String, String?]
        def assign_types
          @types = IR::Types.new(@f)
          @types.all
        rescue IR::Types::Refused => e
          raise self.class::Refused, e.message, cause: e # sorbet:ignore
        end

        # Every value that the backend reads has a type.
        #: (String v) -> String
        def type_of(v)
          @types.of(v) #: String
        rescue IR::Types::Refused => e
          raise self.class::Refused, e.message, cause: e # sorbet:ignore
        end

        # The first instruction after `n` of `insts` that is not neutral to
        # the flags: the one that reads them, if any does. An instruction
        # that emits nothing does not separate a compare from its reader.
        #: (Array[IR::Inst] insts, Integer n) -> IR::Inst?
        def flag_reader(insts, n)
          j = n + 1
          j += 1 while j < insts.size && (flag_neutral?(insts[j].op) || @silent.include?(insts[j].results[0]))
          insts[j]
        end

        # The instruction that has its code just before the one at `n`.
        #: (Array[IR::Inst] insts, Integer n) -> IR::Inst?
        def coded_before(insts, n)
          n -= 1
          n -= 1 while n >= 0 && @silent.include?(insts[n].results[0])
          insts[n] unless n.negative?
        end

        # An `icmp` whose only use is a `brif` or a `select` in the same block,
        # with no flag write between them, needs no boolean. The compare sets
        # the flags and the branch or select reads them.
        #
        # Without this, the pair costs a compare, a set, a byte store, a byte
        # load, a zero extension and a branch on zero. `Zr::Lower::Function#checked`
        # writes this pair after every call in a compiled Ruby method, so most
        # branches in the program have this shape. The stack check at the
        # start of every Ruby function has a load between the two.
        #
        # A branch on one bit of a word (`brif (band x, 2^n) != 0`) tests
        # the bit of the word (`@bit_tests`). The `band` and the compare emit
        # nothing (`@silent`), and the allocator keeps the word live to the
        # branch (`@via`).
        #: () -> void
        def plan_fusion
          @fused = {}
          @bit_tests = {}
          @mask_tests = {}
          @f.blocks.each do |b|
            insts = b.insts
            insts.each_with_index do |cmp, n|
              r = if cmp.op == :icmp || cmp.op == :fcmp then cmp.results[0]
                  elsif FLAG_SETTERS.include?(cmp.op) then cmp.results[1]
                  else next
                  end
              next if @uses[r] != 1

              reader = flag_reader(insts, n)
              next unless reader && (reader.op == :brif || reader.op == :select) && reader.args[0] == r

              # In both cases the boolean is never made, so it has no home.
              @silent << r
              if cmp.op == :icmp && reader.op == :brif && (test = bit_test(cmp))
                @bit_tests[reader] = test
                @silent << cmp.args.find { |a| @def_of[a]&.op == :band }
                @via[r] = test[0]
              else
                @fused[cmp] = reader
                next unless cmp.op == :icmp && (test = mask_test(cmp, coded_before(insts, n)))

                # The test reads the word, so the `band` is never made.
                @mask_tests[cmp] = test
                m = cmp.args.find { |a| @def_of[a]&.op == :band }
                @silent << m
                @via[m] = test[0]
              end
            end
          end
        end

        # Returns `[word, bit, branch]` when `cmp` tests one bit of a word:
        # it compares a `band` of the word and a power of two with zero, and
        # nothing else reads the `band`. The branch is `:tbnz` when it is
        # taken for a set bit and `:tbz` when it is taken for a clear one.
        #: (IR::Inst cmp) -> [String, Integer, Symbol]?
        def bit_test(cmp)
          return unless (x, mask = banded(cmp))
          return unless mask&.positive? && (mask & (mask - 1)).zero?

          [x, mask.bit_length - 1, cmp.cond == "ne" ? :tbnz : :tbz]
        end

        # Returns `[word, mask]` when `cmp` tests whether any of some bits of
        # a word are set: a `band` of the word and a mask that one
        # flag-setting `and` takes as an immediate, compared with zero, and
        # nothing else reads the `band`. The mask can also be a second word
        # (a value), when the `band` is `prev`, the instruction just before
        # the compare. Then the second word is still in its place at the
        # compare, though the `band` was its last read.
        #: (IR::Inst cmp, IR::Inst? prev) -> [String, Integer | String]?
        def mask_test(cmp, prev)
          x, mask, k, band = banded(cmp)
          return unless x && k
          return [x, mask] if mask && logical_immediate?(mask, wide?(x) ? 64 : 32)

          [x, k] if prev.equal?(band) && type_of(k) == type_of(x)
        end

        # Returns `[word, mask, k, band]` when `cmp` compares with zero a
        # `band` that nothing else reads, of a word and `k`: `mask` is `k`'s
        # number when it is a constant.
        #: (IR::Inst cmp) -> [String, Integer?, String, IR::Inst]?
        def banded(cmp)
          return unless cmp.cond == "eq" || cmp.cond == "ne"

          m, z = cmp.args
          m, z = z, m if @const.key?(m)
          return unless constant(z, type_of(m)) == 0 && @uses[m] == 1 && @def_of[m]&.op == :band

          band = @def_of[m]
          x, k = band.args
          x, k = k, x if @const.key?(x)
          return if @const.key?(x)

          [x, constant(k, type_of(x)), k, band]
        end

        # Finds in one walk what the plans need of each instruction: its
        # results, the slot addresses, the constants, and the additions that
        # an address can fold.
        #: () -> void
        def survey
          @uses = @f.analysis.uses
          @def_of = {}
          # Whether foreign code calls this function. Such a function sets
          # up the gates and restores them before it returns.
          @enters = false
          # Whether anything reads the gate word.
          @gated = false
          @va_list = nil
          @stack = {}
          @const = {}
          @symbol = {}
          @remade = Set.new
          @clean = Set.new
          @sums = []
          @chain = {}
          @accesses = {}
          place_slots
          @f.blocks.each do |b|
            b.insts.each do |i|
              v = i.results[0]
              @def_of[v] = i if v
              case i.op
              when :iconst then constant_at(i, v)
              when :symbol_value
                g = global_of(i.args[0])
                @symbol[v] = [g.symbol, g.colocated]
                @remade << v if @uses.fetch(v, 0) <= 1 || !symbol_register?
              when :stack_addr
                at = @slot_at[Integer(i.args[0].delete_prefix("ss"))]
                if slot_address?(at)
                  @stack[v] = at
                  @remade << v
                end
              when :iadd
                sum_at(i, v)
                @clean << v if type_of(v) == "i32"
              when :load
                @accesses[i.args[0]]&.push(i.offset, WIDTHS.fetch(i.type))
                @clean << v if NARROW.include?(i.type)
              when :store
                @accesses[i.args[1]]&.push(i.offset, WIDTHS.fetch(type_of(i.args[0])))
              when :icmp, :fcmp then @clean << v
              when :isub, :imul, :udiv, :sdiv, :urem, :srem, :ishl, :ushr, :sshr, :rotr, :ctz, :clz, :popcnt, :bswap
                @clean << v if type_of(v) == "i32"
              when :band, :bor, :bxor
                type = type_of(v)
                @clean << v if type == "i32" || (type == "i8" && i.args.all? { |a| @clean.include?(a) })
              when :gates_enter then @enters = true
              when :gates then @gated = true
              when :va_list then @va_list = i
              end
            end
          end
        end

        # The offset of each slot above sp. Slots come first in the frame,
        # after `frame_base`, so the offsets are known before any value has
        # a home.
        #
        # A slot's address is made at each read, as for a small constant
        # (`@stack`). `IR::Function#hoisted` puts every `stack_addr` in the
        # entry block, so otherwise each one uses a register for the whole
        # function, and the frame saves and restores it. A load or store
        # through a slot address uses sp directly and makes nothing.
        #: () -> void
        def place_slots
          off = frame_base
          @slot_at = @f.slots.map do |s|
            off = Bytes.align(off, [s.align, 8].max)
            at = off
            off += s.bytes
            at
          end
          @slots_end = Bytes.align(off, 8)
        end

        # Maps the result of the `iconst` `i` to its value. A value is defined
        # once, so its number is known at each use, and an instruction with
        # an immediate form can use the number in place of a register.
        #
        # A constant is made at each read and nowhere else (`@remade`) when
        # one instruction makes it, or when it is read at most once. It has no
        # register, no slot, and no code at its definition. A read that takes
        # it as an immediate makes nothing. Example: the line words that
        # `Zr::Lower::Function` stores before every send are each read once,
        # and `IR::Function#hoisted` puts them in the entry block, where each
        # one otherwise uses a register for the whole function. A constant
        # that is read many times and takes several instructions is made once.
        #
        # A symbol's address that is read once is also made at its read.
        # `IR::Function#hoisted` puts it in the entry block, where it
        # otherwise uses a callee-saved register for the whole function. An
        # address read more than once keeps its register where a read costs an
        # instruction of its own (`symbol_register?`): a send reads its site's
        # cell five times before the call.
        #: (IR::Inst i, String v) -> void
        def constant_at(i, v)
          k = @const[v] = i.args[0]
          mask = WIDTH_MASK[i.type] or return

          @remade << v if @uses.fetch(v, 0) <= 1 || materialized(k & mask) == 1
          @clean << v if i.type == "i8" && k.between?(0, 255)
        end

        # Folds an address that is a base plus a constant into the loads and
        # stores that use it: one load from `[base + k + off]` in place of an
        # `iadd` into a register. The `iadd` then emits nothing (`@silent`),
        # and the allocator keeps its base live at each read (`@via`). A
        # chain of such additions folds to its first base with the sum of
        # the constants.
        #
        # An addition folds only when every use is a load or store through it,
        # and every offset fits the immediate. Otherwise it is made as a
        # value and its reads use it. Examples: the record slots where
        # `Zr::Lower::Function` puts a send's arguments, and a struct field
        # that a kernel def reads (an `iadd` of the pointer and the offset).
        #: () -> void
        def plan_addresses
          @derived = {}
          @via = {}
          @silent = @remade | @pinned
          @from_sp = {}
          # A read that an addition does not fold into still uses it as a
          # value. A later addition that folds releases its base, so the
          # outer additions of a chain are decided first.
          folded = {} #: Hash[String, Integer]
          @sums.reverse_each do |v, base, root, k|
            accesses = @accesses.fetch(v)
            if (accesses.size / 2) + folded.fetch(v, 0) == @uses.fetch(v, 0) &&
               accesses.each_slice(2).all? { |off, width| reaches?(root, k + off, width) }
              @derived[v] = [root, k]
              @via[v] = root
              @silent << v
              folded[base] = folded.fetch(base, 0) + 1
            elsif (at = @stack[root]) && frame_reach?(at + k)
              # Read as a value, but it is a slot address plus a constant:
              # one addition from sp, which reads nothing of the chain. The
              # argument vector that `Zr::Lower::Function` gives a send is one.
              # A sum past the reach (a constant that the kernel folds into
              # a slot's address) stays an addition.
              @from_sp[v] = at + k
              folded[base] = folded.fetch(base, 0) + 1
            end
          end
        end

        # Notes the addition `i`, which makes `v`, when it adds a constant:
        # its own base, and the first base of its chain with the sum of the
        # constants. `@accesses` then collects the offset and the width of
        # each load and store through it.
        #: (IR::Inst i, String v) -> void
        def sum_at(i, v)
          base, k = summed(i)
          return unless base && k

          root, j = @chain[base]
          @chain[v] = root ? [root, k += j] : [base, k]
          @sums << [v, base, root || base, k]
          @accesses[v] = []
        end

        # Returns `[base, k]` for an `iadd` of a value and a signed
        # constant, or nil for any other addition.
        #: (IR::Inst i) -> [String, Integer]?
        def summed(i)
          return nil unless type_of(i.results[0]) == "i64"

          a, b = i.args
          a, b = b, a if constant(a, "i64") && !constant(b, "i64")
          k = constant(b, "i64")
          return nil if k.nil? || constant(a, "i64") || !IR.value?(a)

          [a, k >= 1 << 63 ? k - (1 << 64) : k]
        end

        # Whether one load or store of `width` bytes can encode `off` past
        # `root`: from sp when `root` is a slot's address, or else from the
        # register that contains `root`.
        #: (String root, Integer off, Integer width) -> bool
        def reaches?(root, off, width)
          at = @stack[root]
          off += at if at
          immediate?(off, width)
        end

        # The value of `v` at the width of `type`, when `v` is a constant.
        #: (untyped v, String type) -> Integer?
        def constant(v, type)
          k = @const[v]
          k & WIDTH_MASK.fetch(type, 0xFFFF_FFFF_FFFF_FFFF) if k
        end

        # A frame home for each value with no register and no plan, and for
        # each register that a call on a slow path saves. Then a place for
        # each callee-saved register that the frame saves.
        #: () -> void
        def assign_homes
          off = @slots_end
          saved = {} #: Hash[String, bool]
          @saves.each_value { |vs| vs.each { |v| saved[v] = true } }
          place = lambda do |v|
            next if (@reg.key?(v) && !saved.key?(v)) || @silent.include?(v)

            @home[v] = off
            off += 8
          end
          @f.blocks.each do |b|
            b.params.each { |v, _| place.call(v) }
            b.insts.each { |i| i.results.each(&place) }
          end
          place_saves(off, callee_saves(@reg.values.uniq))
        end

        # Every name in a function's instructions is defined in it.
        #: (String? fn) -> IR::Sig
        def sig_of(fn) = @types.sig_of(fn)
        #: (String? sig) -> IR::Sig
        def sig_named(sig) = @types.sig_named(sig)
        #: (String? fn) -> IR::Callee
        def callee_of(fn) = @types.callee_named(fn) #: IR::Callee
        #: (String gv) -> IR::Global
        def global_of(gv) = @types.global_named(gv) #: IR::Global
        #: (String name) -> IR::Block
        def block_named(name) = @types.block_named(name)
      end
    end
  end
end
