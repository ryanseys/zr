# frozen_string_literal: true

# `Sends` for the functions of Math, and for the power of a Float: the site
# calls the kernel with doubles, so neither the numbers nor the result are
# objects. All that is out of the domain, or no number, makes the send.

module Zr
  class Lower
    class Function
      # @rbs module-self: Function
      module Sends
        # The functions of Math that a site calls itself, by the numbers that
        # they take. Those of the others are the core's to answer or to refuse
        # (lib/zr/runtime/core/float.rb).
        MATH_DOMAINS = {
          sqrt: :positive, log: :positive, log2: :positive, log10: :positive,
          log1p: :above_minus_one, acosh: :from_one, asin: :up_to_one, acos: :up_to_one, atanh: :up_to_one, gamma: :positive_fraction,
          cbrt: :all, sin: :all, cos: :all, tan: :all, atan: :all, atan2: :all, sinh: :all, cosh: :all, tanh: :all, asinh: :all,
          exp: :all, expm1: :all, hypot: :all, erf: :all, erfc: :all
        }.freeze #: Hash[Symbol, Symbol]

        private

        # Whether the site of `node` runs a function itself.
        #: (Hir::Send node) -> bool
        def math_site?(node) = math_call?(node) || float_power?(node)

        # Whether `node` is `Math.f(x)` with plain arguments.
        #: (Hir::Send node) -> bool
        def math_call?(node)
          return false if one_time?

          recv = node.recv
          Hir::Kinds::Reader::MATH[node.name] == node.args.size && recv.is_a?(Hir::ConstRead) && recv.name == :Math &&
            [nil, :top].include?(recv.scope) && !Scope.spread?(node.args) && node.block.nil? && node.kwargs.nil? && !node.safe &&
            !owner_using?(node) && !traced?
        end

        # Whether `node` is `x ** y` where `x` can be a Float.
        #: (Hir::Send node) -> bool
        def float_power?(node)
          return false if node.name != :** || one_time? || node.args.size != 1 || node.args.first.is_a?(Hir::Splat)
          return false if node.block || node.kwargs || node.write || node.safe || owner_using?(node) || traced? || funcall?(node)

          left, = @l.kinds.operands(node)
          left.anybits?(Hir::Kinds::FLOAT)
        end

        # A function (`math_site?`). Each way ends in the block (`operate`).
        #: (Hir::Send node) { (Symbol, String) -> void } -> void
        def math(node, &) = node.name == :** ? power(node, &) : math_function(node, &)

        # The function on doubles, when the constant is Math, and its methods
        # and Integer#to_f are the core's.
        #: (Hir::Send node) { (Symbol, String) -> void } -> void
        def math_function(node)
          math, *operands = math_operands(node)
          slow = @f.cold(@f.label)
          heap = @f.label
          core = @f.label
          @f.brif(cellp(math.value), heap, slow)
          switch(heap)
          own = @f.icmp("eq", class_word(math.value), global("G_MATH_META"))
          @f.brif(@f.band(own, gates_clear("GATE_MATH", "GATE_INT_TO_F")), core, slow)
          switch(core)
          x, y = operands.map { |o| double_of(o, 0, slow, strict: false, exact: false) }
          in_domain(MATH_DOMAINS.fetch(node.name), x, slow)
          yield :double, node.name == :sqrt ? @f.funop(:sqrt, x) : kernel("zr_#{node.name}", *[x, y].compact)
          switch(slow)
          yield :value, sent(node, [math, *operands])
        end

        # A Float to the power of a Float or an Integer. A negative number to
        # a power that is not whole is a Complex, which the send makes.
        #: (Hir::Send node) { (Symbol, String) -> void } -> void
        def power(node)
          a, b = site_operands(node, numbers: true)
          left, right = @l.kinds.operands(node)
          slow = @f.cold(@f.label)
          go = @f.label
          @f.brif(gate_clear("GATE_FLO_POW"), go, slow)
          switch(go)
          x = double_of(a, left, slow, strict: true, exact: false)
          yield :double, short_power(node.args.first, x) || general_power(x, double_of(b, right, slow, strict: false, exact: false), slow)
          switch(slow)
          yield :value, sent(node, [a, b])
        end

        # `x ** 2` and `x ** -1`: one operation, which rounds right, as
        # zr_pow does.
        #: (Hir::node? exponent, String x) -> String?
        def short_power(exponent, x)
          case exponent.is_a?(Hir::Literal) ? exponent.value : nil
          when 2 then @f.fbinop(:fmul, x, x)
          when -1 then @f.fbinop(:fdiv, double_constant(1.0), x)
          end
        end

        #: (String x, String y, String slow) -> String
        def general_power(x, y, slow)
          real = @f.label
          whole = @f.fcmp("eq", y, @f.funop(:nearest, y))
          @f.brif(@f.bor(@f.fcmp("ge", x, double_constant(0.0)), whole), real, slow)
          switch(real)
          kernel("zr_pow", x, y)
        end

        # Goes to `slow` with a number that is not in `domain`.
        #: (Symbol domain, String x, String slow) -> void
        def in_domain(domain, x, slow)
          return if domain == :all

          inside = @f.label
          @f.brif(domain_test(domain, x), inside, slow)
          switch(inside)
        end

        #: (Symbol domain, String x) -> String
        def domain_test(domain, x)
          case domain
          when :positive then @f.fcmp("gt", x, double_constant(0.0))
          when :above_minus_one then @f.fcmp("gt", x, double_constant(-1.0))
          when :from_one then @f.fcmp("ge", x, double_constant(1.0))
          when :up_to_one then @f.fcmp("le", @f.funop(:fabs, x), double_constant(1.0))
          else
            # Gamma has its exact results at the whole numbers.
            @f.band(@f.fcmp("gt", x, double_constant(0.0)), @f.fcmp("ne", x, @f.funop(:floor, x)))
          end
        end

        # The receiver and the arguments of a function, in order. While one
        # that can collect runs, those before it wait in the slots that the
        # send has for them, as in `site_operands`.
        #: (Hir::Send node) -> Array[Operand]
        def math_operands(node)
          return site_operands(node, numbers: true) if node.args.size == 1

          base = reserve(2)
          held = [node.recv, node.args.first].each_with_index.map do |part, i|
            o = number(part)
            @f.store(o.value, @rec, value_offset(base + i))
            o
          end
          last = number(node.args.last)
          held = held.each_with_index.map { |o, i| Operand.new(@f.fetch("i64", @rec, value_offset(base + i)), o.double) }
          release(base)
          [*held, last]
        end
      end
    end
  end
end
