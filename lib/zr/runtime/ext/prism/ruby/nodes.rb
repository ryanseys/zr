# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

using Prism::Ruby::Mutation

module Prism
  module Ruby
    # pm_arguments_t: a call's arguments with the parentheses or brackets
    # around them and its block, as parse_arguments_list fills them in.
    # `list` has the arguments from `list_start` to `list_end`, and `kind` is
    # the reduction that the call is (see Parser#reduction).
    class Arguments
      attr_accessor :opening_loc, :list, :list_start, :list_end, :list_flags, :closing_loc, :block, :has_forwarding, :kind

      def initialize
        @opening_loc = nil
        @list = []
        @list_start = 0
        @list_end = 0
        @list_flags = 0
        @closing_loc = nil
        @block = nil
        @has_forwarding = false
        @kind = :default
      end
    end

    # pm_multi_targets_t: the targets of a multiple assignment, and which of
    # them is the first splat.
    class MultiTargets
      attr_reader :nodes
      attr_accessor :rest, :rest_index

      def initialize
        @nodes = []
        @rest = nil
        @rest_index = 0
      end
    end

    # pm_parameters_t: the parameters read so far.
    class Parameters
      attr_reader :requireds, :optionals, :posts, :keywords
      attr_accessor :location, :rest, :keyword_rest, :block

      def initialize
        @location = 0
        @requireds = []
        @optionals = []
        @rest = nil
        @posts = []
        @keywords = []
        @keyword_rest = nil
        @block = nil
      end
    end

    # pm_statements_t: the statements read so far.
    class Statements
      attr_reader :nodes
      attr_accessor :location, :flags

      def initialize
        @nodes = []
        @location = 0
        @flags = 0
      end
    end

    # prism.c's node functions: the checks on nodes, and one method per
    # pm_*_node_create and its setters. A node gets its id when it is made,
    # at the point the C's PM_NODE_INIT runs, so ids follow the C's order.
    class Parser
      # Internal flags the C keeps on nodes beside the public ones.
      WRITE_NODE_FLAGS_IMPLICIT_ARRAY = 1 << 2
      CALL_NODE_FLAGS_LAST = CallNodeFlags::IGNORE_VISIBILITY + 1
      CALL_NODE_FLAGS_IMPLICIT_ARRAY = (CALL_NODE_FLAGS_LAST - 1) << 1
      CALL_NODE_FLAGS_COMPARISON = (CALL_NODE_FLAGS_LAST - 1) << 2
      CALL_NODE_FLAGS_INDEX = (CALL_NODE_FLAGS_LAST - 1) << 3

      # PM_REGULAR_EXPRESSION_ENCODING_MASK
      REGULAR_EXPRESSION_ENCODING_MASK = ~(RegularExpressionFlags::EUC_JP | RegularExpressionFlags::ASCII_8BIT |
                                           RegularExpressionFlags::WINDOWS_31J | RegularExpressionFlags::UTF_8)

      # The keywords pm_local_is_keyword knows.
      LOCAL_KEYWORDS = %w[
        do if in or and def end for nil not case else next redo self then true when alias begin break class
        elsif false retry super undef until while yield ensure module rescue return unless __LINE__ __FILE__
        __ENCODING__
      ].to_h { |keyword| [keyword.b, true] }.freeze

      private

      # -- nodes and locations ----------------------------------------------

      # The id PM_NODE_INIT gives the next node.
      def next_node_id = @node_id += 1

      # pm_location_join: the location over two.
      def join_locations(left, right)
        loc([left >> 32, right >> 32].min, [loc_end(left), loc_end(right)].max)
      end

      # A location packed as `(start << 32) | length`.
      def loc(start, finish) = Mutation::Location.pack(start, finish)

      def loc_start(location) = location >> 32
      def loc_end(location) = Mutation::Location.packed_end(location)

      # A location of some length: the C's `length > 0`. A missing token
      # leaves one of no length.
      def loc_present?(location) = !location.nil? && (location & 0xFFFF_FFFF) > 0

      # PM_LOCATION_NULL_VALUE
      def null_location = 0

      # -- constants --------------------------------------------------------

      # The Symbol of the constant numbered `id`, as a node stores it. A name
      # that is not valid in the source's encoding keeps its bytes.
      def constant_symbol(id)
        @constant_symbols[id] ||= begin
          bytes = @constant_pool.bytes(id).dup.force_encoding(ruby_encoding)
          bytes.valid_encoding? ? bytes.to_sym : bytes.b.to_sym
        end
      end

      # The constant id of a name in a node.
      def constant_id_of(symbol) = @constant_pool.find(symbol.name)

      # pm_parser_constant_id_token, as the node's Symbol.
      def token_name(token) = constant_symbol(constant_id_location(token.start, token.end))

      # pm_parser_optional_constant_id_token, as the node's Symbol or nil.
      def optional_token_name(token) = token.provided? ? token_name(token) : nil

      # pm_parser_constant_id_location, as the node's Symbol.
      def location_name(start, finish) = constant_symbol(constant_id_location(start, finish))

      # pm_parser_constant_id_constant, as the node's Symbol.
      def constant_name(bytes) = constant_symbol(constant_id_constant(bytes))

      # -- diagnostics on nodes and tokens ----------------------------------

      # pm_parser_err_node, PM_PARSER_ERR_NODE_FORMAT
      def err_node(node, id, *arguments) = err(node.start_offset, node.end_offset, id, *arguments)

      # pm_parser_err_token, PM_PARSER_ERR_TOKEN_FORMAT
      def err_token(token, id, *arguments) = err(token.start, token.end, id, *arguments)

      # pm_parser_warn_node, PM_PARSER_WARN_NODE_FORMAT
      def warn_node(node, id, *arguments) = warn(node.start_offset, node.end_offset, id, *arguments)

      # pm_parser_warn_token, PM_PARSER_WARN_TOKEN_FORMAT
      def warn_token(token, id, *arguments) = warn(token.start, token.end, id, *arguments)

      # PM_PARSER_ERR_NODE_FORMAT_CONTENT
      def err_node_content(node, id) = err_node(node, id, node_slice(node))

      # PM_PARSER_ERR_TOKEN_FORMAT_CONTENT
      def err_token_content(token, id) = err_token(token, id, token_slice(token))

      # PM_PARSER_WARN_TOKEN_FORMAT_CONTENT
      def warn_token_content(token, id) = warn_token(token, id, token_slice(token))

      def token_slice(token) = @source.byteslice(token.start, token.end - token.start)
      def location_slice(location) = @source.byteslice(location >> 32, location & 0xFFFF_FFFF)
      def node_slice(node) = @source.byteslice(node.start_offset, node.end_offset - node.start_offset)

      def command_line_e? = command_line?(Options::COMMAND_LINE["e"])

      # -- checks on nodes --------------------------------------------------

      # PM_CASE_VOID_VALUE
      VOID_VALUE_NODES = [ReturnNode, BreakNode, NextNode, RedoNode, RetryNode, MatchRequiredNode].freeze

      # pm_check_value_expression: the node that makes `node` no value (a
      # return, break, next, redo, retry or `=>` match on every path), or
      # nil. `value_used` is false for a statement whose value is not used,
      # where a write to a local is no use of it.
      def check_value_expression(node, value_used = true)
        void_node = nil
        # Bug #21669: from 4.1, the check sees every branch.
        thorough = @version >= Options::VERSION_CRUBY_4_1

        until node.nil?
          case node
          when *VOID_VALUE_NODES
            return void_node || node
          when MatchPredicateNode
            return
          when BeginNode
            if node.rescue_clause
              rescue_void = nil
              if node.else_clause.nil? || !thorough
                rescue_void = check_value_expression(node.statements, value_used)
                if rescue_void.nil?
                  node = node.ensure_clause
                  next
                end
              end

              rescue_has_value = false
              rescue_clause = node.rescue_clause
              until rescue_clause.nil?
                if check_value_expression(rescue_clause.statements, value_used).nil?
                  rescue_has_value = true
                  break
                end
                rescue_clause = rescue_clause.subsequent
              end

              if rescue_has_value && thorough
                node = node.ensure_clause
                next
              end

              if node.else_clause
                value = check_value_expression(node.else_clause, value_used)
                if value
                  return void_node || rescue_void || value if !thorough && !rescue_has_value

                  return value
                end
              elsif !rescue_has_value && rescue_void
                return void_node || rescue_void
              end

              node = node.ensure_clause
            elsif node.ensure_clause
              value = check_value_expression(node.statements, value_used)
              return value if value

              node = node.ensure_clause
            else
              node = node.statements
            end
          when RescueModifierNode
            return if @version < Options::VERSION_CRUBY_3_4

            # `a rescue b rescue c` nests in the expression.
            body = node.expression
            handlers = []
            while body.is_a?(RescueModifierNode)
              handlers << body.rescue_expression
              body = body.expression
            end

            value = check_value_expression(body, value_used)
            return if value.nil?

            void_node ||= value
            return if handlers.reverse_each.any? { |handler| check_value_expression(handler, value_used).nil? }

            node = node.rescue_expression
          when CaseNode, CaseMatchNode
            return if !thorough || node.else_clause.nil?

            node.conditions.each do |condition|
              value = check_value_expression(condition.statements, value_used)
              return if value.nil?

              void_node ||= value
            end
            node = node.else_clause
          when EnsureNode, ElseNode
            node = node.statements
          when ParenthesesNode
            node = node.body
          when StatementsNode
            if thorough
              node.body[0...-1].each do |statement|
                value = check_value_expression(statement, false)
                return value if value
              end
            end

            node = node.body.last
          when IfNode
            return if node.statements.nil? || node.subsequent.nil?

            value = check_value_expression(node.statements, value_used)
            return if value.nil?

            void_node ||= value
            node = node.subsequent
          when UnlessNode
            return if node.statements.nil? || node.else_clause.nil?

            value = check_value_expression(node.statements, value_used)
            return if value.nil?

            void_node ||= value
            node = node.else_clause
          when AndNode, OrNode
            # The left operand was checked when the node was made.
            return
          when LocalVariableWriteNode
            @locals.read(constant_id_of(node.name)) if value_used
            return
          else
            return
          end
        end
        nil
      end

      # pm_assert_value_expression
      def assert_value_expression(node)
        void_node = check_value_expression(node)
        err_node(void_node, :void_expression) if void_node
      end

      # The one- and two-byte operator names pm_void_statement_check warns
      # about.
      VOID_OPERATORS = %w[+ - * / % | ^ & > < <= >= != == +@ -@ ** <=>].to_h { |name| [name.b, true] }.freeze

      # pm_void_statement_check: a warning for a statement whose value is
      # thrown away.
      def void_statement_check(node)
        type =
          case node
          when BackReferenceReadNode, ClassVariableReadNode, GlobalVariableReadNode, InstanceVariableReadNode,
               ItLocalVariableReadNode, LocalVariableReadNode, NumberedReferenceReadNode
            "a variable"
          when CallNode
            if node.call_operator_loc.nil? && loc_present?(node.message_loc)
              message = @constant_pool.bytes(constant_id_of(node.name))
              message if VOID_OPERATORS.key?(message)
            end
          when ConstantPathNode then "::"
          when ConstantReadNode then "a constant"
          when DefinedNode then "defined?"
          when FalseNode then "false"
          when FloatNode, ImaginaryNode, IntegerNode, InterpolatedRegularExpressionNode, InterpolatedStringNode,
               RationalNode, RegularExpressionNode, SourceEncodingNode, SourceFileNode, SourceLineNode, StringNode,
               SymbolNode
            "a literal"
          when NilNode then "nil"
          when RangeNode then node.flag?(RangeFlags::EXCLUDE_END) ? "..." : ".."
          when SelfNode then "self"
          when TrueNode then "true"
          end

        warn_node(node, :void_statement, type) if type
      end

      # pm_void_statement_check_unwrap: the check on the statement whose value
      # plain begin/end blocks and parentheses pass on.
      def void_statement_check_unwrap(node)
        case node
        when BeginNode
          return if node.statements.nil? || node.rescue_clause || node.else_clause || node.ensure_clause

          void_statement_check_unwrap(node.statements.body.last)
        when ParenthesesNode
          body = node.body
          void_statement_check(body.body[0]) if body.is_a?(StatementsNode) && body.body.size == 1
        else
          void_statement_check(node)
        end
      end

      # pm_void_statements_check
      def void_statements_check(node, last_value)
        body = node.body
        (last_value ? body.size - 1 : body.size).times { |index| void_statement_check_unwrap(body[index]) }
      end

      # pm_parser_warn_conditional_predicate_literal
      def warn_conditional_predicate_literal(node, type, id, prefix)
        case type
        when :conditional then warn_node(node, id, prefix, "condition")
        when :flip_flop then warn_node(node, id, prefix, "flip-flop")
        end
      end

      # pm_conditional_predicate_warn_write_literal_p
      def conditional_predicate_write_literal?(node)
        case node
        when ArrayNode
          node.flag?(NodeFlags::STATIC_LITERAL) || node.elements.all? { |element| conditional_predicate_write_literal?(element) }
        when HashNode
          node.flag?(NodeFlags::STATIC_LITERAL) ||
            node.elements.all? do |element|
              element.is_a?(AssocNode) && conditional_predicate_write_literal?(element.key) &&
                conditional_predicate_write_literal?(element.value)
            end
        when FalseNode, FloatNode, ImaginaryNode, IntegerNode, NilNode, RationalNode, RegularExpressionNode,
             SourceEncodingNode, SourceFileNode, SourceLineNode, StringNode, SymbolNode, TrueNode
          true
        else
          false
        end
      end

      # pm_conditional_predicate_warn_write_literal
      def conditional_predicate_warn_write_literal(node)
        return unless conditional_predicate_write_literal?(node)

        warn_node(node, @version <= Options::VERSION_CRUBY_3_3 ? :equal_in_conditional_3_3 : :equal_in_conditional)
      end

      # pm_conditional_predicate_statements: the statements a predicate's
      # parentheses or plain begin/end hold.
      def conditional_predicate_statements(node)
        case node
        when ParenthesesNode
          node.body if node.body.is_a?(StatementsNode)
        when BeginNode
          node.statements if node.rescue_clause.nil? && node.else_clause.nil? && node.ensure_clause.nil?
        end
      end

      # pm_conditional_predicate: in a predicate, a range is a flip-flop and
      # a regexp matches $_, and literals cause warnings. `type` is
      # :conditional, :flip_flop or :not. The C changes a node's type in
      # place; this returns the node to use in its place.
      def conditional_predicate(predicate, type)
        node = predicate
        parent = nil
        allow_flip_flop = true

        while (statements = conditional_predicate_statements(node))
          allow_flip_flop = false unless statements_node_single_expression?(statements)
          parent = statements.body
          node = parent.last
        end

        case node
        when AndNode, OrNode
          node.left = conditional_predicate(node.left, :conditional)
          node.right = conditional_predicate(node.right, :conditional)
        when RangeNode
          if allow_flip_flop
            node.left = conditional_predicate(node.left, :flip_flop) if node.left
            node.right = conditional_predicate(node.right, :flip_flop) if node.right
            node = retype(node, FlipFlopNode)
          end
        when RegularExpressionNode
          node = retype(node, MatchLastLineNode)
          warn_conditional_predicate_literal(node, type, :literal_in_condition_default, "regex ") unless command_line_e?
        when InterpolatedRegularExpressionNode
          node = retype(node, InterpolatedMatchLastLineNode)
          warn_conditional_predicate_literal(node, type, :literal_in_condition_verbose, "regex ") unless command_line_e?
        when IntegerNode
          if type == :flip_flop && parent.nil?
            warn_node(node, :integer_in_flip_flop) unless command_line_e?
          else
            warn_conditional_predicate_literal(node, type, :literal_in_condition_verbose, "")
          end
        when StringNode, SourceFileNode, InterpolatedStringNode
          warn_conditional_predicate_literal(node, type, :literal_in_condition_default, "string ")
        when SymbolNode, InterpolatedSymbolNode
          warn_conditional_predicate_literal(node, type, :literal_in_condition_verbose, "symbol ")
        when SourceLineNode, SourceEncodingNode, FloatNode, RationalNode, ImaginaryNode
          warn_conditional_predicate_literal(node, type, :literal_in_condition_verbose, "")
        when ClassVariableWriteNode, ConstantWriteNode, GlobalVariableWriteNode, InstanceVariableWriteNode,
             LocalVariableWriteNode, MultiWriteNode
          conditional_predicate_warn_write_literal(node.value)
        end

        return node if parent.nil?

        parent[-1] = node
        predicate
      end

      # A node as another type with the same fields, as the C changes a
      # node's type in place. It keeps the node's id.
      def retype(node, type) = type.new(@node_source, node.node_id, node.location, node.flags, *node.fields)

      # pm_arguments_end
      def arguments_end(arguments)
        # A missing `)` leaves a closing location of no length.
        closing = arguments.closing_loc if loc_present?(arguments.closing_loc)
        if arguments.block
          finish = arguments.block.end_offset
          finish = loc_end(closing) if closing && loc_end(closing) > finish
          return finish
        end
        return loc_end(closing) if closing
        return arguments.list_end unless arguments.list.empty?
        return loc_end(arguments.opening_loc) if loc_present?(arguments.opening_loc)

        nil
      end

      # pm_arguments_validate_block: a brace block cannot attach to a call
      # whose arguments have no parentheses.
      def arguments_validate_block(arguments, block)
        return if arguments.list.empty? || loc_present?(arguments.closing_loc)
        return if arguments.list.size == 1 && arguments.list[0].is_a?(ParenthesesNode)

        err_node(block, :argument_unexpected_block)
      end

      # token_is_setter_name
      def token_setter_name?(token)
        token.type == :BRACKET_LEFT_RIGHT_EQUAL ||
          (token.type == :IDENTIFIER && token.end - token.start >= 2 && @source.getbyte(token.end - 1) == 0x3D)
      end

      # pm_local_is_keyword
      def local_keyword?(bytes) = LOCAL_KEYWORDS.key?(bytes)

      # pm_node_flag_set_repeated_parameter
      def flag_repeated_parameter(node) = node.flag_set(ParameterFlags::REPEATED_PARAMETER)

      # pm_regular_expression_flags_create: the flags a regexp's closing
      # token spells, with an error for letters that are no option.
      def regular_expression_flags(closing)
        flags = 0
        return flags unless closing.type == :REGEXP_END

        # A newline as the closing delimiter can be two bytes.
        delimiter = @source.byteslice(closing.start, 2) == "\r\n" && closing.end - closing.start >= 2 ? 2 : 1
        unknown = "".b
        ((closing.start + delimiter)...closing.end).each do |at|
          case (byte = @source.getbyte(at))
          when 0x69 then flags |= RegularExpressionFlags::IGNORE_CASE # i
          when 0x6D then flags |= RegularExpressionFlags::MULTI_LINE # m
          when 0x78 then flags |= RegularExpressionFlags::EXTENDED # x
          when 0x6F then flags |= RegularExpressionFlags::ONCE # o
          when 0x65 then flags = (flags & REGULAR_EXPRESSION_ENCODING_MASK) | RegularExpressionFlags::EUC_JP # e
          when 0x6E then flags = (flags & REGULAR_EXPRESSION_ENCODING_MASK) | RegularExpressionFlags::ASCII_8BIT # n
          when 0x73 then flags = (flags & REGULAR_EXPRESSION_ENCODING_MASK) | RegularExpressionFlags::WINDOWS_31J # s
          when 0x75 then flags = (flags & REGULAR_EXPRESSION_ENCODING_MASK) | RegularExpressionFlags::UTF_8 # u
          else unknown << byte
          end
        end

        unless unknown.empty?
          err(@previous_start, @previous_end, :regexp_unknown_options, unknown.bytesize >= 2 ? "options" : "option", unknown)
        end
        flags
      end

      # -- node creation ----------------------------------------------------

      # pm_error_recovery_node_create: a node that stands where the parser
      # expected one and found none.
      def error_recovery_node(start, finish) = ErrorRecoveryNode.new(@node_source, next_node_id, loc(start, finish), 0, nil)

      # pm_error_recovery_node_create_unexpected: a node that stands where
      # the parser found `unexpected`, which is not valid there.
      def error_recovery_node_unexpected(unexpected)
        ErrorRecoveryNode.new(@node_source, next_node_id, unexpected.location, 0, unexpected)
      end

      # pm_error_recovery_node_missing_p
      def error_recovery_node_missing?(node) = node.is_a?(ErrorRecoveryNode) && node.unexpected.nil?

      # pm_alias_global_variable_node_create
      def alias_global_variable_node(keyword, new_name, old_name)
        AliasGlobalVariableNode.new(@node_source, next_node_id, loc(keyword.start, old_name.end_offset), 0,
                                    new_name, old_name, keyword.location)
      end

      # pm_alias_method_node_create
      def alias_method_node(keyword, new_name, old_name)
        AliasMethodNode.new(@node_source, next_node_id, loc(keyword.start, old_name.end_offset), 0,
                            new_name, old_name, keyword.location)
      end

      # pm_alternation_pattern_node_create
      def alternation_pattern_node(left, right, operator)
        AlternationPatternNode.new(@node_source, next_node_id, loc(left.start_offset, right.end_offset), 0,
                                   left, right, operator.location)
      end

      # pm_and_node_create
      def and_node(left, operator, right)
        assert_value_expression(left)
        AndNode.new(@node_source, next_node_id, loc(left.start_offset, right.end_offset), 0, left, right, operator.location)
      end

      # pm_arguments_node_create: nil when no arguments were parsed.
      def arguments_node(arguments)
        return if arguments.list.empty?

        ArgumentsNode.new(@node_source, next_node_id, loc(arguments.list_start, arguments.list_end), arguments.list_flags,
                          arguments.list)
      end

      # pm_arguments_flags_update
      def arguments_flags_update(flags, argument)
        return flags unless argument.is_a?(SplatNode)

        if flags.anybits?(ArgumentsNodeFlags::CONTAINS_SPLAT)
          flags | ArgumentsNodeFlags::CONTAINS_MULTIPLE_SPLATS
        else
          flags | ArgumentsNodeFlags::CONTAINS_SPLAT
        end
      end

      # pm_arguments_node_single_create
      def arguments_node_single(argument)
        ArgumentsNode.new(@node_source, next_node_id, argument.location, arguments_flags_update(0, argument), [argument])
      end

      # pm_arguments_node_extend: one more argument on a node that is already
      # made, or a new node.
      def arguments_node_extend(node, argument)
        return arguments_node_single(argument) if node.nil?

        node.end_offset = argument.end_offset if node.end_offset < argument.end_offset
        node.flags = arguments_flags_update(node.flags, argument)
        node.arguments << argument
        node
      end

      # pm_static_literal_element_p: whether an element leaves the array, hash
      # or pair around it a static literal.
      def static_literal_element?(node)
        case node
        when ArrayNode, AssocNode, HashNode, RangeNode, FlipFlopNode, MatchLastLineNode, InterpolatedMatchLastLineNode
          return false
        when InterpolatedStringNode
          return node.flag?(InterpolatedStringNodeFlags::LITERAL_CONTENT) &&
                 @frozen_string_literal == Options::FROZEN_STRING_LITERAL_ENABLED
        when InterpolatedSymbolNode
          return false if node.flag?(InterpolatedSymbolNodeFlags::CONTAINS_INTERPOLATION)
        when InterpolatedRegularExpressionNode
          return false if node.flag?(RegularExpressionFlags::CONTAINS_INTERPOLATION)
        end
        node.flag?(NodeFlags::STATIC_LITERAL)
      end

      # pm_array_node_create, from its elements. The C works out the flags as
      # each element is appended (pm_array_elements_append).
      def array_node(opening, elements, closing)
        flags = 0
        flags |= NodeFlags::STATIC_LITERAL if elements.all? { |element| static_literal_element?(element) }
        flags |= ArrayNodeFlags::CONTAINS_SPLAT if elements.any?(SplatNode)

        start = finish = 0
        if opening.provided?
          start = opening.start
          finish = opening.end
        elsif !elements.empty?
          start = elements.first.start_offset
        end
        finish = elements.last.end_offset unless elements.empty?
        finish = closing.end if closing.provided?

        ArrayNode.new(@node_source, next_node_id, loc(start, finish), flags, elements,
                      opening.optional_location, closing.optional_location)
      end

      # pm_array_pattern_node_node_list_create: at least two nodes, split
      # around the first splat.
      def array_pattern_node_node_list(nodes)
        rest_index = nodes.index { |child| child.is_a?(SplatNode) || child.is_a?(ImplicitRestNode) }
        requireds = rest_index ? nodes[0...rest_index] : nodes
        rest = rest_index && nodes[rest_index]
        posts = rest_index ? nodes[(rest_index + 1)..] : []

        ArrayPatternNode.new(@node_source, next_node_id, loc(nodes.first.start_offset, nodes.last.end_offset), 0,
                             nil, requireds, rest, posts, nil, nil)
      end

      # pm_array_pattern_node_rest_create
      def array_pattern_node_rest(rest)
        ArrayPatternNode.new(@node_source, next_node_id, rest.location, 0, nil, [], rest, [], nil, nil)
      end

      # pm_array_pattern_node_constant_create
      def array_pattern_node_constant(constant, opening, inner, closing)
        ArrayPatternNode.new(@node_source, next_node_id, loc(constant.start_offset, closing.end), 0,
                             constant, inner.nil? ? [] : [inner], nil, [], opening.location, closing.location)
      end

      # pm_array_pattern_node_bracket_create
      def array_pattern_node_bracket(opening, inner, closing)
        ArrayPatternNode.new(@node_source, next_node_id, loc(opening.start, closing.end), 0,
                             nil, inner.nil? ? [] : [inner], nil, [], opening.location, closing.location)
      end

      # pm_assoc_node_create
      def assoc_node(key, operator, value)
        finish =
          if value && value.end_offset > key.end_offset then value.end_offset
          elsif operator.provided? then operator.end
          else key.end_offset
          end

        # A string key is frozen, which also makes it a static literal.
        key.flag_set(StringFlags::FROZEN | NodeFlags::STATIC_LITERAL) if key.is_a?(StringNode)

        static_key =
          if key.is_a?(InterpolatedStringNode)
            key.flag?(InterpolatedStringNodeFlags::LITERAL_CONTENT)
          else
            static_literal_element?(key)
          end
        flags = static_key && value && static_literal_element?(value) ? NodeFlags::STATIC_LITERAL : 0

        AssocNode.new(@node_source, next_node_id, loc(key.start_offset, finish), flags, key, value, operator.optional_location)
      end

      # pm_assoc_splat_node_create
      def assoc_splat_node(value, operator)
        location = value.nil? ? operator.location : loc(operator.start, value.end_offset)
        AssocSplatNode.new(@node_source, next_node_id, location, 0, value, operator.location)
      end

      # pm_back_reference_read_node_create
      def back_reference_read_node(name)
        BackReferenceReadNode.new(@node_source, next_node_id, name.location, 0, token_name(name))
      end

      # pm_begin_node_create
      def begin_node(begin_keyword, statements)
        location = statements.nil? ? begin_keyword.location : loc(begin_keyword.start, statements.end_offset)
        BeginNode.new(@node_source, next_node_id, location, 0, begin_keyword.optional_location, statements, nil, nil, nil, nil)
      end

      # pm_begin_node_rescue_clause_set
      def begin_node_rescue_clause_set(node, rescue_clause)
        node.start_offset = rescue_clause.start_offset if node.begin_keyword_loc.nil?
        node.end_offset = rescue_clause.end_offset
        node.rescue_clause = rescue_clause
      end

      # pm_begin_node_else_clause_set
      def begin_node_else_clause_set(node, else_clause)
        node.end_offset = else_clause.end_offset
        node.else_clause = else_clause
      end

      # pm_begin_node_ensure_clause_set
      def begin_node_ensure_clause_set(node, ensure_clause)
        node.end_offset = ensure_clause.end_offset
        node.ensure_clause = ensure_clause
      end

      # pm_begin_node_end_keyword_set
      def begin_node_end_keyword_set(node, end_keyword)
        node.end_offset = end_keyword.end
        node.end_keyword_loc = end_keyword.optional_location
      end

      # pm_block_argument_node_create
      def block_argument_node(operator, expression)
        location = expression.nil? ? operator.location : loc(operator.start, expression.end_offset)
        BlockArgumentNode.new(@node_source, next_node_id, location, 0, expression, operator.location)
      end

      # pm_block_node_create
      def block_node(locals, opening, parameters, body, closing)
        BlockNode.new(@node_source, next_node_id, loc(opening.start, closing.end), 0,
                      locals, parameters, body, opening.location, closing.location)
      end

      # pm_block_parameter_node_create
      def block_parameter_node(name, operator)
        location = name.provided? ? loc(operator.start, name.end) : operator.location
        BlockParameterNode.new(@node_source, next_node_id, location, 0,
                               optional_token_name(name), name.optional_location, operator.location)
      end

      # pm_block_parameters_node_create: only an opening leaves room for block
      # locals.
      def block_parameters_node(parameters, opening, locals)
        start =
          if opening.provided? then opening.start
          elsif parameters then parameters.start_offset
          else 0
          end
        finish =
          if !locals.empty? then locals.last.end_offset
          elsif parameters then parameters.end_offset
          elsif opening.provided? then opening.end
          else 0
          end

        BlockParametersNode.new(@node_source, next_node_id, loc(start, finish), 0,
                                parameters, locals, opening.optional_location, nil)
      end

      # pm_block_parameters_node_closing_set
      def block_parameters_node_closing_set(node, closing)
        node.end_offset = closing.end
        node.closing_loc = closing.location
      end

      # pm_block_local_variable_node_create
      def block_local_variable_node(name)
        BlockLocalVariableNode.new(@node_source, next_node_id, name.location, 0, token_name(name))
      end

      # pm_break_node_create
      def break_node(keyword, arguments)
        location = arguments.nil? ? keyword.location : loc(keyword.start, arguments.end_offset)
        BreakNode.new(@node_source, next_node_id, location, 0, arguments, keyword.location)
      end

      # pm_call_node_create: a call with nothing set, for the variants to
      # fill in.
      def call_node(flags)
        CallNode.new(@node_source, next_node_id, null_location, flags, nil, nil, nil, nil, nil, nil, nil, nil, nil)
      end

      # pm_call_node_ignore_visibility_flag
      def call_node_ignore_visibility_flag(receiver)
        receiver.is_a?(SelfNode) ? CallNodeFlags::IGNORE_VISIBILITY : 0
      end

      # pm_call_node_aref_create: receiver[arguments]
      def call_node_aref(receiver, arguments)
        assert_value_expression(receiver)

        flags = call_node_ignore_visibility_flag(receiver)
        flags |= CALL_NODE_FLAGS_INDEX if arguments.block.nil? || arguments.block.is_a?(BlockArgumentNode)

        node = call_node(flags)
        node.location = loc(receiver.start_offset, arguments_end(arguments))
        node.receiver = receiver
        node.message_loc = loc(loc_start(arguments.opening_loc), loc_end(arguments.closing_loc))
        node.opening_loc = arguments.opening_loc
        node.arguments = arguments_node(arguments)
        node.closing_loc = arguments.closing_loc
        node.block = arguments.block
        node.name = constant_name("[]")
        node
      end

      # pm_call_node_binary_create
      def call_node_binary(receiver, operator, argument, flags)
        assert_value_expression(receiver)
        assert_value_expression(argument)

        node = call_node(call_node_ignore_visibility_flag(receiver) | flags)
        node.location = loc([receiver.start_offset, argument.start_offset].min, [receiver.end_offset, argument.end_offset].max)
        node.receiver = receiver
        node.message_loc = operator.optional_location
        node.arguments = arguments_node_single(argument)
        node.name = token_name(operator)
        node
      end

      # pm_call_node_call_create: receiver.message(arguments). `kind` is the
      # reduction that gave the receiver.
      def call_node_call(receiver, kind, operator, message, arguments)
        assert_value_expression(receiver) unless kind == :block_call

        node = call_node(call_node_ignore_visibility_flag(receiver))
        node.location = loc(receiver.start_offset, arguments_end(arguments) || message.end)
        node.receiver = receiver
        node.call_operator_loc = operator.optional_location
        node.message_loc = message.optional_location
        node.opening_loc = arguments.opening_loc
        node.arguments = arguments_node(arguments)
        node.closing_loc = arguments.closing_loc
        node.block = arguments.block

        node.flag_set(CallNodeFlags::SAFE_NAVIGATION) if operator.type == :AMPERSAND_DOT

        # `foo.~@` names ~, as the symbol does.
        node.name = location_name(message.start, operator_symbol_name_end(message))
        node
      end

      # pm_call_node_call_synthesized_create
      def call_node_call_synthesized(receiver, message, arguments, location)
        node = call_node(0)
        node.location = location
        node.receiver = receiver
        node.arguments = arguments
        node.name = constant_name(message)
        node
      end

      # pm_call_node_fcall_create: message(arguments), which cannot be a
      # local variable.
      def call_node_fcall(message, arguments)
        node = call_node(CallNodeFlags::IGNORE_VISIBILITY)
        node.location = loc(message.start, arguments_end(arguments))
        node.message_loc = message.optional_location
        node.opening_loc = arguments.opening_loc
        node.arguments = arguments_node(arguments)
        node.closing_loc = arguments.closing_loc
        node.block = arguments.block
        node.name = token_name(message)
        node
      end

      # pm_call_node_fcall_synthesized_create
      def call_node_fcall_synthesized(arguments, name)
        node = call_node(CallNodeFlags::IGNORE_VISIBILITY)
        node.location = null_location
        node.arguments = arguments
        node.name = name
        node
      end

      # pm_call_node_not_create
      def call_node_not(receiver, message, arguments)
        assert_value_expression(receiver)
        receiver = conditional_predicate(receiver, :not) if receiver

        node = call_node(receiver.nil? ? 0 : call_node_ignore_visibility_flag(receiver))
        finish = loc_present?(arguments.closing_loc) ? loc_end(arguments.closing_loc) : receiver.end_offset
        node.location = loc(message.start, finish)
        node.receiver = receiver
        node.message_loc = message.optional_location
        node.opening_loc = arguments.opening_loc
        node.arguments = arguments_node(arguments)
        node.closing_loc = arguments.closing_loc
        node.name = constant_name("!")
        node
      end

      # pm_call_node_shorthand_create: receiver.(arguments)
      def call_node_shorthand(receiver, kind, operator, arguments)
        assert_value_expression(receiver) unless kind == :block_call

        node = call_node(call_node_ignore_visibility_flag(receiver))
        node.location = loc(receiver.start_offset, arguments_end(arguments))
        node.receiver = receiver
        node.call_operator_loc = operator.optional_location
        node.opening_loc = arguments.opening_loc
        node.arguments = arguments_node(arguments)
        node.closing_loc = arguments.closing_loc
        node.block = arguments.block

        node.flag_set(CallNodeFlags::SAFE_NAVIGATION) if operator.type == :AMPERSAND_DOT

        node.name = constant_name("call")
        node
      end

      # pm_call_node_unary_create
      def call_node_unary(operator, receiver, name)
        assert_value_expression(receiver)

        node = call_node(call_node_ignore_visibility_flag(receiver))
        node.location = loc(operator.start, receiver.end_offset)
        node.receiver = receiver
        node.message_loc = operator.optional_location
        node.name = constant_name(name)
        node
      end

      # pm_call_node_variable_call_create: a name that could also have been
      # a local variable.
      def call_node_variable_call(message)
        node = call_node(CallNodeFlags::IGNORE_VISIBILITY)
        node.location = message.location
        node.message_loc = message.optional_location
        node.name = token_name(message)
        node
      end

      # pm_call_node_writable_p: whether `node` can be the target of an
      # operator write.
      def call_node_writable?(node)
        message_loc = node.message_loc
        return false unless loc_present?(message_loc)

        last = @source.getbyte(loc_end(message_loc) - 1)
        last != 0x21 && last != 0x3F && (node.receiver.nil? || loc_present?(node.call_operator_loc)) &&
          identifier_start_width(loc_start(message_loc)) != 0 && node.opening_loc.nil? && node.arguments.nil? && node.block.nil?
      end

      # pm_call_node_index_target_p: `a[b]`, and not `a[b] = c`.
      def call_node_index_target?(node)
        node.flags & (CALL_NODE_FLAGS_INDEX | CallNodeFlags::ATTRIBUTE_WRITE) == CALL_NODE_FLAGS_INDEX
      end

      # pm_call_write_read_name_init: the write name without its `=`.
      def call_write_read_name(write_name)
        bytes = @constant_pool.bytes(constant_id_of(write_name))
        return constant_name("") if bytes.empty?

        constant_symbol(constant_id_owned(bytes.byteslice(0, bytes.bytesize - 1)))
      end

      # pm_call_and_write_node_create
      def call_and_write_node(target, operator, value)
        CallAndWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), target.flags,
                             target.receiver, target.call_operator_loc, target.message_loc,
                             call_write_read_name(target.name), target.name, operator.location, value)
      end

      # pm_index_arguments_check: from 3.4, no keywords or block in an index.
      def index_arguments_check(arguments, block)
        return unless @version >= Options::VERSION_CRUBY_3_4

        if arguments&.flag?(ArgumentsNodeFlags::CONTAINS_KEYWORDS)
          keywords = arguments.arguments.find { |argument| argument.is_a?(KeywordHashNode) }
          err_node(keywords, :unexpected_index_keywords) if keywords
        end

        err_node(block, :unexpected_index_block) if block
      end

      # pm_index_and_write_node_create
      def index_and_write_node(target, operator, value)
        index_arguments_check(target.arguments, target.block)
        IndexAndWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), target.flags,
                              target.receiver, target.call_operator_loc, target.opening_loc, target.arguments,
                              target.closing_loc, target.block, operator.location, value)
      end

      # pm_call_operator_write_node_create
      # The binary operator is interned before the read name, as the C's
      # initializer runs first.
      def call_operator_write_node(target, operator, value)
        location = loc(target.start_offset, value.end_offset)
        id = next_node_id
        binary_operator = location_name(operator.start, operator.end - 1)
        CallOperatorWriteNode.new(@node_source, id, location, target.flags, target.receiver, target.call_operator_loc,
                                  target.message_loc, call_write_read_name(target.name), target.name, binary_operator,
                                  operator.location, value)
      end

      # pm_index_operator_write_node_create
      def index_operator_write_node(target, operator, value)
        index_arguments_check(target.arguments, target.block)
        IndexOperatorWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), target.flags,
                                   target.receiver, target.call_operator_loc, target.opening_loc, target.arguments,
                                   target.closing_loc, target.block, location_name(operator.start, operator.end - 1),
                                   operator.location, value)
      end

      # pm_call_or_write_node_create
      def call_or_write_node(target, operator, value)
        CallOrWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), target.flags,
                            target.receiver, target.call_operator_loc, target.message_loc,
                            call_write_read_name(target.name), target.name, operator.location, value)
      end

      # pm_index_or_write_node_create
      def index_or_write_node(target, operator, value)
        index_arguments_check(target.arguments, target.block)
        IndexOrWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), target.flags,
                             target.receiver, target.call_operator_loc, target.opening_loc, target.arguments,
                             target.closing_loc, target.block, operator.location, value)
      end

      # pm_call_target_node_create. A call operator missing after an error
      # gets an empty location, as the location is required.
      def call_target_node(target)
        call_operator_loc = target.call_operator_loc || loc(target.start_offset, target.start_offset)
        CallTargetNode.new(@node_source, next_node_id, target.location, target.flags,
                           target.receiver, call_operator_loc, target.name, target.message_loc)
      end

      # pm_index_target_node_create
      def index_target_node(target)
        index_arguments_check(target.arguments, target.block)
        IndexTargetNode.new(@node_source, next_node_id, target.location, target.flags | CallNodeFlags::ATTRIBUTE_WRITE,
                            target.receiver, target.opening_loc, target.arguments, target.closing_loc, target.block)
      end

      # pm_capture_pattern_node_create
      def capture_pattern_node(value, target, operator)
        CapturePatternNode.new(@node_source, next_node_id, loc(value.start_offset, target.end_offset), 0,
                               value, target, operator.location)
      end

      # pm_case_node_create
      def case_node(case_keyword, predicate, conditions, else_clause, end_keyword)
        CaseNode.new(@node_source, next_node_id, loc(case_keyword.start, end_keyword.end), 0,
                     predicate, conditions, else_clause, case_keyword.location, end_keyword.location)
      end

      # pm_case_match_node_create
      def case_match_node(case_keyword, predicate, conditions, else_clause, end_keyword)
        CaseMatchNode.new(@node_source, next_node_id, loc(case_keyword.start, end_keyword.end), 0,
                          predicate, conditions, else_clause, case_keyword.location, end_keyword.location)
      end

      # pm_class_node_create
      def class_node(locals, class_keyword, constant_path, name, inheritance_operator, superclass, body, end_keyword)
        location = loc(class_keyword.start, end_keyword.end)
        id = next_node_id
        ClassNode.new(@node_source, id, location, 0, locals, class_keyword.location, constant_path,
                      inheritance_operator.optional_location, superclass, body, end_keyword.location, token_name(name))
      end

      # pm_class_variable_and_write_node_create
      def class_variable_and_write_node(target, operator, value)
        ClassVariableAndWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                      target.name, target.location, operator.location, value)
      end

      # pm_class_variable_operator_write_node_create
      def class_variable_operator_write_node(target, operator, value)
        ClassVariableOperatorWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                           target.name, target.location, operator.location, value,
                                           location_name(operator.start, operator.end - 1))
      end

      # pm_class_variable_or_write_node_create
      def class_variable_or_write_node(target, operator, value)
        ClassVariableOrWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                     target.name, target.location, operator.location, value)
      end

      # pm_class_variable_read_node_create
      def class_variable_read_node(token)
        ClassVariableReadNode.new(@node_source, next_node_id, token.location, 0, token_name(token))
      end

      # pm_implicit_array_write_flags: `flags` when the value is an array
      # without brackets (`a = 1, 2` or `a = *b`).
      def implicit_array_write_flags(node, flags)
        node.is_a?(ArrayNode) && node.opening_loc.nil? ? flags : 0
      end

      # pm_class_variable_write_node_create
      def class_variable_write_node(read_node, operator, value)
        flags = implicit_array_write_flags(value, WRITE_NODE_FLAGS_IMPLICIT_ARRAY)
        ClassVariableWriteNode.new(@node_source, next_node_id, loc(read_node.start_offset, value.end_offset), flags,
                                   read_node.name, read_node.location, value, operator.location)
      end

      # pm_constant_path_and_write_node_create
      def constant_path_and_write_node(target, operator, value)
        ConstantPathAndWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                     target, operator.location, value)
      end

      # pm_constant_path_operator_write_node_create
      def constant_path_operator_write_node(target, operator, value)
        ConstantPathOperatorWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                          target, operator.location, value, location_name(operator.start, operator.end - 1))
      end

      # pm_constant_path_or_write_node_create
      def constant_path_or_write_node(target, operator, value)
        ConstantPathOrWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                    target, operator.location, value)
      end

      # pm_constant_path_node_create
      def constant_path_node(parent, delimiter, name_token)
        assert_value_expression(parent)

        name = name_token.type == :CONSTANT ? token_name(name_token) : nil
        start = parent.nil? ? delimiter.start : parent.start_offset
        ConstantPathNode.new(@node_source, next_node_id, loc(start, name_token.end), 0,
                             parent, name, delimiter.location, name_token.location)
      end

      # pm_constant_path_write_node_create
      def constant_path_write_node(target, operator, value)
        flags = implicit_array_write_flags(value, WRITE_NODE_FLAGS_IMPLICIT_ARRAY)
        ConstantPathWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), flags,
                                  target, operator.optional_location, value)
      end

      # pm_constant_and_write_node_create
      def constant_and_write_node(target, operator, value)
        ConstantAndWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                 target.name, target.location, operator.location, value)
      end

      # pm_constant_operator_write_node_create
      def constant_operator_write_node(target, operator, value)
        ConstantOperatorWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                      target.name, target.location, operator.location, value,
                                      location_name(operator.start, operator.end - 1))
      end

      # pm_constant_or_write_node_create
      def constant_or_write_node(target, operator, value)
        ConstantOrWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                target.name, target.location, operator.location, value)
      end

      # pm_constant_read_node_create
      def constant_read_node(name)
        ConstantReadNode.new(@node_source, next_node_id, name.location, 0, token_name(name))
      end

      # pm_constant_write_node_create
      def constant_write_node(target, operator, value)
        flags = implicit_array_write_flags(value, WRITE_NODE_FLAGS_IMPLICIT_ARRAY)
        ConstantWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), flags,
                              target.name, target.location, value, operator.optional_location)
      end

      # pm_def_node_receiver_array_literal_p: whether an array with a splat in
      # it is still a literal, as `[1, *[2]]` is.
      def def_node_receiver_array_literal?(array)
        elements = array.elements
        return false if elements.size == 1 || elements[1].is_a?(KeywordHashNode)

        elements.all? do |element|
          next true unless element.is_a?(SplatNode)

          operand = element.expression
          operand.is_a?(ArrayNode) && !operand.elements.empty? &&
            (!operand.flag?(ArrayNodeFlags::CONTAINS_SPLAT) || def_node_receiver_array_literal?(operand))
        end
      end

      # pm_def_node_receiver_check: no singleton methods on literals.
      def def_node_receiver_check(node)
        case node
        when BeginNode
          return if node.rescue_clause || node.ensure_clause

          def_node_receiver_check(node.statements) if node.statements
        when ParenthesesNode
          def_node_receiver_check(node.body) if node.body
        when StatementsNode
          def_node_receiver_check(node.body.last)
        when ArrayNode, FloatNode, ImaginaryNode, IntegerNode, InterpolatedRegularExpressionNode, InterpolatedStringNode,
             InterpolatedSymbolNode, InterpolatedXStringNode, RationalNode, RegularExpressionNode, SourceEncodingNode,
             SourceFileNode, SourceLineNode, StringNode, SymbolNode, XStringNode
          return if node.is_a?(ArrayNode) && node.flag?(ArrayNodeFlags::CONTAINS_SPLAT) && !def_node_receiver_array_literal?(node)

          err_node(node, :singleton_for_literals)
        end
      end

      # pm_def_node_create
      def def_node(name, name_loc, receiver, parameters, body, locals, def_keyword, operator, lparen, rparen, equal, end_keyword)
        def_node_receiver_check(receiver) if receiver

        location = end_keyword.provided? ? loc(def_keyword.start, end_keyword.end) : loc(def_keyword.start, body.end_offset)
        DefNode.new(@node_source, next_node_id, location, 0, name, name_loc.location, receiver, parameters, body, locals,
                    def_keyword.location, operator.optional_location, lparen.optional_location,
                    rparen.optional_location, equal.optional_location, end_keyword.optional_location)
      end

      # pm_defined_node_create
      def defined_node(lparen, value, rparen, keyword)
        location = rparen.provided? ? loc(keyword.start, rparen.end) : loc(keyword.start, value.end_offset)
        DefinedNode.new(@node_source, next_node_id, location, 0, lparen.optional_location, value,
                        rparen.optional_location, keyword.location)
      end

      # pm_else_node_create
      def else_node(else_keyword, statements, end_keyword)
        finish = end_keyword.provided? ? end_keyword.end : statements.end_offset
        ElseNode.new(@node_source, next_node_id, loc(else_keyword.start, finish), 0,
                     else_keyword.location, statements, end_keyword.optional_location)
      end

      # pm_embedded_statements_node_create
      def embedded_statements_node(opening, statements, closing)
        value = statements_node_single_expression_unwrap(statements)
        literal = value.is_a?(StringNode) ||
                  (value.is_a?(InterpolatedStringNode) && value.flag?(InterpolatedStringNodeFlags::LITERAL_CONTENT))

        EmbeddedStatementsNode.new(@node_source, next_node_id, loc(opening.start, closing.end),
                                   literal ? EmbeddedStatementsNodeFlags::LITERAL_CONTENT : 0,
                                   opening.location, statements, closing.location)
      end

      # pm_embedded_variable_node_create
      def embedded_variable_node(operator, variable)
        EmbeddedVariableNode.new(@node_source, next_node_id, loc(operator.start, variable.end_offset), 0,
                                 operator.location, variable)
      end

      # pm_ensure_node_create
      def ensure_node(ensure_keyword, statements, end_keyword)
        EnsureNode.new(@node_source, next_node_id, loc(ensure_keyword.start, end_keyword.end), 0,
                       ensure_keyword.location, statements, end_keyword.location)
      end

      # pm_false_node_create
      def false_node(token) = FalseNode.new(@node_source, next_node_id, token.location, NodeFlags::STATIC_LITERAL)

      # pm_find_pattern_node_create: the first and the last node are splats.
      def find_pattern_node(nodes)
        left = nodes.first
        right = nodes.last
        FindPatternNode.new(@node_source, next_node_id, loc(left.start_offset, right.end_offset), 0,
                            nil, left, nodes[1...-1], right, nil, nil)
      end

      # pm_float_node_value: the token's value, with a warning when it is out
      # of range that shows at most 20 of the token's bytes.
      def float_node_value(token)
        text = token_slice(token)
        value = quietly { Float(text.delete("_"), exception: false) } || 0.0
        # A value too small to be more than zero is out of range too.
        if value.infinite? || (value.zero? && text.sub(/e.*/i, "").match?(/[1-9]/))
          truncated = text.bytesize > 20
          warn_token(token, :float_out_of_range, truncated ? text.byteslice(0, 20) : text, truncated ? "..." : "")
        end
        value
      end

      # The block's return value, without ruby's own out-of-range warning,
      # which $VERBOSE prints.
      def quietly
        verbose = $VERBOSE
        $VERBOSE = nil
        yield
      ensure
        $VERBOSE = verbose
      end

      # pm_float_node_create
      def float_node(token)
        id = next_node_id
        FloatNode.new(@node_source, id, token.location, NodeFlags::STATIC_LITERAL, float_node_value(token))
      end

      # pm_float_node_imaginary_create: the numeric is made after the
      # imaginary, as the C's initializer runs in order.
      def float_node_imaginary(token)
        location = token.location
        id = next_node_id
        numeric = float_node(Token.new(:FLOAT, token.start, token.end - 1))
        ImaginaryNode.new(@node_source, id, location, NodeFlags::STATIC_LITERAL, numeric)
      end

      # pm_float_node_rational_create: the digits over a power of ten, in
      # lowest terms (pm_integer_parse_rational).
      def float_node_rational(token)
        node = RationalNode.new(@node_source, next_node_id, token.location,
                                IntegerBaseFlags::DECIMAL | NodeFlags::STATIC_LITERAL, 0, 0)

        whole, fraction = @source.byteslice(token.start, token.end - 1 - token.start).delete("_").split(".", 2)
        fraction = fraction.sub(/0+\z/, "")
        numerator = "#{whole}#{fraction}".to_i(10)
        denominator = 10**fraction.bytesize
        divisor = numerator.gcd(denominator)

        node.numerator = numerator / divisor
        node.denominator = denominator / divisor
        node
      end

      # pm_float_node_rational_imaginary_create
      def float_node_rational_imaginary(token)
        location = token.location
        id = next_node_id
        numeric = float_node_rational(Token.new(:FLOAT_RATIONAL, token.start, token.end - 1))
        ImaginaryNode.new(@node_source, id, location, NodeFlags::STATIC_LITERAL, numeric)
      end

      # pm_for_node_create
      def for_node(index, collection, statements, for_keyword, in_keyword, do_keyword, end_keyword)
        ForNode.new(@node_source, next_node_id, loc(for_keyword.start, end_keyword.end), 0,
                    index, collection, statements, for_keyword.location, in_keyword.location,
                    do_keyword.optional_location, end_keyword.location)
      end

      # pm_forwarding_arguments_node_create
      def forwarding_arguments_node(token) = ForwardingArgumentsNode.new(@node_source, next_node_id, token.location, 0)

      # pm_forwarding_parameter_node_create
      def forwarding_parameter_node(token) = ForwardingParameterNode.new(@node_source, next_node_id, token.location, 0)

      # pm_forwarding_super_node_create
      def forwarding_super_node(token, arguments)
        block = arguments.block
        location = block.nil? ? token.location : loc(token.start, block.end_offset)
        ForwardingSuperNode.new(@node_source, next_node_id, location, 0, token.location, block)
      end

      # pm_hash_pattern_node_empty_create
      def hash_pattern_node_empty(opening, closing)
        HashPatternNode.new(@node_source, next_node_id, loc(opening.start, closing.end), 0,
                            nil, [], nil, opening.location, closing.location)
      end

      # pm_hash_pattern_node_node_list_create
      def hash_pattern_node_node_list(elements, rest)
        if elements.empty?
          location = rest.location
        else
          start = elements.first.start_offset
          finish = elements.last.end_offset
          location = rest ? loc([rest.start_offset, start].min, [rest.end_offset, finish].max) : loc(start, finish)
        end

        HashPatternNode.new(@node_source, next_node_id, location, 0, nil, elements, rest, nil, nil)
      end

      # pm_global_variable_write_name
      def global_variable_write_name(target)
        case target
        when GlobalVariableReadNode, BackReferenceReadNode then target.name
        when NumberedReferenceReadNode then location_name(target.start_offset, target.end_offset)
        end
      end

      # pm_global_variable_and_write_node_create
      def global_variable_and_write_node(target, operator, value)
        location = loc(target.start_offset, value.end_offset)
        id = next_node_id
        GlobalVariableAndWriteNode.new(@node_source, id, location, 0, global_variable_write_name(target),
                                       target.location, operator.location, value)
      end

      # pm_global_variable_operator_write_node_create
      def global_variable_operator_write_node(target, operator, value)
        location = loc(target.start_offset, value.end_offset)
        id = next_node_id
        name = global_variable_write_name(target)
        GlobalVariableOperatorWriteNode.new(@node_source, id, location, 0, name, target.location, operator.location,
                                            value, location_name(operator.start, operator.end - 1))
      end

      # pm_global_variable_or_write_node_create
      def global_variable_or_write_node(target, operator, value)
        location = loc(target.start_offset, value.end_offset)
        id = next_node_id
        GlobalVariableOrWriteNode.new(@node_source, id, location, 0, global_variable_write_name(target),
                                      target.location, operator.location, value)
      end

      # pm_global_variable_read_node_create
      def global_variable_read_node(name)
        GlobalVariableReadNode.new(@node_source, next_node_id, name.location, 0, token_name(name))
      end

      # pm_global_variable_read_node_synthesized_create
      def global_variable_read_node_synthesized(name)
        GlobalVariableReadNode.new(@node_source, next_node_id, null_location, 0, name)
      end

      # pm_global_variable_write_node_create
      def global_variable_write_node(target, operator, value)
        flags = implicit_array_write_flags(value, WRITE_NODE_FLAGS_IMPLICIT_ARRAY)
        location = loc(target.start_offset, value.end_offset)
        id = next_node_id
        GlobalVariableWriteNode.new(@node_source, id, location, flags, global_variable_write_name(target),
                                    target.location, value, operator.optional_location)
      end

      # pm_global_variable_write_node_synthesized_create
      def global_variable_write_node_synthesized(name, value)
        GlobalVariableWriteNode.new(@node_source, next_node_id, null_location, 0, name, null_location, value, null_location)
      end

      # pm_hash_node_create, from its elements. The C works out the flags as
      # each element is appended (pm_hash_elements_append).
      def hash_node(opening, elements, closing)
        flags = elements.all? { |element| element.flag?(NodeFlags::STATIC_LITERAL) } ? NodeFlags::STATIC_LITERAL : 0
        HashNode.new(@node_source, next_node_id, loc(opening.start, closing.end), flags,
                     opening.location, elements, closing.location)
      end

      # pm_if_node_create
      def if_node(if_keyword, predicate, then_keyword, statements, subsequent, end_keyword)
        predicate = conditional_predicate(predicate, :conditional)

        finish =
          if end_keyword.provided? then end_keyword.end
          elsif subsequent then subsequent.end_offset
          elsif statements_node_body_length(statements) != 0 then statements.end_offset
          else predicate.end_offset
          end

        IfNode.new(@node_source, next_node_id, loc(if_keyword.start, finish), NodeFlags::NEWLINE,
                   if_keyword.location, predicate, then_keyword.optional_location, statements, subsequent,
                   end_keyword.optional_location)
      end

      # pm_if_node_modifier_create
      def if_node_modifier(statement, if_keyword, predicate)
        predicate = conditional_predicate(predicate, :conditional)
        statements = statements_node_single(statement, true)

        IfNode.new(@node_source, next_node_id, loc(statement.start_offset, predicate.end_offset), NodeFlags::NEWLINE,
                   if_keyword.location, predicate, nil, statements, nil, nil)
      end

      # pm_if_node_ternary_create
      def if_node_ternary(predicate, qmark, true_expression, colon, false_expression)
        assert_value_expression(predicate)
        predicate = conditional_predicate(predicate, :conditional)

        if_statements = statements_node_single(true_expression, true)
        else_statements = statements_node_single(false_expression, true)
        subsequent = else_node(colon, else_statements, NOT_PROVIDED)

        IfNode.new(@node_source, next_node_id, loc(predicate.start_offset, false_expression.end_offset), NodeFlags::NEWLINE,
                   nil, predicate, qmark.location, if_statements, subsequent, nil)
      end

      # pm_if_node_end_keyword_loc_set, pm_else_node_end_keyword_loc_set,
      # pm_unless_node_end_keyword_loc_set
      def end_keyword_loc_set(node, keyword)
        node.end_offset = keyword.end
        node.end_keyword_loc = keyword.location
      end

      # pm_implicit_node_create
      def implicit_node(value) = ImplicitNode.new(@node_source, next_node_id, value.location, 0, value)

      # pm_implicit_rest_node_create
      def implicit_rest_node(token) = ImplicitRestNode.new(@node_source, next_node_id, token.location, 0)

      # The pm_integer_base_t of a node's base flag.
      INTEGER_BASES = {
        IntegerBaseFlags::BINARY => :binary, IntegerBaseFlags::OCTAL => :octal,
        IntegerBaseFlags::DECIMAL => :decimal, IntegerBaseFlags::HEXADECIMAL => :hexadecimal
      }

      # pm_integer_parse: the value of digits in `base` (:default, :binary,
      # :octal, :decimal, :hexadecimal or :unknown) from `start` to `finish`,
      # past the prefix and without underscores. The lexer has validated
      # them.
      def integer_parse(base, start, finish)
        start += 1 if @source.getbyte(start) == 0x2B # +

        radix = 10
        case base
        when :default
          start += 1 while @source.getbyte(start) == 0x30
        when :binary
          start += 2
          radix = 2
        when :octal
          start += 1
          start += 1 if [0x5F, 0x6F, 0x4F].include?(@source.getbyte(start)) # _ o O
          radix = 8
        when :decimal
          start += 2 if @source.getbyte(start) == 0x30 && finish - start > 1
        when :hexadecimal
          start += 2
          radix = 16
        when :unknown
          if @source.getbyte(start) == 0x30 && finish - start > 1
            case @source.getbyte(start + 1)
            when 0x5F then start += 2; radix = 8
            when 0x30..0x37 then start += 1; radix = 8
            when 0x62, 0x42 then start += 2; radix = 2
            when 0x6F, 0x4F then start += 2; radix = 8
            when 0x64, 0x44 then start += 2
            when 0x78, 0x58 then start += 2; radix = 16
            end
          end
        end

        return 0 if start >= finish

        @source.byteslice(start, finish - start).delete("_").to_i(radix)
      end

      # pm_integer_node_create
      def integer_node(base, token)
        node = IntegerNode.new(@node_source, next_node_id, token.location, base | NodeFlags::STATIC_LITERAL, 0)
        # The lexer keeps the value of the last short decimal it read.
        node.value =
          if @integer_start == token.start
            @integer_value
          else
            integer_parse(INTEGER_BASES.fetch(base), token.start, token.end)
          end
        node
      end

      # pm_integer_node_imaginary_create
      def integer_node_imaginary(base, token)
        location = token.location
        id = next_node_id
        numeric = integer_node(base, Token.new(:INTEGER, token.start, token.end - 1))
        ImaginaryNode.new(@node_source, id, location, NodeFlags::STATIC_LITERAL, numeric)
      end

      # pm_integer_node_rational_create
      def integer_node_rational(base, token)
        node = RationalNode.new(@node_source, next_node_id, token.location, base | NodeFlags::STATIC_LITERAL, 0, 1)
        node.numerator = integer_parse(INTEGER_BASES.fetch(base), token.start, token.end - 1)
        node
      end

      # pm_integer_node_rational_imaginary_create
      def integer_node_rational_imaginary(base, token)
        location = token.location
        id = next_node_id
        numeric = integer_node_rational(base, Token.new(:INTEGER_RATIONAL, token.start, token.end - 1))
        ImaginaryNode.new(@node_source, id, location, NodeFlags::STATIC_LITERAL, numeric)
      end

      # pm_in_node_create
      def in_node(pattern, statements, in_keyword, then_keyword)
        finish =
          if statements then statements.end_offset
          elsif then_keyword.provided? then then_keyword.end
          else pattern.end_offset
          end

        InNode.new(@node_source, next_node_id, loc(in_keyword.start, finish), 0,
                   pattern, statements, in_keyword.location, then_keyword.optional_location)
      end

      # pm_instance_variable_and_write_node_create
      def instance_variable_and_write_node(target, operator, value)
        InstanceVariableAndWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                         target.name, target.location, operator.location, value)
      end

      # pm_instance_variable_operator_write_node_create
      def instance_variable_operator_write_node(target, operator, value)
        InstanceVariableOperatorWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                              target.name, target.location, operator.location, value,
                                              location_name(operator.start, operator.end - 1))
      end

      # pm_instance_variable_or_write_node_create
      def instance_variable_or_write_node(target, operator, value)
        InstanceVariableOrWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                        target.name, target.location, operator.location, value)
      end

      # pm_instance_variable_read_node_create
      def instance_variable_read_node(token)
        InstanceVariableReadNode.new(@node_source, next_node_id, token.location, 0, token_name(token))
      end

      # pm_instance_variable_write_node_create
      def instance_variable_write_node(read_node, operator, value)
        flags = implicit_array_write_flags(value, WRITE_NODE_FLAGS_IMPLICIT_ARRAY)
        InstanceVariableWriteNode.new(@node_source, next_node_id, loc(read_node.start_offset, value.end_offset), flags,
                                      read_node.name, read_node.location, value, operator.optional_location)
      end

      # pm_interpolated_part_flags: the flags of a regexp, symbol or xstring
      # after one of its parts, which may leave it no static literal.
      def interpolated_part_flags(flags, part, unwrap_begin)
        case part
        when StringNode
          part.flag_set(NodeFlags::STATIC_LITERAL | StringFlags::FROZEN)
        when EmbeddedStatementsNode
          embedded =
            if unwrap_begin
              statements_node_single_expression_unwrap(part.statements)
            else
              statements_node_single_expression(part.statements)
            end

          if embedded.is_a?(StringNode)
            embedded.flag_set(NodeFlags::STATIC_LITERAL | StringFlags::FROZEN)
          elsif !(embedded.is_a?(InterpolatedStringNode) && embedded.flag?(INTERPOLATED_STRING_FLAGS_STATIC_VALUE))
            return flags & ~NodeFlags::STATIC_LITERAL
          end
        when EmbeddedVariableNode
          return flags & ~NodeFlags::STATIC_LITERAL
        end
        flags
      end

      # pm_interpolated_location
      def interpolated_location(opening, parts, closing)
        start = 0
        finish = closing.provided? ? closing.end : 0

        if opening.provided?
          start = opening.start
          finish = opening.end unless closing.provided?
        elsif !parts.empty?
          start = parts.first.start_offset
        end
        finish = parts.last.end_offset if !parts.empty? && parts.last.end_offset > finish
        loc(start, finish)
      end

      # pm_interpolated_regular_expression_node_create
      def interpolated_regular_expression_node(opening, parts, closing)
        flags = NodeFlags::STATIC_LITERAL
        parts.each do |part|
          flags = interpolated_part_flags(flags, part, true)
          flags |= RegularExpressionFlags::CONTAINS_INTERPOLATION unless part.is_a?(StringNode)
        end
        flags |= regular_expression_flags(closing)

        InterpolatedRegularExpressionNode.new(@node_source, next_node_id, loc(opening.start, closing.end), flags,
                                              opening.location, parts, closing.location)
      end

      # PM_INTERPOLATED_STRING_NODE_FLAGS_STATIC_VALUE and _DEDENTED: a string
      # whose value is known while parsing, frozen or not, and one a `<<~`
      # heredoc dedents.
      INTERPOLATED_STRING_FLAGS_LAST = InterpolatedStringNodeFlags.constants.map { |name| InterpolatedStringNodeFlags.const_get(name) }.max
      INTERPOLATED_STRING_FLAGS_STATIC_VALUE = INTERPOLATED_STRING_FLAGS_LAST << 1
      INTERPOLATED_STRING_FLAGS_DEDENTED = INTERPOLATED_STRING_FLAGS_LAST << 2

      # PM_STRING_CONCAT_ENCODING_*: the one encoding of adjacent plain
      # strings, once they are joined. None of them means it is unknown.
      STRING_CONCAT_ENCODING_ASCII_ONLY = INTERPOLATED_STRING_FLAGS_LAST << 3
      STRING_CONCAT_ENCODING_SOURCE = INTERPOLATED_STRING_FLAGS_LAST << 4
      STRING_CONCAT_ENCODING_UTF8 = INTERPOLATED_STRING_FLAGS_LAST << 5
      STRING_CONCAT_ENCODING_BINARY = INTERPOLATED_STRING_FLAGS_LAST << 6

      INTERPOLATED_STRING_FLAGS = NodeFlags::STATIC_LITERAL | InterpolatedStringNodeFlags::FROZEN | InterpolatedStringNodeFlags::MUTABLE

      # pm_string_part_literal_content_p: whether the part's text is known
      # while parsing. Dedenting a heredoc folds `#{"..."}` into its text.
      def string_part_literal_content?(part, dedent)
        case part
        when StringNode then true
        when InterpolatedStringNode then part.flag?(InterpolatedStringNodeFlags::LITERAL_CONTENT)
        when EmbeddedStatementsNode then dedent && part.flag?(EmbeddedStatementsNodeFlags::LITERAL_CONTENT)
        else false
        end
      end

      # The MUTABLE_FLAGS of pm_interpolated_string_node_create, for a string
      # that is still a static literal.
      def interpolated_string_mutable_flags(flags)
        return flags if flags.nobits?(NodeFlags::STATIC_LITERAL)

        (flags | InterpolatedStringNodeFlags::MUTABLE) & ~InterpolatedStringNodeFlags::FROZEN
      end

      # The flags a string literal starts with under the
      # frozen_string_literal magic comment or option.
      def frozen_string_literal_flags(disabled, enabled)
        case @frozen_string_literal
        when Options::FROZEN_STRING_LITERAL_DISABLED then disabled
        when Options::FROZEN_STRING_LITERAL_ENABLED then enabled
        else 0
        end
      end

      # pm_interpolated_string_node_create: `dedent` for a `<<~` heredoc.
      def interpolated_string_node(opening, parts, closing, dedent = false)
        location = interpolated_location(opening, parts, closing)
        flags = NodeFlags::STATIC_LITERAL | INTERPOLATED_STRING_FLAGS_STATIC_VALUE | InterpolatedStringNodeFlags::LITERAL_CONTENT |
                frozen_string_literal_flags(InterpolatedStringNodeFlags::MUTABLE, InterpolatedStringNodeFlags::FROZEN)
        flags |= INTERPOLATED_STRING_FLAGS_DEDENTED if dedent

        parts.each_with_index do |part, index|
          flags &= ~InterpolatedStringNodeFlags::LITERAL_CONTENT unless string_part_literal_content?(part, dedent)

          case part
          when StringNode
            # Joined frozen strings (`'foo' 'bar'`) stay frozen.
            flags &= ~NodeFlags::STATIC_LITERAL unless part.flag?(StringFlags::FROZEN)
            part.flags = (part.flags | NodeFlags::STATIC_LITERAL | StringFlags::FROZEN) & ~StringFlags::MUTABLE
          when InterpolatedStringNode
            flags &= ~INTERPOLATED_STRING_FLAGS unless part.flag?(NodeFlags::STATIC_LITERAL)
            flags &= ~INTERPOLATED_STRING_FLAGS_STATIC_VALUE unless part.flag?(INTERPOLATED_STRING_FLAGS_STATIC_VALUE)
          when EmbeddedStatementsNode
            embedded = statements_node_single_expression(part.statements)

            if embedded.is_a?(StringNode)
              embedded.flags = (embedded.flags | NodeFlags::STATIC_LITERAL | StringFlags::FROZEN) & ~StringFlags::MUTABLE
              flags = interpolated_string_mutable_flags(flags)
            else
              interpolated = embedded.is_a?(InterpolatedStringNode)
              flags =
                if interpolated && embedded.flag?(NodeFlags::STATIC_LITERAL) then interpolated_string_mutable_flags(flags)
                else flags & ~INTERPOLATED_STRING_FLAGS
                end
              unless interpolated && embedded.flag?(INTERPOLATED_STRING_FLAGS_STATIC_VALUE)
                flags &= ~INTERPOLATED_STRING_FLAGS_STATIC_VALUE
              end
            end
          when EmbeddedVariableNode, ErrorRecoveryNode
            flags &= ~(INTERPOLATED_STRING_FLAGS | INTERPOLATED_STRING_FLAGS_STATIC_VALUE)
          when XStringNode, InterpolatedXStringNode, SymbolNode, InterpolatedSymbolNode
            # Only after an error: the part is not valid here.
            flags &= ~(INTERPOLATED_STRING_FLAGS | INTERPOLATED_STRING_FLAGS_STATIC_VALUE)
            parts[index] = error_recovery_node_unexpected(part)
          end
        end

        InterpolatedStringNode.new(@node_source, next_node_id, location, flags,
                                   opening.optional_location, parts, closing.optional_location)
      end

      # pm_interpolated_symbol_node_create. With an `error_token`, a symbol of
      # text alone that a heredoc in the middle split is checked as a whole,
      # since the lexer checked only the source's bytes.
      def interpolated_symbol_node(opening, error_token, parts, closing)
        flags = NodeFlags::STATIC_LITERAL
        literal = !error_token.nil? && parts.size > 1
        rewritten = false

        parts.each do |part|
          flags = interpolated_part_flags(flags, part, false)

          if !part.is_a?(StringNode)
            flags |= InterpolatedSymbolNodeFlags::CONTAINS_INTERPOLATION
            literal = false
          elsif literal && !rewritten
            rewritten = !part.unescaped.empty? && part.unescaped != location_slice(part.content_loc)
          end
        end

        if literal && rewritten
          joined = parts.map { |part| part.unescaped.b }.join
          symbol_encoding(error_token, joined, true, string_node_encoding(parts.last))
        end

        InterpolatedSymbolNode.new(@node_source, next_node_id, interpolated_location(opening, parts, closing), flags,
                                   opening.optional_location, parts, closing.optional_location)
      end

      # pm_interpolated_xstring_node_create
      def interpolated_xstring_node(opening, parts, closing, dedent = false)
        heredoc = opening.type == :HEREDOC_START
        flags = InterpolatedXStringNodeFlags::LITERAL_CONTENT
        parts.each do |part|
          flags &= ~InterpolatedXStringNodeFlags::LITERAL_CONTENT unless string_part_literal_content?(part, dedent)
          flags = interpolated_part_flags(flags, part, false) unless heredoc
        end

        InterpolatedXStringNode.new(@node_source, next_node_id, heredoc ? opening.location : loc(opening.start, closing.end), flags,
                                    opening.location, parts, closing.location)
      end

      # pm_it_local_variable_read_node_create
      def it_local_variable_read_node(name) = ItLocalVariableReadNode.new(@node_source, next_node_id, name.location, 0)

      # pm_it_parameters_node_create
      def it_parameters_node(opening, closing)
        ItParametersNode.new(@node_source, next_node_id, loc(opening.start, closing.end), 0)
      end

      # pm_keyword_hash_node_create, from its elements. The C works out the
      # flags as each element is appended (pm_hash_elements_append).
      def keyword_hash_node(elements)
        symbol_keys = elements.all? do |element|
          next false unless element.is_a?(AssocNode)

          key = element.key
          key.is_a?(SymbolNode) ||
            (key.is_a?(InterpolatedSymbolNode) && !key.flag?(InterpolatedSymbolNodeFlags::CONTAINS_INTERPOLATION))
        end
        flags = symbol_keys ? KeywordHashNodeFlags::SYMBOL_KEYS : 0
        flags |= KeywordHashNodeFlags::CONTAINS_ONLY_SPLATS if elements.none?(AssocNode)

        location = elements.empty? ? null_location : loc(elements.first.start_offset, elements.last.end_offset)
        KeywordHashNode.new(@node_source, next_node_id, location, flags, elements)
      end

      # pm_required_keyword_parameter_node_create
      def required_keyword_parameter_node(name)
        RequiredKeywordParameterNode.new(@node_source, next_node_id, name.location, 0,
                                         location_name(name.start, name.end - 1), name.location)
      end

      # pm_optional_keyword_parameter_node_create
      def optional_keyword_parameter_node(name, value)
        OptionalKeywordParameterNode.new(@node_source, next_node_id, loc(name.start, value.end_offset), 0,
                                         location_name(name.start, name.end - 1), name.location, value)
      end

      # pm_keyword_rest_parameter_node_create
      def keyword_rest_parameter_node(operator, name)
        location = name.provided? ? loc(operator.start, name.end) : operator.location
        KeywordRestParameterNode.new(@node_source, next_node_id, location, 0,
                                     optional_token_name(name), name.optional_location, operator.location)
      end

      # pm_lambda_node_create
      def lambda_node(locals, operator, opening, closing, parameters, body)
        LambdaNode.new(@node_source, next_node_id, loc(operator.start, closing.end), 0,
                       locals, operator.location, opening.location, closing.location, parameters, body)
      end

      # pm_local_variable_and_write_node_create
      def local_variable_and_write_node(target, operator, value, name, depth)
        LocalVariableAndWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                      target.location, operator.location, value, name, depth)
      end

      # pm_local_variable_operator_write_node_create
      def local_variable_operator_write_node(target, operator, value, name, depth)
        location = loc(target.start_offset, value.end_offset)
        id = next_node_id
        LocalVariableOperatorWriteNode.new(@node_source, id, location, 0, target.location, operator.location, value,
                                           name, location_name(operator.start, operator.end - 1), depth)
      end

      # pm_local_variable_or_write_node_create
      def local_variable_or_write_node(target, operator, value, name, depth)
        LocalVariableOrWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), 0,
                                     target.location, operator.location, value, name, depth)
      end

      # pm_local_variable_read_node_create_constant_id: a read counts toward
      # the local's uses unless the local is missing.
      def local_variable_read_node_constant_id(name, name_id, depth, missing)
        @locals.read(name_id) unless missing
        LocalVariableReadNode.new(@node_source, next_node_id, name.location, 0, constant_symbol(name_id), depth)
      end

      # pm_local_variable_read_node_missing_create
      def local_variable_read_node_missing(name, depth)
        local_variable_read_node_constant_id(name, constant_id_location(name.start, name.end), depth, true)
      end

      # pm_local_variable_write_node_create
      def local_variable_write_node(name, depth, value, name_loc, operator)
        flags = implicit_array_write_flags(value, WRITE_NODE_FLAGS_IMPLICIT_ARRAY)
        LocalVariableWriteNode.new(@node_source, next_node_id, loc(loc_start(name_loc), value.end_offset), flags,
                                   name, depth, name_loc, value, operator.optional_location)
      end

      # pm_token_is_it
      def token_it?(start, finish) = finish - start == 2 && @source.getbyte(start) == 0x69 && @source.getbyte(start + 1) == 0x74

      # pm_name_is_numbered_parameter
      def name_numbered_parameter?(name) = name.bytesize == 2 && name.getbyte(0) == 0x5F && name.getbyte(1).between?(0x31, 0x39)

      # pm_refute_numbered_parameter
      def refute_numbered_parameter(start, finish, name)
        err(start, finish, :parameter_numbered_reserved, name) if name_numbered_parameter?(name)
      end

      # pm_refute_numbered_parameter_at
      def refute_numbered_parameter_at(start, finish)
        refute_numbered_parameter(start, finish, @source.byteslice(start, finish - start)) if finish - start == 2
      end

      # pm_local_variable_target_node_create
      def local_variable_target_node(location, name, depth)
        refute_numbered_parameter(loc_start(location), loc_end(location), name.name.b) if name.name.bytesize == 2
        LocalVariableTargetNode.new(@node_source, next_node_id, location, 0, name, depth)
      end

      # pm_match_predicate_node_create
      def match_predicate_node(value, pattern, operator)
        assert_value_expression(value)
        MatchPredicateNode.new(@node_source, next_node_id, loc(value.start_offset, pattern.end_offset), 0,
                               value, pattern, operator.location)
      end

      # pm_match_required_node_create
      def match_required_node(value, pattern, operator)
        assert_value_expression(value)
        MatchRequiredNode.new(@node_source, next_node_id, loc(value.start_offset, pattern.end_offset), 0,
                              value, pattern, operator.location)
      end

      # pm_match_write_node_create
      def match_write_node(call, targets)
        MatchWriteNode.new(@node_source, next_node_id, call.location, 0, call, targets)
      end

      # pm_module_node_create
      def module_node(locals, module_keyword, constant_path, name, body, end_keyword)
        location = loc(module_keyword.start, end_keyword.end)
        id = next_node_id
        ModuleNode.new(@node_source, id, location, 0, locals || [], module_keyword.location, constant_path, body,
                       end_keyword.location, token_name(name))
      end

      # pm_multi_target_node_create, from the targets that
      # multi_targets_append gathered.
      def multi_target_node(targets, lparen, rparen)
        nodes = targets.nodes
        if targets.rest
          lefts = nodes[0...targets.rest_index]
          rights = nodes[(targets.rest_index + 1)..]
        else
          lefts = nodes
          rights = []
        end

        location =
          if lparen.provided? then loc(lparen.start, rparen.end)
          else loc(nodes.first.start_offset, nodes.last.end_offset)
          end
        MultiTargetNode.new(@node_source, next_node_id, location, 0, lefts, targets.rest, rights,
                            lparen.optional_location, rparen.optional_location)
      end

      # pm_multi_targets_append
      def multi_targets_append(targets, target)
        if target.is_a?(SplatNode) || target.is_a?(ImplicitRestNode)
          if targets.rest.nil?
            targets.rest = target
            targets.rest_index = targets.nodes.size
          elsif target.is_a?(SplatNode)
            err_node(target, :multi_assign_multi_splats)
          else
            err_token_content(current_token, :multi_assign_unexpected_rest)
          end
        end
        targets.nodes << target
      end

      # pm_multi_write_node_create
      def multi_write_node(target, operator, value)
        flags = implicit_array_write_flags(value, WRITE_NODE_FLAGS_IMPLICIT_ARRAY)
        MultiWriteNode.new(@node_source, next_node_id, loc(target.start_offset, value.end_offset), flags,
                           target.lefts, target.rest, target.rights, target.lparen_loc, target.rparen_loc,
                           operator.location, value)
      end

      # pm_next_node_create
      def next_node(keyword, arguments)
        location = arguments.nil? ? keyword.location : loc(keyword.start, arguments.end_offset)
        NextNode.new(@node_source, next_node_id, location, 0, arguments, keyword.location)
      end

      # pm_nil_node_create
      def nil_node(token) = NilNode.new(@node_source, next_node_id, token.location, NodeFlags::STATIC_LITERAL)

      # pm_no_keywords_parameter_node_create
      def no_keywords_parameter_node(operator, keyword)
        NoKeywordsParameterNode.new(@node_source, next_node_id, loc(operator.start, keyword.end), 0,
                                    operator.location, keyword.location)
      end

      # pm_numbered_parameters_node_create
      def numbered_parameters_node(location, maximum)
        NumberedParametersNode.new(@node_source, next_node_id, location, 0, maximum)
      end

      # NTH_REF_MAX
      NTH_REF_MAX = (2**31 - 1) >> 1

      # pm_numbered_reference_read_node_number: 0, with a warning, past the
      # largest reference.
      def numbered_reference_read_node_number(token)
        start = token.start + 1
        value = @source.byteslice(start, token.end - start).to_i
        return value if value <= NTH_REF_MAX

        warn(start, token.end, :invalid_numbered_reference, token_slice(token))
        0
      end

      # pm_numbered_reference_read_node_create
      def numbered_reference_read_node(name)
        location = name.location
        id = next_node_id
        NumberedReferenceReadNode.new(@node_source, id, location, 0, numbered_reference_read_node_number(name))
      end

      # pm_optional_parameter_node_create
      def optional_parameter_node(name, operator, value)
        OptionalParameterNode.new(@node_source, next_node_id, loc(name.start, value.end_offset), 0,
                                  token_name(name), name.location, operator.location, value)
      end

      # pm_or_node_create
      def or_node(left, operator, right)
        assert_value_expression(left)
        OrNode.new(@node_source, next_node_id, loc(left.start_offset, right.end_offset), 0, left, right, operator.location)
      end

      # pm_parameters_node_create, from the parameters that the functions
      # below gathered.
      def parameters_node(params)
        ParametersNode.new(@node_source, next_node_id, params.location, 0, params.requireds, params.optionals, params.rest,
                           params.posts, params.keywords, params.keyword_rest, params.block)
      end

      # pm_parameters_location_extend
      def parameters_location_extend(params, param)
        params.location = loc_present?(params.location) ? join_locations(params.location, param.location) : param.location
      end

      # pm_parameters_requireds_append
      def parameters_requireds_append(params, param)
        parameters_location_extend(params, param)
        params.requireds << param
      end

      # pm_parameters_optionals_append
      def parameters_optionals_append(params, param)
        parameters_location_extend(params, param)
        params.optionals << param
      end

      # pm_parameters_posts_append
      def parameters_posts_append(params, param)
        parameters_location_extend(params, param)
        params.posts << param
      end

      # pm_parameters_rest_set
      def parameters_rest_set(params, param)
        parameters_location_extend(params, param)
        params.rest = param
      end

      # pm_parameters_keywords_append
      def parameters_keywords_append(params, param)
        parameters_location_extend(params, param)
        params.keywords << param
      end

      # pm_parameters_keyword_rest_set
      def parameters_keyword_rest_set(params, param)
        parameters_location_extend(params, param)
        params.keyword_rest = param
      end

      # pm_no_block_parameter_node_create: `&nil`.
      def no_block_parameter_node(operator, keyword)
        NoBlockParameterNode.new(@node_source, next_node_id, loc(operator.start, keyword.end), 0, operator.location, keyword.location)
      end

      # pm_parameters_block_set
      def parameters_block_set(params, param)
        parameters_location_extend(params, param)
        params.block = param
      end

      # pm_program_node_create
      def program_node(locals, statements)
        ProgramNode.new(@node_source, next_node_id, statements.location, 0, locals, statements)
      end

      # pm_parentheses_node_create
      def parentheses_node(opening, body, closing, flags)
        ParenthesesNode.new(@node_source, next_node_id, loc(opening.start, closing.end), flags,
                            body, opening.location, closing.location)
      end

      # pm_pinned_expression_node_create
      def pinned_expression_node(expression, operator, lparen, rparen)
        PinnedExpressionNode.new(@node_source, next_node_id, loc(operator.start, rparen.end), 0,
                                 expression, operator.location, lparen.location, rparen.location)
      end

      # pm_pinned_variable_node_create
      def pinned_variable_node(operator, variable)
        PinnedVariableNode.new(@node_source, next_node_id, loc(operator.start, variable.end_offset), 0,
                               variable, operator.location)
      end

      # pm_post_execution_node_create
      def post_execution_node(keyword, opening, statements, closing)
        PostExecutionNode.new(@node_source, next_node_id, loc(keyword.start, closing.end), 0,
                              statements, keyword.location, opening.location, closing.location)
      end

      # pm_pre_execution_node_create
      def pre_execution_node(keyword, opening, statements, closing)
        PreExecutionNode.new(@node_source, next_node_id, loc(keyword.start, closing.end), 0,
                             statements, keyword.location, opening.location, closing.location)
      end

      # pm_range_node_create
      def range_node(left, operator, right)
        assert_value_expression(left)
        assert_value_expression(right)

        flags = 0
        flags |= RangeFlags::EXCLUDE_END if operator.type == :DOT_DOT_DOT || operator.type == :UDOT_DOT_DOT

        # nil..1 and 1..2 are static literals.
        if (left.nil? || left.is_a?(NilNode) || left.is_a?(IntegerNode)) &&
           (right.nil? || right.is_a?(NilNode) || right.is_a?(IntegerNode))
          flags |= NodeFlags::STATIC_LITERAL
        end

        start = left.nil? ? operator.start : left.start_offset
        finish = right.nil? ? operator.end : right.end_offset
        RangeNode.new(@node_source, next_node_id, loc(start, finish), flags, left, right, operator.location)
      end

      # pm_redo_node_create
      def redo_node(token) = RedoNode.new(@node_source, next_node_id, token.location, 0)

      # pm_regular_expression_node_create_unescaped
      def regular_expression_node_unescaped(opening, content, closing, unescaped)
        flags = regular_expression_flags(closing) | NodeFlags::STATIC_LITERAL
        RegularExpressionNode.new(@node_source, next_node_id, loc(opening.start, closing.end), flags,
                                  opening.location, content.location, closing.location, unescaped)
      end

      # pm_regular_expression_node_create
      def regular_expression_node(opening, content, closing)
        regular_expression_node_unescaped(opening, content, closing, "".b)
      end

      # pm_required_parameter_node_create
      def required_parameter_node(token)
        RequiredParameterNode.new(@node_source, next_node_id, token.location, 0, token_name(token))
      end

      # pm_rescue_modifier_node_create
      def rescue_modifier_node(expression, keyword, rescue_expression)
        RescueModifierNode.new(@node_source, next_node_id, loc(expression.start_offset, rescue_expression.end_offset), 0,
                               expression, keyword.location, rescue_expression)
      end

      # pm_rescue_node_create
      def rescue_node(keyword, exceptions, operator, reference, then_keyword, statements)
        finish =
          if statements_node_body_length(statements) > 0 then statements.end_offset
          elsif reference then reference.end_offset
          elsif !exceptions.empty? then exceptions.last.end_offset
          else keyword.end
          end

        RescueNode.new(@node_source, next_node_id, loc(keyword.start, finish), 0, keyword.location, exceptions,
                       operator.optional_location, reference, then_keyword.optional_location, statements, nil)
      end

      # pm_rescue_node_subsequent_set
      def rescue_node_subsequent_set(node, subsequent)
        node.subsequent = subsequent
        node.end_offset = subsequent.end_offset
      end

      # pm_rest_parameter_node_create
      def rest_parameter_node(operator, name)
        location = name.provided? ? loc(operator.start, name.end) : operator.location
        RestParameterNode.new(@node_source, next_node_id, location, 0,
                              optional_token_name(name), name.optional_location, operator.location)
      end

      # pm_retry_node_create
      def retry_node(token) = RetryNode.new(@node_source, next_node_id, token.location, 0)

      # pm_return_node_create
      def return_node(keyword, arguments)
        location = arguments.nil? ? keyword.location : loc(keyword.start, arguments.end_offset)
        ReturnNode.new(@node_source, next_node_id, location, 0, keyword.location, arguments)
      end

      # pm_self_node_create
      def self_node(token) = SelfNode.new(@node_source, next_node_id, token.location, 0)

      # pm_shareable_constant_node_create
      def shareable_constant_node(write, value)
        ShareableConstantNode.new(@node_source, next_node_id, write.location, value, write)
      end

      # pm_singleton_class_node_create
      def singleton_class_node(locals, class_keyword, operator, expression, body, end_keyword)
        SingletonClassNode.new(@node_source, next_node_id, loc(class_keyword.start, end_keyword.end), 0,
                               locals, class_keyword.location, operator.location, expression, body, end_keyword.location)
      end

      # pm_source_encoding_node_create
      def source_encoding_node(token)
        SourceEncodingNode.new(@node_source, next_node_id, token.location, NodeFlags::STATIC_LITERAL)
      end

      # pm_source_file_node_create: from 4.1, `__FILE__` is no static
      # literal, as ruby reads it when the code runs.
      def source_file_node(file_keyword)
        frozen = StringFlags::FROZEN
        frozen |= NodeFlags::STATIC_LITERAL if @version < Options::VERSION_CRUBY_4_1
        flags = frozen_string_literal_flags(StringFlags::MUTABLE, frozen)
        SourceFileNode.new(@node_source, next_node_id, file_keyword.location, flags, @filepath)
      end

      # pm_source_line_node_create
      def source_line_node(token)
        SourceLineNode.new(@node_source, next_node_id, token.location, NodeFlags::STATIC_LITERAL)
      end

      # pm_splat_node_create
      def splat_node(operator, expression)
        location = expression.nil? ? operator.location : loc(operator.start, expression.end_offset)
        SplatNode.new(@node_source, next_node_id, location, 0, operator.location, expression)
      end

      # pm_statements_node_create, from the statements that
      # statements_body_append gathered.
      def statements_node(body)
        StatementsNode.new(@node_source, next_node_id, body.location, body.flags, body.nodes)
      end

      # pm_statements_unreachable_check: a warning for a statement after a
      # jump.
      def statements_unreachable_check(previous, statement)
        case previous
        when BreakNode, NextNode, RedoNode, RetryNode, ReturnNode
          warn_node(statement, :unreachable_statement)
        end
      end

      # pm_statements_body_append
      def statements_body_append(body, statement, newline)
        body.location = body.nodes.empty? ? statement.location : join_locations(body.location, statement.location)

        statements_unreachable_check(body.nodes.last, statement)
        body.nodes << statement
        body.flags |= StatementsFlags::CONTAINS_PRE_EXECUTION if statement.is_a?(PreExecutionNode)
        statement.flag_set(NodeFlags::NEWLINE) if newline
      end

      # pm_statements_node_single_create
      def statements_node_single(statement, newline)
        statement.flag_set(NodeFlags::NEWLINE) if newline
        flags = statement.is_a?(PreExecutionNode) ? StatementsFlags::CONTAINS_PRE_EXECUTION : 0
        StatementsNode.new(@node_source, next_node_id, statement.location, flags, [statement])
      end

      # pm_statements_node_single_expression_p: a leading semicolon is an
      # empty statement before the expression.
      def statements_node_single_expression?(node)
        !node.nil? && node.body.size == 1 && !node.flag?(StatementsFlags::LEADING_SEMICOLON)
      end

      # pm_statements_node_single_expression
      def statements_node_single_expression(node) = statements_node_single_expression?(node) ? node.body[0] : nil

      # pm_statements_node_single_expression_unwrap: the expression, also
      # inside plain begin/end blocks.
      def statements_node_single_expression_unwrap(statements)
        node = statements_node_single_expression(statements)
        while node.is_a?(BeginNode) && node.rescue_clause.nil? && node.else_clause.nil? && node.ensure_clause.nil?
          node = statements_node_single_expression(node.statements)
        end
        node
      end

      # pm_statements_node_body_length
      def statements_node_body_length(node) = node.nil? ? 0 : node.body.size

      # pm_statements_node_body_update
      def statements_node_body_update(node, statement)
        node.location = node.body.empty? ? statement.location : join_locations(node.location, statement.location)
        node.flag_set(StatementsFlags::CONTAINS_PRE_EXECUTION) if statement.is_a?(PreExecutionNode)
      end

      # pm_statements_node_body_append: one more statement on a node that is
      # already made.
      def statements_node_body_append(node, statement)
        statements_node_body_update(node, statement)
        statements_unreachable_check(node.body.last, statement)
        node.body << statement
        statement.flag_set(NodeFlags::NEWLINE)
      end

      # pm_statements_node_body_prepend
      def statements_node_body_prepend(node, statement)
        statements_node_body_update(node, statement)
        node.body.unshift(statement)
        statement.flag_set(NodeFlags::NEWLINE)
      end

      # pm_string_node_create_unescaped
      def string_node_unescaped(opening, content, closing, string)
        flags = frozen_string_literal_flags(StringFlags::MUTABLE, NodeFlags::STATIC_LITERAL | StringFlags::FROZEN)
        start = opening.provided? ? opening.start : content.start
        finish = closing.provided? ? closing.end : content.end

        StringNode.new(@node_source, next_node_id, loc(start, finish), flags,
                       opening.optional_location, content.location, closing.optional_location, string)
      end

      # pm_string_node_create
      def string_node(opening, content, closing) = string_node_unescaped(opening, content, closing, "".b)

      # pm_string_node_create_current_string
      def string_node_current_string(opening, content, closing)
        node = string_node_unescaped(opening, content, closing, @current_string)
        @current_string = "".b
        node
      end

      # pm_super_node_create
      def super_node(keyword, arguments)
        location = loc(keyword.start, arguments_end(arguments))
        id = next_node_id
        SuperNode.new(@node_source, id, location, 0,
                      keyword.location, arguments.opening_loc, arguments_node(arguments), arguments.closing_loc, arguments.block)
      end

      # pm_string_node_encoding: the encoding an escape forced on a string, or
      # nil.
      def string_node_encoding(node, source_encoding = nil)
        return Encodings::UTF_8 if node.flag?(StringFlags::FORCED_UTF8_ENCODING)
        return Encodings::ASCII_8BIT if node.flag?(StringFlags::FORCED_BINARY_ENCODING)

        source_encoding
      end

      # parse_symbol_encoding_validate_utf8, parse_symbol_encoding_validate_other
      def symbol_encoding_validate(location, contents, encoding)
        cursor = 0
        while cursor < contents.bytesize
          width = encoding.char_width(contents, cursor, contents.bytesize - cursor)
          if width == 0
            err(location.start, location.end, :invalid_symbol)
            break
          end
          cursor += width
        end
      end

      # parse_symbol_encoding: the encoding flag of a symbol, which is
      # US-ASCII when ASCII only, or the encoding an escape fixed.
      def symbol_encoding(location, contents, validate, explicit)
        if explicit
          if explicit == Encodings::UTF_8
            symbol_encoding_validate(location, contents, Encodings::UTF_8) if validate
            return SymbolFlags::FORCED_UTF8_ENCODING
          elsif @encoding == Encodings::US_ASCII
            return SymbolFlags::FORCED_BINARY_ENCODING
          elsif validate
            symbol_encoding_validate(location, contents, @encoding)
          end
        elsif contents.ascii_only?
          return SymbolFlags::FORCED_US_ASCII_ENCODING
        elsif validate
          symbol_encoding_validate(location, contents, @encoding)
        end
        0
      end

      # pm_symbol_node_create_unescaped
      def symbol_node_unescaped(opening, value, closing, unescaped, flags)
        start = opening.provided? ? opening.start : value.start
        finish = closing.provided? ? closing.end : value.end
        SymbolNode.new(@node_source, next_node_id, loc(start, finish), NodeFlags::STATIC_LITERAL | flags,
                       opening.optional_location, value.location, closing.optional_location, unescaped)
      end

      # pm_symbol_node_create
      def symbol_node(opening, value, closing) = symbol_node_unescaped(opening, value, closing, "".b, 0)

      # pm_symbol_node_create_current_string
      def symbol_node_current_string(opening, value, closing)
        flags = symbol_encoding(value, @current_string, false, @explicit_encoding)
        node = symbol_node_unescaped(opening, value, closing, @current_string, flags)
        @current_string = "".b
        node
      end

      # pm_symbol_node_label_create
      def symbol_node_label(token)
        case token.type
        when :LABEL
          closing = Token.new(:LABEL_END, token.end - 1, token.end)
          label = Token.new(:LABEL, token.start, token.end - 1)
          node = symbol_node(NOT_PROVIDED, label, closing)
          node.unescaped = shared_string(label.start, label.end)
          node.flag_set(symbol_encoding(label, node.unescaped, false, nil))
          node
        when :MISSING
          symbol_node(NOT_PROVIDED, Token.new(:LABEL, token.start, token.end), NOT_PROVIDED)
        end
      end

      # pm_symbol_node_synthesized_create
      def symbol_node_synthesized(content)
        SymbolNode.new(@node_source, next_node_id, null_location,
                       NodeFlags::STATIC_LITERAL | SymbolFlags::FORCED_US_ASCII_ENCODING, nil, null_location, nil, content.b)
      end

      # pm_symbol_node_label_p: a symbol or interpolated symbol closed by `:`
      # (`a:`) or `":` (`"a":`).
      def symbol_node_label?(node)
        case node
        when SymbolNode then expected_length = loc_present?(node.opening_loc) ? 2 : 1
        when InterpolatedSymbolNode then expected_length = 2
        else return false
        end

        closing = node.closing_loc
        !closing.nil? && loc_end(closing) - loc_start(closing) == expected_length && @source.getbyte(loc_end(closing) - 1) == 0x3A
      end

      # pm_string_node_to_symbol_node
      def string_node_to_symbol_node(node, opening, closing)
        new_node = SymbolNode.new(@node_source, next_node_id, loc(opening.start, closing.end), NodeFlags::STATIC_LITERAL,
                                  opening.optional_location, node.content_loc, closing.optional_location, node.unescaped)

        content = Token.new(:IDENTIFIER, loc_start(node.content_loc), loc_end(node.content_loc))
        new_node.flag_set(symbol_encoding(content, node.unescaped, true, string_node_encoding(node)))
        new_node
      end

      # pm_symbol_node_to_string_node
      def symbol_node_to_string_node(node)
        flags = frozen_string_literal_flags(StringFlags::MUTABLE, NodeFlags::STATIC_LITERAL | StringFlags::FROZEN)
        flags |= StringFlags::FORCED_UTF8_ENCODING if node.flag?(SymbolFlags::FORCED_UTF8_ENCODING)
        flags |= StringFlags::FORCED_BINARY_ENCODING if node.flag?(SymbolFlags::FORCED_BINARY_ENCODING)
        StringNode.new(@node_source, next_node_id, node.location, flags,
                       node.opening_loc, node.content_loc, node.closing_loc, node.unescaped)
      end

      # pm_true_node_create
      def true_node(token) = TrueNode.new(@node_source, next_node_id, token.location, NodeFlags::STATIC_LITERAL)

      # pm_true_node_synthesized_create
      def true_node_synthesized = TrueNode.new(@node_source, next_node_id, null_location, NodeFlags::STATIC_LITERAL)

      # pm_undef_node_create
      def undef_node(keyword, names)
        location = names.empty? ? keyword.location : loc(keyword.start, names.last.end_offset)
        UndefNode.new(@node_source, next_node_id, location, 0, names, keyword.location)
      end

      # pm_unless_node_create
      def unless_node(keyword, predicate, then_keyword, statements)
        predicate = conditional_predicate(predicate, :conditional)
        finish = statements.nil? ? predicate.end_offset : statements.end_offset

        UnlessNode.new(@node_source, next_node_id, loc(keyword.start, finish), NodeFlags::NEWLINE,
                       keyword.location, predicate, then_keyword.optional_location, statements, nil, nil)
      end

      # pm_unless_node_modifier_create
      def unless_node_modifier(statement, unless_keyword, predicate)
        predicate = conditional_predicate(predicate, :conditional)
        statements = statements_node_single(statement, true)

        UnlessNode.new(@node_source, next_node_id, loc(statement.start_offset, predicate.end_offset), NodeFlags::NEWLINE,
                       unless_keyword.location, predicate, nil, statements, nil, nil)
      end

      # pm_until_node_create
      def until_node(keyword, do_keyword, closing, predicate, statements, flags)
        predicate = conditional_predicate(predicate, :conditional)
        UntilNode.new(@node_source, next_node_id, loc(keyword.start, closing.end), flags, keyword.location,
                      do_keyword.optional_location, closing.optional_location, predicate, statements)
      end

      # pm_until_node_modifier_create
      def until_node_modifier(keyword, predicate, statements, flags)
        predicate = conditional_predicate(predicate, :conditional)
        UntilNode.new(@node_source, next_node_id, loc(statements.start_offset, predicate.end_offset), flags,
                      keyword.location, nil, nil, predicate, statements)
      end

      # pm_when_node_create
      def when_node(keyword, conditions, then_keyword, statements)
        finish = then_keyword.provided? ? then_keyword.end : conditions.last.end_offset
        finish = statements.end_offset if statements && statements.end_offset > finish
        WhenNode.new(@node_source, next_node_id, loc(keyword.start, finish), 0, keyword.location, conditions,
                     then_keyword.optional_location, statements)
      end

      # pm_while_node_create
      def while_node(keyword, do_keyword, closing, predicate, statements, flags)
        predicate = conditional_predicate(predicate, :conditional)
        WhileNode.new(@node_source, next_node_id, loc(keyword.start, closing.end), flags, keyword.location,
                      do_keyword.optional_location, closing.optional_location, predicate, statements)
      end

      # pm_while_node_modifier_create
      def while_node_modifier(keyword, predicate, statements, flags)
        predicate = conditional_predicate(predicate, :conditional)
        WhileNode.new(@node_source, next_node_id, loc(statements.start_offset, predicate.end_offset), flags,
                      keyword.location, nil, nil, predicate, statements)
      end

      # pm_while_node_synthesized_create
      def while_node_synthesized(predicate, statements)
        WhileNode.new(@node_source, next_node_id, null_location, 0, null_location, null_location, null_location,
                      predicate, statements)
      end

      # pm_xstring_node_create_unescaped
      def xstring_node_unescaped(opening, content, closing, unescaped)
        XStringNode.new(@node_source, next_node_id, loc(opening.start, closing.end), StringFlags::FROZEN,
                        opening.location, content.location, closing.location, unescaped)
      end

      # pm_xstring_node_create
      def xstring_node(opening, content, closing) = xstring_node_unescaped(opening, content, closing, "".b)

      # pm_yield_node_create
      def yield_node(keyword, lparen_loc, arguments, rparen_loc)
        finish =
          if loc_present?(rparen_loc) then loc_end(rparen_loc)
          elsif arguments then arguments.end_offset
          elsif loc_present?(lparen_loc) then loc_end(lparen_loc)
          else keyword.end
          end

        YieldNode.new(@node_source, next_node_id, loc(keyword.start, finish), 0,
                      keyword.location, lparen_loc, arguments, rparen_loc)
      end

      # -- scopes and locals ------------------------------------------------

      # pm_parser_scope_toplevel_p
      def scope_toplevel?
        scope = @current_scope
        until scope.nil?
          return true if scope.previous.nil?
          return false if scope.closed?

          scope = scope.previous
        end
        true
      end

      # pm_parser_scope_find
      def scope_find(depth)
        scope = @current_scope
        depth.times { scope = scope.previous }
        scope
      end

      # pm_parser_scope_forwarding_param_check: :pass, :conflict or :fail.
      def scope_forwarding_param_check(mask)
        scope = @current_scope
        conflict = false

        until scope.nil?
          if scope.parameters.anybits?(mask)
            return conflict ? :conflict : :pass if scope.closed?

            conflict = true
          end
          break if scope.closed?

          scope = scope.previous
        end
        :fail
      end

      # pm_parser_scope_forwarding_block_check, _positionals_check,
      # _all_check and _keywords_check
      def scope_forwarding_check(token, mask, conflict_id, fail_id)
        case scope_forwarding_param_check(mask)
        when :conflict then err_token(token, conflict_id) if conflict_id
        when :fail then err_token(token, fail_id)
        end
      end

      def scope_forwarding_block_check(token)
        scope_forwarding_check(token, Scope::FORWARDING_BLOCK, :argument_conflict_ampersand, :argument_no_forwarding_ampersand)
      end

      def scope_forwarding_positionals_check(token)
        scope_forwarding_check(token, Scope::FORWARDING_POSITIONALS, :argument_conflict_star, :argument_no_forwarding_star)
      end

      # A conflict cannot happen for `...`, which blocks cannot declare.
      def scope_forwarding_all_check(token)
        scope_forwarding_check(token, Scope::FORWARDING_ALL, nil, :argument_no_forwarding_ellipses)
      end

      def scope_forwarding_keywords_check(token)
        scope_forwarding_check(token, Scope::FORWARDING_KEYWORDS, :argument_conflict_star_star, :argument_no_forwarding_star_star)
      end

      # pm_parser_scope_shareable_constant_get
      def scope_shareable_constant = @current_scope.shareable_constant

      # pm_parser_scope_shareable_constant_set: on each scope open to this
      # one.
      def scope_shareable_constant_set(value)
        scope = @current_scope
        loop do
          scope.shareable_constant = value
          break if scope.closed? || (scope = scope.previous).nil?
        end
      end

      # pm_locals_order: the scope's locals in the order they were added,
      # warning about any never read.
      def locals_order(toplevel)
        warn_unused = !toplevel || (!@parsing_eval && !command_line_e?)

        @locals.scope_locals(@current_scope).map do |local|
          if warn_unused && local.reads == 0 && (@start_line >= 0 || newline_line(local.start, @start_line) >= 0)
            bytes = @constant_pool.bytes(local.name)
            if bytes.bytesize >= 1 && bytes.getbyte(0) != 0x5F
              warn(local.start, local.end, :unused_local_variable, bytes)
            end
          end
          constant_symbol(local.name)
        end
      end

      # pm_newline_list_line: the line of `offset`, counting from
      # `start_line`.
      def newline_line(offset, start_line) = @newlines.bsearch_index { |line_start| line_start > offset }.then { |index| line_number((index || @newlines.size) - 1, start_line) }

      # pm_line_offset_list_line_number: a line number is 32 bits, and wraps.
      def line_number(index, start_line) = ((index + start_line + 0x8000_0000) & 0xFFFF_FFFF) - 0x8000_0000

      # pm_parser_local_add_location
      def local_add_location(start, finish, reads)
        constant_id = constant_id_location(start, finish)
        local_add(constant_id, start, finish, reads) if constant_id != 0
        constant_id
      end

      # pm_parser_local_add_token
      def local_add_token(token, reads) = local_add_location(token.start, token.end, reads)

      # pm_parser_local_add_constant
      def local_add_constant(bytes)
        constant_id = constant_id_constant(bytes)
        local_add(constant_id, 0, 0, 1) if constant_id != 0
        constant_id
      end

      # pm_parser_parameter_name_check: whether the name repeats a
      # parameter, with an error unless it starts with `_`.
      def parameter_name_check(name)
        refute_numbered_parameter_at(name.start, name.end)

        constant_id = constant_id_location(name.start, name.end)
        return false unless @locals.declared?(@current_scope, constant_id)

        err_token(name, :parameter_name_duplicated) if name.start < name.end && @source.getbyte(name.start) != 0x5F
        true
      end
    end
  end
end
