# frozen_string_literal: true

require_relative "../../backend"
require_relative "registers"
require_relative "assembler"
require_relative "../../ir/function"
require_relative "../../ir/types"
require_relative "../native/moves"
require_relative "../native/planner"
require_relative "../../obj/model"

module Zr
  module Backend
    module X86_64
      # Compiles an `IR::Function` to `Obj::Code` of x86-64 machine code
      # for the System V ABI, with a relocation for each symbol that it
      # refers to.
      #
      # A value is in the register that `Regalloc` gives it, or else in an
      # 8-byte frame slot, as on aarch64 (`Native::Planner`). An f64 value
      # is in an xmm register, or as bits in a general one when it lives
      # across a call. rax and rcx, xmm0 and xmm1 hold no value: an
      # instruction computes in the register of its result, and in rax or
      # xmm0 when the result has none. An operand is a
      # register, an immediate or a word of memory: a frame slot, or a load
      # that this instruction alone reads (`plan_loads`). A symbol's address
      # needs no register, because each load, store and `lea` can start from
      # `rip`. A compare that one branch or select reads leaves its result
      # in the flags.
      #
      # The frame is `push` for each callee-saved register, then `sub rsp,
      # frame`, laid out as `[outgoing stack arguments) [slots) [values)`
      # and addressed from rsp. rsp stays 16-byte aligned at each call.
      # There is no frame pointer, so rbp is one more register for values.
      # The gate word is not in a register: a `gates` value is a load of
      # the kernel's static (`zr_static_gates`), which `Machine.gates_set`
      # stores first, so `gates_set` and `gates_enter` emit nothing.
      class Codegen
        # @rbs @f: IR::Function
        # @rbs @defined: Set[String] | Native::Spelled | Native::Joined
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
        # @rbs @saved: Array[Registers::Register]
        # @rbs @memory: Hash[String, IR::Inst]
        # @rbs @outgoing: Integer
        # @rbs @saves: Hash[IR::Inst, Array[String]]
        # @rbs @frequency: IR::Frequency
        # @rbs @frame: Integer

        include Registers
        include Native::Planner
        include Native::Moves

        # The two registers that `Native::Moves` moves values through. rcx is
        # also an argument register: only a copy to a frame slot uses it.
        SCRATCH = [RCX, RAX].freeze #: [Registers::Register, Registers::Register]
        # The kernel's static that holds the gate word.
        GATE_WORD = "zr_static_gates"
        # The kernel's static that is not 0 when the processor has FMA.
        HAS_FMA = "zr_static_fma"
        # A `gates` value is never in a register here (`@pinned` is empty).
        GATES = nil
        # IR conditions as x86 condition codes.
        CONDS = {
          "eq" => :e, "ne" => :ne, "slt" => :l, "sle" => :le, "sgt" => :g, "sge" => :ge,
          "ult" => :b, "ule" => :be, "ugt" => :a, "uge" => :ae
        }.freeze #: Hash[String, Symbol]
        # The condition that is true for `b op a` when the IR gives `a op b`.
        SWAPPED = {
          "eq" => "eq", "ne" => "ne", "slt" => "sgt", "sle" => "sge", "sgt" => "slt", "sge" => "sle",
          "ult" => "ugt", "ule" => "uge", "ugt" => "ult", "uge" => "ule"
        }.freeze #: Hash[String, String]
        # The condition that is true only when the other is false: x86
        # numbers them in pairs that differ in the low bit.
        INVERSE = Assembler::CONDITIONS.to_h do |c, n|
          [c, Assembler::CONDITIONS.key(n ^ 1)]
        end.freeze #: Hash[Symbol, Symbol]
        # The branch of a bit test (`Native::Planner#bit_test`) after `test`,
        # and after `bt`, which puts the bit in CF.
        BIT_BRANCHES = { tbnz: :ne, tbz: :e }.freeze #: Hash[Symbol, Symbol]
        CARRY_BRANCHES = { tbnz: :b, tbz: :ae }.freeze #: Hash[Symbol, Symbol]
        # The opcodes whose lowering here does not change the flags: moves,
        # loads, stores, address forms and conversions. Every ALU operation
        # writes them, and a constant is made with `mov`, never `xor`.
        FLAG_NEUTRAL = Set.new(%i[iconst load store stack_addr symbol_value func_addr ireduce uextend sextend bitcast
                                  gates gates_set gates_enter fcvt_from_sint]).freeze #: Set[IR::op]
        # The instructions that take a load as an operand (`plan_loads`), with
        # the places of their operands in the order to try.
        LOADS_AT = { icmp: [1, 0], iadd: [1, 0], imul: [1, 0], band: [1, 0], bor: [1, 0], bxor: [1, 0], isub: [1],
                     sadd_overflow: [1, 0], smul_overflow: [1, 0], ssub_overflow: [1], brif: [0],
                     uextend: [0], sextend: [0], ireduce: [0], bitcast: [0] }.freeze #: Hash[IR::op, Array[Integer]]
        FBINOPS = { fadd: :addsd, fsub: :subsd, fmul: :mulsd, fdiv: :divsd }.freeze #: Hash[IR::op, Symbol]
        # `roundsd`'s mode for each rounding op.
        ROUNDS = { floor: 9, ceil: 10, trunc: 11, nearest: 8 }.freeze #: Hash[IR::op, Integer]
        # The Value that a QUNDEF check reads, for the stubs.
        QUNDEF = 0x24

        class Refused < Backend::Refused; end

        attr_reader :asm #: Assembler

        # @rbs function: IR::Function
        # @rbs defined: Array[String] | Set[String] | untyped
        # @rbs assembler: singleton(Assembler)
        # @rbs far: bool -- unused: every branch reaches 2 GiB
        # @rbs allocate: bool
        # @rbs return: void
        def initialize(function, defined: [], assembler: Assembler, far: false, allocate: true)
          @f = function
          @defined = defined.to_set
          @allocate = allocate
          @asm = assembler.new
          @relocs = []
          @reg = {}
          @saves = {}
          @home = {}
          @memory = {}
          @labels = {}
          @versioned = X86_64.fused?(function)
        end

        #: () -> Obj::Code
        def compile
          split_values(POOLS) if @allocate
          types = assign_types
          @outgoing = outgoing
          @pinned = Set.new
          @pairs = {}
          @paired = Set.new
          survey
          plan_addresses
          plan_fusion
          plan_loads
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
          Obj::Code.new(@f.name, @asm.to_binary, relocs: @relocs, linkage: :export, align: 16)
        end

        private

        # --- Native::Planner hooks ----------------------------------------

        #: (IR::op op) -> bool
        def flag_neutral?(op) = FLAG_NEUTRAL.include?(op)

        # `test r64, imm32` sign-extends its immediate, and a `test` of the
        # low 32 bits takes any mask of them.
        #: (Integer mask, Integer bits) -> bool
        def logical_immediate?(mask, bits) = bits == 32 || mask <= 0xFFFF_FFFF || !imm32(mask, true).nil?

        # Every constant is one `mov`.
        #: (Integer _n) -> Integer
        def materialized(_n) = 1

        #: (Integer off, Integer _width) -> bool
        def immediate?(off, _width) = off.between?(-(1 << 31), (1 << 31) - 1)

        #: (Integer _off) -> bool
        def slot_address?(_off) = true

        # `lea` takes a signed 32-bit displacement.
        #: (Integer off) -> bool
        def frame_reach?(off) = off.between?(-(1 << 31), (1 << 31) - 1)

        # Each read makes the address of a symbol: it is a `lea`, or a part
        # of a load or store.
        #: () -> bool
        def symbol_register? = false

        # The outgoing area for a call's 7th and 8th integer arguments is
        # below the slots.
        #: () -> Integer
        def frame_base = @outgoing

        #: () -> Integer
        def outgoing
          most = 0
          @f.blocks.each do |b|
            b.insts.each do |i|
              next unless i.args.size > ARGS.size && (i.op == :call || i.op == :call_indirect)

              args = i.op == :call ? i.args : i.args.drop(1)
              most = [most, args.count { |v| !float?(v) } - ARGS.size].max
            end
          end
          8 * most
        end

        # A function that foreign code enters saves every callee-saved
        # register, so the collector's scan of the C frames finds the
        # values that C keeps in them.
        #: (Array[Registers::Register] used) -> Array[Registers::Register]
        def callee_saves(used)
          saved = @enters ? POOLS.callee : used.select { |r| POOLS.callee?(r) }
          saved.sort_by(&:to_i) #: Array[Registers::Register]
        end

        # The pushes and the return address are above the frame, and rsp is
        # aligned below it.
        #: (Integer bytes, Array[Registers::Register] saved) -> void
        def place_saves(bytes, saved)
          @saved = saved
          above = 8 * (saved.size + 1)
          @frame = Bytes.align(bytes + above, 16) - above
        end

        # A load goes into the instruction that reads it, when that is its
        # only reader, in the same block, with no write to memory between
        # them. It then needs no register of its own, and most instructions
        # read the word from memory. The base of the load stays live to the
        # reader (`@via`). An instruction has one such operand at most. A
        # call and a jump take none: their copies can write the base before
        # they read the word.
        #: () -> void
        def plan_loads
          return unless @allocate

          held = {} #: Hash[String, IR::Inst]
          @f.blocks.each do |b|
            held.clear unless held.empty?
            b.insts.each do |i|
              case i.op
              when :load, :gates
                v = i.results[0]
                held[v] = i if @uses[v] == 1 && i.type != "f64" && !@silent.include?(v)
              when :store, :call, :call_indirect, :gates_set, :gates_enter then held.clear
              else fold_load(i, held) unless held.empty?
              end
            end
          end
        end

        # The operands are the ones that the code of `i` reads: a test of
        # bits reads the word, not the `band`.
        #: (IR::Inst i, Hash[String, IR::Inst] held) -> void
        def fold_load(i, held)
          if (x, = @bit_tests[i])
            fold_into(i.args[0], x, held)
          elsif (x, mask = @mask_tests[i])
            band = i.args.find { |a| @via[a] == x } #: String
            fold_into(band, x, held)
            fold_into(mask, mask, held) if mask.is_a?(String) && !@memory.key?(x)
          elsif (places = LOADS_AT[i.op])
            return if i.results[0] && @silent.include?(i.results[0]) && !@fused.key?(i)

            n = places.find { |k| held.key?(i.args[k]) }
            fold_into(i.args[n], i.args[n], held) if n
          end
        end

        # Makes the reader of `v`, which names it `key`, load it.
        #: (untyped key, untyped v, Hash[String, IR::Inst] held) -> void
        def fold_into(key, v, held)
          i = held.delete(v) or return
          @memory[v] = i
          @silent << v
          @via.delete(key)
          @via[key] = @derived.fetch(i.args[0], i.args)[0] if i.op == :load
        end

        #: (untyped x) -> bool
        def register?(x) = x.is_a?(Register)

        #: (String v) -> bool
        def wide?(v) = type_of(v) == "i64" || type_of(v) == "f64"

        #: (String v) -> bool
        def float?(v) = type_of(v) == "f64"

        # The register at the width of `v`: 64 bits, else 32.
        #: (String v, Registers::Register x) -> Registers::Register
        def reg_for(v, x) = wide?(v) ? x : x.w

        # `k` as a signed 32-bit immediate of an operation of the width
        # `wide`, or nil when no immediate form takes it.
        #: (Integer k, bool wide) -> Integer?
        def imm32(k, wide)
          return k if !wide && k.between?(0, 0xFFFF_FFFF)

          k -= 1 << 64 if k >= 1 << 63
          k if k.between?(-(1 << 31), (1 << 31) - 1)
        end

        # --- values ---------------------------------------------------------

        #: (Integer off) -> [Registers::Register, Integer]
        def frame(off) = [RSP, off]

        #: (String v, Registers::Register reg) -> void
        def load_value(v, reg)
          home = @reg[v]
          return narrow(reg, home, type_of(v), @clean.include?(v)) if home
          return @asm.lea(reg, frame(@stack[v])) if @stack.key?(v)
          if @remade.include?(v)
            s = @symbol[v]
            return symbol_address(reg, s[0], s[1]) if s

            return constant_in(reg, @const[v] & WIDTH_MASK[type_of(v)])
          end

          at = memory(v, reg.float? ? RAX : reg)
          case type_of(v)
          when "i64", "f64" then @asm.ld(reg, at)
          when "i32" then @asm.ld(reg.w, at)
          when "i8" then @asm.ld(reg.b, at)
          else raise Refused, "#{@f.name}: a #{type_of(v)} value"
          end
        end

        # `reg = k`. An xmm register gets its bits through rax.
        #: (Registers::Register reg, Integer k) -> void
        def constant_in(reg, k)
          return @asm.mov_imm(reg, k) unless reg.float?
          return @asm.xorps(reg, reg) if k.zero?

          @asm.mov_imm(RAX, k)
          @asm.movq(reg, RAX)
        end

        # The memory of a value with no register: its frame home, or the word
        # that its load reads. `scratch` holds the base of that load when the
        # base has no register.
        #: (String v, Registers::Register scratch) -> untyped
        def memory(v, scratch)
          i = @memory[v] or return frame(@home.fetch(v))
          return Assembler::Rip.new(@relocs, GATE_WORD, 0) if i.op == :gates

          through(i.args[0], scratch, i.offset)
        end

        # Whether `v` is in memory: it has no register, and nothing makes it
        # at its reads.
        #: (String v) -> bool
        def in_memory?(v) = @memory.key?(v) || (!@reg.key?(v) && @home.key?(v))

        # The register to read an operand from: its register home, or else
        # `scratch` after a load. An `i8` is read directly only when it is
        # `@clean`.
        #: (String v, Registers::Register scratch) -> Registers::Register
        def value_in(v, scratch)
          home = @reg[v]
          return home if home && (type_of(v) != "i8" || @clean.include?(v))

          load_value(v, scratch)
          scratch
        end

        # The xmm register to read an f64 operand from: its own, or else
        # `scratch` after a move or a load.
        #: (String v, Registers::Register scratch) -> Registers::Register
        def float_in(v, scratch)
          home = @reg[v]
          return home if home&.float?

          load_value(v, scratch)
          scratch
        end

        # The xmm register to make the f64 result `v` in.
        #: (String v) -> Registers::Register
        def float_out(v)
          home = @reg[v]
          home&.float? ? home : XMM0
        end

        # What an instruction can read `v` from: an immediate (an Integer),
        # memory, or a register of the width of `v`. `scratch` is for a value
        # that none of these holds yet.
        #: (String v, Registers::Register scratch) -> untyped
        def operand(v, scratch)
          type = type_of(v)
          k = constant(v, type)
          if k && type != "f64" && (n = imm32(k, type == "i64"))
            return n
          end
          return memory(v, scratch) if type != "i8" && in_memory?(v)

          reg_for(v, value_in(v, scratch))
        end

        # Whether `operand` is a word of memory.
        #: (untyped operand) -> bool
        def memory?(operand) = !operand.is_a?(Register) && !operand.is_a?(Integer)

        # Whether reading `operand` needs the register `reg`.
        #: (untyped operand, Registers::Register reg) -> bool
        def reads?(operand, reg)
          case operand
          when Integer, Assembler::Rip then false
          when Register then operand.to_i == reg.to_i
          else operand[0].equal?(reg)
          end
        end

        #: (String v, Registers::Register scratch) -> Registers::Register
        def result_in(v, scratch) = @reg[v] || scratch

        #: (Registers::Register reg, Registers::Register home, String type, bool clean) -> void
        def narrow(reg, home, type, clean)
          return if clean && reg.equal?(home)

          case type
          when "i64", "f64" then @asm.mov(reg, home)
          when "i32" then @asm.mov(reg.w, home.w)
          when "i8" then clean ? @asm.mov(reg.w, home.w) : @asm.movzx8(reg.w, home.b)
          else raise Refused, "#{@f.name}: a #{type} value"
          end
        end

        #: (String v, Registers::Register reg) -> void
        def store_value(v, reg)
          home = @reg[v]
          return if home.equal?(reg)
          return @asm.mov(home, reg) if home

          @asm.store(frame(@home.fetch(v)), reg)
        end

        #: (String v, Registers::Register reg) -> void
        def store_param(v, reg)
          home = @reg[v]
          return @asm.mov(home, reg) if home

          off = @home.fetch(v)
          case type_of(v)
          when "i64", "f64" then @asm.store(frame(off), reg)
          when "i32" then @asm.store(frame(off), reg.w)
          when "i8" then @asm.store(frame(off), reg.b)
          else raise Refused, "#{@f.name}: a #{type_of(v)} parameter"
          end
        end

        # --- prologue and epilogue ---------------------------------------

        #: () -> void
        def prologue
          choose_version if @versioned
          @saved.each { |r| @asm.push r }
          @asm.sub RSP, @frame if @frame.positive?
          entry = @f.blocks.first
          raise Refused, "#{@f.name}: more than eight parameters" if entry.params.size > IR::REGISTER_ARGS

          ints, floats = entry.params.partition { |_, t| t != "f64" }.map { |list| list.map(&:first) } #: [Array[String], Array[String]]
          va_list_prologue(ints.size, floats.size)
          held = ints.first(ARGS.size)
          move_registers(held.map { |v| [place(v), v] }, ARGS.first(held.size))
          ints.drop(ARGS.size).each_with_index do |v, n|
            @asm.ld(RAX, arrival(n))
            store_param(v, RAX)
          end
          move_registers(floats.map { |v| [place(v), v] }, XMM.first(floats.size))
        end

        # A function with an `ffma` goes on in its other version
        # (`X86_64.software`) on a processor with no such instruction. All
        # arguments are still where the caller put them.
        #: () -> void
        def choose_version
          here = @asm.make_label("here")
          @asm.cmp_mem Assembler::Rip.new(@relocs, HAS_FMA, 0), 0, 8
          @asm.j :ne, here
          @asm.jmp_rel { |at| reloc(at, :plt32, X86_64.software(@f.name)) }
          @asm.put_label here
        end

        # Where the integer argument `n` past the sixth comes in: above the
        # frame, the saved registers and the return address.
        #: (Integer n) -> [Registers::Register, Integer]
        def arrival(n) = [RSP, @frame + (8 * (@saved.size + 1 + n))]

        # Fills a System V va_list (kind 2) before the parameters move: its
        # 24 bytes, then the register save area of rdi..r9 and xmm0..xmm7.
        # `gp_offset` and `fp_offset` skip the named parameters, and the
        # stack arguments start past the named ones that came on the stack.
        #: (Integer ints, Integer floats) -> void
        def va_list_prologue(ints, floats)
          i = @va_list or return

          at = @slot_at[Integer(i.args[0].delete_prefix("ss"))]
          @asm.lea R10, frame(at)
          ARGS.each_with_index { |r, n| @asm.store([R10, 24 + (8 * n)], r) }
          XMM.first(8).each_with_index { |x, n| @asm.movsd_store([R10, 72 + (16 * n)], x) }
          @asm.lea R11, arrival([ints - ARGS.size, 0].max)
          @asm.store([R10, 8], R11)
          @asm.lea R11, [R10, 24]
          @asm.store([R10, 16], R11)
          @asm.mov_imm(R11, ([ints, ARGS.size].min * 8) | ((48 + (16 * [floats, 8].min)) << 32))
          @asm.store([R10, 0], R11)
        end

        # A return has its own epilogue when it is on the common path, or when
        # that is as short as a jump. Another one jumps to the first epilogue.
        #: (IR::Inst i) -> void
        def emit_return(i)
          load_value(i.args[0], float?(i.args[0]) ? XMM0 : RAX) unless i.args.empty?
          if (shared = @epilogue)
            return @asm.jmp(shared) unless @common || @saved.size <= 2
          else
            @asm.put_label(@epilogue = @asm.make_label("epilogue"))
          end
          epilogue
        end

        #: () -> void
        def epilogue
          @asm.add RSP, @frame if @frame.positive?
          @saved.reverse_each { |r| @asm.pop r }
          @asm.ret
        end

        # --- instructions -------------------------------------------------

        #: (IR::Inst i) -> void
        def lower(i)
          case i.op
          when :iconst
            return if @remade.include?(i.results[0])

            d = result_in(i.results[0], RAX)
            constant_in(d, i.args[0])
            store_value(i.results[0], d)
          when :load then emit_load(i)
          when :store then emit_store(i)
          when :stack_addr, :va_list
            return if @remade.include?(i.results[0])

            d = result_in(i.results[0], RAX)
            @asm.lea(d, frame(@slot_at[Integer(i.args[0].delete_prefix("ss"))]))
            store_value(i.results[0], d)
          when :symbol_value
            return if @remade.include?(i.results[0])

            emit_symbol(i.results[0], global_of(i.args[0]).symbol, global_of(i.args[0]).colocated)
          when :gates
            return if @memory.key?(i.results[0])

            d = result_in(i.results[0], RAX)
            @asm.ld(d, Assembler::Rip.new(@relocs, GATE_WORD, 0))
            store_value(i.results[0], d)
          when :gates_set, :gates_enter then nil
          when :func_addr
            c = callee_of(i.args[0])
            emit_symbol(i.results[0], c.symbol, @defined.include?(c.symbol))
          when :call then saving(i) { emit_call(i) }
          when :call_indirect then saving(i) { emit_call_indirect(i) }
          when :icmp, :fcmp
            if (reader = @fused[i])
              @fused[reader] = i.op == :icmp ? emit_compare(i) : emit_fcompare(i)
              return
            end
            return if @silent.include?(i.results[0])

            cond = i.op == :icmp ? emit_compare(i) : emit_fcompare(i)
            d = result_in(i.results[0], RAX)
            @asm.set(cond, d)
            @asm.movzx8(d.w, d.b)
            store_value(i.results[0], d)
          when :iadd, :isub, :imul, :band, :bor, :bxor, :ishl, :ushr, :sshr, :rotr
            return if @silent.include?(i.results[0])

            if (at = @from_sp[i.results[0]])
              d = result_in(i.results[0], RAX)
              @asm.lea(d, frame(at))
              store_value(i.results[0], d)
              return
            end
            emit_binop(i)
          when :udiv, :sdiv, :urem, :srem then emit_divide(i)
          when :ctz, :clz, :popcnt, :bswap then emit_bitop(i)
          when :ireduce, :uextend, :bitcast
            d = result_in(i.results[0], RAX)
            load_value(i.args[0], d)
            store_value(i.results[0], d)
          when :sextend
            a = value_in(i.args[0], RAX)
            d = result_in(i.results[0], RAX)
            type_of(i.args[0]) == "i8" ? @asm.movsx8(d, a.b) : @asm.movsxd(d, a.w)
            store_value(i.results[0], d)
          when :select then emit_select(i)
          when :sadd_overflow, :ssub_overflow, :smul_overflow then emit_overflow(i)
          when :umul_add then emit_umul_add(i)
          when :fadd, :fsub, :fmul, :fdiv
            emit_float(i)
          when :ffma then emit_fma(i)
          when :fneg, :fabs
            d = float_out(i.results[0])
            load_value(i.args[0], d)
            @asm.sign_mask(XMM1, i.op == :fneg)
            i.op == :fneg ? @asm.xorps(d, XMM1) : @asm.andps(d, XMM1)
            store_value(i.results[0], d)
          when :sqrt, :floor, :ceil, :trunc, :nearest
            # These and the conversion keep the high half of `d`, so they
            # wait for what made it: the operand, or a zero.
            d = float_out(i.results[0])
            load_value(i.args[0], d)
            i.op == :sqrt ? @asm.sqrtsd(d, d) : @asm.roundsd(d, d, ROUNDS.fetch(i.op))
            store_value(i.results[0], d)
          when :fcvt_from_sint
            x = reg_for(i.args[0], value_in(i.args[0], RAX))
            d = float_out(i.results[0])
            @asm.xorps d, d
            @asm.cvtsi2sd d, x
            store_value(i.results[0], d)
          when :fcvt_to_sint_sat then emit_to_sint(i)
          when :brif then emit_brif(i)
          when :switch then emit_switch(i)
          when :jump then emit_jump(i)
          when :return then emit_return(i)
          else raise Refused, "#{@f.name}: no lowering for #{i.op}"
          end
        end

        # `d = a; d op= b`, where `d` is the result's register.
        #: (IR::Inst i) -> void
        def emit_float(i)
          a, b = i.args
          d = float_out(i.results[0])
          a, b = b, a if @reg[b].equal?(d) && (i.op == :fadd || i.op == :fmul)
          y = float_in(b, XMM1)
          d = XMM0 if y.equal?(d) && !@reg[a].equal?(d)
          load_value(a, d)
          @asm.public_send(FBINOPS.fetch(i.op), d, y)
          store_value(i.results[0], d)
        end

        # `d = x * y + z`, rounded once: the instruction writes over `z` or
        # over a factor, so the form depends on what the register of the
        # result holds already.
        #: (IR::Inst i) -> void
        def emit_fma(i)
          x, y, z = i.args
          d = float_out(i.results[0])
          x, y = y, x if @reg[y].equal?(d)
          if @reg[z].equal?(d) && !@reg[x].equal?(d)
            @asm.vfmadd231sd d, float_in(x, XMM1), float_in(y, XMM0)
          elsif @reg[x].equal?(d) || !d.equal?(XMM0) || @reg[z]&.float? || @reg[y]&.float?
            second = float_in(y, @reg[z]&.float? || !d.equal?(XMM0) ? XMM1 : XMM0)
            third = float_in(z, d.equal?(XMM0) ? XMM1 : XMM0)
            load_value(x, d)
            @asm.vfmadd213sd d, second, third
          else
            # Both scratch registers are taken: `z` goes below the stack,
            # where a signal handler does not write.
            load_value(z, XMM0)
            @asm.movsd_store [RSP, -8], XMM0
            load_value(x, XMM0)
            load_value(y, XMM1)
            @asm.vfmadd213sd_below
          end
          store_value(i.results[0], d)
        end

        # A branch to one of two blocks: on a bit test, on the flags of a
        # fused compare, or on the boolean. The next block needs no branch.
        #: (IR::Inst i) -> void
        def emit_brif(i)
          yes, no = i.targets.map(&:first) #: [String, String]
          if (x, bit, op = @bit_tests[i])
            cond = emit_bit_test(x, bit, op)
          elsif (fused = @fused[i])
            cond = fused
          else
            cond = truth(i.args[0])
          end
          yes, no, cond = no, yes, INVERSE.fetch(cond) if turned?(yes, no)
          @asm.j cond, @labels.fetch(yes)
          @asm.jmp @labels.fetch(no) unless follows?(no)
        end

        # Tests the boolean or word `c`, for the condition `ne`.
        #: (String c) -> Symbol
        def truth(c)
          type = type_of(c)
          if in_memory?(c)
            @asm.cmp_mem(memory(c, RAX), 0, BITS.fetch(type))
          else
            r = @reg[c] || RAX
            load_value(c, r) unless @reg.key?(c)
            r = type == "i8" ? r.b : reg_for(c, r)
            @asm.tst r, r
          end
          :ne
        end

        BITS = { "i8" => 8, "i32" => 32, "i64" => 64, "f64" => 64 }.freeze #: Hash[String, Integer]

        # Tests bit `bit` of `x` for the branch `op` of `@bit_tests`.
        #: (String x, Integer bit, Symbol op) -> Symbol
        def emit_bit_test(x, bit, op)
          if bit < 32 || in_memory?(x)
            emit_test(x, 1 << bit)
            return BIT_BRANCHES.fetch(op)
          end
          @asm.bt value_in(x, RAX), bit
          CARRY_BRANCHES.fetch(op)
        end

        # `test` of `x` and the constant `mask`, for `e` or `ne`, in the
        # shortest form: a byte when one byte contains the mask, else its
        # low half.
        #: (String x, Integer mask) -> void
        def emit_test(x, mask)
          if in_memory?(x)
            at = memory(x, RAX)
            byte = ((mask & -mask).bit_length - 1) / 8
            part = mask >> (8 * byte)
            if part < 256
              @asm.tst_mem(past(at, byte), part, 8)
            elsif mask <= 0xFFFF_FFFF
              @asm.tst_mem(at, mask, 32)
            else
              @asm.tst_mem(at, wide_mask(mask), 64)
            end
            return
          end
          r = @reg[x] || RAX
          load_value(x, r) unless @reg.key?(x)
          if mask < 256
            @asm.tst r.b, mask
          elsif mask <= 0xFFFF_FFFF
            @asm.tst r.w, mask
          else
            @asm.tst r, wide_mask(mask)
          end
        end

        #: (Integer mask) -> Integer
        def wide_mask(mask) = imm32(mask, true) || raise(Refused, "#{@f.name}: a mask past 32 bits")

        # The memory `n` bytes past `at`.
        #: (untyped at, Integer n) -> untyped
        def past(at, n)
          return at if n.zero?
          return Assembler::Rip.new(@relocs, at.symbol, at.offset + n) if at.is_a?(Assembler::Rip)

          base, disp, *index = at
          [base, disp + n, *index]
        end

        # A jump table of 32-bit distances from the table to each block,
        # after a check that sends an index past the table to the default.
        #: (IR::Inst i) -> void
        def emit_switch(i)
          v, *keys = i.args
          names = i.targets.map(&:first)
          default = names.fetch(0)
          to = keys.zip(names.drop(1)).to_h
          lo, hi = keys.minmax
          wide = wide?(v)
          index = reg_for(v, RAX)
          load_value(v, RAX)
          offset_by(index, -lo, wide) unless lo.zero?
          span = hi - lo
          if (k = imm32(span, wide))
            @asm.cmp index, k
          else
            @asm.mov_imm RCX, span
            @asm.cmp index, reg_for(v, RCX)
          end
          @asm.j :a, @labels.fetch(default)
          table = @asm.make_label("#{@f.name}_table")
          @asm.lea_label RCX, table
          @asm.movsxd_load RAX, [RCX, 0, RAX, 4]
          @asm.add RAX, RCX
          @asm.jmp_reg RAX
          @asm.put_label(table)
          (lo..hi).each { |n| @asm.table_word(@labels.fetch(to.fetch(n, default)), table) }
        end

        # `reg += k`, through rcx when `k` takes no immediate.
        #: (Registers::Register reg, Integer k, bool wide) -> void
        def offset_by(reg, k, wide)
          k &= wide ? WIDTH_MASK["i64"] : WIDTH_MASK["i32"]
          if (n = imm32(k, wide))
            @asm.add reg, n
          else
            @asm.mov_imm RCX, k
            @asm.add reg, wide ? RCX : RCX.w
          end
        end

        # `cmov` on the flags of a fused compare, or on its own `test` of
        # the boolean. The moves between the test and the `cmov` keep the
        # flags.
        #: (IR::Inst i) -> void
        def emit_select(i)
          c, a, b = i.args
          cond = @fused[i] || truth(c)
          return select_float(i, cond) if float?(a)

          d = result_in(i.results[0], RAX)
          if @reg[a].equal?(d) && !@reg[b].equal?(d)
            # The result is in place already: move the other arm over it.
            a, b = b, a
            cond = INVERSE.fetch(cond)
          end
          x = operand(a, RCX)
          if x.is_a?(Integer)
            load_value(a, RCX)
            x = reg_for(a, RCX)
          end
          d = RAX if reads?(x, d) && !@reg[b].equal?(d)
          load_value(b, d) unless @reg[b].equal?(d)
          @asm.cmov cond, reg_for(a, d), x
          store_value(i.results[0], d)
        end

        # No `cmov` writes an xmm register, so a jump goes over a move.
        # Nothing before the jump changes the flags.
        #: (IR::Inst i, Symbol cond) -> void
        def select_float(i, cond)
          _, a, b = i.args
          d = float_out(i.results[0])
          a, b, cond = b, a, INVERSE.fetch(cond) if @reg[a].equal?(d)
          x = float_in(a, XMM1)
          d = XMM0 if x.equal?(d)
          load_value(b, d)
          done = @asm.make_label("done")
          @asm.j INVERSE.fetch(cond), done
          @asm.mov d, x
          @asm.put_label(done)
          store_value(i.results[0], d)
        end

        #: (IR::Inst i) -> void
        def emit_load(i)
          return if @memory.key?(i.results[0])

          d = result_in(i.results[0], RAX)
          at = through(i.args[0], RCX, i.offset)
          case i.type
          when "i64", "f64" then @asm.ld(d, at)
          when "i32" then @asm.ld(d.w, at)
          when "i8" then @asm.ld(d.b, at)
          else raise Refused, "#{@f.name}: load.#{i.type}"
          end
          store_value(i.results[0], d)
        end

        #: (IR::Inst i) -> void
        def emit_store(i)
          type = type_of(i.args[0])
          at = through(i.args[1], RCX, i.offset)
          k = constant(i.args[0], type)
          if k && (n = type == "i64" || type == "f64" ? imm32(k, true) : k)
            return @asm.store_imm(at, n, BITS.fetch(type))
          end

          v = value_in(i.args[0], RAX)
          case type
          when "i64", "f64" then @asm.store(at, v)
          when "i32" then @asm.store(at, v.w)
          when "i8" then @asm.store(at, v.b)
          end
        end

        # The memory operand for `off` past the address in `base`: rsp when
        # `base` is a slot's address, a folded base's root plus its
        # constant (`@derived`), a symbol of this link from rip, or the
        # address in a register.
        #: (String base, Registers::Register scratch, Integer off) -> untyped
        def through(base, scratch, off)
          root, k = @derived[base]
          if root
            base = root
            off += k
          end
          raise Refused, "#{@f.name}: an offset of #{off}" unless immediate?(off, 8)

          at = @stack[base] || @from_sp[base]
          return [RSP, at + off] if at

          symbol, local = @symbol[base]
          return Assembler::Rip.new(@relocs, symbol, off) if symbol && local

          [value_in(base, scratch), off]
        end

        # A symbol's address: rip-relative for a symbol of this link, or
        # from the GOT for an import.
        #: (String result, String symbol, bool local) -> void
        def emit_symbol(result, symbol, local)
          d = result_in(result, RAX)
          symbol_address(d, symbol, local)
          store_value(result, d)
        end

        #: (Registers::Register reg, String symbol, bool local) -> void
        def symbol_address(reg, symbol, local)
          if local
            @asm.lea_rip(reg) { |at| reloc(at, :pc32, symbol) }
          else
            @asm.load_rip(reg) { |at| reloc(at, :gotpcrel, symbol) }
          end
        end

        # The registers that a call on a slow path must not lose go to their
        # frame homes, and come back after its result is in its place.
        #: (IR::Inst i) { () -> void } -> void
        def saving(i)
          values = @saves[i] or return yield
          values.each { |v| @asm.store(frame(@home.fetch(v)), @reg.fetch(v)) }
          yield
          values.each { |v| @asm.ld(@reg.fetch(v), frame(@home.fetch(v))) }
        end

        #: (IR::Inst i) -> void
        def emit_call(i)
          c = callee_of(i.callee)
          sig = sig_of(i.callee)
          raise Refused, "#{@f.name}: a call with more than eight arguments" if i.args.size > IR::REGISTER_ARGS

          floats = load_args(i.args)
          count_floats(floats) unless @defined.include?(c.symbol)
          @asm.call_rel { |at| reloc(at, :plt32, c.symbol) }
          store_result(i.results[0], sig.ret) unless i.results.empty?
        end

        # The pointer stays in its register when no argument goes there, or
        # else it goes to r11 with the arguments.
        #: (IR::Inst i) -> void
        def emit_call_indirect(i)
          sig = sig_named(i.callee)
          ptr, *args = i.args
          raise Refused, "#{@f.name}: a call with more than eight arguments" if args.size > IR::REGISTER_ARGS

          at = @reg[ptr]
          at = nil if at && ARGS.first(args.size).include?(at)
          floats = load_args(args, at ? nil : ptr)
          count_floats(floats)
          @asm.call_reg at || R11
          store_result(i.results[0], sig.ret) unless i.results.empty?
        end

        # A variadic C function reads in al how many vector registers carry
        # arguments.
        #: (Integer floats) -> void
        def count_floats(floats) = floats.zero? ? @asm.xor(RAX.w, RAX.w) : @asm.mov_imm(RAX.w, floats)

        # The 7th and 8th integer arguments go to the outgoing area, the
        # floats to xmm0.., then the first six integers move as one
        # parallel copy, with the pointer `ptr` of the call when it needs
        # r11. Returns the number of float arguments.
        #: (Array[String] args, ?String? ptr) -> Integer
        def load_args(args, ptr = nil)
          floats, ints = args.partition { |v| float?(v) }
          ints.drop(ARGS.size).each_with_index { |v, n| @asm.store(frame(8 * n), value_in(v, RAX)) }
          move_registers(XMM.first(floats.size).map { |x| [x, nil] }, floats)
          held = ints.first(ARGS.size)
          to = ARGS.first(held.size).map { |r| [r, nil] } #: Array[[Registers::Register, String?]]
          if ptr
            to << [R11, nil]
            held << ptr
          end
          move_registers(to, held)
          floats.size
        end

        # A narrower result has undefined bits above: clear them. A float
        # comes back in xmm0.
        #: (String v, String? ret) -> void
        def store_result(v, ret)
          return store_value(v, XMM0) if ret == "f64"

          @asm.mov RAX.w, RAX.w if ret != "i64"
          store_value(v, RAX)
        end

        # `cmp`, or `test` for a mask test or a compare with zero, and the
        # condition that reads its flags. A constant on the left moves to the
        # right, and one of the operands can be in memory.
        #: (IR::Inst i) -> Symbol
        def emit_compare(i)
          if (x, mask = @mask_tests[i])
            mask.is_a?(Integer) ? emit_test(x, mask) : test_words(x, mask)
            return CONDS.fetch(i.cond)
          end

          a, b = i.args
          cond = i.cond #: String
          type = type_of(a)
          if !constant(b, type) && constant(a, type)
            a, b = b, a
            cond = SWAPPED.fetch(cond)
          end
          y = operand(b, RCX)
          if type == "i8" && y.is_a?(Integer) && @memory.key?(a) && !cond.start_with?("s")
            @asm.cmp_mem(memory(a, RAX), y, 8)
            return CONDS.fetch(cond)
          end
          x = operand(a, RAX)
          if x.is_a?(Integer) || (memory?(x) && memory?(y))
            load_value(a, RAX)
            x = reg_for(a, RAX)
          end
          if !x.is_a?(Register) then @asm.cmp_mem(x, y, BITS.fetch(type))
          elsif y == 0 then @asm.tst x, x
          else @asm.cmp x, y
          end
          CONDS.fetch(cond)
        end

        # `test` of two words, one of which can be in memory.
        #: (String a, String b) -> void
        def test_words(a, b)
          a, b = b, a if in_memory?(b) && !in_memory?(a)
          y = reg_for(b, value_in(b, RCX))
          x = operand(a, RAX)
          if x.is_a?(Register) then @asm.tst x, y
          elsif x.is_a?(Integer) then @asm.tst y, x
          else @asm.tst_mem x, y
          end
        end

        # `ucomisd` sets ZF, PF and CF for an unordered pair. `above` and
        # `above or equal` are false then, so `<` and `<=` compare the
        # other way round. Equality needs ZF and not PF: it makes a byte
        # and tests it, so the reader takes `ne`.
        #: (IR::Inst i) -> Symbol
        def emit_fcompare(i)
          x = float_in(i.args[0], XMM0)
          y = float_in(i.args[1], XMM1)
          case i.cond
          when "gt", "ge"
            @asm.ucomisd x, y
            i.cond == "gt" ? :a : :ae
          when "lt", "le"
            @asm.ucomisd y, x
            i.cond == "lt" ? :a : :ae
          else
            @asm.ucomisd x, y
            if i.cond == "eq"
              @asm.set :e, RAX
              @asm.set :np, RCX
              @asm.and RAX.b, RCX.b
            else
              @asm.set :ne, RAX
              @asm.set :p, RCX
              @asm.or RAX.b, RCX.b
            end
            :ne
          end
        end

        COMMUTES = %i[iadd imul band bor bxor].freeze #: Array[IR::op]
        ALU = { iadd: :add, isub: :sub, band: :and, bor: :or, bxor: :xor }.freeze #: Hash[IR::op, Symbol]
        SHIFTS = { ishl: :shl, ushr: :shr, sshr: :sar, rotr: :ror }.freeze #: Hash[IR::op, Symbol]

        # `d = a; d op= b`, where `d` is the result's register, and `b` is a
        # register, an immediate or memory. A sum whose operands stay is one
        # `lea`. When `b` needs `d`, a commutative operation starts from `b`
        # and any other one computes in rax. A shift by a register reads its
        # amount in cl.
        #: (IR::Inst i) -> void
        def emit_binop(i)
          a, b = i.args
          type = type_of(a)
          a, b = b, a if COMMUTES.include?(i.op) && !constant(b, type) && constant(a, type)
          return emit_shift(i, a, b) if SHIFTS.key?(i.op)

          v = i.results[0]
          d = result_in(v, RAX)
          y = operand(b, RCX)
          if (i.op == :iadd || i.op == :isub) && (at = sum_address(i, a, y, d))
            @asm.lea(reg_for(a, d), at)
            return store_value(v, d)
          end

          if i.op == :imul && y.is_a?(Integer)
            x = operand(a, RAX)
            x = reg_for(a, value_in(a, RAX)) if x.is_a?(Integer)
            @asm.imul(reg_for(a, d), x, y)
            return store_value(v, d)
          end
          if reads?(y, d)
            if COMMUTES.include?(i.op) && !@reg[a].equal?(d)
              load_value(b, d) unless y.is_a?(Register)
              y = operand(a, RCX)
            else
              d = RAX
              load_value(a, d)
            end
          else
            load_value(a, d)
          end
          i.op == :imul ? @asm.imul(reg_for(a, d), y) : @asm.public_send(ALU.fetch(i.op), reg_for(a, d), y)
          store_value(v, d)
        end

        # The operand of a `lea` that makes the sum or difference `i`, when
        # its first operand is in a register that the result does not take.
        #: (IR::Inst i, String a, untyped y, Registers::Register d) -> Array[untyped]?
        def sum_address(i, a, y, d)
          x = @reg[a]
          return if x.nil? || x.equal?(d) || type_of(a) == "i8"

          case y
          when Integer
            y = -y if i.op == :isub
            y = ((y + (1 << 31)) & 0xFFFF_FFFF) - (1 << 31) unless wide?(a)
            [x, y] unless y == 1 << 31
          when Register
            [x, 0, y.q, 1] unless i.op == :isub || y.to_i == d.to_i
          end
        end

        #: (IR::Inst i, String a, String b) -> void
        def emit_shift(i, a, b)
          d = result_in(i.results[0], RAX)
          by = constant(b, type_of(a))
          if by
            by %= wide?(a) ? 64 : 32
          else
            load_value(b, RCX)
            by = :cl
          end
          load_value(a, d)
          @asm.public_send(SHIFTS.fetch(i.op), reg_for(a, d), by)
          store_value(i.results[0], d)
        end

        # A division or remainder with the IR's rules: by zero gives 0, or
        # the dividend for a remainder; the most negative number by -1
        # wraps for `sdiv` and gives 0 for `srem`.
        #: (IR::Inst i) -> void
        def emit_divide(i)
          a, b = i.args
          wide = wide?(a)
          c = divisor(i)
          return emit_divide_by(i, c) if c

          ax = reg_for(a, RAX)
          cx = reg_for(a, RCX)
          load_value(a, RAX)
          load_value(b, RCX)
          zero = @asm.make_label("zero")
          done = @asm.make_label("done")
          signed = i.op == :sdiv || i.op == :srem
          rem = i.op == :urem || i.op == :srem
          minus = nil #: Assembler::Label?
          @asm.tst cx, cx
          @asm.j :e, zero
          if signed
            minus = @asm.make_label("minus")
            @asm.cmp cx, -1
            @asm.j :e, minus
            @asm.sign_extend_rax(wide)
            @asm.idiv cx
          else
            @asm.mov_imm RDX.w, 0
            @asm.div cx
          end
          @asm.mov RAX, RDX if rem
          @asm.jmp done
          @asm.put_label(zero)
          @asm.mov_imm(RAX, 0) unless rem
          if minus
            @asm.jmp done
            @asm.put_label(minus)
            rem ? @asm.mov_imm(RAX, 0) : @asm.neg(ax)
          end
          @asm.put_label(done)
          store_value(i.results[0], RAX)
        end

        # A division or remainder by the constant `c`, by multiplication
        # (`Native::Division`). The quotient comes to rax.
        #: (IR::Inst i, Integer c) -> void
        def emit_divide_by(i, c)
          x = value_in(i.args[0], RCX)
          if x.equal?(RDX)
            @asm.mov RCX, RDX
            x = RCX
          end
          i.op == :udiv || i.op == :urem ? unsigned_quotient(x, c) : signed_quotient(x, c)
          if i.op == :urem || i.op == :srem
            if c < 1 << 31
              @asm.imul RAX, RAX, c
            else
              @asm.mov_imm RDX, c
              @asm.imul RAX, RDX
            end
            @asm.neg RAX
            @asm.add RAX, x
          end
          store_value(i.results[0], RAX)
        end

        #: (Registers::Register x, Integer c) -> void
        def unsigned_quotient(x, c)
          by = Native::Division.unsigned(c)
          @asm.mov RAX, x
          @asm.shr RAX, by.pre if by.pre.positive?
          @asm.mov_imm RDX, by.magic
          @asm.mul RDX
          if by.add
            @asm.mov RAX, x
            @asm.sub RAX, RDX
            @asm.shr RAX, 1
            @asm.add RAX, RDX
          else
            @asm.mov RAX, RDX
          end
          @asm.shr RAX, by.post if by.post.positive?
        end

        # A power of two rounds a negative number up with an addition first.
        #: (Registers::Register x, Integer c) -> void
        def signed_quotient(x, c)
          if (c & (c - 1)).zero?
            bits = c.bit_length - 1
            @asm.mov RAX, x
            @asm.sar RAX, 63
            @asm.shr RAX, 64 - bits
            @asm.add RAX, x
            @asm.sar RAX, bits
            return
          end
          by = Native::Division.signed(c)
          @asm.mov_imm RAX, by.magic
          @asm.imul_wide x
          @asm.add RDX, x if by.magic >= 1 << 63
          @asm.sar RDX, by.post if by.post.positive?
          @asm.mov RAX, x
          @asm.shr RAX, 63
          @asm.add RAX, RDX
        end

        # `ctz` and `clz` of zero give the width: `bsf` and `bsr` set ZF
        # for a zero source, and a `cmov` puts the width in. `clz` is the
        # top bit's index, flipped.
        #: (IR::Inst i) -> void
        def emit_bitop(i)
          a = i.args[0]
          bits = wide?(a) ? 64 : 32
          ax = reg_for(a, RAX)
          case i.op
          when :popcnt then @asm.popcnt ax, reg_for(a, value_in(a, RCX))
          when :bswap
            load_value(a, RAX)
            @asm.bswap ax
          when :ctz
            @asm.bsf ax, reg_for(a, value_in(a, RAX))
            @asm.mov_imm RCX, bits
            @asm.cmov :e, ax, reg_for(a, RCX)
          when :clz
            @asm.bsr ax, reg_for(a, value_in(a, RAX))
            @asm.mov_imm RCX, (2 * bits) - 1
            @asm.cmov :e, ax, reg_for(a, RCX)
            @asm.xor ax, bits - 1
          end
          store_value(i.results[0], RAX)
        end

        # The operation, then the overflow flag for the branch or select
        # that reads it, or as a byte. `imul` sets OF on a signed overflow
        # of 64 bits.
        #: (IR::Inst i) -> void
        def emit_overflow(i)
          raise Refused, "#{@f.name}: smul_overflow on #{type_of(i.args[0])}" if i.op == :smul_overflow && !wide?(i.args[0])

          a, b = i.args
          type = type_of(a)
          commutes = i.op != :ssub_overflow
          a, b = b, a if commutes && !constant(b, type) && constant(a, type)
          v = i.results[0]
          d = result_in(v, RAX)
          y = operand(b, RCX)
          if commutes && @reg[b].equal?(d) && !@reg[a].equal?(d)
            a, b = b, a
            y = operand(b, RCX)
          end
          d = RAX if reads?(y, d)
          if i.op == :smul_overflow && y.is_a?(Integer)
            @asm.imul(d, value_in(a, d), y)
          else
            load_value(a, d)
            case i.op
            when :sadd_overflow then @asm.add reg_for(a, d), y
            when :ssub_overflow then @asm.sub reg_for(a, d), y
            else @asm.imul d, y
            end
          end
          store_value(v, d)
          if (reader = @fused[i])
            @fused[reader] = :o
            return
          end
          flag = result_in(i.results[1], RCX)
          @asm.set :o, flag
          @asm.movzx8 flag.w, flag.b
          store_value(i.results[1], flag)
        end

        # `mul` leaves the product in rdx:rax, and each sum goes in there with
        # its carry. A factor of 1, for a sum with a carry, needs no product.
        #: (IR::Inst i) -> void
        def emit_umul_add(i)
          x, y, *terms = i.args
          x, y = y, x if constant(x, "i64")
          load_value(x, RAX)
          if constant(y, "i64") == 1
            @asm.mov_imm RDX.w, 0
          else
            factor = operand(y, RCX)
            if factor.is_a?(Integer)
              load_value(y, RCX)
              factor = RCX
            end
            @asm.mul factor
          end
          terms.each do |t|
            next if constant(t, "i64") == 0

            @asm.add RAX, operand(t, RCX)
            @asm.adc RDX, 0
          end
          store_value(i.results[0], RAX)
          store_value(i.results[1], RDX)
        end

        # `cvttsd2si` gives the most negative number for NaN and for every
        # value past the range. NaN goes to 0, and a positive value past
        # the range to the most positive number, as arm64's `fcvtzs` does.
        #: (IR::Inst i) -> void
        def emit_to_sint(i)
          x = float_in(i.args[0], XMM0)
          @asm.cvttsd2si RAX, x
          done = @asm.make_label("done")
          nan = @asm.make_label("nan")
          @asm.mov_imm RCX, 1 << 63
          @asm.cmp RAX, RCX
          @asm.j :ne, done
          @asm.ucomisd x, x
          @asm.j :p, nan
          @asm.movq RCX, x
          @asm.tst RCX, RCX
          @asm.j :s, done
          @asm.mov_imm RAX, (1 << 63) - 1
          @asm.jmp done
          @asm.put_label(nan)
          @asm.mov_imm RAX, 0
          @asm.put_label(done)
          store_value(i.results[0], RAX)
        end

        # Block arguments as a parallel copy (`Native::Moves`).
        #: (IR::Inst i) -> void
        def emit_jump(i)
          name, args = i.targets[0]
          parallel_copy(block_named(name).params.map(&:first), args)
          @asm.jmp @labels.fetch(name) unless follows?(name)
        end

        # A relocation at the displacement `at`, which ends its instruction,
        # so the value is relative to `at + 4`.
        #: (Integer at, Obj::reloc_kind kind, String symbol) -> void
        def reloc(at, kind, symbol)
          @relocs << Obj::Reloc.new(at, kind, symbol, -4)
        end
      end
    end
  end
end
