# frozen_string_literal: true
# typed: false

# `Sends` for the operators: what a site does itself with small Integers
# and with doubles while the core's methods have their gates clear, and
# the call for all else.

module Zr
  class Lower
    class Function
      module Sends
        # @type instance: Function

        private

        # Whether the site of `node` does an operator itself: one of OPS or
        # UNARY with plain operands. A traced program sends each operator, so
        # a :c_call sees it. An operator that the core calls by name has no
        # fast path (`funcall?`).
        #: (Hir::Send node) -> bool
        def operator_site?(node)
          return false if node.block || node.kwargs || node.write || node.vcall || node.safe || owner_using?(node) || traced? || funcall?(node)
          return false if one_time? && !native_operators?

          case node.args.size
          when 0 then UNARY.key?(node.name) && explicit?(node)
          when 1 then OPS.key?(node.name) && !node.args.first.is_a?(Hir::Splat)
          else false
          end
        end

        # Runs an operator (`operator_site?`) or a square root (`root?`).
        # Each way through the site ends in the block, which gets what the
        # way has: a `:value`, a `:double`, or the condition of a `:test`.
        #: (Hir::Send node) { (Symbol, String) -> void } -> void
        def operate(node, &)
          if node.name == :sqrt then root(node, &)
          elsif node.args.empty? then unary(node, &)
          else operator(node, &)
          end
        end

        # What `operate` gives, as a Value.
        #: (Hir::Send node) -> String
        def operated(node)
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          operate(node) do |kind, v|
            v = float_value(v) if kind == :double
            v = ruby_bool(v) if kind == :test
            @f.jump(merge, [v])
          end
          switch(merge)
          result
        end

        # `a < b` and the other comparisons as a test (`Control#jump_if`),
        # which branches on the comparison itself: no true or false is made
        # only to be tested again (for example, fib's `n < 2` or a loop's
        # `i < n`).
        #: (Hir::Send node, String yes, String no) -> void
        def relation_jump(node, yes, no)
          operate(node) { |kind, v| @f.brif(kind == :test ? v : truthy(v), yes, no) }
        end

        # Whether `relation_jump` takes `node`: a comparison, unless it is an
        # identity test (`identity?`).
        #: (Hir::Send node) -> bool
        def relation_test?(node)
          RELATIONS.key?(node.name) && operator_site?(node) && !identity?(node)
        end

        # An operator with an argument. The site does it for two fixnums, and
        # for doubles, in the order that `common_way` gives. All other
        # operands, and all operands while a gate is set, make the call.
        # Equality also uses the call for other operands: `1 == obj` sends
        # `obj == 1`.
        #: (Hir::Send node) { (Symbol, String) -> void } -> void
        def operator(node, &)
          op = node.name
          common = common_way(node)
          floats = common != :integers || float_path?(node)
          a, b = site_operands(node, numbers: floats && !(native_operators? && %i[== !=].include?(op)))
          slow = @f.cold(@f.label)
          unless common == :doubles
            fast = @f.label
            rest = floats ? @f.label : slow
            @f.aside(rest) if floats && common == :integers
            @f.brif(@f.band(fixnums?(a.value, b.value), gate_clear(OPS.fetch(op))), fast, rest)
            switch(fast)
            relation = RELATIONS[op]
            relation ? yield(:test, @f.icmp(relation, a.value, b.value)) : yield(:value, fast_path(op, a.value, b.value, slow))
            switch(rest) if floats
          end
          float_operator(node, common, a, b, slow, &) if floats
          switch(slow)
          native_equality(node, a.value, b.value) { |equal| yield :test, equal }
          yield :value, sent(node, [a, b])
        end

        # What the operator `node` probably gets: at least one Float
        # (`:doubles`), a Float or two Integers (`:either`), or two Integers
        # (`:integers`), which is also the way when the code does not tell.
        #: (Hir::Send node) -> Symbol
        def common_way(node)
          left, right = @l.kinds.operands(node)
          float = Hir::Kinds::FLOAT
          return :integers unless FLOAT_OPS.key?(node.name) && (left | right).anybits?(float)
          # The receiver can be any object whose class has the operator.
          return :integers if left.zero? && @l.hints.known?(node.name)

          left == float || right == float ? :doubles : :either
        end

        # The operator on doubles. One of the operands is a Float here, the
        # other one is a Float or an Integer. A comparison is as in ruby:
        # false with a NaN, and exact with an Integer.
        #: (Hir::Send node, Symbol common, Operand a, Operand b, String slow) { (Symbol, String) -> void } -> void
        def float_operator(node, common, a, b, slow)
          operation = FLOAT_OPS.fetch(node.name).first
          x, y = common == :integers ? rare_doubles(node.name, a, b, slow) : doubles(node, common, a, b, slow)
          if operation.is_a?(String) then yield :test, @f.fcmp(operation, x, y)
          elsif node.name == :/ then yield :double, quotient(x, y, node.args.first)
          else yield :double, @f.fbinop(operation, x, y)
          end
        end

        # The operands as doubles, when a Float is common: a test for each
        # operand, with the most probable one first.
        #: (Hir::Send node, Symbol common, Operand a, Operand b, String slow) -> [String, String]
        def doubles(node, common, a, b, slow)
          operation, gate = FLOAT_OPS.fetch(node.name)
          go = @f.label
          @f.brif(gates_clear(OPS.fetch(node.name), gate), go, slow)
          switch(go)
          left, right = @l.kinds.operands(node)
          exact = operation.is_a?(String)
          # Two Integers never come here: they were tested before, or the
          # operand that the code makes only Floats for refuses them.
          only = common == :doubles ? Hir::Kinds::FLOAT : nil
          x = double_of(a, left, slow, strict: left == only, exact: exact)
          [x, double_of(b, right, slow, strict: right == only, exact: exact)]
        end

        # The operands as doubles, in code that probably does not run: one
        # test for both. Both are flonums, or one is a flonum and the other a
        # fixnum (within 2^53 for a comparison).
        #: (Symbol op, Operand a, Operand b, String slow) -> [String, String]
        def rare_doubles(op, a, b, slow)
          operation, gate = FLOAT_OPS.fetch(op)
          go = @f.label
          numbers = [a, b].map { |o| either_way(o) { |v| number?(v, exact: operation.is_a?(String)) } }.reduce { |x, y| @f.band(x, y) }
          some_float = [a, b].map { |o| either_way(o) { |v| flonum?(v) } }.reduce { |x, y| @f.bor(x, y) }
          @f.brif(@f.band(@f.band(numbers, some_float), gates_clear(OPS.fetch(op), gate)), go, slow)
          switch(go)
          x = rare_double(a)
          [x, rare_double(b)]
        end

        # Whether the number of `o` is in its double, or its Value passes the
        # test in the block.
        #: (Operand o) { (String) -> String } -> String
        def either_way(o)
          test = yield o.value
          o.double ? @f.bor(unboxed?(o), test) : test
        end

        # The double of `o`, a flonum, a fixnum or a double, with no branch.
        #: (Operand o) -> String
        def rare_double(o)
          v = o.value
          converted = @f.bitcast("i64", @f.fcvt_from_sint(@f.sshr(v, imm(1))))
          bits = @f.csel(flonum?(v), flonum_bits(v), converted)
          double = o.double
          bits = @f.csel(unboxed?(o), @f.bitcast("i64", double), bits) if double
          @f.bitcast("f64", bits)
        end

        # `x / y` as ruby has it: 0.0 / 0.0 is a NaN with a clear sign, on
        # each processor.
        #: (String x, String y, Hir::node? divisor) -> String
        def quotient(x, y, divisor)
          divisor = Inline.single(divisor)
          literal = divisor.value if divisor.is_a?(Hir::Literal)
          return @f.fbinop(:fdiv, x, y) if literal.is_a?(Numeric) && !literal.zero?

          merge, (q,) = @f.block(["f64"]) #: [String, [String]]
          give_if(@f.fcmp("ne", y, double_constant(0.0)), merge, @f.cold(@f.label)) { @f.fbinop(:fdiv, x, y) }
          @f.jump(merge, [kernel("zr_float_div", x, y)])
          switch(merge)
          q
        end

        # The receiver and the argument of a site, in order. While an argument
        # that can collect runs, the receiver waits in the slot that the send
        # has for it (`Scope.staging` counts it). With `numbers`, an operand
        # that is a double stays one.
        #: (Hir::Send node, numbers: bool) -> [Operand, Operand]
        def site_operands(node, numbers:)
          recv = node.recv || Hir::SelfRef.new(node.line)
          arg = node.args.first
          read = ->(part) { numbers ? number(part) : Operand.new(expr(part), nil) }
          a = read.call(recv)
          return [a, read.call(arg)] if recv.is_a?(Hir::SelfRef) || @f.iconst_of(a.value) || plain_read?(arg, numbers)

          base = reserve(1)
          @f.store(a.value, @rec, value_offset(base))
          b = read.call(arg)
          held = @f.fetch("i64", @rec, value_offset(base))
          release(base)
          [Operand.new(held, a.double), b]
        end

        # Whether to read `node` runs no code and makes no object: a local,
        # self or an immediate literal. A local that is a double becomes an
        # object when it is read as a Value.
        #: (Hir::node? node, bool numbers) -> bool
        def plain_read?(node, numbers)
          node = Inline.single(node)
          case node
          when Hir::SelfRef then true
          when Hir::Local then numbers || double_slot(node).nil?
          when Hir::Literal then Inline.immediate_literal?(node.value) || (numbers && node.value.is_a?(Float))
          else false
          end
        end

        # The send of an operator. The operands go into their slots first, so
        # a Float that is made for one of them does not free the other one.
        #: (Hir::Send node, Array[Operand] operands) -> String
        def sent(node, operands)
          value = :value.to_proc #: ^(untyped) -> String
          staged(operands, evaluate: value) do |slots, base|
            operands.each_with_index do |o, i|
              v = boxed(o)
              @f.store(v, @rec, value_offset(base + i)) unless v == o.value
            end
            result = dispatch(node, @f.fetch("i64", slots), @f.iadd(slots, imm(8)), imm(operands.size - 1))
            deactivate(node)
            result
          end
        end

        # In the core library, `==` and `!=` answer natively for the values
        # that CRuby's C compares natively (zr_native_eq_kind). The block
        # takes the answer as a condition, and the send follows for all
        # other operands.
        #: (Hir::Send node, String recv, String arg) { (String) -> void } -> void
        def native_equality(node, recv, arg)
          return unless native_operators? && %i[== !=].include?(node.name)

          kind = kernel("zr_native_eq_kind", recv, arg)
          answered = @f.label
          sent = @f.label
          @f.brif(@f.icmp("ne", kind, imm(0)), answered, sent)
          switch(answered)
          yield @f.icmp(node.name == :== ? "eq" : "ne", kind, imm(1))
          switch(sent)
        end

        # In the core library, `<=>` of two fixnums answers natively while
        # Integer#<=> is ruby's own, as CRuby's OPTIMIZED_CMP does. All
        # other operands send it.
        #: (Hir::Send node, String recv, String argv) -> String
        def native_compare(node, recv, argv)
          arg = @f.fetch("i64", argv)
          fast = @f.label
          slow = @f.cold(@f.label)
          merge, (result,) = @f.block(["i64"]) #: [String, [String]]
          own = @f.icmp("eq", @f.band(@f.gates, imm(@l.const("GATE_CMP"))), imm(0))
          @f.brif(@f.band(fixnums?(recv, arg), own), fast, slow)
          switch(fast)
          less = @f.icmp("slt", recv, arg)
          more = @f.icmp("sgt", recv, arg)
          @f.jump(merge, [@f.csel(less, imm(-1), @f.csel(more, imm(3), imm(1)))])
          switch(slow)
          @f.jump(merge, [dispatch(node, recv, argv, imm(1))])
          switch(merge)
          result
        end

        # `recv.succ` and `-recv`: a fixnum's sum or difference while
        # Integer's method is not redefined, and for `-recv` also a Float
        # with the other sign.
        #: (Hir::Send node) { (Symbol, String) -> void } -> void
        def unary(node)
          kinds, = @l.kinds.operands(node)
          gate = FLOAT_UNARY[node.name]
          recv = node.recv
          a = gate ? number(recv) : Operand.new(expr(recv), nil)
          slow = @f.cold(@f.label)
          unless gate && kinds == Hir::Kinds::FLOAT
            fast = @f.label
            rest = gate ? @f.label : slow
            @f.aside(rest) if gate && kinds.nobits?(Hir::Kinds::FLOAT)
            @f.brif(@f.band(fixnum?(a.value), gate_clear(UNARY.fetch(node.name))), fast, rest)
            switch(fast)
            value = node.name == :succ ? @f.sadd_overflow(a.value, imm(2)) : @f.ssub_overflow(imm(2), a.value)
            yield :value, overflow_or(value, slow)
            switch(rest) if gate
          end
          if gate
            go = @f.label
            @f.brif(gate_clear(gate), go, slow)
            switch(go)
            yield :double, @f.funop(:fneg, double_of(a, kinds, slow, strict: true, exact: false))
          end
          switch(slow)
          yield :value, sent(node, [a])
        end

        # Whether `node` is `Math.sqrt(x)`, which the site computes itself.
        #: (Hir::Send node) -> bool
        def root?(node) = node.name == :sqrt && math_call?(node)

        # The square root of a number above zero, when the constant is Math,
        # and its functions and Integer#to_f are the core's. All else makes
        # the call.
        #: (Hir::Send node) { (Symbol, String) -> void } -> void
        def root(node)
          math, x = site_operands(node, numbers: true)
          slow = @f.cold(@f.label)
          heap = @f.label
          core = @f.label
          above = @f.label
          @f.brif(cellp(math.value), heap, slow)
          switch(heap)
          own = @f.icmp("eq", class_word(math.value), global("G_MATH_META"))
          @f.brif(@f.band(own, gates_clear("GATE_MATH", "GATE_INT_TO_F")), core, slow)
          switch(core)
          double = double_of(x, 0, slow, strict: false, exact: false)
          @f.brif(@f.fcmp("gt", double, double_constant(0.0)), above, slow)
          switch(above)
          yield :double, @f.funop(:sqrt, double)
          switch(slow)
          yield :value, sent(node, [math, x])
        end

        # Whether the site has a way for doubles, which is about forty
        # instructions, when no Float is known to come (`common_way`): an
        # operator that has one, unless an operand is an Integer literal in a
        # sum, a difference or a comparison. Those count and index much more
        # often than they get a Float (`x * 2` and `x / 2` keep the way).
        #: (Hir::Send node) -> bool
        def float_path?(node)
          return false unless FLOAT_OPS.key?(node.name)
          return true if %i[* /].include?(node.name)

          [node.recv, node.args.first].none? { |n| n.is_a?(Hir::Literal) && n.value.is_a?(Integer) }
        end

        # Whether the operator `node` can give a double.
        #: (Hir::Send node) -> bool
        def float_result?(node)
          return FLOAT_UNARY.key?(node.name) if node.args.empty?

          operation = FLOAT_OPS[node.name]&.first
          operation.is_a?(Symbol) && (common_way(node) != :integers || float_path?(node))
        end

        #: (String a, String b) -> String
        def fixnums?(a, b) = @f.icmp("ne", @f.band(@f.band(a, b), imm(1)), imm(0))

        # Whether `v` is a flonum or a fixnum, with `exact` one that a double
        # has exactly.
        #: (String v, exact: bool) -> String
        def number?(v, exact:)
          fix = fixnum?(v)
          fix = @f.band(fix, exact?(v)) if exact
          @f.bor(flonum?(v), fix)
        end

        # The tagged result of `op` on tagged fixnums `a` and `b`. A result
        # outside the fixnum range goes to `slow`.
        #: (Symbol op, String a, String b, String slow) -> String
        def fast_path(op, a, b, slow)
          one = imm(1)
          case op
          when :+ then overflow_or(@f.sadd_overflow(a, @f.isub(b, one)), slow)
          when :- then @f.bor(overflow_or(@f.ssub_overflow(a, b), slow), one)
          when :* then @f.bor(overflow_or(@f.smul_overflow(@f.sshr(a, one), @f.isub(b, one)), slow), one)
          when :/, :%
            # -2^62 / -1 is outside the fixnum range, so that pair uses the
            # call.
            x = @f.sshr(a, one)
            y = @f.sshr(b, one)
            unless_equal(y, 0, slow)
            unless_equal(y, -1, slow) if op == :/
            @f.bor(@f.ishl(floored(op, x, y), one), one)
          when :& then @f.band(a, b)
          when :| then @f.bor(a, b)
          when :^ then @f.bor(@f.bxor(a, b), one)
          when :>>
            # A shift of 63 or more, or a negative count, is not a right
            # shift of a fixnum, so it uses the call.
            k = @f.sshr(b, one)
            unless_unsigned_below(k, 63, slow)
            @f.bor(@f.sshr(a, k), one)
          when *RELATIONS.keys then ruby_bool(@f.icmp(RELATIONS.fetch(op), a, b))
          end #: String
        end

        # A negative count is a very large unsigned value, so one branch
        # checks both ends of the range.
        #: (String value, Integer n, String escape) -> void
        def unless_unsigned_below(value, n, escape)
          ok = @f.label
          @f.brif(@f.icmp("uge", value, imm(n)), escape, ok)
          switch(ok)
        end

        # `x / y` or `x % y` rounded toward minus infinity, for `y` not 0.
        # If neither is negative, the machine's truncation gives the same
        # result. Else use the kernel's floor.
        #: (Symbol op, String x, String y) -> String
        def floored(op, x, y)
          same = @f.label
          call = @f.label
          merge, (q,) = @f.block(["i64"]) #: [String, [String]]
          @f.brif(@f.icmp("sge", @f.bor(x, y), imm(0)), same, call)
          switch(same)
          @f.jump(merge, [op == :/ ? @f.sdiv(x, y) : @f.srem(x, y)])
          switch(call)
          @f.jump(merge, [kernel(op == :/ ? "zr_floor_div" : "zr_floor_mod", x, y)])
          switch(merge)
          q
        end

        #: (String value, Integer n, String escape) -> void
        def unless_equal(value, n, escape)
          ok = @f.label
          @f.brif(@f.icmp("eq", value, imm(n)), escape, ok)
          switch(ok)
        end

        # No annotation: Steep cannot type a destructured parameter.
        def overflow_or((value, flag), slow)
          ok = @f.label
          @f.brif(flag, slow, ok)
          switch(ok)
          value
        end

        #: (String name) -> String
        def gate_clear(name) = gates_clear(name)

        # Whether the fast paths ignore the gates. The core library and
        # the compiler that eval carries are ruby's C, which compares and
        # counts its own values natively whatever a program redefines or
        # removes. A method whose operators CRuby sends by name
        # (`:sends_ops`) does not ignore them. Most methods that CRuby
        # writes in Ruby (`:ruby`), such as Array#last, have a C body
        # behind their Ruby signature.
        #: () -> bool
        def native_operators?
          # Nil only until the first call sets it.
          known = @native_operators
          return known unless known.nil?

          fn = self #: Function
          # The walk stops at the first scope that is not a block, so it
          # never reaches an eval's Outer.
          while fn.kind == :block && (up = fn.outer).is_a?(Function)
            fn = up
          end
          # False, not nil, for a program's code, so the memo holds.
          @native_operators = @l.internal? || @l.support? ? !fn.attributes.intersect?(%i[sends_ops sends_all]) : false
        end

        # Whether `each` finds the core's own method. Ruby's C walks its
        # own Arrays and Hashes directly, and sends `each` by name only in
        # Enumerable (Primitive.zr_enum_each) and where a def is marked
        # `:sends_each`: rb_block_call(obj, id_each) in the Lazy and Chain
        # enumerators, zip of an enumerable and Range#first, and the few
        # methods that CRuby writes in Ruby with an `each` of their own
        # (Pathname, Ractor.select). A `:ruby` method alone, such as
        # Kernel#warn, has a C body behind its Ruby signature.
        #: () -> bool
        def native_each?
          # Nil only until the first call sets it.
          known = @native_each
          return known unless known.nil?

          fn = self #: Function
          # The walk stops at the first scope that is not a block, so it
          # never reaches an eval's Outer.
          while fn.kind == :block && (up = fn.outer).is_a?(Function)
            fn = up
          end
          @native_each = @l.internal? || @l.support? ? !fn.attributes.intersect?(%i[sends_each sends_all]) : false
        end

        # Whether the code stands in for CRuby's C: the core library or
        # eval's compiler, outside the defs that CRuby writes in Ruby.
        #: () -> bool
        def c_stand_in?
          (@l.internal? || @l.support?) && !sends_all?
        end

        # Whether the def is one that CRuby writes in Ruby alone
        # (`:sends_all`), so its every send goes by name, as Ruby's do.
        #: () -> bool
        def sends_all?
          # Nil only until the first call sets it.
          known = @sends_all
          return known unless known.nil?

          fn = self #: Function
          while fn.kind == :block && (up = fn.outer).is_a?(Function)
            fn = up
          end
          @sends_all = fn.attributes.include?(:sends_all)
        end

        # Whether all the given gates are clear: one test of the gate word,
        # from its register.
        #: (*String names) -> String
        def gates_clear(*names)
          return @f.icmp("eq", imm(0), imm(0)) if native_operators?

          gate_test(names)
        end

        # The gate of an inline `each` over an Array or a Range, which a
        # def marked `:sends_each` keeps (`native_each?`).
        #: (String name) -> String
        def each_gate_clear(name)
          return @f.icmp("eq", imm(0), imm(0)) if native_each?

          gate_test([name])
        end

        #: (Array[String] names) -> String
        def gate_test(names)
          @f.icmp("eq", @f.band(@f.gates, imm(names.sum { |name| @l.const(name) })), imm(0))
        end

        # `!v` inline for nil, true and false while none of their classes
        # redefines `!` (GATE_NOT). All other receivers send `!` through
        # the site's own cell, as a call does. The three are the only
        # Values below 28 with their low two bits clear. In the core's
        # stand-ins for C, `!v` is CRuby's !RTEST(v), which sends nothing.
        #: (Hir::Not node) -> String
        def negate(node)
          staged([node.value]) do |slots, base|
            v = @f.fetch("i64", @rec, value_offset(base))
            next @f.csel(truthy(v), imm(@l.const("QFALSE")), imm(@l.const("QTRUE"))) if c_stand_in?

            fast = @f.label
            slow = @f.aside(@f.label)
            merge, (result,) = @f.block(["i64"]) #: [String, [String]]
            boolean = @f.icmp("eq", @f.bor(v, imm(28)), imm(28))
            @f.brif(@f.band(boolean, gate_clear("GATE_NOT")), fast, slow)
            switch(fast)
            @f.jump(merge, [@f.csel(truthy(v), imm(@l.const("QFALSE")), imm(@l.const("QTRUE")))])
            switch(slow)
            send = @l.noted(Hir::Send.of(node.value, :!, [], node.line), node)
            @f.jump(merge, [dispatch(send, v, @f.iadd(slots, imm(8)), imm(0))])
            switch(merge)
            result
          end
        end
      end
    end
  end
end
