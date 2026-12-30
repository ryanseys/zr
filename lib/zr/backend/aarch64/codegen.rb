# frozen_string_literal: true

require_relative "../../backend"
require_relative "registers"
require_relative "assembler"
require_relative "../../ir/function"
require_relative "../../ir/types"
require_relative "../native/moves"
require_relative "../native/planner"
require_relative "../../obj/model"
require_relative "codegen/layout"

module Zr
  module Backend
    module Aarch64
      # Compiles an `IR::Function` to `Obj::Code` of Apple arm64
      # machine code, with a relocation for each symbol that it refers to.
      #
      # A value is in the register that `Regalloc` gives it, or else in an
      # 8-byte frame slot. These are made at each read and have no home: a
      # constant that one instruction makes or that is read once, a slot's
      # address, and a base plus a constant. An instruction loads frame
      # operands into x9..x12, computes in a register, and stores a frame
      # result from a register. A compare that one branch or select reads
      # leaves its result in the flags.
      #
      # The frame is `[x29, x30) [slots) [values) [saved callee registers)`,
      # addressed from sp with unsigned scaled offsets (x17 contains a page
      # base when an offset does not fit). A frame of 496 bytes or less uses
      # one pre-indexed `stp` and one post-indexed `ldp`. A larger frame keeps
      # the x29 pair at its top and uses `sub sp` below it. x29 keeps the
      # frame chain, x18 is never used, and sp stays 16-byte aligned.
      #
      # Encodings come from `Backend::Aarch64`. This class records each
      # relocation at the instruction's offset. `Native::Planner` and
      # `codegen/layout.rb` plan the layout, and `Native::Moves` makes the
      # parallel moves.
      class Codegen
        # @rbs @f: IR::Function
        # @rbs @defined: Set[String] | Native::Spelled | Native::Joined
        # @rbs @far: bool
        # @rbs @allocate: bool
        # @rbs @asm: Assembler
        # @rbs @relocs: Array[Obj::Reloc]
        # @rbs @reg: Hash[String, Registers::Register]
        # @rbs @home: Hash[String, Integer]
        # @rbs @labels: Hash[String, Assembler::Label]
        # @rbs @epilogue: Assembler::Label?
        # The label of the block that comes next.
        # @rbs @next: Assembler::Label?
        # Whether the block is on the common path.
        # @rbs @common: bool
        # @rbs @types: IR::Types
        # @rbs @uses: Hash[String, Integer]
        # @rbs @def_of: Hash[String, IR::Inst]
        # @rbs @enters: bool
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
        # @rbs @clean: Set[String]
        # A compare maps to its reader, and the reader to its condition.
        # The key's role tells the two apart.
        # @rbs @fused: Hash[IR::Inst, untyped]
        # @rbs @bit_tests: Hash[IR::Inst, [String, Integer, Symbol]]
        # @rbs @mask_tests: Hash[IR::Inst, [String, Integer | String]]
        # @rbs @pairs: Hash[IR::Inst, IR::Inst]
        # @rbs @paired: Set[IR::Inst]
        # @rbs @saved_at: Hash[Registers::Register, Integer]
        # @rbs @saves: Hash[IR::Inst, Array[String]]
        # @rbs @frequency: IR::Frequency
        # @rbs @frame: Integer

        include Registers
        include Native::Planner
        include Native::Moves

        # The two registers that `parallel_copy` moves values through. An
        # instruction that needs more uses x11 and x12. x13 to x15 belong to
        # the allocator, in `POOLS.caller_saved`.
        SCRATCH = [X9, X10].freeze #: [Registers::Register, Registers::Register]
        # Maps IR condition codes to arm64 condition codes.
        CONDS = {
          "eq" => :eq, "ne" => :ne, "slt" => :lt, "sle" => :le, "sgt" => :gt, "sge" => :ge,
          "ult" => :lo, "ule" => :ls, "ugt" => :hi, "uge" => :hs
        }.freeze #: Hash[String, Symbol]
        # Float comparisons after fcmp: NaN on either side sets C and V and
        # clears N and Z. Every condition except `ne` then reads as false.
        FCONDS = { "eq" => :eq, "ne" => :ne, "lt" => :mi, "le" => :ls, "gt" => :gt, "ge" => :ge }.freeze #: Hash[String, Symbol]
        # The condition that is true for `b op a` when the IR gives `a op b`.
        SWAPPED = {
          "eq" => "eq", "ne" => "ne", "slt" => "sgt", "sle" => "sge", "sgt" => "slt", "sge" => "sle",
          "ult" => "ugt", "ule" => "uge", "ugt" => "ult", "uge" => "ule"
        }.freeze #: Hash[String, String]
        # The condition that is true only when the other is false. arm64
        # numbers them in pairs, so this is the code with its low bit
        # inverted, written out so that it is easy to read.
        INVERSE = {
          eq: :ne, ne: :eq, lt: :ge, ge: :lt, le: :gt, gt: :le,
          lo: :hs, hs: :lo, ls: :hi, hi: :ls, mi: :pl, pl: :mi, vs: :vc, vc: :vs
        }.freeze #: Hash[Symbol, Symbol]
        # The branch that is taken when the other is not taken.
        OPPOSITE = { cbz: :cbnz, cbnz: :cbz, tbz: :tbnz, tbnz: :tbz }.freeze #: Hash[Symbol, Symbol]
        # The opcodes whose lowering does not change NZCV. A compare's flags
        # stay valid across them until the branch or select that reads the
        # flags. A compare, a select with its own `cmp`, an overflow check and
        # a call all write the flags. A terminator ends the block.
        FLAG_NEUTRAL = Set.new(%i[iconst load store stack_addr symbol_value func_addr ireduce uextend sextend bitcast
                                  fcvt_from_sint fcvt_to_sint_sat gates] +
                               IR::Inst::BINOPS + IR::Inst::BITOPS + IR::Inst::FBINOPS + IR::Inst::FMAS + IR::Inst::FUNOPS).freeze #: Set[IR::op]

        # The mnemonics of the one-operand float instructions.
        FUNOPS = { fneg: :fneg, fabs: :fabs, sqrt: :fsqrt, floor: :frintm,
                   ceil: :frintp, trunc: :frintz, nearest: :frintn }.freeze #: Hash[IR::op, Symbol]
        # The register that `popcnt` counts in: a scratch one.
        COUNTER = D31

        class Refused < Backend::Refused; end

        # The assembler that the compile used. A caller that gave its own
        # assembler reads the listing from it.
        attr_reader :asm #: Assembler

        # `defined`: every symbol that this unit defines. It sets whether a
        # symbol is reached directly or through the GOT. It is a Set, because
        # a unit has thousands of symbols and each function checks it once per
        # symbol. `to_set` on a Set returns the same Set, so it costs nothing.
        # `far`: every conditional branch can reach past the 1 MB range of a
        # conditional branch. Only a function that large pays for it.
        # `allocate: false` keeps every value in its frame home. This is the
        # reference for the allocator: both modes must give the same result,
        # and the tests check it.
        # @rbs function: IR::Function
        # @rbs defined: Array[String] | Set[String] | Native::Spelled | Native::Joined
        # @rbs assembler: singleton(Assembler)
        # @rbs far: bool
        # @rbs allocate: bool
        # @rbs return: void
        def initialize(function, defined: [], assembler: Assembler, far: false, allocate: true)
          @f = function
          @defined = defined.to_set
          @far = far
          @allocate = allocate
          @asm = assembler.new
          @relocs = []
          @reg = {}
          @saves = {}
          @home = {}
          @labels = {}
        end

        #: () -> Obj::Code
        def compile
          split_values(POOLS) if @allocate
          types = assign_types
          survey
          plan_pinned
          plan_addresses
          plan_fusion
          plan_pairs
          give_registers(POOLS, FLOATS, types) if @allocate
          assign_homes
          order = place_blocks(@asm)
          prologue
          order.each_with_index do |b, n|
            @asm.put_label(@labels[b.name])
            @next = @labels[order[n + 1]&.name]
            @common = common?(b)
            b.insts.each { |i| lower(i) }
          end
          Obj::Code.new(@f.name, @asm.to_binary, relocs: @relocs, linkage: :export)
        rescue Assembler::OutOfReach
          # A conditional branch cannot reach its block. Compile the
          # function again, with every such branch in the far form.
          raise if @far

          # The code and plans of this attempt are as large as the function,
          # and nothing reads them again. Release them before the second attempt.
          assembler = @asm.class
          release
          again = self.class.new(@f, defined: @defined, assembler: assembler, far: true)
          bytes = again.compile
          @asm = again.asm
          bytes
        end

        private

        # Replaces the code and plans with empty ones, so that the old ones
        # can be collected.
        #: () -> void
        def release
          @asm = Assembler.new
          @reg = {}
          @saves = {}
          @home = {}
          @labels = {}
          @relocs = []
          @const = {}
          @remade = Set.new
          @silent = Set.new
          @derived = {}
          @via = {}
          @types = IR::Types.new(@f)
          @epilogue = nil
          @pairs = {}
          @paired = Set.new
        end

        # --- frame access -------------------------------------------------

        # Returns `[base, offset]` for `off` from sp, with an offset that fits
        # a scaled immediate of `width` bytes. When it does not fit, x17
        # contains a page base.
        #
        # x17, not a scratch register: an instruction can call this while its
        # scratch registers contain its operands (`parallel_copy` keeps a
        # broken cycle's value in x10 across several stores). A page base in
        # a scratch register would overwrite the value to store. x16 and x17
        # are the linker's veneer registers. They are dead across every call
        # and the backend uses them nowhere else.
        #: (Integer off, Integer width) -> [Registers::Register, Integer]
        def address(off, width)
          return [SP, off] if off % width == 0 && off / width <= 4095

          hi = off & ~0xFFF
          @asm.add X17, SP, hi >> 12, lsl: 12
          [X17, off & 0xFFF]
        end

        # `reg = sp + off`: one `add` for an offset of 12 bits, two for a larger one.
        #: (Registers::Register reg, Integer off) -> void
        def frame_address(reg, off)
          return @asm.add(reg, SP, off) if off <= 4095

          @asm.add reg, SP, off >> 12, lsl: 12
          @asm.add reg, reg, off & 0xFFF unless (off & 0xFFF).zero?
        end

        # An f64 value is in a d register, or as bits in a slot or, when it
        # lives across a call, in a general register. Each move takes any of
        # them.
        #: (String v, Registers::Register reg) -> void
        def load_value(v, reg)
          return @asm.mov(reg, GATES) if @pinned.include?(v)

          home = @reg[v]
          return narrow(reg, home, type_of(v), @clean.include?(v)) if home
          return frame_address(reg, @stack[v]) if @stack.key?(v)
          if @remade.include?(v)
            s = @symbol[v]
            return symbol_address(reg, s[0], s[1]) if s

            return constant_in(reg, @const[v] & WIDTH_MASK[type_of(v)])
          end

          off = @home.fetch(v)
          case type_of(v)
          when "i64", "f64" then @asm.ldr reg, address(off, 8)
          when "i32" then @asm.ldr w(reg), address(off, 4)
          when "i8" then @asm.ldrb w(reg), address(off, 1)
          else raise Refused, "#{@f.name}: a #{type_of(v)} value"
          end
        end

        # `reg = k`. A d register gets its bits through x9.
        #: (Registers::Register reg, Integer k) -> void
        def constant_in(reg, k)
          return materialize(reg, k) unless reg.float?
          return @asm.fmov(reg, XZR) if k.zero?

          materialize(X9, k)
          @asm.fmov reg, X9
        end

        # The register to read an operand from: its register home, or else
        # `scratch` after a load.
        #
        # Only operands use this. A result always goes to a scratch register
        # and is stored from there. Otherwise, an instruction that writes its
        # destination before it reads all sources can overwrite an operand
        # in the same register.
        #
        # An `i8` is read directly only when it is `@clean`. Its home contains
        # the whole word, and a w-register read gives the bits above the
        # byte to a 32-bit operation.
        #: (String v, Registers::Register scratch) -> Registers::Register
        def value_in(v, scratch)
          return GATES if @pinned.include?(v)

          home = @reg[v]
          return home if home && (type_of(v) != "i8" || @clean.include?(v))

          load_value(v, scratch)
          scratch
        end

        # The register for a result: its register home, or else a scratch
        # register to store from.
        #
        # Use this only in an instruction that reads every operand before it
        # writes its destination. An instruction that reads an operand after
        # that (`emit_rem`, `emit_mul_overflow`) finds the operand overwritten.
        #: (String v, Registers::Register scratch) -> Registers::Register
        def result_in(v, scratch) = @reg[v] || scratch

        # A register home contains the whole word, so a narrower value uses
        # its low bits, the same bits that the narrow load gives. A `clean`
        # value has zeros above them (`@clean`).
        #: (Registers::Register reg, Registers::Register home, String type, bool clean) -> void
        def narrow(reg, home, type, clean)
          return if clean && reg.equal?(home)

          case type
          when "i64", "f64" then @asm.mov reg, home unless reg.equal?(home)
          when "i32" then @asm.mov w(reg), w(home)
          when "i8" then clean ? @asm.mov(w(reg), w(home)) : @asm.uxtb(w(reg), w(home))
          else raise Refused, "#{@f.name}: a #{type} value"
          end
        end

        # Store the whole 64-bit register: a 32-bit result has zero above.
        #: (String v, Registers::Register reg) -> void
        def store_value(v, reg)
          home = @reg[v]
          return if home.equal?(reg)
          return @asm.mov(home, reg) if home

          @asm.str reg, address(@home.fetch(v), 8)
        end

        #: (String v, Registers::Register reg) -> void
        def store_param(v, reg)
          home = @reg[v]
          return @asm.mov(home, reg) if home

          off = @home.fetch(v)
          case type_of(v)
          when "i64", "f64" then @asm.str reg, address(off, 8)
          when "i32" then @asm.str w(reg), address(off, 4)
          when "i8" then @asm.strb w(reg), address(off, 1)
          else raise Refused, "#{@f.name}: a #{type_of(v)} parameter"
          end
        end

        #: (Registers::Register x) -> Registers::Register
        def w(x)
          Registers.w(x.to_i)
        end

        #: (untyped x) -> bool
        def register?(x) = x.is_a?(Register)

        #: (String v) -> bool
        def wide?(v)
          type_of(v) == "i64" || type_of(v) == "f64"
        end

        #: (String v) -> bool
        def float?(v)
          type_of(v) == "f64"
        end

        #: (String v, Registers::Register x) -> Registers::Register
        def reg_for(v, x)
          wide?(v) ? x : w(x)
        end

        # --- prologue and epilogue ---------------------------------------

        # One `stp` makes a small frame and also moves sp. A large frame
        # keeps the pair where `stp` puts it, above the whole frame, and
        # moves sp down by the frame size. The `PAIR` bytes at the bottom
        # are then not used.
        #: () -> void
        def prologue
          if small_frame?
            @asm.stp X29, X30, [SP, -@frame], :!
          else
            @asm.stp X29, X30, [SP, -PAIR], :!
          end
          @asm.mov X29, SP
          sub_sp(@frame) unless small_frame?
          saved_registers(:stp, :str)
          entry = @f.blocks.first
          # After eight arguments, the ABI puts arguments on the stack. Every
          # lowering keeps a signature to eight, and the whole runtime (4732
          # functions) has at most eight parameters and eight call arguments.
          # Thus this refuses, in place of a stack argument path that no
          # program uses.
          raise Refused, "#{@f.name}: more than eight parameters" if entry.params.size > IR::REGISTER_ARGS

          ints, floats = entry.params.partition { |_, t| t != "f64" }.map { |list| list.map(&:first) } #: [Array[String], Array[String]]
          va_list_prologue(ints.size, floats.size)
          # The integer parameters arrive in x0.., and a home can be one of
          # those registers, so they move as one parallel copy. The floats
          # move after them, because a float's home can also be an argument
          # register that an integer has not left yet.
          move_registers(ints.map { |v| [place(v), v] }, ints.each_index.map { |n| Registers.x(n) })
          move_registers(floats.map { |v| [place(v), v] }, floats.each_index.map { |n| Registers.d(n) })
        end

        # Fills the C va_list of a variadic function (`IR::Function#va_list`)
        # before the parameters move to their homes, which can overwrite the
        # registers that hold the variadic arguments. sp at entry, above a
        # small frame or above a large frame and the x29 pair over it, is
        # where the caller put the arguments that came on the stack.
        #
        # Kind 1, AAPCS64's va_list: `__stack`, `__gr_top`, `__vr_top`,
        # then `__gr_offs` and `__vr_offs`, the negative offsets from each
        # top of the first variadic argument, past the `ints` and `floats`
        # named ones; x0-x7 and d0-d7 go to the save areas after it.
        #: (Integer ints, Integer floats) -> void
        def va_list_prologue(ints, floats)
          i = @va_list or return

          at = @slot_at[Integer(i.args[0].delete_prefix("ss"))]
          frame_address(X9, small_frame? ? @frame : @frame + PAIR)
          frame_address(X10, at)
          @asm.str X9, [X10, 0]
          return if i.offset.zero?

          (0...8).step(2) { |n| @asm.stp Registers.x(n), Registers.x(n + 1), [X10, 32 + (n * 8)] }
          (0...8).each { |n| @asm.str Registers.d(n), [X10, 96 + (n * 16)] }
          @asm.add X9, X10, 96
          @asm.str X9, [X10, 8]
          @asm.add X9, X10, 224
          @asm.str X9, [X10, 16]
          gr_offs = -(8 - ints) * 8
          vr_offs = -(8 - floats) * 16
          materialize(X9, (gr_offs & 0xFFFF_FFFF) | ((vr_offs & 0xFFFF_FFFF) << 32))
          @asm.str X9, [X10, 24]
        end

        # Two immediates reach 16 MiB less one page. A larger frame is a
        # refusal, with a message that gives the function, not a truncated frame.
        #: (Integer n) -> void
        def sub_sp(n)
          raise Refused, "#{@f.name} needs a frame of #{n} bytes, past the 16 MiB sub sp reaches" if n >= 1 << 24

          @asm.sub SP, SP, n >> 12, lsl: 12 if n >= 4096
          @asm.sub SP, SP, n & 0xFFF if (n & 0xFFF) != 0
        end

        # Moves the saved registers to or from their places, two at a time
        # where the pair form reaches (its offset is seven signed bits in
        # units of 8), and one at a time after that.
        #: (Symbol pair, Symbol single) -> void
        def saved_registers(pair, single)
          @saved_at.each_slice(2) do |first, second|
            next unless first # `each_slice` gives no empty slice.

            r1, off = first
            r2 = second&.first
            if r2 && off <= 504
              @asm.public_send(pair, r1, r2, [SP, off])
            else
              base, at = address(off, 8)
              @asm.public_send(single, r1, [base, at])
              @asm.public_send(single, r2, [base, at + 8]) if r2
            end
          end
        end

        # A return on the common path has its own epilogue. Another one
        # branches to the first epilogue.
        #: (IR::Inst i) -> void
        def emit_return(i)
          load_value(i.args[0], float?(i.args[0]) ? D0 : X0) unless i.args.empty?
          if (shared = @epilogue)
            return @asm.b(shared) unless @common
          else
            @asm.put_label(@epilogue = @asm.make_label("epilogue"))
          end
          epilogue
        end

        #: () -> void
        def epilogue
          saved_registers(:ldp, :ldr)
          if small_frame?
            @asm.ldp X29, X30, [SP], @frame
          else
            @asm.mov SP, X29
            @asm.ldp X29, X30, [SP], PAIR
          end
          @asm.ret
        end

        # --- instructions -------------------------------------------------

        #: (IR::Inst i) -> void
        def lower(i)
          case i.op
          when :iconst
            return if @remade.include?(i.results[0])

            d = result_in(i.results[0], X9)
            constant_in(d, i.args[0])
            store_value(i.results[0], d)
          when :load then emit_load(i)
          when :store
            return if @paired.include?(i)

            emit_store(i)
          when :stack_addr
            return if @remade.include?(i.results[0])

            d = result_in(i.results[0], X9)
            frame_address(d, @slot_at[Integer(i.args[0].delete_prefix("ss"))])
            store_value(i.results[0], d)
          when :symbol_value
            return if @remade.include?(i.results[0])

            emit_symbol(i.results[0], global_of(i.args[0]).symbol, global_of(i.args[0]).colocated)
          when :gates
            return if @pinned.include?(i.results[0])

            d = result_in(i.results[0], X9)
            @asm.mov d, GATES
            store_value(i.results[0], d)
          when :gates_set, :gates_enter then @asm.mov GATES, value_in(i.args[0], X9)
          when :va_list
            # The prologue filled it (`va_list_prologue`).
            d = result_in(i.results[0], X9)
            frame_address(d, @slot_at[Integer(i.args[0].delete_prefix("ss"))])
            store_value(i.results[0], d)
          when :func_addr
            c = callee_of(i.args[0])
            emit_symbol(i.results[0], c.symbol, @defined.include?(c.symbol))
          when :call then saving(i) { emit_call(i) }
          when :call_indirect then saving(i) { emit_call_indirect(i) }
          when :icmp, :fcmp
            # The next branch or select reads the flags, so there is no
            # boolean. A bit test reads the word, so it emits nothing here.
            if (reader = @fused[i])
              @fused[reader] = i.op == :icmp ? emit_compare(i) : emit_fcompare(i)
              return
            end
            return if @silent.include?(i.results[0])

            cond = i.op == :icmp ? emit_compare(i) : emit_fcompare(i)
            d = result_in(i.results[0], X11)
            @asm.cset d, cond
            store_value(i.results[0], d)
          when :iadd, :isub, :imul, :udiv, :sdiv, :band, :bor, :bxor, :ishl, :ushr, :sshr, :rotr
            return if @silent.include?(i.results[0])

            if (at = @from_sp[i.results[0]])
              d = result_in(i.results[0], X11)
              frame_address(d, at)
              store_value(i.results[0], d)
              return
            end
            emit_binop(i)
          when :urem, :srem then emit_rem(i)
          when :ctz, :clz, :bswap then emit_bitop(i)
          when :popcnt then emit_popcnt(i)
          when :ireduce, :uextend, :bitcast
            # A narrower value reads the low bits of its slot. A wider value
            # needs zeros in the high bits, which the narrow load gives.
            d = result_in(i.results[0], X9)
            load_value(i.args[0], d)
            store_value(i.results[0], d)
          when :sextend
            a = value_in(i.args[0], X9)
            d = result_in(i.results[0], X9)
            type_of(i.args[0]) == "i8" ? @asm.sxtb(d, w(a)) : @asm.sxtw(d, w(a))
            store_value(i.results[0], d)
          when :select then emit_select(i)
          when :sadd_overflow, :ssub_overflow then emit_overflow(i)
          when :smul_overflow then emit_mul_overflow(i)
          when :umul_add then emit_umul_add(i)
          # IR::Inst::FBINOPS, written out.
          when :fadd, :fsub, :fmul, :fdiv
            d = double_out(i.results[0])
            @asm.public_send(i.op, d, double_in(i.args[0], D30), double_in(i.args[1], D31))
            store_value(i.results[0], d)
          when :ffma then emit_fma(i)
          # IR::Inst::FUNOPS, written out.
          when :fneg, :fabs, :sqrt, :floor, :ceil, :trunc, :nearest
            d = double_out(i.results[0])
            @asm.public_send(FUNOPS.fetch(i.op), d, double_in(i.args[0], D30))
            store_value(i.results[0], d)
          when :fcvt_from_sint
            a = value_in(i.args[0], X9)
            d = double_out(i.results[0])
            @asm.scvtf d, reg_for(i.args[0], a)
            store_value(i.results[0], d)
          when :fcvt_to_sint_sat
            d = result_in(i.results[0], X11)
            @asm.fcvtzs d, double_in(i.args[0], D30)
            store_value(i.results[0], d)
          when :brif then emit_brif(i)
          when :switch then emit_switch(i)
          when :jump then emit_jump(i)
          when :return then emit_return(i)
          else raise Refused, "#{@f.name}: no lowering for #{i.op}"
          end
        end

        # A branch to one of two blocks. A fused compare puts the result in
        # the flags. A bit test reads the word. Otherwise the branch tests
        # the boolean. The next block needs no branch: control falls into it.
        #: (IR::Inst i) -> void
        def emit_brif(i)
          yes, no = i.targets.map(&:first) #: [String, String]
          turn = turned?(yes, no)
          yes, no = no, yes if turn
          if (x, bit, op = @bit_tests[i])
            reg = value_in(x, X9)
            branch_if(turn ? OPPOSITE.fetch(op) : op, yes, bit < 32 ? w(reg) : reg, bit)
          elsif (cond = @fused[i])
            branch_on(turn ? INVERSE.fetch(cond) : cond, yes)
          else
            branch_if(turn ? :cbz : :cbnz, yes, reg_for(i.args[0], value_in(i.args[0], X9)))
          end
          @asm.b @labels.fetch(no) unless follows?(no)
        end

        # A jump table. The value less the lowest key is the index (a word
        # whose lowest key is 0 is its own index); an index past the table
        # (also a value below the lowest key, which wraps) goes to the
        # default. The table follows the `br`: one word for
        # each index, the distance from the table to its block.
        #
        #   sub  w9, wv, #lo           ; a narrow value: zeros above
        #   cmp  x9, #(hi - lo)
        #   b.hi default
        #   adr  x10, table
        #   ldrsw x9, [x10, x9, lsl #2]
        #   add  x10, x10, x9
        #   br   x10
        #: (IR::Inst i) -> void
        def emit_switch(i)
          v, *keys = i.args
          names = i.targets.map(&:first)
          default = names.fetch(0)
          blocks = names.drop(1)
          to = keys.zip(blocks).to_h
          lo, hi = keys.minmax
          index = reg_for(v, X9)
          from = reg_for(v, value_in(v, X9))
          # A word whose lowest key is 0 is its own index.
          if lo.zero? && index.wide?
            index = from
          else
            offset(index, from, lo, X10)
          end
          span = hi - lo
          if span <= 4095
            @asm.cmp index, span
          else
            materialize(X10, span)
            @asm.cmp index, reg_for(v, X10)
          end
          branch_on(:hi, default)
          table = @asm.make_label("#{@f.name}_table")
          @asm.adr X10, table
          @asm.ldrsw_index X9, X10, Registers.x(index.to_i)
          @asm.add X10, X10, X9
          @asm.br X10
          @asm.put_label(table)
          (lo..hi).each { |k| @asm.table_word(@labels.fetch(to.fetch(k, default)), table) }
        end

        # `index = from - lo`. A narrow value's index is zero above its
        # width, as a 32-bit operation leaves it.
        #: (Registers::Register index, Registers::Register from, Integer lo, Registers::Register scratch) -> void
        def offset(index, from, lo, scratch)
          if lo <= 4095
            @asm.sub index, from, lo
          else
            materialize(scratch, lo)
            @asm.sub index, from, index.wide? ? scratch : w(scratch)
          end
        end

        # `cbz`, `cbnz`, `tbz` or `tbnz` of `operands` to a block. A far
        # branch uses the opposite condition to skip over a `b`. A `b`
        # reaches 128 MB, and a conditional branch reaches 1 MB.
        #: (Symbol op, String target, *untyped operands) -> void
        def branch_if(op, target, *operands)
          return @asm.public_send(op, *operands, @labels.fetch(target)) unless @far

          @asm.public_send(OPPOSITE.fetch(op), *operands, 2)
          @asm.b @labels.fetch(target)
        end

        # `csel` on the flags of a fused compare, or else on its own `cmp`
        # of the boolean. A constant zero operand is the zero register.
        #: (IR::Inst i) -> void
        def emit_select(i)
          c, a, b = i.args
          d = result_in(i.results[0], X12)
          cond = @fused[i]
          unless cond
            @asm.cmp reg_for(c, value_in(c, X9)), 0
            cond = :ne
          end
          if float?(a)
            d = double_out(i.results[0])
            @asm.fcsel d, double_in(a, D30), double_in(b, D31), cond
            return store_value(i.results[0], d)
          end
          @asm.csel reg_for(a, d), value_or_zero(a, X10), value_or_zero(b, X11), cond
          store_value(i.results[0], d)
        end

        # An operand's register, or the zero register when it is the
        # constant zero.
        #: (String v, Registers::Register scratch) -> Registers::Register
        def value_or_zero(v, scratch)
          return reg_for(v, scratch).zr if constant(v, type_of(v)) == 0

          reg_for(v, value_in(v, scratch))
        end

        # `b.cond` to a block, on the flags of a fused compare. A far branch
        # uses the opposite condition to skip over a `b`, as in `branch_if`.
        #: (Symbol cond, String target) -> void
        def branch_on(cond, target)
          return @asm.b(@labels.fetch(target), cond: cond) unless @far

          @asm.b 2, cond: INVERSE.fetch(cond)
          @asm.b @labels.fetch(target)
        end

        #: (IR::Inst i) -> void
        def emit_load(i)
          d = result_in(i.results[0], X10)
          case i.type
          when "i64", "f64" then @asm.ldr d, through(i.args[0], X9, i.offset, 8)
          when "i32" then @asm.ldr w(d), through(i.args[0], X9, i.offset, 4)
          when "i8" then @asm.ldrb w(d), through(i.args[0], X9, i.offset, 1)
          else raise Refused, "#{@f.name}: load.#{i.type}"
          end
          store_value(i.results[0], d)
        end

        # The largest offset that a pair reaches: seven signed bits in units of 8.
        PAIR_REACH = 504

        #: (IR::Inst i) -> void
        def emit_store(i)
          return emit_store_pair(i, @pairs[i]) if @pairs.key?(i)

          v = value_in(i.args[0], X9)
          case type_of(i.args[0])
          when "i64", "f64" then @asm.str v, through(i.args[1], X10, i.offset, 8)
          when "i32" then @asm.str w(v), through(i.args[1], X10, i.offset, 4)
          when "i8" then @asm.strb w(v), through(i.args[1], X10, i.offset, 1)
          end
        end

        # Two stores as one `stp` where the pair form reaches, or else as
        # two `str` through one address.
        #: (IR::Inst first, IR::Inst second) -> void
        def emit_store_pair(first, second)
          a = value_in(first.args[0], X9)
          # When both stores write the same value or number, read it into
          # one register. Most pairs are two nils.
          same = first.args[0] == second.args[0] ||
                 (constant(first.args[0], "i64") && constant(first.args[0], "i64") == constant(second.args[0], "i64"))
          b = same ? a : value_in(second.args[0], X12)
          base, off = through(first.args[1], X10, first.offset, 8)
          if off <= PAIR_REACH && a.float? == b.float?
            @asm.stp a, b, [base, off]
          else
            @asm.str a, [base, off]
            # sp cannot be a base for `reach`: the register-form `add` reads
            # register 31 as xzr. `address` puts the page of sp in x17.
            @asm.str b, base.equal?(SP) ? address(off + 8, 8) : reach(base, off + 8, 8)
          end
        end

        # The memory operand for `off` past the address in `base`. This is sp
        # when `base` is a slot's address and the sum fits. Otherwise it is
        # the address in a register, loaded into `scratch` when it has no
        # register. A folded base (`@derived`) is its root plus a constant. A
        # value made from sp (`@from_sp`) is also read from sp: the direct
        # call loads its arguments this way from a send's argument vector.
        #: (String base, Registers::Register scratch, Integer off, Integer width) -> [Registers::Register, Integer]
        def through(base, scratch, off, width)
          root, k = @derived[base]
          if root
            base = root
            off += k
          end
          at = @stack[base] || @from_sp[base]
          return [SP, at + off] if at && immediate?(at + off, width)

          reach(value_in(base, scratch), off, width)
        end

        # A base and an offset that one load or store can encode: the offset
        # scaled into 12 bits, or else the whole address made in X11 first.
        # The two methods above do not use X11.
        #: (Registers::Register base, Integer off, Integer width) -> [Registers::Register, Integer]
        def reach(base, off, width)
          return [base, off] if immediate?(off, width)

          materialize(X11, off)
          @asm.add X11, base, X11
          [X11, 0]
        end

        # A symbol's address: page plus offset for a symbol that this link
        # defines, or through the GOT for an import.
        #: (String result, String symbol, bool local) -> void
        def emit_symbol(result, symbol, local)
          d = result_in(result, X9)
          symbol_address(d, symbol, local)
          store_value(result, d)
        end

        # `reg = &symbol`: the page and the offset for a symbol of this link,
        # or the GOT word for a symbol of another link.
        #: (Registers::Register reg, String symbol, bool local) -> void
        def symbol_address(reg, symbol, local)
          if local
            reloc(:page21, symbol)
            @asm.adrp reg, 0
            reloc(:pageoff12, symbol)
            @asm.add reg, reg, 0
          else
            reloc(:got_page21, symbol)
            @asm.adrp reg, 0
            reloc(:got_pageoff12, symbol)
            @asm.ldr reg, [reg, 0]
          end
        end

        # The registers that a call on a slow path must not lose go to their
        # frame homes, and come back after its result is in its place.
        #: (IR::Inst i) { () -> void } -> void
        def saving(i)
          values = @saves[i] or return yield
          values.each { |v| @asm.str @reg.fetch(v), address(@home.fetch(v), 8) }
          yield
          values.each { |v| @asm.ldr @reg.fetch(v), address(@home.fetch(v), 8) }
        end

        #: (IR::Inst i) -> void
        def emit_call(i)
          c = callee_of(i.callee)
          sig = sig_of(i.callee)
          raise Refused, "#{@f.name}: a call with more than eight arguments" if i.args.size > IR::REGISTER_ARGS

          load_args(i.args)
          reloc(:branch26, c.symbol)
          @asm.bl 0
          return if i.results.empty?

          store_result(i.results[0], sig.ret)
        end

        # Integer arguments go in x0.. and float arguments in d0.., each in
        # its own order, as the ABI specifies. Each kind moves as one parallel
        # copy, because an argument can be in the register of another one. The
        # floats go first: one can be in a general register.
        #: (Array[String] args) -> void
        def load_args(args)
          floats, ints = args.partition { |v| float?(v) }
          move_registers(floats.each_index.map { |n| [Registers.d(n), nil] }, floats)
          move_registers(ints.each_index.map { |n| [Registers.x(n), nil] }, ints)
        end

        # A 32-bit or narrower result has undefined bits above: clear them.
        # A float result comes back in d0.
        #: (String v, String? ret) -> void
        def store_result(v, ret)
          return store_value(v, D0) if ret == "f64"

          @asm.mov W0, W0 if ret != "i64"
          store_value(v, X0)
        end

        # The pointer goes to x16 before the arguments move. It can be in
        # an argument register, and no argument load uses x16.
        #: (IR::Inst i) -> void
        def emit_call_indirect(i)
          sig = sig_named(i.callee)
          ptr, *args = i.args
          raise Refused, "#{@f.name}: a call with more than eight arguments" if args.size > IR::REGISTER_ARGS

          load_value(ptr, X16)
          load_args(args)
          @asm.blr X16
          return if i.results.empty?

          store_result(i.results[0], sig.ret)
        end

        # `fcmp`, and the condition that reads its flags.
        #: (IR::Inst i) -> Symbol
        def emit_fcompare(i)
          @asm.fcmp double_in(i.args[0], D30), double_in(i.args[1], D31)
          FCONDS.fetch(i.cond)
        end

        # --- doubles ------------------------------------------------------

        # The d register to read an f64 operand from: its own, or else
        # `scratch` after a move or a load.
        #: (String v, Registers::Register scratch) -> Registers::Register
        def double_in(v, scratch)
          home = @reg[v]
          return home if home&.float?

          load_value(v, scratch)
          scratch
        end

        # The d register to make the f64 result `v` in.
        #: (String v) -> Registers::Register
        def double_out(v)
          home = @reg[v]
          home&.float? ? home : D30
        end

        # `d = x * y + z`, rounded once. Of three operands with no d register,
        # one is left when both scratch registers are taken: it goes through
        # the result's register, or else through one that x11 keeps.
        #: (IR::Inst i) -> void
        def emit_fma(i)
          d = double_out(i.results[0])
          homes = i.args.map { |v| @reg[v]&.float? ? @reg[v] : nil }
          free = [D30, D31]
          free << (homes.include?(d) || d.equal?(D30) ? Registers.d(29) : d) if homes.count(nil) > 2
          borrowed = free[2] unless d.equal?(free[2])
          @asm.fmov X11, borrowed if borrowed
          x, y, z = i.args.zip(homes).map do |v, home|
            home || free.shift.tap { |r| load_value(v, r) }
          end #: [Registers::Register, Registers::Register, Registers::Register]
          @asm.fmadd d, x, y, z
          @asm.fmov borrowed, X11 if borrowed
          store_value(i.results[0], d)
        end

        # `cmp`, and the arm64 condition that reads its flags. A 12-bit
        # constant uses the immediate form and no register. The check that
        # `Zr::Lower::Function#checked` makes after every call is `cmp x, #36` (QUNDEF).
        # A constant on the left moves to the right, and the condition swaps.
        #: (IR::Inst i) -> Symbol
        def emit_compare(i)
          if (x, mask = @mask_tests[i])
            mask = reg_for(x, value_in(mask, X10)) unless mask.is_a?(Integer)
            @asm.tst reg_for(x, value_in(x, X9)), mask
            return CONDS.fetch(i.cond)
          end

          a, b = i.args
          cond = i.cond
          type = type_of(a)
          if !constant(b, type) && constant(a, type)
            a, b = b, a
            cond = SWAPPED.fetch(cond)
          end
          left = reg_for(a, value_in(a, X9))
          k = constant(b, type)
          if k && k <= 4095
            @asm.cmp left, k
          else
            @asm.cmp left, reg_for(a, value_in(b, X10))
          end
          CONDS.fetch(cond)
        end

        COMMUTES = %i[iadd band bor bxor].freeze #: Array[IR::op]
        SHIFTS = { ishl: :lsl, ushr: :lsr, sshr: :asr, rotr: :ror }.freeze #: Hash[IR::op, Symbol]
        LOGICAL = { band: :and, bor: :orr, bxor: :eor }.freeze #: Hash[IR::op, Symbol]

        # A binary operation. A constant operand is an immediate when the
        # instruction has an immediate form.
        #: (IR::Inst i) -> void
        def emit_binop(i)
          c = divisor(i)
          return emit_divide_by(i, c) if c

          form = immediate_form(i)
          return emit_immediate(i, form[0], form[1], form[2]) if form

          dest = result_in(i.results[0], X11)
          d, a, b = [dest, value_in(i.args[0], X9), value_in(i.args[1], X10)]
                    .map { |x| reg_for(i.args[0], x) } #: [Registers::Register, Registers::Register, Registers::Register]
          case i.op
          when :iadd then @asm.add d, a, b
          when :isub then @asm.sub d, a, b
          when :imul then @asm.mul d, a, b
          when :udiv then @asm.udiv d, a, b
          when :sdiv then @asm.sdiv d, a, b
          when :band then @asm.and d, a, b
          when :bor then @asm.orr d, a, b
          when :bxor then @asm.eor d, a, b
          when :ishl then @asm.lsl d, a, b
          when :ushr then @asm.lsr d, a, b
          when :sshr then @asm.asr d, a, b
          when :rotr then @asm.ror d, a, b
          end
          store_value(i.results[0], dest)
        end

        # `clz` is one instruction. `ctz` is `rbit` then `clz`. `bswap` is `rev`.
        #: (IR::Inst i) -> void
        def emit_bitop(i)
          dest = result_in(i.results[0], X11)
          d, a = [dest, value_in(i.args[0], X9)].map { |x| reg_for(i.args[0], x) } #: [Registers::Register, Registers::Register]
          case i.op
          when :clz then @asm.clz d, a
          when :bswap then @asm.rev d, a
          when :ctz
            @asm.rbit d, a
            @asm.clz d, d
          end
          store_value(i.results[0], dest)
        end

        # Counts the set bits one byte at a time in a d register: move the
        # word in (`fmov s, w` for an i32, which clears the rest), count each
        # byte (`cnt`), add them into the low byte (`addv`), and read the
        # whole register back.
        #: (IR::Inst i) -> void
        def emit_popcnt(i)
          @asm.fmov COUNTER, reg_for(i.args[0], value_in(i.args[0], X9))
          @asm.cnt COUNTER, COUNTER
          @asm.addv COUNTER, COUNTER
          d = result_in(i.results[0], X11)
          @asm.fmov d, COUNTER
          store_value(i.results[0], d)
        end

        # The immediate form of a binary operation, as [mnemonic, immediate,
        # register operand], or nil when the constant fits no form: `add`/
        # `sub` of 12 bits, a shift by less than the register width, and
        # `and`/`orr`/`eor` of a bitmask immediate.
        #
        # The constant has the width of its type, the same as a load gives.
        # The instruction runs at the width of the register form, so the low
        # bits of the result are the same.
        #: (IR::Inst i) -> [Symbol, Integer, String]?
        def immediate_form(i)
          a, b = i.args
          type = type_of(a)
          return nil if type == "f64"

          a, b = b, a if COMMUTES.include?(i.op) && !constant(b, type) && constant(a, type)
          k = constant(b, type)
          return nil unless k

          bits = wide?(a) ? 64 : 32
          full = (1 << bits) - 1
          form =
            case i.op
            when :iadd, :isub
              negated = -k & full
              if k <= 4095 then [i.op == :iadd ? :add : :sub, k]
              elsif negated <= 4095 then [i.op == :iadd ? :sub : :add, negated]
              end
            when :ishl, :ushr, :sshr, :rotr then [SHIFTS.fetch(i.op), k] if k < bits
            when :band, :bor, :bxor then [LOGICAL.fetch(i.op), k] if Assembler.bitmask(k, bits)
            end
          form && [*form, a] #: [Symbol, Integer, String]?
        end

        #: (IR::Inst i, Symbol mnemonic, Integer immediate, String a) -> void
        def emit_immediate(i, mnemonic, immediate, a)
          dest = result_in(i.results[0], X11)
          @asm.public_send(mnemonic, reg_for(a, dest), reg_for(a, value_in(a, X9)), immediate)
          store_value(i.results[0], dest)
        end

        # `a - (a / b) * b`, the arm64 form of a remainder.
        #: (IR::Inst i) -> void
        def emit_rem(i)
          c = divisor(i)
          return emit_divide_by(i, c) if c

          d, a, b = [X11, value_in(i.args[0], X9), value_in(i.args[1], X10)]
                    .map { |x| reg_for(i.args[0], x) } #: [Registers::Register, Registers::Register, Registers::Register]
          i.op == :urem ? @asm.udiv(d, a, b) : @asm.sdiv(d, a, b)
          @asm.msub d, d, b, a
          store_value(i.results[0], X11)
        end

        #: (IR::Inst i) -> void
        def emit_overflow(i)
          dest = result_in(i.results[0], X11)
          d, a, b = [dest, value_in(i.args[0], X9), value_in(i.args[1], X10)]
                    .map { |x| reg_for(i.args[0], x) } #: [Registers::Register, Registers::Register, Registers::Register]
          i.op == :sadd_overflow ? @asm.adds(d, a, b) : @asm.subs(d, a, b)
          store_value(i.results[0], dest)
          # The branch or select that follows reads the flags.
          if (reader = @fused[i])
            @fused[reader] = :vs
            return
          end
          flag = result_in(i.results[1], X12)
          @asm.cset flag, :vs
          store_value(i.results[1], flag)
        end

        # A division or remainder by the constant `c`, by multiplication
        # (`Native::Division`).
        #: (IR::Inst i, Integer c) -> void
        def emit_divide_by(i, c)
          x = value_in(i.args[0], X9)
          i.op == :udiv || i.op == :urem ? unsigned_quotient(x, c) : signed_quotient(x, c)
          if i.op == :urem || i.op == :srem
            materialize(X10, c)
            @asm.msub X11, X11, X10, x
          end
          store_value(i.results[0], X11)
        end

        # x11 = `x` / `c`.
        #: (Registers::Register x, Integer c) -> void
        def unsigned_quotient(x, c)
          by = Native::Division.unsigned(c)
          materialize(X10, by.magic)
          if by.pre.positive?
            @asm.lsr X11, x, by.pre
            @asm.umulh X11, X11, X10
          else
            @asm.umulh X11, x, X10
          end
          if by.add
            @asm.sub X12, x, X11
            @asm.lsr X12, X12, 1
            @asm.add X11, X12, X11
          end
          @asm.lsr X11, X11, by.post if by.post.positive?
        end

        # x11 = `x` / `c`. A power of two rounds a negative number up with an
        # addition first.
        #: (Registers::Register x, Integer c) -> void
        def signed_quotient(x, c)
          if (c & (c - 1)).zero?
            bits = c.bit_length - 1
            @asm.asr X11, x, 63
            @asm.lsr X11, X11, 64 - bits
            @asm.add X11, x, X11
            @asm.asr X11, X11, bits
            return
          end
          by = Native::Division.signed(c)
          materialize(X10, by.magic)
          @asm.smulh X11, x, X10
          @asm.add X11, X11, x if by.magic >= 1 << 63
          @asm.asr X11, X11, by.post if by.post.positive?
          @asm.lsr X12, x, 63
          @asm.add X11, X11, X12
        end

        # 64-bit only: the high half of the product must be the sign of the low.
        #: (IR::Inst i) -> void
        def emit_mul_overflow(i)
          raise Refused, "#{@f.name}: smul_overflow on #{type_of(i.args[0])}" unless wide?(i.args[0])

          a = value_in(i.args[0], X9)
          b = value_in(i.args[1], X10)
          @asm.mul X11, a, b
          @asm.smulh X12, a, b
          @asm.cmp X12, X11, shift: :asr, amount: 63
          store_value(i.results[0], X11)
          if (reader = @fused[i])
            @fused[reader] = :ne
            return
          end
          @asm.cset X12, :ne
          store_value(i.results[1], X12)
        end

        # The two halves of the product, then each sum with its carry. A
        # factor of 1, for a sum with a carry, needs no product. The last sum
        # goes into the results' registers, which can be those of an operand:
        # nothing reads an operand after it.
        #: (IR::Inst i) -> void
        def emit_umul_add(i)
          x, y, *terms = i.args
          x, y = y, x if constant(x, "i64") == 1
          terms.reject! { |t| constant(t, "i64") == 0 }
          low = value_in(x, X9)
          high = XZR
          unless constant(y, "i64") == 1
            y = value_in(y, X10)
            @asm.umulh X12, low, y
            @asm.mul X11, low, y
            low = X11
            high = X12
          end
          until terms.empty?
            term = value_in(terms.shift, X10)
            sum = terms.empty? ? @reg[i.results[0]] || X11 : X11
            carry = terms.empty? ? @reg[i.results[1]] || X12 : X12
            @asm.adds sum, low, term
            @asm.adc carry, high, XZR
            low = sum
            high = carry
          end
          store_value(i.results[0], low)
          store_value(i.results[1], high)
        end

        # Block arguments as a parallel copy: every destination gets the
        # value that its source had before the jump, in any copy order.
        # There is no limit on the number of arguments on an edge, because
        # the resolver keeps only one value in a `SCRATCH` register at a time.
        #: (IR::Inst i) -> void
        def emit_jump(i)
          name, args = i.targets[0]
          parallel_copy(block_named(name).params.map(&:first), args)
          @asm.b @labels.fetch(name) unless follows?(name)
        end

        # The number of instructions that `materialize` uses for `n`.
        #: (Integer n) -> Integer
        def materialized(n)
          n &= 0xFFFF_FFFF_FFFF_FFFF
          chunks = Array.new(4) { |k| (n >> (16 * k)) & 0xFFFF }
          filler = chunks.count(0xFFFF) > chunks.count(0) ? 0xFFFF : 0
          [chunks.count { |c| c != filler }, 1].max
        end

        # `reg = n`, 16 bits at a time. A negative value starts from its
        # complement, so the high halves need no instruction.
        #: (Registers::Register reg, Integer n) -> void
        def materialize(reg, n)
          n &= 0xFFFF_FFFF_FFFF_FFFF
          chunks = Array.new(4) { |k| (n >> (16 * k)) & 0xFFFF }
          if chunks.count(0xFFFF) > chunks.count(0)
            first = chunks.index { |c| c != 0xFFFF } || 0
            @asm.movn reg, chunks[first] ^ 0xFFFF, lsl: 16 * first
            chunks.each_with_index { |c, k| @asm.movk reg, c, lsl: 16 * k if k != first && c != 0xFFFF }
          else
            first = chunks.index { |c| c != 0 } || 0
            @asm.movz reg, chunks[first], lsl: 16 * first
            chunks.each_with_index { |c, k| @asm.movk reg, c, lsl: 16 * k if k != first && c != 0 }
          end
        end

        #: (Obj::reloc_kind kind, String symbol) -> void
        def reloc(kind, symbol)
          @asm.patch_location { |off| @relocs << Obj::Reloc.new(off, kind, symbol) }
        end
      end
    end
  end
end
