# frozen_string_literal: true

require "fiddle"
require_relative "../../lib/zr/ir/function"
require_relative "../../lib/zr/ir/types"
require_relative "../../lib/zr/bytes"
require_relative "../../lib/zr/refused"

module Zr
  module IR
    # An interpreter for `IR::Function`. It gives a second result for each
    # program in the kernel subset, and does not use the aarch64 backend.
    # If it and the compiled binary give different results, the cause is a
    # miscompile. If both give the same wrong result, the cause is a
    # lowering bug.
    #
    # It models the machine that `Backend::Aarch64::Codegen` targets. Each
    # value is in a 64-bit slot, and each use reads the width of its own
    # type. So a narrowing that the backend does at the next load also
    # occurs at the next load here. Arithmetic on a type narrower than
    # `i64` is 32 bits wide, as in the w-registers. If the two differ, the
    # backend is correct and this file has the bug.
    class Interp
      # @rbs @functions: Hash[String, Function]
      # @rbs @raw: Array[String]
      # @rbs @types: Hash[String, Types]
      # @rbs @data_at: Hash[String, Integer]
      # @rbs @code_at: Hash[String, Integer]
      # @rbs @symbol_at: Hash[Integer, String]
      # @rbs @depth: Integer
      # @rbs @floor: Integer
      # @rbs @sp: Integer
      # @rbs @host: Host

      MASK = { 8 => 0xFF, 32 => 0xFFFF_FFFF, 64 => (1 << 64) - 1 }.freeze
      BITS = { "i8" => 8, "i32" => 32, "i64" => 64, "f64" => 64 }.freeze
      # The Ruby operator of each float binary opcode.
      # The C library's fma, which rounds once on every machine.
      FMA = Fiddle::Function.new(Fiddle::Handle::DEFAULT["fma"], [Fiddle::TYPE_DOUBLE] * 3, Fiddle::TYPE_DOUBLE)
      FLOAT_BINOPS = { fadd: :+, fsub: :-, fmul: :*, fdiv: :/ }.freeze
      # The stack for each program, and the deepest call chain that the Ruby
      # stack can hold.
      STACK = 1 << 22
      DEPTH = 4096

      # The interpreter does not model this program.
      class Refused < StandardError
        include Zr::Refusal
      end
      # The program did an operation that no machine can do.
      class Trapped < StandardError; end
      # The program called `abort`.
      class Aborted < Trapped; end

      # The program called `exit`.
      class Exited < StandardError
        attr_reader :status #: Integer

        #: (Integer status) -> void
        def initialize(status)
          @status = status
          super("exit(#{status})")
        end
      end

      # A flat byte-addressed store. Addresses are offsets into one string.
      # The first page is never allocated, so a null dereference traps as on
      # the machine.
      class Memory
        # @rbs @bytes: String

        GUARD = 0x1000

        #: () -> void
        def initialize
          @bytes = ("\0".b * GUARD)
        end

        # The next address at `align`, with `size` bytes of room after it.
        #: (Integer size, ?Integer align) -> Integer
        def reserve(size, align = 8)
          at = Bytes.align(@bytes.bytesize, align)
          Bytes.pad(@bytes, at + size)
          at
        end

        # Puts `string` in memory, at its own address.
        #: (String string, ?Integer align) -> Integer
        def place(string, align = 8)
          at = reserve(string.bytesize, align)
          @bytes[at, string.bytesize] = string.b
          at
        end

        # `reach` checks the range, so `byteslice` gives a String.
        #: (Integer addr, Integer width) -> Integer
        def read(addr, width)
          reach(addr, width)
          @bytes.byteslice(addr, width) #: String
                .unpack1(PACK.fetch(width)) #: Integer
        end

        #: (Integer addr, Integer width, Integer value) -> void
        def write(addr, width, value)
          reach(addr, width)
          @bytes[addr, width] = [value].pack(PACK.fetch(width))
        end

        # The `len` bytes at `addr`, for a host call that takes a buffer.
        #: (Integer addr, Integer len) -> String?
        def slice(addr, len)
          reach(addr, len)
          @bytes.byteslice(addr, len)
        end

        PACK = { 1 => "C", 4 => "L<", 8 => "Q<" }.freeze

        private

        #: (Integer addr, Integer width) -> void
        def reach(addr, width)
          return if addr >= GUARD && addr + width <= @bytes.bytesize

          raise Trapped, format("address 0x%x is outside the program's memory", addr)
        end
      end

      # The libSystem calls that a kernel-subset program makes. All calls
      # that it can reach are here. Any other call is refused, with a message
      # that gives the name.
      class Host
        # @rbs @memory: Memory
        # @rbs @io: Hash[Integer, ::_Writer]

        #: (Memory memory, ?out: ::_Writer, ?err: ::_Writer) -> void
        def initialize(memory, out: $stdout, err: $stderr)
          @memory = memory
          @io = { 1 => out, 2 => err }
        end

        #: (String name) -> bool
        def knows?(name) = CALLS.key?(name)

        #: (String name, Array[Integer] args) -> Integer
        def call(name, args)
          public_send(CALLS.fetch(name), *args)
        end

        #: (Integer fd, Integer buf, Integer len) -> Integer
        def sys_write(fd, buf, len)
          io = @io[fd] or raise Trapped, "a write to descriptor #{fd}"
          io.write(@memory.slice(buf, len))
          len
        end

        #: (Integer status) -> bot
        def sys_exit(status)
          raise Exited, status & 0xFF
        end

        #: () -> bot
        def sys_abort
          raise Aborted, "the program called abort"
        end

        # Anonymous pages only, which is all that the collector needs.
        def sys_mmap(_addr, len, *)
          @memory.reserve(len, 0x4000)
        end

        CALLS = { "write" => :sys_write, "exit" => :sys_exit, "_exit" => :sys_exit, "abort" => :sys_abort, "mmap" => :sys_mmap }.freeze
      end

      # The state of one call: the values it defined, and the addresses of
      # its stack slots.
      Frame = Data.define(:values, :slot_at, :types)

      attr_reader :memory #: Memory

      # `functions` are `IR::Function`s and `data` is `Obj::Datum`. `raw`
      # names the raw functions. A raw function is machine code, not IR, so
      # a call to it is refused, with a message that gives the name.
      #: (Array[Function] functions, ?data: Array[Obj::Datum], ?raw: Array[String], ?out: ::_Writer, ?err: ::_Writer) -> void
      def initialize(functions, data: [], raw: [], out: $stdout, err: $stderr)
        @functions = functions.to_h { |f| [f.name, f] }
        @raw = raw
        @memory = Memory.new
        @types = {}
        @data_at = {}
        @code_at = {}
        @symbol_at = {}
        @depth = 0
        place_data(data)
        place_code(functions.map(&:name) + @raw)
        # Each symbol has an address only at this point, and a relocation in
        # data needs that address.
        relocate(data)
        @floor = @memory.reserve(STACK, 16)
        @sp = @floor + STACK
        @host = Host.new(@memory, out: out, err: err)
      end

      # Runs `main(argc, argv)` and returns the exit status as a shell sees
      # it: the argument of `exit`, or the return value of `main`.
      #: (?Array[String] argv) -> Integer
      def run(argv = [])
        argc, vector = place_argv(argv)
        answer("main", [argc, vector]) & 0xFF
      rescue Exited => e
        e.status
      end

      # The raw value that `name` returns for `args`. The numbers in and out
      # are the 64-bit words that the machine passes.
      #: (String name, ?Array[Integer] args) -> Integer
      def answer(name, args = [])
        f = @functions[name] or raise Refused, "no function named #{name}"
        invoke(f, args)
      end

      private

      # --- the image ----------------------------------------------------

      #: (Array[Obj::Datum] data) -> void
      def place_data(data)
        data.each do |d|
          bytes = d.section == :bss ? "\0".b * d.bytes : d.bytes
          @data_at[d.name] = @memory.place(bytes, [d.align, 1].max)
        end
      end

      #: (Array[Obj::Datum] data) -> void
      def relocate(data)
        data.each { |d| d.relocs.each { |r| patch(@data_at.fetch(d.name) + r.offset, r) } }
      end

      #: (Integer at, Obj::Reloc reloc) -> void
      def patch(at, reloc)
        raise Refused, "a #{reloc.kind} relocation in data" unless reloc.kind == :abs64

        @memory.write(at, 8, (address_of(reloc.symbol) + reloc.addend.to_i) & MASK[64])
      end

      # Each function gets its own address, imports too, so `func_addr` and
      # an indirect call can refer to it.
      #: (Array[String] names) -> void
      def place_code(names)
        names.each do |name|
          at = @memory.reserve(8, 8)
          @code_at[name] = at
          @symbol_at[at] = name
        end
      end

      #: (String symbol) -> Integer
      def address_of(symbol)
        @data_at[symbol] || @code_at[symbol] ||
          raise(Refused, "nothing in this unit defines #{symbol}")
      end

      # `argv` as a NUL-terminated vector of NUL-terminated strings.
      #: (Array[String] argv) -> [Integer, Integer]
      def place_argv(argv)
        pointers = argv.map { |arg| @memory.place("#{arg}\0".b, 1) }
        vector = @memory.reserve(8 * (pointers.size + 1), 8)
        pointers.each_with_index { |at, n| @memory.write(vector + 8 * n, 8, at) }
        [argv.size, vector]
      end

      # --- calls --------------------------------------------------------

      #: (Function f, Array[Integer] args) -> Integer
      def invoke(f, args)
        raise Trapped, "the call depth reached #{DEPTH}" if @depth >= DEPTH

        t = types_of(f)
        sp = @sp
        frame = enter(f, t, args)
        @depth += 1
        begin
          walk(f, frame, t)
        ensure
          @depth -= 1
          @sp = sp
        end
      end

      #: (Function f) -> Types
      def types_of(f)
        @types[f.name] ||= Types.new(f).tap(&:all)
      end

      # Makes the frame: puts its stack slots in memory and binds its
      # parameters to the arguments, each narrowed to the parameter type.
      #: (Function f, Types t, Array[Integer] args) -> Frame
      def enter(f, t, args)
        entry = f.entry_block
        raise Refused, "#{f.name}: more than eight parameters" if entry.params.size > REGISTER_ARGS

        raise Refused, "#{f.name}: #{args.size} arguments for #{entry.params.size} parameters" if args.size != entry.params.size

        off = 0
        slot_at = f.slots.map do |s|
          off = round_up(off, [s.align, 8].max)
          at = off
          off += s.bytes
          at
        end
        # Each frame uses 16 bytes for the saved frame pointer and link
        # register, so a recursion with no slots still gets to the stack limit.
        @sp -= round_up(off, 16) + 16
        raise Trapped, "the stack is exhausted" if @sp < @floor

        frame = Frame.new({}, slot_at.map { |at| @sp + 16 + at }, t)
        entry.params.each_with_index { |(v, type), n| frame.values[v] = narrow(args[n], type) }
        frame
      end

      #: (Function f, Frame frame, Types t) -> Integer
      def walk(f, frame, t)
        block = f.entry_block
        while block
          block, answer, done = run_block(block, frame, t)
          return answer if done
        end
        raise Refused, "#{f.name}: a block with no terminator"
      end

      # Runs a block. Returns its successor, or the return value of the function.
      # The next block, the answer of a `return`, and whether it returned.
      # The answer is untyped: it is an Integer when the block returned.
      #: (Block block, Frame frame, Types t) -> [Block?, untyped, bool]
      def run_block(block, frame, t)
        block.insts.each do |i|
          case i.op
          when :return
            return [nil, i.args.empty? ? 0 : read(frame, i.args[0]), true]
          when :jump
            return [jump(frame, t, i.targets[0]), nil, false]
          when :brif
            raise Refused, "a brif carrying block arguments" unless i.targets.all? { |(_, a)| a.empty? }

            yes, no = i.targets #: [[String, Array[String]], [String, Array[String]]]
            return [jump(frame, t, read(frame, i.args[0]).zero? ? no : yes), nil, false]
          when :switch
            # The key at operand n has the target at n; target 0 is the default.
            x = read(frame, i.args[0])
            at = (1...i.args.size).find { |n| i.args[n] == x }
            return [jump(frame, t, i.targets[at || 0]), nil, false]
          else step(frame, t, i)
          end
        end
        raise Refused, "#{block.name} has no terminator"
      end

      # Copies the block arguments to its parameters. It reads all sources
      # before it writes a parameter: a parallel copy, as in the backend.
      #: (Frame frame, Types t, [String, Array[String]] target) -> Block
      def jump(frame, t, target)
        name, args = target
        block = t.block_named(name)
        values = args.map { |v| read(frame, v) }
        block.params.each_with_index { |(v, _), n| frame.values[v] = values[n] }
        block
      end

      # --- values -------------------------------------------------------

      # Reads a value from its 64-bit slot, as its own type.
      #: (Frame frame, String v) -> Integer
      def read(frame, v)
        raw = frame.values.fetch(v) { raise Refused, "#{v} is used before it is defined" }
        raw & MASK.fetch(BITS.fetch(frame.types.of(v)))
      end

      #: (Frame frame, String v, Integer raw) -> Integer
      def assign(frame, v, raw)
        frame.values[v] = raw & MASK[64]
      end

      #: (Integer raw, String type) -> Integer
      def narrow(raw, type) = raw & MASK.fetch(BITS.fetch(type))

      # The signed value of `raw`, which contains `bits` of a value.
      #: (Integer raw, Integer bits) -> Integer
      def signed(raw, bits)
        top = 1 << (bits - 1)
        raw >= top ? raw - (top << 1) : raw
      end

      #: (Integer n, Integer a) -> Integer
      def round_up(n, a) = Bytes.align(n, a)

      # An operation on a type narrower than `i64` runs in a w-register. So
      # it is 32 bits wide, and the high bits of its result are zero.
      #: (Frame frame, String v) -> Integer
      def width_of(frame, v) = BITS.fetch(frame.types.of(v)) == 64 ? 64 : 32

      #: (Integer raw) -> Float
      def to_f64(raw) = [raw].pack("Q<").unpack1("E") #: Float
      #: (Float float) -> Integer
      def to_bits(float) = [float].pack("E").unpack1("Q<") #: Integer

      # --- instructions -------------------------------------------------

      #: (Frame frame, Types t, Inst i) -> void
      def step(frame, t, i)
        case i.op
        when :iconst then assign(frame, i.results[0], i.args[0])
        when :load then step_load(frame, i)
        when :store then step_store(frame, i)
        when :stack_addr then assign(frame, i.results[0], frame.slot_at.fetch(slot_index(i.args[0])))
        when :symbol_value
          g = t.global_named(i.args[0]) or raise "no global #{i.args[0]}"
          assign(frame, i.results[0], address_of(g.symbol))
        when :func_addr
          c = t.callee_named(i.args[0]) or raise "no callee #{i.args[0]}"
          assign(frame, i.results[0], address_of(c.symbol))
        when :call then step_call(frame, t, i)
        when :call_indirect then step_call_indirect(frame, t, i)
        when :icmp then assign(frame, i.results[0], compare(frame, i) ? 1 : 0)
        when :select
          taken = read(frame, i.args[0]).zero? ? i.args[2] : i.args[1]
          assign(frame, i.results[0], read(frame, taken) & MASK[width_of(frame, i.args[1])])
        when :ireduce, :uextend, :bitcast then assign(frame, i.results[0], read(frame, i.args[0]))
        when :sextend
          bits = BITS.fetch(frame.types.of(i.args[0]))
          assign(frame, i.results[0], signed(read(frame, i.args[0]), bits == 8 ? 8 : 32))
        # Inst::BINOPS, written out.
        when :iadd, :isub, :imul, :udiv, :sdiv, :urem, :srem, :band, :bor, :bxor, :ishl, :ushr, :sshr, :rotr
          assign(frame, i.results[0], binop(frame, i))
        # Inst::BITOPS, written out.
        when :ctz, :clz, :popcnt, :bswap then assign(frame, i.results[0], bitop(frame, i))
        when :sadd_overflow, :ssub_overflow, :smul_overflow then step_overflow(frame, i)
        when :umul_add
          x, y, a, b = i.args.map { |v| read(frame, v) }
          wide = (x * y) + a + b
          assign(frame, i.results[0], wide & MASK[64])
          assign(frame, i.results[1], wide >> 64)
        # Inst::FBINOPS and Inst::FUNOPS, written out.
        when :fadd, :fsub, :fmul, :fdiv, :fneg, :fabs, :sqrt, :floor, :ceil, :trunc, :nearest,
             :fcvt_from_sint, :fcvt_to_sint_sat
          assign(frame, i.results[0], float_op(frame, i))
        when :ffma then assign(frame, i.results[0], to_bits(FMA.call(*i.args.map { |v| to_f64(read(frame, v)) })))
        when :fcmp then assign(frame, i.results[0], float_compare(frame, i) ? 1 : 0)
        # Here, the gate word register is the gate word in memory. Each writer
        # stores the word before it sets the register.
        when :gates then assign(frame, i.results[0], @memory.read(address_of(GATES), 8))
        when :gates_set, :gates_enter then nil
        else raise Refused, "no interpretation for #{i.op}"
        end
      end

      GATES = "zr_static_gates"

      #: (String name) -> Integer
      def slot_index(name) = Integer(name.delete_prefix("ss"))

      #: (Frame frame, Inst i) -> void
      def step_load(frame, i)
        width = Types::WIDTH.fetch(i.type) { raise Refused, "load.#{i.type}" }
        assign(frame, i.results[0], @memory.read(read(frame, i.args[0]) + i.offset, width))
      end

      #: (Frame frame, Inst i) -> void
      def step_store(frame, i)
        width = Types::WIDTH.fetch(frame.types.of(i.args[0]))
        @memory.write(read(frame, i.args[1]) + i.offset, width, read(frame, i.args[0]) & MASK[width * 8])
      end

      #: (Frame frame, Inst i) -> bool
      def compare(frame, i)
        bits = width_of(frame, i.args[0])
        a = read(frame, i.args[0])
        b = read(frame, i.args[1])
        cond = i.cond or raise "#{i.op} has no condition"
        a, b = signed(a, bits), signed(b, bits) if cond.start_with?("s")
        case cond
        when "eq" then a == b
        when "ne" then a != b
        when "slt", "ult" then a < b
        when "sle", "ule" then a <= b
        when "sgt", "ugt" then a > b
        when "sge", "uge" then a >= b
        else raise Refused, "no such condition: #{i.cond}"
        end
      end

      # The two-operand integer instructions. Division by zero gives zero,
      # as `udiv` and `sdiv` do. A shift uses its amount modulo the width, as
      # the register forms do.
      # The return is untyped: the `case` has no `else`, but `step` sends only these opcodes.
      #: (Frame frame, Inst i) -> untyped
      def binop(frame, i)
        bits = width_of(frame, i.args[0])
        mask = MASK[bits]
        a = read(frame, i.args[0])
        b = read(frame, i.args[1])
        sa = signed(a, bits)
        sb = signed(b, bits)
        case i.op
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

      # Division that truncates toward zero, as on arm64. The Ruby `/`
      # operator rounds down, which is different.
      #: (Integer a, Integer b) -> Integer
      def quotient(a, b) = (a < 0) == (b < 0) ? a.abs / b.abs : -(a.abs / b.abs)

      #: (Frame frame, Inst i) -> void
      def step_overflow(frame, i)
        bits = width_of(frame, i.args[0])
        raise Refused, "smul_overflow on #{frame.types.of(i.args[0])}" if i.op == :smul_overflow && bits != 64

        a = signed(read(frame, i.args[0]), bits)
        b = signed(read(frame, i.args[1]), bits)
        exact = case i.op
                when :sadd_overflow then a + b
                when :ssub_overflow then a - b
                else a * b
                end
        top = 1 << (bits - 1)
        assign(frame, i.results[0], exact & MASK[bits])
        assign(frame, i.results[1], exact < -top || exact >= top ? 1 : 0)
      end

      # The bit operations, as wide as the operand. The count of zeros in
      # zero is the width.
      # The return is untyped, as in `binop`: `step` sends only these
      # opcodes.
      #: (Frame frame, Inst i) -> untyped
      def bitop(frame, i)
        bits = width_of(frame, i.args[0])
        a = read(frame, i.args[0]) & MASK[bits]
        case i.op
        when :ctz then a.zero? ? bits : (a & -a).bit_length - 1
        when :clz then bits - a.bit_length
        when :popcnt then a.to_s(2).count("1")
        when :bswap then [a].pack(bits == 64 ? "Q>" : "L>").unpack1(bits == 64 ? "Q<" : "L<")
        end
      end

      # `fcvt_to_sint_sat` saturates and gives zero for NaN, as `fcvtzs`
      # does. All other float instructions use Ruby on the same bits.
      # The return is untyped, as in `binop`.
      #: (Frame frame, Inst i) -> untyped
      def float_op(frame, i)
        return to_bits(signed(read(frame, i.args[0]), width_of(frame, i.args[0])).to_f) if i.op == :fcvt_from_sint

        a = to_f64(read(frame, i.args[0]))
        return saturate(a) & MASK[64] if i.op == :fcvt_to_sint_sat

        case i.op
        when :fadd, :fsub, :fmul, :fdiv
          b = to_f64(read(frame, i.args[1]))
          to_bits(a.public_send(FLOAT_BINOPS.fetch(i.op), b))
        when :fneg then to_bits(-a)
        when :fabs then to_bits(a.abs)
        when :sqrt then to_bits(a.negative? ? Float::NAN : Math.sqrt(a))
        when :floor then rounded(a) { a.floor }
        when :ceil then rounded(a) { a.ceil }
        when :trunc then rounded(a) { a.truncate }
        when :nearest then rounded(a) { a.round(half: :even) }
        end
      end

      # The bits of `a` rounded to the integer that the block gives. A zero
      # has the sign of `a`, as the machines' instructions give it.
      #: (Float a) { () -> Integer } -> Integer
      def rounded(a)
        return to_bits(a) unless a.finite?

        n = yield
        n.zero? ? to_bits(a) & (1 << 63) : to_bits(n.to_f)
      end

      #: (Float a) -> Integer
      def saturate(a)
        return 0 if a.nan?

        a.clamp(-(1 << 63).to_f, ((1 << 63) - 1).to_f).truncate.clamp(-(1 << 63), (1 << 63) - 1)
      end

      # All conditions except `ne` give false for an unordered pair. Ruby
      # comparisons also give false for NaN.
      #: (Frame frame, Inst i) -> bool
      def float_compare(frame, i)
        a = to_f64(read(frame, i.args[0]))
        b = to_f64(read(frame, i.args[1]))
        case i.cond
        when "eq" then a == b
        when "ne" then a != b
        when "lt" then a < b
        when "le" then a <= b
        when "gt" then a > b
        when "ge" then a >= b
        else raise Refused, "no such float condition: #{i.cond}"
        end
      end

      # --- calls --------------------------------------------------------

      #: (Frame frame, Types t, Inst i) -> void
      def step_call(frame, t, i)
        callee = t.callee_named(i.callee) or raise Refused, "no callee #{i.callee}"
        apply(frame, i, callee.symbol, t.sig_named(callee.sig))
      end

      #: (Frame frame, Types t, Inst i) -> void
      def step_call_indirect(frame, t, i)
        sig = t.sig_named(i.callee)
        at = read(frame, i.args[0])
        symbol = @symbol_at[at] or raise Trapped, format("a call through 0x%x, which is not a function", at)
        apply(frame, i, symbol, sig, i.args.drop(1))
      end

      #: (Frame frame, Inst i, String symbol, Sig sig, ?Array[untyped] args) -> void
      def apply(frame, i, symbol, sig, args = i.args)
        raise Refused, "a call with more than eight arguments" if args.size > REGISTER_ARGS

        raw = dispatch(symbol, args.map { |v| read(frame, v) })
        return if i.results.empty?

        # A result narrower than a word has zeros in the high bits.
        assign(frame, i.results[0], BITS.fetch(sig.ret) == 64 ? raw.to_i : raw.to_i & MASK[32])
      end

      #: (String symbol, Array[Integer] args) -> Integer
      def dispatch(symbol, args)
        f = @functions[symbol]
        return invoke(f, args) if f
        return @host.call(symbol, args) if @host.knows?(symbol)
        raise Refused, "#{symbol} is machine code, not IR" if @raw.include?(symbol)

        raise Refused, "nothing in this unit or the host defines #{symbol}"
      end
    end
  end
end
