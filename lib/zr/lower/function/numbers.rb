# frozen_string_literal: true

module Zr
  class Lower
    class Function
      # What an operator takes: the Value, and with it a double, when the
      # code can have one. The number is the double when the Value is
      # QUNDEF. When the Value is a constant, the number is both of them.
      # @rbs skip -- typed in sig/zr/lower/function/numbers.rbs
      Operand = Data.define(:value, :double)

      # Floats that are not Values. An operator works on doubles, and its
      # result goes on as a double: to the operator that takes it, or to a
      # local. It becomes a Value only where the code needs one, for example
      # for a call, a return or an Array. `Hir::Kinds` guesses which
      # operators and locals get Floats, so each place here also takes any
      # other Value.
      #
      # A local that is best kept as a double (`Hir::Kinds#doubles`) has two
      # words in the record: its slot, and a double after all the slots.
      # The slot has QUNDEF while the double is the local's value. So a
      # write of a plain Value is a store into the slot, as for any local,
      # and only a read has to look. The collector never reads the doubles.
      # @rbs module-self: Function
      module Numbers
        # @rbs @def: Hir::owner?
        # @rbs @doubles: Hash[Integer, Integer]
        # @rbs @f: IR::Function
        # @rbs @has_env: bool
        # @rbs @inline_scope: Iterators::InlineScope?
        # @rbs @kind: Function::kind
        # @rbs @l: Lower
        # @rbs @locals: Array[Symbol]
        # @rbs @nvalues: Integer
        # @rbs @own_doubles: Integer
        # @rbs @qnil: String
        # @rbs @rec: String
        # @rbs @record: String

        # The bits of +0.0 as a flonum (lib/zr/runtime/kernel/float.rb).
        FLONUM_ZERO = 0x8000000000000002 - (1 << 64) #: Integer
        # The least biased exponent whose doubles all fit a flonum, and how
        # many there are. The kernel makes the few flonums below them.
        FLONUM_LEAST = 0x301
        FLONUM_RANGE = 0x1FF
        # Every Integer up to this one has a double of its own.
        EXACT = 1 << 53 #: Integer

        private

        # The value of `node` for an operator, or for a local that the record
        # keeps as a double. With `shared`, it is for a second local: then
        # both locals have the same object, if the number is one.
        #: (Hir::node? node, ?shared: bool) -> Operand
        def number(node, shared: false)
          node = Inline.single(node)
          return Operand.new(expr(node), nil) unless double?(node)

          case node
          when Hir::Literal
            float = node.value #: Float
            float_constant(float)
          when Hir::Local, Hir::Assign
            slot = double_slot(node) #: Integer
            write_number(slot, number(node.value, shared: true)) if node.is_a?(Hir::Assign)
            shared ? shared_number(slot) : slot_number(slot)
          when Hir::Seq
            *before, last = node.stmts
            before.each { |statement| unused(statement) unless @f.terminated? }
            @f.terminated? ? Operand.new(@qnil, nil) : number(last, shared: shared)
          when Hir::If then branch_number(node, shared)
          else joined(node)
          end
        end

        # Whether `number` can give `node` as a double.
        #: (Hir::node? node) -> bool
        def double?(node)
          node = Inline.single(node)
          case node
          when Hir::Literal then node.value.is_a?(Float)
          when Hir::Local, Hir::Assign then !double_slot(node).nil?
          when Hir::Seq then double?(node.stmts.last)
          when Hir::If then double?(node.yes) || double?(node.no)
          when Hir::Send then math_site?(node) || (operator_site?(node) && float_result?(node))
          else false
          end
        end

        #: (Hir::If node, bool shared) -> Operand
        def branch_number(node, shared)
          merge, (value, double) = @f.block(%w[i64 f64]) #: [String, [String, String]]
          each_way(node) do |way|
            pair = words(way ? number(way, shared: shared) : Operand.new(@qnil, nil))
            @f.jump(merge, pair) unless @f.terminated?
          end
          switch(merge)
          Operand.new(value, double)
        end

        # The operator that `node` sends, for another operator or a local.
        #: (untyped node) -> Operand
        def joined(node)
          merge, (value, double) = @f.block(%w[i64 f64]) #: [String, [String, String]]
          operate(node) do |kind, v|
            @f.jump(merge, words(kind == :double ? Operand.new(qundef, v) : Operand.new(v, nil)))
          end
          switch(merge)
          Operand.new(value, double)
        end

        # `o` as the two words that a local has.
        #: (Operand o) -> [String, String]
        def words(o) = [slot_word(o), o.double || double_constant(0.0)]

        #: (Operand o) -> String
        def slot_word(o) = certain?(o) ? qundef : o.value

        # Whether `o` has its double in any case.
        #: (Operand o) -> bool
        def certain?(o) = !o.double.nil? && !@f.iconst_of(o.value).nil?

        #: (Float v) -> Operand
        def float_constant(v)
          word = flonum_word(v)
          Operand.new(word ? imm(word) : qundef, double_constant(v))
        end

        #: (Float v) -> String
        def double_constant(v)
          bits = [v].pack("E").unpack1("q<") #: Integer
          @f.bitcast("f64", imm(bits))
        end

        # --- locals that are doubles ----------------------------------------

        # Gives the locals of `owner`, a def or a block with its locals in
        # `slots`, their doubles in the record. The ones of an inline block
        # (`Iterators`) go after those of the scope itself. Two inline
        # blocks never run at the same time, so all use the same words.
        # Returns the slots that have a double now.
        #: (Hir::owner? owner, Hash[Symbol, Integer] slots) -> Array[Integer]
        def keep_doubles(owner, slots)
          kept = @l.kinds.doubles(owner).filter_map { |name| slots[name] }
          kept.each_with_index { |slot, i| @doubles[slot] = @own_doubles + i }
          record = @f.record
          last = value_offset(@nvalues + @own_doubles + kept.size)
          if record && last > record.doubles.end
            @f.resize(@record, last)
            @f.record = record.with(doubles: record.doubles.begin...last)
          end
          kept
        end

        # For each local of a def, the offset of its double in the record, or
        # 0. A trap's String command finds the locals with it
        # (`zr_trap_binding`).
        #: () -> Array[Integer]
        def double_offsets
          return [] if @kind != :def || @doubles.empty?

          @locals.each_index.map { |slot| @doubles.key?(slot) ? double_offset(slot) : 0 }
        end

        # The locals in `slots` have no double yet.
        #: (Array[Integer] slots) -> void
        def clear_doubles(slots)
          slots.each { |slot| @f.store(double_constant(0.0), @rec, double_offset(slot), mark: IR::Inst::CLEAR) }
        end

        # The offset in the record of the double of the local in `slot`.
        #: (Integer slot) -> Integer
        def double_offset(slot) = value_offset(@nvalues + @doubles.fetch(slot))

        # The slot of a local of this function, or of the block that runs
        # inline, if the local has a double. Else nil.
        #: (Hir::Local | Hir::Assign node) -> Integer?
        def double_slot(node)
          return if @doubles.empty?

          depth = node.depth
          depth -= 1 if @inline_scope
          return if depth.positive? || (depth.zero? && @has_env)

          slot = slot_at(node)
          slot if @doubles.key?(slot)
        end

        #: (Integer slot) -> Operand
        def slot_number(slot)
          Operand.new(@f.fetch("i64", @rec, value_offset(slot)), @f.fetch("f64", @rec, double_offset(slot)))
        end

        # The local in `slot` as a Value. A Float that is no flonum becomes
        # an object here, and stays in the local: each read gives the same
        # object, as in ruby.
        #: (Integer slot) -> String
        def slot_value(slot)
          o = slot_number(slot)
          double = o.double #: String
          box = @f.label
          keep = @f.label
          merge, (v,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(unboxed?(o), box, keep)
          switch(keep)
          @f.jump(merge, [o.value])
          switch(box)
          @f.jump(merge, [float_value(double) { |made| @f.store(made, @rec, value_offset(slot)) }])
          switch(merge)
          v
        end

        # The local in `slot`, for another local. A Float that is no flonum
        # becomes an object here, which both locals have then.
        #: (Integer slot) -> Operand
        def shared_number(slot)
          o = slot_number(slot)
          double = o.double #: String
          loose = @f.label
          other = @f.aside(@f.label)
          heap = @f.aside(@f.label)
          same = @f.label
          merge, (value,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(unboxed?(o), loose, same)
          switch(loose)
          bits = @f.bitcast("i64", double)
          @f.brif(flonum_bits?(bits), same, other)
          switch(other)
          @f.brif(@f.icmp("eq", bits, imm(0)), same, heap)
          switch(heap)
          made = kernel("zr_float_new", double)
          @f.store(made, @rec, value_offset(slot))
          @f.jump(merge, [made])
          switch(same)
          @f.jump(merge, [o.value])
          switch(merge)
          Operand.new(value, double)
        end

        #: (Integer slot, Operand o) -> void
        def write_number(slot, o)
          double = o.double
          @f.store(slot_word(o), @rec, value_offset(slot))
          @f.store(double, @rec, double_offset(slot), mark: IR::Inst::PLAIN) if double
        end

        # --- from Values to doubles, and back -------------------------------

        # Whether the number is only in the double of `o`.
        #: (Operand o) -> String
        def unboxed?(o) = @f.icmp("eq", o.value, qundef)

        #: (String v) -> String
        def fixnum?(v) = @f.icmp("ne", @f.band(v, imm(1)), imm(0))

        #: (String v) -> String
        def flonum?(v) = @f.icmp("eq", @f.band(v, imm(3)), imm(2))

        # Whether a double has the fixnum `v` exactly.
        #: (String v) -> String
        def exact?(v) = @f.icmp("ult", @f.iadd(@f.sshr(v, imm(1)), imm(EXACT)), imm(EXACT * 2))

        # The number `o` as a double. `kinds` (`Hir::Kinds`) tells what comes
        # first. An Integer counts unless `strict`, and with `exact` only one
        # that a double has exactly. All else goes to `slow`. An operand that
        # can be a double already is one nearly always, so the ways of its
        # Value are aside.
        #: (Operand o, Integer kinds, String slow, strict: bool, exact: bool) -> String
        def double_of(o, kinds, slow, strict:, exact:)
          have = o.double
          return have if have && certain?(o)

          v = o.value
          known = integer_constant(v) unless strict
          return known if known

          merge, (double,) = @f.block(["f64"]) #: [String, [String]]
          give_if(unboxed?(o), merge, @f.aside(@f.label)) { have } if have
          tests = strict ? %i[flonum] : %i[flonum fixnum]
          tests.reverse! if kinds == Hir::Kinds::INTEGER
          tests.each do |kind|
            rest = @f.label
            @f.cold(rest) if kind == tests.last
            if kind == :flonum
              give_if(flonum?(v), merge, rest) { flonum_double(v) }
            else
              whole = exact ? @f.band(fixnum?(v), exact?(v)) : fixnum?(v)
              give_if(whole, merge, rest) { @f.fcvt_from_sint(@f.sshr(v, imm(1))) }
            end
          end
          heap_double(v, merge, slow)
          switch(merge)
          double
        end

        # Goes to `merge` with the value of the block when `test` is true.
        # Else the code after this goes on in `rest`.
        #: (String test, String merge, String rest) { () -> String } -> void
        def give_if(test, merge, rest)
          given = @f.label
          @f.brif(test, given, rest)
          switch(given)
          @f.jump(merge, [yield])
          switch(rest)
        end

        # Goes to `merge` with the double of the Float `v` that is an object.
        # Any other value goes to `slow`.
        #: (String v, String merge, String slow) -> void
        def heap_double(v, merge, slow)
          cell = @f.cold(@f.label)
          float = @f.cold(@f.label)
          @f.brif(cellp(v), cell, slow)
          switch(cell)
          type = @f.band(header(v), imm(@l.const("T_MASK")))
          @f.brif(@f.icmp("eq", type, imm(@l.const("T_FLOAT"))), float, slow)
          switch(float)
          @f.jump(merge, [@f.fetch("f64", v, off(@l.layout("RFloat"), "bits"), region: :heap)])
        end

        # The double of a constant that is a small Integer, or nil.
        #: (String v) -> String?
        def integer_constant(v)
          word = @f.iconst_of(v)
          return if word.nil? || word.even?

          n = word >> 1
          double_constant(n.to_f) if n.abs <= EXACT
        end

        # The double of the flonum `v`: `zr_float_value`'s rotation, and +0.0
        # for the flonum zero.
        #: (String v) -> String
        def flonum_double(v) = @f.bitcast("f64", flonum_bits(v))

        #: (String v) -> String
        def flonum_bits(v)
          x = @f.iadd(v, @f.sshr(v, imm(63)))
          rotated = @f.bor(@f.ushr(x, imm(3)), @f.ishl(x, imm(61)))
          @f.csel(@f.icmp("eq", v, imm(FLONUM_ZERO)), imm(0), rotated)
        end

        # Whether the double with these bits is a flonum, for nearly all that
        # are one: the exponent alone decides.
        #: (String bits) -> String
        def flonum_bits?(bits)
          exponent = @f.ushr(@f.iadd(bits, bits), imm(53))
          @f.icmp("ult", @f.isub(exponent, imm(FLONUM_LEAST)), imm(FLONUM_RANGE))
        end

        # The Float of the double `double`: a flonum (`zr_float_new`'s
        # rotation), the flonum zero, or a new object, which the block gets.
        #: (String double) ?{ (String) -> void } -> String
        def float_value(double)
          bits = @f.bitcast("i64", double)
          other = @f.label
          heap = @f.aside(@f.label)
          merge, (value,) = @f.block(["i64"]) #: [String, [String]]
          give_if(flonum_bits?(bits), merge, other) do
            rotated = @f.bor(@f.ishl(bits, imm(3)), @f.ushr(bits, imm(61)))
            @f.bxor(@f.bor(rotated, imm(3)), imm(1))
          end
          give_if(@f.icmp("eq", bits, imm(0)), merge, heap) { imm(FLONUM_ZERO) }
          made = kernel("zr_float_new", double)
          yield made if block_given?
          @f.jump(merge, [made])
          switch(merge)
          value
        end

        # `o` as a Value, in code that runs rarely.
        #: (Operand o) -> String
        def boxed(o)
          double = o.double
          known = @f.iconst_of(o.value)
          return o.value if double.nil? || (known && known != @l.const("QUNDEF"))
          return kernel("zr_float_new", double) if known

          merge, (value,) = @f.block(["i64"]) #: [String, [String]]
          give_if(unboxed?(o), merge, @f.label) { kernel("zr_float_new", double) }
          @f.jump(merge, [o.value])
          switch(merge)
          value
        end
      end
    end
  end
end
