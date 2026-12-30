# frozen_string_literal: true

module Zr
  module IR
    # The first byte of a value name. Each entity name is a sigil and a
    # number, and only a value name starts with `v`.
    VALUE_SIGIL = "v".ord

    # Whether `name` is a value name. Only values have names that start
    # with `v`: a block is `block0`, a global `gv0`, a slot `ss0`, a callee
    # `fn0` and a signature `sig0`.
    #
    # This compares one byte and does not use `start_with?`, because that
    # method takes `*prefixes` and makes an Array at each call. The
    # compiler calls this method more than any other: 19 million times in
    # one cold runtime build.
    #: (untyped name) -> bool
    def self.value?(name) = name.is_a?(String) && name.getbyte(0) == VALUE_SIGIL

    # One instruction, with only the opcodes that zr emits: an opcode, its
    # type (`iadd.i64`, or none), its operands, its results, and the fields
    # of the control and memory forms.
    #
    # Operands are value names (`"v3"`), block names (`"block2"`), entity
    # names (`"fn0"`, `"gv1"`, `"ss2"`) or an Integer immediate.
    #
    # The IR defines the result of each opcode. Each backend and the
    # interpreter must give the same result (test/native/fixtures.rb
    # `divide` tests this):
    #
    # - i8 and i32 arithmetic is 32 bits wide, and i64 is 64 bits wide.
    # - `udiv` and `sdiv` by zero give 0; `urem` and `srem` by zero give
    #   the dividend.
    # - The most negative number `sdiv` -1 wraps to itself, and `srem` -1
    #   gives 0.
    # - A shift uses its amount modulo the width.
    # - `ctz` and `clz` of zero give the width; `popcnt` counts the set
    #   bits; `bswap` reverses the bytes. All four are as wide as their
    #   operand, which is i32 or i64.
    # - `umul_add x, y, a, b` is `x * y + a + b` of four unsigned i64
    #   values, which always fits 128 bits: the low half and the high half.
    # - `ffma x, y, z` is `x * y + z` of three f64 values, rounded once. Its
    #   callee is the kernel's function that gives the same result, for a
    #   machine with no such instruction.
    # - A function takes, and a call passes, at most `REGISTER_ARGS` values.
    #   A call to a wasm import passes all the arguments of the import,
    #   because no native backend makes such a call.
    class Inst
      # Opcodes that end a block. A `switch` is a jump table: its first
      # operand is an integer value, the others are its keys (Integers,
      # masked to the value's type, in rising order), and its targets are
      # the default and then one target for each key. Like a `brif`, it
      # passes no block arguments.
      TERMINATORS = %i[jump brif switch return].freeze #: Array[op]
      # Opcodes with two results, of which the second one is a flag.
      PAIRS = %i[sadd_overflow ssub_overflow smul_overflow].freeze #: Array[op]
      # The two-operand integer opcodes with one result.
      BINOPS = %i[iadd isub imul udiv sdiv urem srem band bor bxor ishl ushr sshr rotr].freeze #: Array[op]
      # The shifts, and the rotation to the right. Their amount can be any integer width.
      SHIFTS = %i[ishl ushr sshr rotr].freeze #: Array[op]
      # The opcodes whose operands can change places.
      COMMUTATIVE = %i[iadd imul band bor bxor].freeze #: Array[op]
      # The one-operand integer opcodes: the bit operations.
      BITOPS = %i[ctz clz popcnt bswap].freeze #: Array[op]
      # The comparison conditions.
      CONDS = %w[eq ne slt sle sgt sge ult ule ugt uge].freeze
      # The f64 opcodes with two operands, three and one.
      FBINOPS = %i[fadd fsub fmul fdiv].freeze #: Array[op]
      FMAS = %i[ffma].freeze #: Array[op]
      # The kernel's def that gives the result of an `ffma` in software.
      SOFT_FMA = "zr_fma"
      FUNOPS = %i[fneg fabs sqrt floor ceil trunc nearest].freeze #: Array[op]
      # Float comparisons: false when either side is NaN, except `ne`.
      FCONDS = %w[eq ne lt le gt ge].freeze
      # The conversions between i64 and f64: by value, and by bits.
      CONVERSIONS = %i[fcvt_from_sint fcvt_to_sint_sat bitcast].freeze #: Array[op]
      # The gate word. The kernel keeps it in its own register (`x28`; a
      # global on wasm). `gates` reads it. `gates_set` writes it after a
      # store of the word. `gates_enter` loads it where foreign code enters
      # compiled code; at return, the register gets back the value of the
      # foreign code.
      GATES = %i[gates gates_set gates_enter].freeze #: Array[op]

      # What `flags` says of a load or a store: it does not trap, and its
      # address is aligned. The lowering marks three kinds of stores with
      # what they tell of the function's record (`Passes::Records`): a slot
      # is free from here, the record becomes the top of its chain, and the
      # frame before it does. A fourth mark says that the value is not a
      # cell (a fixnum). To all other code they are stores.
      ACCESS = "notrap aligned"
      CLEAR = "clear"
      PLAIN = "plain"
      LINK = "link"
      UNLINK = "unlink"

      # `region`: for a load or a store, the `IR::Effects` region of the
      # word, or nil when the lowering does not know it.
      attr_accessor :op #: op
      attr_accessor :type #: String?
      attr_accessor :args #: Array[untyped]
      attr_accessor :results #: Array[String]
      attr_accessor :cond #: String?
      attr_accessor :offset #: Integer
      # `targets` is nil for an instruction that is not a terminator. Each
      # reader checks the opcode or uses `&.` first, so its type leaves out
      # nil.
      attr_accessor :targets #: Array[[String, Array[String]]]
      attr_accessor :callee #: String?
      attr_accessor :flags #: String?
      attr_accessor :region #: region?

      # @rbs op: op
      # @rbs type: String?
      # @rbs args: Array[untyped]
      # @rbs results: Array[String]
      # @rbs cond: String?
      # @rbs offset: Integer
      # @rbs targets: Array[[String, Array[String]]]?
      # @rbs callee: String?
      # @rbs flags: String?
      # @rbs region: region?
      # @rbs return: void
      def initialize(op, type: nil, args: [], results: [], cond: nil, offset: 0, targets: nil, callee: nil, flags: nil,
                     region: nil)
        @op = op
        @type = type
        @args = args
        @results = results
        @cond = cond
        @offset = offset
        @targets = targets #: Array[[String, Array[String]]]
        @callee = callee
        @flags = flags
        @region = region
      end

      #: () -> bool
      def terminator?
        TERMINATORS.include?(@op)
      end
    end
  end
end
