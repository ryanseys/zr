# frozen_string_literal: true
# shareable_constant_value: literal

using Prism::Ruby::Mutation

module Prism
  module Ruby
    class Parser
      # The node an operator write makes of each target, by operator:
      # [&&=, ||=, op=].
      OPERATOR_WRITES = {
        global: %i[global_variable_and_write_node global_variable_or_write_node global_variable_operator_write_node],
        class_variable: %i[class_variable_and_write_node class_variable_or_write_node class_variable_operator_write_node],
        constant_path: %i[constant_path_and_write_node constant_path_or_write_node constant_path_operator_write_node],
        constant: %i[constant_and_write_node constant_or_write_node constant_operator_write_node],
        instance_variable: %i[instance_variable_and_write_node instance_variable_or_write_node instance_variable_operator_write_node],
        local_variable: %i[local_variable_and_write_node local_variable_or_write_node local_variable_operator_write_node],
        index: %i[index_and_write_node index_or_write_node index_operator_write_node],
        call: %i[call_and_write_node call_or_write_node call_operator_write_node]
      }

      # The errors of each operator write: [value missing, multiple write].
      OPERATOR_WRITE_ERRORS = [
        %i[expect_expression_after_ampampeq ampampeq_multi_assign],
        %i[expect_expression_after_pipepipeeq pipepipeeq_multi_assign],
        %i[expect_expression_after_operator operator_multi_assign]
      ]

      # The operators that call a method of their left side with their right.
      BINARY_OPERATORS = %i[
        UAMPERSAND USTAR USTAR_STAR BANG_EQUAL BANG_TILDE EQUAL_EQUAL EQUAL_EQUAL_EQUAL LESS_EQUAL_GREATER CARET PIPE
        AMPERSAND GREATER_GREATER LESS_LESS MINUS PLUS PERCENT SLASH STAR STAR_STAR
      ]

      OPERATOR_ASSIGNMENTS = %i[
        AMPERSAND_EQUAL CARET_EQUAL GREATER_GREATER_EQUAL LESS_LESS_EQUAL MINUS_EQUAL PERCENT_EQUAL PIPE_EQUAL
        PLUS_EQUAL SLASH_EQUAL STAR_EQUAL STAR_STAR_EQUAL
      ]

      private

      # -- rescue modifiers ---------------------------------------------------

      # parse_rescue_modifier_value: after a statement, a rescue modifier
      # takes a statement without modifiers of its own.
      def parse_rescue_modifier_value(flags, statement, depth)
        if statement
          parse_expression(BINDING_POWER_STATEMENT, flags | NO_STATEMENT_MODIFIERS, :rescue_modifier_value, depth + 1)
        else
          parse_expression(BINDING_POWER_DEFINED, flags, :rescue_modifier_value, depth + 1)
        end
      end

      # parse_unexpected_statement_operator: an operator that cannot follow
      # a command is an error; it and its right side are skipped.
      def parse_unexpected_statement_operator(flags, depth)
        # The `in` of the next clause of a case.
        if @current_type == :KEYWORD_IN && @contexts.include?(:case_in)
          context = current_context
          return if context == :case_in || context == :rescue_modifier
        end

        err_current(:expect_eol_after_statement, token_human(@current_type))
        lex
        parse_expression(BINDING_POWERS[@previous_type].right, flags & ACCEPTS_DO_BLOCK, :expect_expression_after_operator, depth + 1)
      end

      # parse_rescue_modifier_terminator, after a handler of `kind`.
      def parse_rescue_modifier_terminator(kind, flags, depth)
        return if kind == :expression

        parse_unexpected_statement_operator(flags, depth) if BINDING_POWERS[@current_type].left > BINDING_POWER_MODIFIER
      end

      # -- assignments --------------------------------------------------------

      # parse_assignment_command_flag: whether a value may be a command.
      def parse_assignment_command_flag(binding_power, flags)
        return flags & ACCEPTS_COMMAND_CALL if binding_power == BINDING_POWER_ASSIGNMENT

        binding_power < BINDING_POWER_MODIFIER ? ACCEPTS_COMMAND_CALL : 0
      end

      # parse_assignment_rescue: `a = b rescue c` rescues the value `node`,
      # which was reduced to `value_kind`.
      def parse_assignment_rescue(node, value_kind, multiple_assignment, flags, depth)
        command = value_kind == :command || command_before_comma?(value_kind)

        if BINDING_POWERS[@current_type].left > BINDING_POWER_MODIFIER && (command || command_call_value?(node))
          parse_unexpected_statement_operator(flags, depth)
        end

        kind = !multiple_assignment && command ? :command_assignment : :default
        return reduction(node, kind) if @current_type != :KEYWORD_RESCUE_MODIFIER || value_kind == :command_assignment
        return reduction(node, kind) if multiple_assignment && command

        statement = multiple_assignment || command
        rescue_flags = (flags & ACCEPTS_DO_BLOCK) | (statement ? ACCEPTS_COMMAND_CALL : 0)

        context_push(:rescue_modifier)
        keyword = current_token
        lex
        right = parse_rescue_modifier_value(rescue_flags, statement, depth + 1)
        right_kind = @kind
        context_pop

        parse_rescue_modifier_terminator(right_kind, flags, depth) if statement
        reduction(rescue_modifier_node(node, keyword, right), kind)
      end

      # parse_assignment_value: the value of an operator write.
      def parse_assignment_value(previous_binding_power, binding_power, flags, diag_id, depth)
        command_flags = parse_assignment_command_flag(previous_binding_power, flags)
        value = parse_expression(binding_power, (flags & ACCEPTS_DO_BLOCK) | command_flags, diag_id, depth + 1)
        kind = @kind
        assert_value_expression(value)
        parse_assignment_rescue(value, kind, false, flags, depth)
      end

      # parse_assignment_value_local: a local written in the value of an
      # assignment is read by it.
      def parse_assignment_value_local(node)
        case node
        when BeginNode
          parse_assignment_value_local(node.statements) if node.statements
        when LocalVariableWriteNode
          @locals.read(constant_id_of(node.name))
        when ParenthesesNode
          parse_assignment_value_local(node.body) if node.body
        when StatementsNode
          node.body.each { |statement| parse_assignment_value_local(statement) }
        end
      end

      # parse_assignment_values: the value of `=`, which at the start of a
      # statement may be several that make an array.
      def parse_assignment_values(previous_binding_power, binding_power, flags, diag_id, depth)
        statement_level = previous_binding_power == BINDING_POWER_STATEMENT
        multiple_assignment = binding_power == BINDING_POWER_MULTI_ASSIGNMENT + 1
        permitted = statement_level || @current_type != :USTAR

        command_flags = parse_assignment_command_flag(previous_binding_power, flags)
        value = parse_starred_expression(binding_power, (flags & ACCEPTS_DO_BLOCK) | command_flags, diag_id, depth + 1)
        kind = @kind

        err_node(value, :unexpected_multi_write) unless permitted
        parse_assignment_value_local(value)

        err_current(:invalid_comma) if statement_level && @current_type == :COMMA && command_before_comma?(kind)

        if statement_level && kind != :block_call && (value.is_a?(SplatNode) || @current_type == :COMMA)
          elements = [value]

          while accept(:COMMA)
            element = parse_starred_expression(binding_power, 0, :array_element, depth + 1)
            elements << element
            break if error_recovery_node_missing?(element)

            parse_assignment_value_local(element)
          end

          value = array_node(NOT_PROVIDED, elements, NOT_PROVIDED)
          kind = :default
          return reduction(value, :statement) unless multiple_assignment
        end

        value = parse_assignment_rescue(value, kind, multiple_assignment, flags, depth)
        @kind = :statement if multiple_assignment
        value
      end

      # parse_call_operator_write: `foo.bar(1) { } += 1` has arguments and a
      # block that its target cannot take.
      def parse_call_operator_write(call_node, operator)
        if call_node.arguments
          err_token(operator, :operator_write_arguments)
          node_unreference(call_node.arguments)
          call_node.arguments = nil
        end

        return unless call_node.block

        err_token(operator, :operator_write_block)
        node_unreference(call_node.block)
        call_node.block = nil
      end

      # parse_equal: `target = value`
      def parse_equal(node, previous_binding_power, binding_power, flags, depth)
        operator = current_token

        case node
        when CallNode, ClassVariableReadNode, ConstantPathNode, ConstantReadNode, GlobalVariableReadNode,
             LocalVariableReadNode, InstanceVariableReadNode, MultiTargetNode, BackReferenceReadNode,
             NumberedReferenceReadNode, ItLocalVariableReadNode
          # A method call named like a local becomes one before its value.
          if node.is_a?(CallNode) && node.flag?(CallNodeFlags::VARIABLE_CALL)
            local_add_location(loc_start(node.message_loc), loc_end(node.message_loc), 0)
          end

          # `it = value` makes `it` a local before the value.
          local_add_location(node.start_offset, node.end_offset, 0) if node.is_a?(ItLocalVariableReadNode)

          lex
          value_power = node.is_a?(MultiTargetNode) ? BINDING_POWER_MULTI_ASSIGNMENT + 1 : binding_power
          value = parse_assignment_values(previous_binding_power, value_power, flags, :expect_expression_after_equal, depth + 1)
          kind = @kind

          err_node(node, :unexpected_multi_write) if node.is_a?(MultiTargetNode) && previous_binding_power != BINDING_POWER_STATEMENT

          write = parse_write(node, operator, value)
          kind = :default if kind == :statement && write.is_a?(CallNode) && !write.flag?(CALL_NODE_FLAGS_IMPLICIT_ARRAY)
          reduction(write, kind)
        when SplatNode
          targets = MultiTargets.new
          multi_targets_append(targets, node)
          multi_target = multi_target_node(targets, NOT_PROVIDED, NOT_PROVIDED)

          lex
          value = parse_assignment_values(previous_binding_power, BINDING_POWER_MULTI_ASSIGNMENT + 1, flags, :expect_expression_after_equal, depth + 1)
          kind = @kind
          reduction(parse_write(multi_target, operator, value), kind)
        when SourceEncodingNode, FalseNode, SourceFileNode, SourceLineNode, NilNode, SelfNode, TrueNode
          # `nil = 1`: these are parsed as writes, for the error.
          lex
          value = parse_assignment_values(previous_binding_power, binding_power, flags, :expect_expression_after_equal, depth + 1)
          write = parse_unwriteable_write(node, operator, value)
          reduction(write, write.flag?(WRITE_NODE_FLAGS_IMPLICIT_ARRAY) ? :statement : :default)
        else
          lex
          err_token(operator, :expression_not_writable)
          reduction(node)
        end
      end

      # The kind of write an operator write makes of `node`, or nil when it
      # is no target.
      def operator_write_kind(node)
        case node
        when BackReferenceReadNode, NumberedReferenceReadNode, GlobalVariableReadNode then :global
        when ClassVariableReadNode then :class_variable
        when ConstantPathNode then :constant_path
        when ConstantReadNode then :constant
        when InstanceVariableReadNode then :instance_variable
        when ItLocalVariableReadNode, LocalVariableReadNode then :local_variable
        when CallNode then :call
        when MultiWriteNode then :multi_write
        end
      end

      # parse_and_equal, parse_or_equal, parse_operator_equal: `operator` is
      # 0 for &&=, 1 for ||= and 2 for another operator.
      def parse_operator_write(node, operator, previous_binding_power, binding_power, flags, depth)
        token = current_token
        value_error, multi_error = OPERATOR_WRITE_ERRORS[operator]
        value = -> { parse_assignment_value(previous_binding_power, binding_power, flags, value_error, depth + 1) }

        case (kind = operator_write_kind(node))
        when :global, :class_variable, :instance_variable, :constant_path, :constant
          err_node_content(node, :write_target_readonly) if node.is_a?(BackReferenceReadNode) || node.is_a?(NumberedReferenceReadNode)
          lex
          right = value.()
          value_kind = @kind
          write = send(OPERATOR_WRITES.fetch(kind)[operator], node, token, right)

          # A dynamic constant assignment.
          err_node(write, :write_target_in_method) if kind == :constant && context_def?
          write = parse_shareable_constant_write(write) if kind == :constant || kind == :constant_path
          reduction(write, value_kind)
        when :local_variable
          parse_operator_write_local(node, token, OPERATOR_WRITES.fetch(kind)[operator], value)
        when :call
          parse_operator_write_call(node, token, operator, value)
        when :multi_write
          lex
          err_token(token, multi_error)
          reduction(node, :statement)
        else
          lex
          if operator == 2
            err_token(token, value_error, token_human(@current_type))
          else
            err_token(token, value_error)
          end
          reduction(node)
        end
      end

      # An operator write of a local, with the method that makes its node.
      def parse_operator_write_local(node, token, create, value)
        if node.is_a?(ItLocalVariableReadNode)
          name = constant_symbol(local_add_constant("it"))
          lex
          right = value.()
          kind = @kind
          write = send(create, node, token, right, name, 0)
          node_unreference(node)
          return reduction(write, kind)
        end

        if numbered_parameter?(node.start_offset, node.end_offset)
          err_node_content(node, :parameter_numbered_reserved)
          node_unreference(node)
        end

        lex
        right = value.()
        kind = @kind
        reduction(send(create, node, token, right, node.name, node.depth), kind)
      end

      # An operator write of a call: of `foo`, a local from here on, of
      # `foo[bar]` or of `foo.bar`.
      def parse_operator_write_call(node, token, operator, value)
        if node.flag?(CallNodeFlags::VARIABLE_CALL)
          start = loc_start(node.message_loc)
          finish = loc_end(node.message_loc)
          refute_numbered_parameter_at(start, finish)
          name = constant_symbol(local_add_location(start, finish, 1))

          lex
          right = value.()
          kind = @kind
          return reduction(send(OPERATOR_WRITES[:local_variable][operator], node, token, right, name, 0), kind)
        end

        lex

        if call_node_index_target?(node)
          right = value.()
          kind = @kind
          return reduction(send(OPERATOR_WRITES[:index][operator], node, token, right), kind)
        end

        if call_node_writable?(node)
          node.name = parse_write_name(node.name)
        else
          err_node(node, :write_target_unexpected)
        end

        parse_call_operator_write(node, token)
        right = value.()
        kind = @kind
        reduction(send(OPERATOR_WRITES[:call][operator], node, token, right), kind)
      end

      # -- =~ and patterns ----------------------------------------------------

      # parse_match_write: `/(?<name>)/ =~ value` writes the locals that the
      # regexp's captures name.
      def parse_match_write(call, match)
        targets = []
        names = {}

        match.captures.each do |name, location|
          next unless slice_valid_local?(name)

          start = loc_start(location)
          finish = loc_end(location)
          id = name == location_slice(location) ? constant_id_location(start, finish) : constant_id_owned(name)
          next if id == 0 || names[id]

          names[id] = true
          depth = local_depth_constant_id(id)
          if depth == -1
            next if local_keyword?(name)

            local_add(id, start, finish, 0)
            depth = 0
          end

          targets << local_variable_target_node(location, constant_symbol(id), depth)
        end

        targets.empty? ? call : match_write_node(call, targets)
      end

      # parse_match: =~
      def parse_match(node, kind, binding_power, flags, depth)
        match = @regexp_match
        @regexp_match = nil

        operator = current_token
        lex

        argument = parse_expression(binding_power, flags & ACCEPTS_DO_BLOCK, :expect_expression_after_operator, depth + 1)
        call = call_node_binary(node, operator, argument, 0)
        return call if match.nil?

        receiver = node
        if kind == :parenthesized_argument && node.is_a?(ParenthesesNode)
          receiver = statements_node_single_expression_unwrap(node.body)
        end

        match.receiver.equal?(receiver) ? parse_match_write(call, match) : call
      end

      # `value in pattern` and `value => pattern`
      def parse_match_pattern(node, required, depth)
        previous_in_keyword_arg = @in_keyword_arg
        @in_keyword_arg = true

        operator = current_token
        @command_start = false
        @lex_state = STATE_BEG | STATE_LABEL
        lex

        id = required ? :pattern_expression_after_hrocket : :pattern_expression_after_in
        pattern = parse_pattern([], PARSE_PATTERN_TOP | PARSE_PATTERN_MULTI, id, depth + 1)
        @in_keyword_arg = previous_in_keyword_arg

        match = required ? match_required_node(node, pattern, operator) : match_predicate_node(node, pattern, operator)
        reduction(match, :expression)
      end

      # -- calls --------------------------------------------------------------

      # parse_call_shorthand: foo.()
      def parse_call_shorthand(node, kind, operator, depth)
        arguments = Arguments.new

        if kind == :block_call
          err_current(:expect_message, token_human(@current_type)) if @version < Options::VERSION_CRUBY_4_0
          lex
          parse_paren_args(arguments, true, 0, depth)
        else
          parse_arguments_list(arguments, :method, 0, depth)
        end

        chained_call_reduction(kind, call_node_shorthand(node, kind, operator, arguments), arguments)
      end

      # parse_constant_path_infix: ::
      def parse_constant_path_infix(node, kind, previous_binding_power, flags, depth)
        delimiter = current_token
        lex

        case @current_type
        when :CONSTANT
          lex

          if kind == :block_call || @current_type == :PARENTHESIS_LEFT ||
             (flags.anybits?(ACCEPTS_COMMAND_CALL) && token_begins_argument?(@current_type))
            # Foo::Bar() calls Bar.
            message = previous_token
            arguments = Arguments.new
            brace_command = @current_type == :BRACE_LEFT && kind != :block_call

            parse_arguments_list(arguments, :method, flags, depth + 1)
            arguments.kind = :brace_command if brace_command

            path = chained_call_reduction(kind, call_node_call(node, kind, delimiter, message, arguments), arguments)
          else
            path = reduction(constant_path_node(node, delimiter, previous_token))
          end

          parse_multi_target(path, previous_binding_power, depth, @kind)
        when *CASE_OPERATOR, *CASE_KEYWORD, :IDENTIFIER, :METHOD_NAME
          lex
          message = previous_token

          arguments = Arguments.new
          parse_arguments_list(arguments, :method, flags, depth + 1)

          call = chained_call_reduction(kind, call_node_call(node, kind, delimiter, message, arguments), arguments)
          parse_multi_target(call, previous_binding_power, depth, @kind)
        when :PARENTHESIS_LEFT
          # Foo::(bar)
          parse_call_shorthand(node, kind, delimiter, depth + 1)
        else
          expect(:CONSTANT, :constant_path_colon_colon_constant)
          reduction(constant_path_node(node, delimiter, previous_token))
        end
      end

      # parse_call: `.` and `&.`
      def parse_call(node, kind, previous_binding_power, flags, depth)
        operator = current_token
        lex

        return parse_call_shorthand(node, kind, operator, depth + 1) if @current_type == :PARENTHESIS_LEFT

        case @current_type
        when *CASE_OPERATOR, *CASE_KEYWORD, :CONSTANT, :IDENTIFIER, :METHOD_NAME
          lex
          message = previous_token
        else
          err_current(:expect_message, token_human(@current_type))
          message = Token.new(:MISSING, @previous_end, @previous_end)
        end

        arguments = Arguments.new
        parse_arguments_list(arguments, :method, flags, depth + 1)

        call = chained_call_reduction(kind, call_node_call(node, kind, operator, message, arguments), arguments)
        if arguments.list.empty? && !loc_present?(arguments.opening_loc)
          return parse_multi_target(call, previous_binding_power, depth, @kind)
        end

        call
      end

      # parse_aref: foo[bar]
      def parse_aref(node, previous_binding_power, flags, depth)
        lex

        arguments = Arguments.new
        arguments.opening_loc = previous_token.location

        unless accept(:BRACKET_RIGHT)
          parse_arguments(arguments, false, :BRACKET_RIGHT, parse_delimited_arguments_flags(flags, true), depth + 1)
          expect(:BRACKET_RIGHT, :expect_rbracket)
        end

        arguments.closing_loc = previous_token.location

        # foo[1], bar = ...
        if previous_binding_power == BINDING_POWER_STATEMENT && @current_type == :COMMA
          return parse_targets_validate(call_node_aref(node, arguments), BINDING_POWER_INDEX, depth + 1)
        end

        block = nil
        if accept(:BRACE_LEFT)
          block = parse_block(depth + 1)
          arguments_validate_block(arguments, block)
        elsif accepts_block_stack? && accept(:KEYWORD_DO)
          block = parse_block(depth + 1)
        end

        if block
          if arguments.block
            err_node(block, :argument_after_block)
            parse_arguments_append(arguments, arguments.block)
          end

          arguments.block = block
        end

        call_node_aref(node, arguments)
      end

      # -- other infix operators ----------------------------------------------

      # parse_ternary
      def parse_ternary(node, flags, depth)
        context_push(:ternary)
        previous_block_exits = push_block_exits

        qmark = current_token
        lex

        true_expression = parse_expression(BINDING_POWER_DEFINED, flags & ACCEPTS_DO_BLOCK, :ternary_expression_true, depth + 1)

        if @recovering
          # Placeholders for missing pieces go in before `expect` can pass a
          # later `:`.
          colon = Token.new(:MISSING, @previous_end, @previous_end)
          false_expression = error_recovery_node(colon.start, colon.end)
        else
          accept(:NEWLINE)
          expect(:COLON, :ternary_colon)

          colon = previous_token
          false_expression = parse_expression(BINDING_POWER_DEFINED, flags & ACCEPTS_DO_BLOCK, :ternary_expression_false, depth + 1)
        end

        context_pop
        pop_block_exits(previous_block_exits)

        if_node_ternary(node, qmark, true_expression, colon, false_expression)
      end

      # `&&`, `||`, `and` and `or`, which make their node with `create`.
      def parse_logical_operator(node, create, keyword, previous_binding_power, binding_power, flags, depth)
        token = current_token
        lex

        command_flags = keyword ? ACCEPTS_COMMAND_CALL : 0
        right = parse_expression(binding_power, (flags & ACCEPTS_DO_BLOCK) | command_flags, :expect_expression_after_operator, depth + 1)

        result = send(create, node, token, right)
        keyword ? logical_expression_reduction(result, previous_binding_power) : reduction(result)
      end

      # An operator that calls a method.
      def parse_binary_operator(node, binding_power, call_flags, flags, depth)
        token = current_token
        lex
        argument = parse_expression(binding_power, flags & ACCEPTS_DO_BLOCK, :expect_expression_after_operator, depth + 1)
        reduction(call_node_binary(node, token, argument, call_flags))
      end

      # The `if`, `unless`, `while` and `until` modifiers.
      def parse_modifier(node, binding_power, flags, depth)
        keyword = current_token
        lex

        loop_modifier = keyword.type == :KEYWORD_UNTIL_MODIFIER || keyword.type == :KEYWORD_WHILE_MODIFIER
        statements = statements_node_single(node, true) if loop_modifier

        error =
          case keyword.type
          when :KEYWORD_IF_MODIFIER then :conditional_if_predicate
          when :KEYWORD_UNLESS_MODIFIER then :conditional_unless_predicate
          when :KEYWORD_UNTIL_MODIFIER then :conditional_until_predicate
          else :conditional_while_predicate
          end
        predicate = parse_value_expression(binding_power, (flags & ACCEPTS_DO_BLOCK) | ACCEPTS_COMMAND_CALL, error, depth + 1)

        if loop_modifier
          # A break or next in the statement or the predicate is in the loop.
          @current_block_exits.clear
          loop_flags = node.is_a?(BeginNode) ? LoopFlags::BEGIN_MODIFIER : 0
        end

        result =
          case keyword.type
          when :KEYWORD_IF_MODIFIER then if_node_modifier(node, keyword, predicate)
          when :KEYWORD_UNLESS_MODIFIER then unless_node_modifier(node, keyword, predicate)
          when :KEYWORD_UNTIL_MODIFIER then until_node_modifier(keyword, predicate, statements, loop_flags)
          else while_node_modifier(keyword, predicate, statements, loop_flags)
          end
        reduction(result, :statement)
      end

      # The rescue modifier of a statement.
      def parse_rescue_modifier(node, previous_binding_power, flags, depth)
        token = current_token

        context_push(:rescue_modifier)
        lex
        accept(:NEWLINE)

        value = parse_rescue_modifier_value((flags & ACCEPTS_DO_BLOCK) | ACCEPTS_COMMAND_CALL, previous_binding_power == BINDING_POWER_STATEMENT, depth + 1)
        kind = @kind
        context_pop

        parse_rescue_modifier_terminator(kind, flags, depth)
        reduction(rescue_modifier_node(node, token, value), :statement)
      end

      # parse_expression_infix: an operator with `node`, an expression of
      # `kind`, on its left.
      def parse_expression_infix(node, kind, previous_binding_power, binding_power, flags, depth)
        case @current_type
        when :AMPERSAND_DOT, :DOT then parse_call(node, kind, previous_binding_power, flags, depth)
        when :EQUAL then parse_equal(node, previous_binding_power, binding_power, flags, depth)
        when :AMPERSAND_AMPERSAND_EQUAL then parse_operator_write(node, 0, previous_binding_power, binding_power, flags, depth)
        when :PIPE_PIPE_EQUAL then parse_operator_write(node, 1, previous_binding_power, binding_power, flags, depth)
        when *OPERATOR_ASSIGNMENTS then parse_operator_write(node, 2, previous_binding_power, binding_power, flags, depth)
        when :AMPERSAND_AMPERSAND then parse_logical_operator(node, :and_node, false, previous_binding_power, binding_power, flags, depth)
        when :KEYWORD_AND then parse_logical_operator(node, :and_node, true, previous_binding_power, binding_power, flags, depth)
        when :PIPE_PIPE then parse_logical_operator(node, :or_node, false, previous_binding_power, binding_power, flags, depth)
        when :KEYWORD_OR then parse_logical_operator(node, :or_node, true, previous_binding_power, binding_power, flags, depth)
        when :EQUAL_TILDE then reduction(parse_match(node, kind, binding_power, flags, depth))
        when *BINARY_OPERATORS then parse_binary_operator(node, binding_power, 0, flags, depth)
        when :GREATER, :GREATER_EQUAL, :LESS, :LESS_EQUAL
          if node.is_a?(CallNode) && node.flag?(CALL_NODE_FLAGS_COMPARISON)
            warn_token_content(current_token, :comparison_after_comparison)
          end
          parse_binary_operator(node, binding_power, CALL_NODE_FLAGS_COMPARISON, flags, depth)
        when :DOT_DOT, :DOT_DOT_DOT
          token = current_token
          lex

          right = nil
          if token_begins_expression?(@current_type)
            right = parse_expression(binding_power, flags & ACCEPTS_DO_BLOCK, :expect_expression_after_operator, depth + 1)
          end

          reduction(range_node(node, token, right))
        when :KEYWORD_IF_MODIFIER, :KEYWORD_UNLESS_MODIFIER, :KEYWORD_UNTIL_MODIFIER, :KEYWORD_WHILE_MODIFIER
          parse_modifier(node, binding_power, flags, depth)
        when :QUESTION_MARK then reduction(parse_ternary(node, flags, depth))
        when :COLON_COLON then parse_constant_path_infix(node, kind, previous_binding_power, flags, depth)
        when :KEYWORD_RESCUE_MODIFIER then parse_rescue_modifier(node, previous_binding_power, flags, depth)
        when :BRACKET_LEFT then reduction(parse_aref(node, previous_binding_power, flags, depth))
        when :KEYWORD_IN then parse_match_pattern(node, false, depth)
        when :EQUAL_GREATER then parse_match_pattern(node, true, depth)
        end
      end

      # -- expressions --------------------------------------------------------

      # pm_call_node_command_p: a call with arguments and no parentheses.
      def call_node_command?(node)
        !loc_present?(node.opening_loc) && (node.block.nil? || node.block.is_a?(BlockArgumentNode)) &&
          !(node.arguments.nil? && node.block.nil?)
      end

      # pm_command_call_value_p: whether a value is a command, which takes
      # no operator after it.
      def command_call_value?(node)
        case node
        when ReturnNode, BreakNode, NextNode
          !node.arguments.nil?
        when CallNode
          if call_node_command?(node) && !node.flag?(CallNodeFlags::ATTRIBUTE_WRITE) &&
             (node.receiver.nil? || loc_present?(node.call_operator_loc))
            return true
          end

          # `!foo bar`
          if node.receiver && node.arguments.nil? && !loc_present?(node.opening_loc) && !loc_present?(node.call_operator_loc)
            return command_call_value?(node.receiver)
          end

          false
        when SuperNode
          !loc_present?(node.lparen_loc) && !(node.arguments.nil? && node.block.nil?) && !node.block.is_a?(BlockNode)
        when YieldNode
          !loc_present?(node.lparen_loc) && !node.arguments.nil?
        when RescueModifierNode
          command_call_value?(node.expression)
        else
          false
        end
      end

      # PRISM_DEPTH_MAXIMUM
      DEPTH_MAXIMUM = 10_000

      # parse_expression_terminator: whether an expression of `kind` ends
      # before the current token, though it is an operator.
      def parse_expression_terminator(kind)
        left = BINDING_POWERS[@current_type].left

        case kind
        when :command, :brace_command then left > BINDING_POWER_COMPOSITION
        when :jump, :expression then left == BINDING_POWER_MATCH
        when :block_call then left > BINDING_POWER_COMPOSITION && left != BINDING_POWER_CALL
        when :command_assignment, :statement then left > BINDING_POWER_MODIFIER
        else false
        end
      end

      # parse_expression: an expression of at least `binding_power`. Its kind
      # is in @kind.
      def parse_expression(binding_power, flags, diag_id, depth)
        return reduction(parse_resource_recovery) if depth >= DEPTH_MAXIMUM

        node = parse_expression_prefix(binding_power, flags, diag_id, depth)
        kind = @kind

        # A label is never followed by an operator.
        return node if node.is_a?(ErrorRecoveryNode) || symbol_node_label?(node)
        return node if parse_expression_terminator(kind)

        parse_expression_infixes(node, kind, binding_power, flags, depth)
      end

      # parse_expression_infixes: the operators after `node`.
      def parse_expression_infixes(node, kind, binding_power, flags, depth)
        minimum = flags.anybits?(NO_STATEMENT_MODIFIERS) ? BINDING_POWERS[:KEYWORD_RESCUE_MODIFIER].right : binding_power

        loop do
          current_type = @current_type
          powers = BINDING_POWERS[current_type]
          break unless minimum <= powers.left && powers.binary

          node = parse_expression_infix(node, kind, binding_power, powers.right, flags, depth + 1)
          kind = @kind
          return node if parse_expression_terminator(kind)
          break if powers.nonassoc && nonassoc_operator_ends?(node, powers, current_type)

          flags &= ~ACCEPTS_COMMAND_CALL if flags.anybits?(ACCEPTS_COMMAND_CALL) && !command_call_continues?(node)
        end

        if binding_power == BINDING_POWER_STATEMENT && accept(:BRACE_LEFT_ARGUMENT)
          parse_unexpected_command_block(node, depth + 1)
        end
        reduction(node, kind)
      end

      # Whether the expression ends after an operator that does not
      # associate, as `1 == 2 == 3`, `1 == 2 != 3` and `1...2..3` are errors.
      def nonassoc_operator_ends?(node, powers, type)
        next_powers = BINDING_POWERS[@current_type]

        if next_powers.nonassoc && next_powers.left == powers.left
          err_current(:non_associative_operator, token_human(@current_type), token_human(type))
          return true
        end
        return powers.left <= next_powers.left unless node.is_a?(RangeNode) && node.right.nil?

        # `1.. & 2` and `1.. * 2`
        if match?(:UAMPERSAND, :USTAR, :DOT, :AMPERSAND_DOT)
          err_current(:non_associative_operator, token_human(@current_type), token_human(type))
          return true
        end

        BINDING_POWER_TERM <= next_powers.left
      end

      # Whether a call without parentheses may still follow: only a method
      # chain takes one, as `foo.bar baz` and `foo[1].bar baz` do.
      def command_call_continues?(node)
        case node
        when CallNode
          return true if node.block.is_a?(BlockNode)

          if loc_present?(node.call_operator_loc)
            return true if loc_present?(node.opening_loc)

            node.arguments.nil? && node.block.nil?
          else
            message = node.message_loc
            loc_present?(message) && @source.getbyte(loc_start(message)) == 0x5B && @source.getbyte(loc_end(message) - 1) == 0x5D # [ ]
          end
        when ConstantPathNode
          true
        else
          false
        end
      end

      # -- the program --------------------------------------------------------

      # wrap_statements: the loop and the print of `ruby -n` and `ruby -p`.
      def wrap_statements(statements)
        location = statements.nil? ? null_location : statements.location

        if command_line?(Options::COMMAND_LINE["p"])
          statements ||= statements_node(Statements.new)
          arguments = arguments_node_single(global_variable_read_node_synthesized(constant_name("$_")))
          statements_node_body_append(statements, call_node_fcall_synthesized(arguments, constant_name("print")))
        end

        return statements unless command_line?(Options::COMMAND_LINE["n"])

        if command_line?(Options::COMMAND_LINE["a"])
          statements ||= statements_node(Statements.new)
          arguments = arguments_node_single(global_variable_read_node_synthesized(constant_name("$;")))
          receiver = global_variable_read_node_synthesized(constant_name("$_"))
          call = call_node_call_synthesized(receiver, "split", arguments, location)
          statements_node_body_prepend(statements, global_variable_write_node_synthesized(constant_name("$F"), call))
        end

        gets_arguments = Arguments.new
        parse_arguments_append(gets_arguments, global_variable_read_node_synthesized(constant_name("$/")))

        if command_line?(Options::COMMAND_LINE["l"])
          chomp = assoc_node(symbol_node_synthesized("chomp"), NOT_PROVIDED, true_node_synthesized)
          parse_arguments_append(gets_arguments, keyword_hash_node([chomp]))
          gets_arguments.list_flags |= ArgumentsNodeFlags::CONTAINS_KEYWORDS
        end

        gets = call_node_fcall_synthesized(arguments_node(gets_arguments), constant_name("gets"))
        statements_node_single(while_node_synthesized(gets, statements), true)
      end

      # parse_program
      def parse_program
        # Scopes given in the options are already pushed.
        scope_push(true) if @current_scope.nil?
        previous_block_exits = push_block_exits

        lex
        statements = parse_statements(:main, 0)

        # The last statement's value is checked here, as parse_statements
        # checks all but the last.
        void_statement_check_unwrap(statements.body.last) if statements && !@parsing_eval

        locals = locals_order(true)
        scope_pop

        if @command_line.anybits?(Options::COMMAND_LINE["p"] | Options::COMMAND_LINE["n"])
          statements = wrap_statements(statements)
        else
          flush_block_exits(previous_block_exits)
        end

        program_node(locals, statements || statements_node(Statements.new))
      end

      # pm_parse_continuable: whether more input could make the source valid,
      # for irb: every error is then at the end of the source, or comes from
      # one that is.
      def parse_continuable
        return @continuable = false if @errors.empty?
        return unless @continuable

        others = @errors.any? { |error| !STRAY_ERRORS[error.id] && !FATAL_ERRORS[error.id] }
        first_other = nil

        @continuable = @errors.all? do |error|
          at_end = error.end >= @source_end
          next false if FATAL_ERRORS[error.id] && !at_end
          next false if (error.id == :class_name || error.id == :module_name) && !name_error_at_end?(error)

          unless STRAY_ERRORS[error.id]
            first_other = error.start if first_other.nil? || error.start < first_other
            next true
          end
          next true if first_other && first_other < error.start

          single = error.end - error.start == 1
          byte = @source.getbyte(error.start)
          if at_end && error.start.positive?
            next !")]}".include?(byte.chr) if single
            next true if others
          end

          # The start of =begin.
          single && byte == 0x3D && (error.start.zero? || @source.getbyte(error.start - 1) == 0x0A)
        end
      end

      # Whether only whitespace and comments follow the missing name of a
      # class or module.
      def name_error_at_end?(error)
        cursor = error.end
        cursor += 1 if @end - cursor == 1 && @source.getbyte(cursor) == 0x3A # :

        while cursor < @end
          cursor += 1 while cursor < @end && whitespace?(@source.getbyte(cursor))
          break if cursor == @end || @source.getbyte(cursor) != 0x23 # #

          newline = next_newline(cursor)
          cursor = newline ? newline + 1 : @end
        end

        cursor >= @end
      end
    end
  end
end
