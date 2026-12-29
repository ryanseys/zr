# frozen_string_literal: true

require_relative "../parse"

module Zr
  module Machine
    # Finds the slow paths of the kernel, so that the backend puts them out
    # of the way of the common path and keeps no register for them
    # (`IR::Block#cold`).
    #
    # An arm of an `if` is a slow path in two cases:
    #
    # * Each way through it comes to a call of a slow def, in the arm or in
    #   the statements after the `if`. A kernel file declares such a def
    #   (`slow :zr_raise_as_is`), or the def itself does nothing but come to
    #   such a call, as the helpers that raise do. A C function that does
    #   not return (NO_RETURN) counts the same.
    # * It passes an error on: `return v if v == QUNDEF`, with or without
    #   other work before the `return`.
    class SlowPaths
      # @rbs @slow: Set[String]

      # The C functions that end the process.
      NO_RETURN = %w[abort exit _exit].freeze

      # `calls` gives the defs that each def calls.
      #: (Hash[String, Def] defs, Hash[String, Array[String | Symbol]] calls, Array[String] declared) -> void
      def initialize(defs, calls, declared)
        @slow = (declared + NO_RETURN).to_set
        callers = Hash.new { |all, name| all[name] = [] } #: Hash[String | Symbol, Array[String]]
        calls.each { |name, called| called.uniq.each { |c| callers[c] << name } }
        # Each def is looked at once, then again when a def that it calls
        # turned out to be slow.
        left = defs.keys
        while (name = left.pop)
          next if @slow.include?(name) || !always?(defs.fetch(name).node.body)

          @slow << name
          left.concat(callers.fetch(name, []))
        end
      end

      # Whether each call of the def `name` is on a slow path.
      #: (String name) -> bool
      def slow?(name) = @slow.include?(name)

      # Whether the arm `body` of an `if` is a slow path. `test` is the
      # test that sends a run there, or nil when the arm runs where the
      # test fails. `after` tells whether what runs after the `if` always
      # comes to a call of a slow def (`rest?`).
      #: (Prism::node? test, Prism::node? body, ?after: bool) -> bool
      def arm?(test, body, after: false) = always?(body) || passes_error?(test, body) || (after && !leaves_any?(body))

      # Whether a run that comes to the statement `from` of `body` always
      # comes to a call of a slow def. `after` tells the same of what runs
      # when `body` ends.
      #: (Array[Prism::node] body, Integer from, ?after: bool) -> bool
      def rest?(body, from, after: false)
        body.drop(from).each do |s|
          return true if always?(s)
          return false if leaves?(s)
        end
        after
      end

      private

      # Whether each way through `node` comes to a call of a slow def.
      #: (Prism::node? node) -> bool
      def always?(node)
        case node
        when nil then false
        when Prism::StatementsNode then rest?(node.body, 0)
        when Prism::IfNode
          always?(node.predicate) || (arm?(node.predicate, node.statements) && always?(node.subsequent))
        when Prism::UnlessNode, Prism::WhileNode then always?(node.predicate)
        when Prism::AndNode, Prism::OrNode then always?(node.left)
        when Prism::CallNode then slow_call?(node) || node.compact_child_nodes.any? { |c| always?(c) }
        else node.compact_child_nodes.any? { |c| always?(c) }
        end
      end

      # Whether `node` can leave the def or the loop on a path that is not
      # slow.
      #: (Prism::node node) -> bool
      def leaves?(node)
        case node
        when Prism::ReturnNode, Prism::BreakNode then !always?(node)
        when Prism::IfNode
          rest = node.subsequent
          leaves?(node.predicate) || (!arm?(node.predicate, node.statements) && leaves_any?(node.statements)) || leaves_any?(rest)
        else node.compact_child_nodes.any? { |c| leaves?(c) }
        end
      end

      #: (Prism::node? node) -> bool
      def leaves_any?(node) = !node.nil? && leaves?(node)

      # A bare call goes to a def, and `Libc.name` to C.
      #: (Prism::CallNode node) -> bool
      def slow_call?(node)
        receiver = node.receiver
        return slow?(node.name.to_s) if receiver.nil?

        receiver.is_a?(Prism::ConstantReadNode) && receiver.name == :Libc && NO_RETURN.include?(node.name.to_s)
      end

      # Whether the arm ends in `v` or `return v` for a local `v` that the
      # test found to be undef: an error is pending, and the caller is to
      # see it.
      #: (Prism::node? test, Prism::node? body) -> bool
      def passes_error?(test, body)
        local = undef_local(test) or return false
        last = body.body.last if body.is_a?(Prism::StatementsNode)
        last = last.arguments&.arguments&.first if last.is_a?(Prism::ReturnNode)
        last.is_a?(Prism::LocalVariableReadNode) && last.name == local
      end

      # The local `v` of the test `v == QUNDEF` or
      # `Machine.word(v) == QUNDEF`, or nil for another test.
      #: (Prism::node? test) -> Symbol?
      def undef_local(test)
        return unless test.is_a?(Prism::CallNode) && test.name == :==

        value, word = test.receiver, test.arguments&.arguments&.first
        return unless word.is_a?(Prism::ConstantReadNode) && word.name == :QUNDEF

        value = value.arguments&.arguments&.first if value.is_a?(Prism::CallNode) && value.name == :word
        value.name if value.is_a?(Prism::LocalVariableReadNode)
      end
    end
  end
end
