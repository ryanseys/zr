# frozen_string_literal: true

require_relative "registers"
require_relative "../../obj/model"
require_relative "../../refused"

module Zr
  module Backend
    module X86_64
      # An x86-64 encoder for only the forms that the codegen and the
      # stubs emit. Code is a byte string; a label is a byte offset, and
      # every branch to a label takes a 32-bit displacement, which
      # `to_binary` fills in once each label has its place.
      #
      # A memory operand is `[base, disp]` or `[base, disp, index, scale]`
      # with 64-bit registers and a signed 32-bit displacement, or a `Rip`:
      # a word of a symbol, from `rip`. A form whose name ends in `_rip` has
      # no operand of its own: the caller's block gets the offset of the
      # displacement, where a relocation goes.
      class Assembler
        # @rbs @code: String
        # @rbs @fixups: Array[[Integer, Label, Label?]]

        include Registers

        class Refused < StandardError
          include Zr::Refusal
        end
        # A branch whose target is out of reach. Every branch here takes
        # 32 bits, so a function would need 2 GiB of code.
        class OutOfReach < Refused; end

        # The condition codes, as the low nibble of `jcc`, `setcc` and
        # `cmovcc`.
        CONDITIONS = {
          o: 0x0, no: 0x1, b: 0x2, ae: 0x3, e: 0x4, ne: 0x5, be: 0x6, a: 0x7,
          s: 0x8, ns: 0x9, p: 0xA, np: 0xB, l: 0xC, ge: 0xD, le: 0xE, g: 0xF
        }.freeze #: Hash[Symbol, Integer]

        # The memory `offset` bytes into `symbol`. The assembler adds the
        # relocation of its displacement to `relocs`.
        # @rbs skip -- in sig/zr/backend/x86_64/assembler.rbs
        Rip = Struct.new(:relocs, :symbol, :offset)

        class Label
          attr_reader :name #: String
          attr_reader :offset #: Integer?

          #: (String name) -> void
          def initialize(name)
            @name = name
            @offset = nil
          end

          #: (Integer offset) -> self
          def at_offset(offset)
            @offset = offset
            self
          end

          #: () -> Integer
          def to_i = @offset || raise(Refused, "the label #{@name} has no place")
        end

        #: () -> void
        def initialize
          @code = +"".b
          @fixups = []
        end

        #: (String name) -> Label
        def make_label(name) = Label.new(name)

        #: (Label label) -> self
        def put_label(label)
          label.at_offset(@code.bytesize)
          self
        end

        # The byte offset of the next byte.
        #: [T] () { (Integer) -> T } -> T
        def patch_location
          yield @code.bytesize
        end

        #: () -> Integer
        def size = @code.bytesize

        #: () -> String
        def to_binary
          out = @code.dup
          @fixups.each do |at, label, base|
            value = base ? label.to_i - base.to_i : label.to_i - (at + 4)
            out[at, 4] = [value].pack("l<")
          end
          out
        end

        # --- moves --------------------------------------------------------

        # `mov d, s` between registers of one width, two xmm registers
        # (`movaps`), or an xmm register and a general one (`movq`).
        #: (Registers::Register d, Registers::Register s) -> self
        def mov(d, s)
          # Between the low halves of one register, it clears the high half.
          return self if d.equal?(s) && d.size != 32
          return rr([0x0F, 0x28], d, s, w: false) if d.float? && s.float?
          return movq(d, s) if d.float? || s.float?

          rr(d.byte? ? [0x88] : [0x89], s, d, w: d.wide?, byte: d.byte?)
        end

        # `d = n`: a 32-bit move for a value that fits 32 unsigned bits,
        # which clears the high half; a sign-extended 32-bit move; or
        # `movabs`. None of them writes the flags.
        #: (Registers::Register d, Integer n) -> self
        def mov_imm(d, n)
          n &= (1 << 64) - 1
          if n < 1 << 32
            rex(false, 0, 0, d.to_i)
            byte(0xB8 + (d.to_i & 7))
            imm32(n)
          elsif n >= (1 << 64) - (1 << 31)
            rr([0xC7], 0, d, w: true)
            imm32(n - (1 << 64))
          else
            rex(true, 0, 0, d.to_i)
            byte(0xB8 + (d.to_i & 7))
            @code << [n].pack("Q<")
            self
          end
        end

        # A load of `d`'s width; an 8-bit load zero-extends into the 32-bit
        # register.
        #: (Registers::Register d, untyped mem) -> self
        def ld(d, mem)
          return movsd_load(d, mem) if d.float?
          return rm([0x0F, 0xB6], d, mem, w: false) if d.byte?

          rm([0x8B], d, mem, w: d.wide?)
        end

        #: (untyped mem, Registers::Register s) -> self
        def store(mem, s)
          return movsd_store(mem, s) if s.float?

          rm(s.byte? ? [0x88] : [0x89], s, mem, w: s.wide?, byte: s.byte?)
        end

        # `mov [mem], n` of `size` bits, from an immediate that a 64-bit
        # store sign-extends from 32 bits.
        #: (untyped mem, Integer n, ?Integer size) -> self
        def store_imm(mem, n, size = 64)
          if size == 8
            rm([0xC6], 0, mem, w: false, trail: 1)
            return byte(n & 0xFF)
          end
          rm([0xC7], 0, mem, w: size == 64, trail: 4)
          imm32(n)
        end

        #: (Registers::Register d, untyped mem) -> self
        def lea(d, mem) = rm([0x8D], d, mem, w: d.wide?)

        # `movzx d32, s8`.
        #: (Registers::Register d, Registers::Register s) -> self
        def movzx8(d, s) = rr([0x0F, 0xB6], d, s, w: false, byte: true)
        # `movsx d64, s8` and `movsxd d64, s32`.
        #: (Registers::Register d, Registers::Register s) -> self
        def movsx8(d, s) = rr([0x0F, 0xBE], d, s, w: true, byte: true)
        #: (Registers::Register d, Registers::Register s) -> self
        def movsxd(d, s) = rr([0x63], d, s, w: true)
        # `movsxd d64, dword [mem]`.
        #: (Registers::Register d, untyped mem) -> self
        def movsxd_load(d, mem) = rm([0x63], d, mem, w: true)

        # `lea d, [rip + disp32]`.
        #: (Registers::Register d) { (Integer) -> void } -> self
        def lea_rip(d, &) = rip([0x8D], d, w: true, &)
        # `mov d, [rip + disp32]`.
        #: (Registers::Register d) { (Integer) -> void } -> self
        def load_rip(d, &) = rip([0x8B], d, w: d.wide?, &)

        # --- arithmetic ---------------------------------------------------

        # The opcode of the r/m, reg form and the /digit of the immediate form.
        ALU = { add: [0x01, 0], or: [0x09, 1], adc: [0x11, 2], and: [0x21, 4],
                sub: [0x29, 5], xor: [0x31, 6], cmp: [0x39, 7] }.freeze #: Hash[Symbol, [Integer, Integer]]

        ALU.each do |op, (opcode, digit)|
          # `op d, s` of two registers (8-bit ones too), of a register and
          # memory, or of a register and a signed 32-bit immediate.
          define_method(op) do |d, s|
            #: self as Assembler
            if s.is_a?(Integer)
              if s.between?(-128, 127)
                rr([0x83], digit, d, w: d.wide?)
                byte(s & 0xFF)
              else
                rr([0x81], digit, d, w: d.wide?)
                imm32(s)
              end
            elsif !s.is_a?(Registers::Register)
              rm([opcode + 2], d, s, w: d.wide?)
            elsif d.byte?
              rr([opcode - 1], s, d, w: false, byte: true)
            else
              rr([opcode], s, d, w: d.wide?)
            end
          end
        end

        # `cmp [mem], s`: with a register, or with an immediate and the
        # `size` of the word in bits.
        #: (untyped mem, Registers::Register | Integer s, ?Integer size) -> self
        def cmp_mem(mem, s, size = 64)
          return rm([s.byte? ? 0x38 : 0x39], s, mem, w: s.wide?, byte: s.byte?) unless s.is_a?(Integer)

          if size == 8 || s.between?(-128, 127)
            rm([size == 8 ? 0x80 : 0x83], 7, mem, w: size == 64, trail: 1)
            byte(s & 0xFF)
          else
            rm([0x81], 7, mem, w: size == 64, trail: 4)
            imm32(s)
          end
        end

        # `test d, s` of two registers of one width, or of a register and an
        # immediate.
        #: (Registers::Register d, Registers::Register | Integer s) -> self
        def tst(d, s)
          return rr([d.byte? ? 0x84 : 0x85], s, d, w: d.wide?, byte: d.byte?) unless s.is_a?(Integer)

          rr([d.byte? ? 0xF6 : 0xF7], 0, d, w: d.wide?, byte: d.byte?)
          d.byte? ? byte(s) : imm32(s)
        end

        # `test [mem], s`: with a register, or with an immediate and the
        # `size` of the word in bits.
        #: (untyped mem, Registers::Register | Integer s, ?Integer size) -> self
        def tst_mem(mem, s, size = 64)
          return rm([s.byte? ? 0x84 : 0x85], s, mem, w: s.wide?, byte: s.byte?) unless s.is_a?(Integer)
          return rm([0xF6], 0, mem, w: false, trail: 1).byte(s) if size == 8

          rm([0xF7], 0, mem, w: size == 64, trail: 4)
          imm32(s)
        end

        # `imul d, s` or `imul d, s, k`, where `s` is a register or memory.
        #: (Registers::Register d, untyped s, ?Integer? k) -> self
        def imul(d, s, k = nil)
          opcode, trail = [0x0F, 0xAF], 0
          opcode, trail = [0x69], 4 if k
          opcode, trail = [0x6B], 1 if k&.between?(-128, 127)
          s.is_a?(Registers::Register) ? rr(opcode, d, s, w: d.wide?) : rm(opcode, d, s, w: d.wide?, trail: trail)
          return self unless k

          trail == 1 ? byte(k) : imm32(k)
        end

        SHIFTS = { ror: 1, shl: 4, shr: 5, sar: 7 }.freeze #: Hash[Symbol, Integer]

        SHIFTS.each do |op, digit|
          # A shift by an immediate, or by `cl` with `:cl`.
          define_method(op) do |d, by|
            #: self as Assembler
            if by == :cl
              rr([0xD3], digit, d, w: d.wide?)
            else
              rr([0xC1], digit, d, w: d.wide?)
              byte(by)
            end
          end
        end

        #: (Registers::Register d) -> self
        def neg(d) = rr([0xF7], 3, d, w: d.wide?)
        # `mul s`: rdx:rax is rax by `s`, a register or memory.
        #: (untyped s) -> self
        def mul(s)
          s.is_a?(Registers::Register) ? rr([0xF7], 4, s, w: s.wide?) : rm([0xF7], 4, s, w: true)
        end
        # The same for signed numbers.
        #: (Registers::Register s) -> self
        def imul_wide(s) = rr([0xF7], 5, s, w: s.wide?)
        # `div s` and `idiv s`: rdx:rax by `s`.
        #: (Registers::Register s) -> self
        def div(s) = rr([0xF7], 6, s, w: s.wide?)
        #: (Registers::Register s) -> self
        def idiv(s) = rr([0xF7], 7, s, w: s.wide?)
        # The sign of rax into rdx, at 64 (`cqo`) or 32 (`cdq`) bits.
        #: (bool wide) -> self
        def sign_extend_rax(wide)
          byte(0x48) if wide
          byte(0x99)
        end

        # --- bits ---------------------------------------------------------

        BIT_TESTS = { bt: 4, bts: 5, btr: 6, btc: 7 }.freeze #: Hash[Symbol, Integer]

        BIT_TESTS.each do |op, digit|
          # A test of bit `n` into CF, and a set, clear or flip of it.
          define_method(op) do |d, n|
            #: self as Assembler
            rr([0x0F, 0xBA], digit, d, w: d.wide?)
            byte(n)
          end
        end

        #: (Registers::Register d, Registers::Register s) -> self
        def bsf(d, s) = rr([0x0F, 0xBC], d, s, w: d.wide?)
        #: (Registers::Register d, Registers::Register s) -> self
        def bsr(d, s) = rr([0x0F, 0xBD], d, s, w: d.wide?)
        #: (Registers::Register d, Registers::Register s) -> self
        def popcnt(d, s) = rr([0x0F, 0xB8], d, s, w: d.wide?, prefix: 0xF3)

        #: (Registers::Register d) -> self
        def bswap(d)
          rex(d.wide?, 0, 0, d.to_i)
          bytes(0x0F, 0xC8 + (d.to_i & 7))
        end

        # `cmovcc d, s`, where `s` is a register or memory.
        #: (Symbol cond, Registers::Register d, untyped s) -> self
        def cmov(cond, d, s)
          opcode = [0x0F, 0x40 | CONDITIONS.fetch(cond)]
          s.is_a?(Registers::Register) ? rr(opcode, d, s, w: d.wide?) : rm(opcode, d, s, w: d.wide?)
        end

        # `setcc d8`.
        #: (Symbol cond, Registers::Register d) -> self
        def set(cond, d) = rr([0x0F, 0x90 | CONDITIONS.fetch(cond)], 0, d.b, w: false, byte: true)

        # --- branches -----------------------------------------------------

        #: (Label label) -> self
        def jmp(label)
          byte(0xE9)
          rel32(label)
        end

        #: (Symbol cond, Label label) -> self
        def j(cond, label)
          bytes(0x0F, 0x80 | CONDITIONS.fetch(cond))
          rel32(label)
        end

        # `call rel32` to a symbol: the block gets the displacement's offset.
        #: () { (Integer) -> void } -> self
        def call_rel
          byte(0xE8)
          yield @code.bytesize
          imm32(0)
        end

        # `jmp rel32` to a symbol, in the same way.
        #: () { (Integer) -> void } -> self
        def jmp_rel
          byte(0xE9)
          yield @code.bytesize
          imm32(0)
        end

        #: (Registers::Register s) -> self
        def call_reg(s) = rr([0xFF], 2, s, w: false)
        #: (untyped mem) -> self
        def call_mem(mem) = rm([0xFF], 2, mem, w: false)
        #: (Registers::Register s) -> self
        def jmp_reg(s) = rr([0xFF], 4, s, w: false)
        #: () -> self
        def ret = byte(0xC3)
        #: () -> self
        def cpuid = bytes(0x0F, 0xA2)
        #: () -> self
        def xgetbv = bytes(0x0F, 0x01, 0xD0)

        #: (Registers::Register s) -> self
        def push(s)
          rex(false, 0, 0, s.to_i)
          byte(0x50 + (s.to_i & 7))
        end

        #: (Registers::Register d) -> self
        def pop(d)
          rex(false, 0, 0, d.to_i)
          byte(0x58 + (d.to_i & 7))
        end

        # One word of a jump table: the distance from `base` to `label`.
        #: (Label label, Label base) -> self
        def table_word(label, base)
          @fixups << [@code.bytesize, label, base]
          imm32(0)
        end

        # `lea d, [rip + label]`.
        #: (Registers::Register d, Label label) -> self
        def lea_label(d, label)
          rex(true, d.to_i, 0, 0)
          bytes(0x8D, 0x05 | ((d.to_i & 7) << 3))
          rel32(label)
        end

        # --- floats -------------------------------------------------------

        # `movq` between a general register and an xmm register.
        #: (Registers::Register d, Registers::Register s) -> self
        def movq(d, s)
          return rr([0x0F, 0x6E], d, s, w: true, prefix: 0x66) if d.float?

          rr([0x0F, 0x7E], s, d, w: true, prefix: 0x66)
        end

        SSE = { addsd: 0x58, mulsd: 0x59, subsd: 0x5C, divsd: 0x5E, sqrtsd: 0x51 }.freeze #: Hash[Symbol, Integer]

        SSE.each do |op, opcode|
          define_method(op) do |d, s|
            #: self as Assembler
            rr([0x0F, opcode], d, s, w: false, prefix: 0xF2)
          end
        end

        # `vfmadd213sd a, b, c` is a = b * a + c, and `vfmadd231sd a, b, c` is
        # a = b * c + a, both rounded once. An old processor has neither.
        FMAS = { vfmadd213sd: 0xA9, vfmadd231sd: 0xB9 }.freeze #: Hash[Symbol, Integer]

        FMAS.each do |op, opcode|
          define_method(op) do |a, b, c|
            #: self as Assembler
            bytes(*vex(a, b, c), opcode, 0xC0 | ((a.to_i & 7) << 3) | (c.to_i & 7))
          end
        end

        # `xmm0 = xmm1 * xmm0 + c`, where `c` is the double below the stack.
        #: () -> self
        def vfmadd213sd_below = bytes(*vex(Registers::XMM0, Registers::XMM1, Registers::XMM0), 0xA9, 0x44, 0x24, 0xF8)

        # `xorps d, s`, and `xorps d, d` for zero.
        #: (Registers::Register d, Registers::Register s) -> self
        def xorps(d, s) = rr([0x0F, 0x57], d, s, w: false)
        #: (Registers::Register d, Registers::Register s) -> self
        def andps(d, s) = rr([0x0F, 0x54], d, s, w: false)

        # `d` = a double's sign bit alone (`psllq`), or every other bit
        # (`psrlq`), from all ones.
        #: (Registers::Register d, bool sign) -> self
        def sign_mask(d, sign)
          rr([0x0F, 0x76], d, d, w: false, prefix: 0x66)
          rr([0x0F, 0x73], sign ? 6 : 2, d, w: false, prefix: 0x66)
          byte(sign ? 63 : 1)
        end

        #: (Registers::Register a, Registers::Register b) -> self
        def ucomisd(a, b) = rr([0x0F, 0x2E], a, b, w: false, prefix: 0x66)
        # `cvtsi2sd xmm, r`, from a 64- or 32-bit register.
        #: (Registers::Register d, Registers::Register s) -> self
        def cvtsi2sd(d, s) = rr([0x0F, 0x2A], d, s, w: s.wide?, prefix: 0xF2)
        # `cvttsd2si r64, xmm`.
        #: (Registers::Register d, Registers::Register s) -> self
        def cvttsd2si(d, s) = rr([0x0F, 0x2C], d, s, w: true, prefix: 0xF2)

        # `roundsd d, s, mode`: 8 to nearest even, 9 down, 10 up, 11 toward
        # zero, each without the precision exception.
        #: (Registers::Register d, Registers::Register s, Integer mode) -> self
        def roundsd(d, s, mode)
          rr([0x0F, 0x3A, 0x0B], d, s, w: false, prefix: 0x66)
          byte(mode)
        end

        #: (Registers::Register d, untyped mem) -> self
        def movsd_load(d, mem) = rm([0x0F, 0x10], d, mem, w: false, prefix: 0xF2)
        #: (untyped mem, Registers::Register s) -> self
        def movsd_store(mem, s) = rm([0x0F, 0x11], s, mem, w: false, prefix: 0xF2)

        # `stmxcsr [mem]`, `ldmxcsr [mem]`, `fnstcw [mem]` and `fldcw [mem]`.
        #: (untyped mem) -> self
        def stmxcsr(mem) = rm([0x0F, 0xAE], 3, mem, w: false)
        #: (untyped mem) -> self
        def ldmxcsr(mem) = rm([0x0F, 0xAE], 2, mem, w: false)
        #: (untyped mem) -> self
        def fnstcw(mem) = rm([0xD9], 7, mem, w: false)
        #: (untyped mem) -> self
        def fldcw(mem) = rm([0xD9], 5, mem, w: false)

        # One byte: an immediate, for this class.
        #: (Integer b) -> self
        def byte(b)
          @code << (b & 0xFF)
          self
        end

        private

        #: (*Integer list) -> self
        def bytes(*list)
          list.each { |b| @code << b }
          self
        end

        # The three-byte VEX prefix of a scalar double instruction from the
        # map 0F38 with the registers `reg`, `second` and `rm`.
        #: (Registers::Register reg, Registers::Register second, Registers::Register rm) -> Array[Integer]
        def vex(reg, second, rm)
          [0xC4, 0x42 | (reg.to_i > 7 ? 0 : 0x80) | (rm.to_i > 7 ? 0 : 0x20), 0x81 | ((second.to_i ^ 15) << 3)]
        end

        #: (Integer n) -> self
        def imm32(n)
          raise Refused, "#{n} does not fit 32 bits" unless n.between?(-(1 << 31), (1 << 32) - 1)

          @code << [n & 0xFFFF_FFFF].pack("L<")
          self
        end

        #: (Label label) -> self
        def rel32(label)
          @fixups << [@code.bytesize, label, nil]
          imm32(0)
        end

        # A REX prefix when one is needed: a 64-bit operand, a register
        # from r8 up in a field, or (`byte`) spl, bpl, sil or dil. An
        # empty REX before a form with no byte register changes nothing.
        #: (bool w, Integer r, Integer x, Integer b, ?byte: bool) -> void
        def rex(w, r, x, b, byte: false)
          bits = (w ? 8 : 0) | ((r >> 3) << 2) | ((x >> 3) << 1) | (b >> 3)
          @code << (0x40 | bits) if bits.positive? || (byte && (r.between?(4, 7) || b.between?(4, 7)))
        end

        # A register-direct form: `reg` (a register or a /digit) in ModRM's
        # reg field and the register `rm` in its r/m field.
        #: (Array[Integer] opcode, Registers::Register | Integer reg, Registers::Register rm, w: bool, ?byte: bool, ?prefix: Integer?) -> self
        def rr(opcode, reg, rm, w:, byte: false, prefix: nil)
          r = reg.is_a?(Integer) ? reg : reg.to_i
          @code << prefix if prefix
          rex(w, r, 0, rm.to_i, byte: byte)
          opcode.each { |o| @code << o }
          @code << (0xC0 | ((r & 7) << 3) | (rm.to_i & 7))
          self
        end

        # A memory form: `reg` in ModRM's reg field, and `[base + disp]`,
        # `[base + index * scale + disp]` or `[rip + symbol + offset]`.
        # `trail` is the number of bytes of the immediate that follows: a
        # displacement from `rip` counts from the end of the instruction.
        #: (Array[Integer] opcode, Registers::Register | Integer reg, untyped mem, w: bool, ?byte: bool, ?prefix: Integer?, ?trail: Integer) -> self
        def rm(opcode, reg, mem, w:, byte: false, prefix: nil, trail: 0)
          r = reg.is_a?(Integer) ? reg : reg.to_i
          if mem.is_a?(Rip)
            @code << prefix if prefix
            rex(w, r, 0, 0, byte: byte && !reg.is_a?(Integer))
            opcode.each { |o| @code << o }
            @code << (0x05 | ((r & 7) << 3))
            mem.relocs << Obj::Reloc.new(@code.bytesize, :pc32, mem.symbol, mem.offset - 4 - trail)
            return imm32(0)
          end

          base, disp, index, scale = mem
          x = index ? index.to_i : 0
          @code << prefix if prefix
          bits = (w ? 8 : 0) | ((r >> 3) << 2) | ((x >> 3) << 1) | (base.to_i >> 3)
          # Only a byte register in `reg` needs an empty REX, not the base.
          @code << (0x40 | bits) if bits.positive? || (byte && r.between?(4, 7) && !reg.is_a?(Integer))
          opcode.each { |o| @code << o }
          b = base.to_i & 7
          mod = if disp.zero? && b != 5 then 0
                elsif disp.between?(-128, 127) then 1
                else 2
                end
          if index || b == 4
            @code << ((mod << 6) | ((r & 7) << 3) | 4)
            ss = { nil => 0, 1 => 0, 2 => 1, 4 => 2, 8 => 3 }.fetch(scale)
            @code << ((ss << 6) | (index ? (x & 7) << 3 : 4 << 3) | b)
          else
            @code << ((mod << 6) | ((r & 7) << 3) | b)
          end
          if mod == 1
            @code << (disp & 0xFF)
          elsif mod == 2
            imm32(disp)
          end
          self
        end

        # A `[rip + disp32]` form. The block gets the displacement's offset,
        # which is the instruction's last four bytes.
        #: (Array[Integer] opcode, Registers::Register reg, w: bool) { (Integer) -> void } -> self
        def rip(opcode, reg, w:)
          rex(w, reg.to_i, 0, 0)
          opcode.each { |o| @code << o }
          @code << (0x05 | ((reg.to_i & 7) << 3))
          yield @code.bytesize
          imm32(0)
        end
      end
    end
  end
end
