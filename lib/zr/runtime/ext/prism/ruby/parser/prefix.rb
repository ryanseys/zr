# frozen_string_literal: true
# shareable_constant_value: literal

using Prism::Ruby::Mutation

module Prism
  module Ruby
    class Parser
      # SIZE_MAX: a <<~ heredoc's common whitespace before any line sets it.
      COMMON_WHITESPACE_UNSET = 2**64 - 1

      private

      # -- errors and checks --------------------------------------------------

      # pm_parser_err_prefix: the error for a token that starts no
      # expression, with the arguments its message takes.
      def err_prefix(diag_id)
        case diag_id
        when :hash_key
          err_previous(diag_id, token_human(@previous_type))
        when :hash_value, :expect_expression_after_operator, :unary_disallowed, :expect_argument
          err_current(diag_id, token_human(@current_type))
        when :unary_receiver
          err_previous(diag_id, token_human(@current_type), @source.getbyte(@previous_start))
        else
          err_previous(diag_id)
        end
      end

      # What each context means to a retry inside it. A context that is not
      # here is passed over.
      RETRY_CONTEXTS = {
        defined: :valid,
        rescue: :rescue, rescue_header: :rescue, rescue_modifier: :rescue,
        postexe: :invalid, class: :invalid, def: :invalid, def_params: :invalid, main: :invalid, module: :invalid,
        preexe: :invalid, sclass: :invalid,
        rescue_else: :else, ensure: :ensure,
        block_braces: :scope, block_keywords: :scope, block_parameters: :scope, for: :scope, for_index: :scope,
        lambda_braces: :scope, lambda_do_end: :scope, lambda_parameters: :scope
      }

      # ensure_valid_retry: a retry belongs in a rescue clause of the same
      # block or method.
      def ensure_valid_retry(node)
        diagnostic = :invalid_retry_without_rescue
        same_scope = true

        @contexts.reverse_each do |context|
          kind = RETRY_CONTEXTS[context]

          case kind
          when :valid then return
          when :rescue, :invalid
            return if kind == :rescue && same_scope

            err_node(node, diagnostic) unless @contexts.include?(:defined)
            return
          when :else
            diagnostic = :invalid_retry_after_else if diagnostic == :invalid_retry_without_rescue
          when :ensure
            same_scope = false
            diagnostic = :invalid_retry_after_ensure if diagnostic == :invalid_retry_without_rescue
          when :scope
            same_scope = false
          end
        end
      end

      # block_parameter_default_p: at the start of the default value of a
      # block's parameter, which takes only a primary.
      def block_parameter_default?(binding_power)
        binding_power == BINDING_POWER_INDEX && current_context == :default_params &&
          (@previous_type == :EQUAL || @previous_type == :LABEL)
      end

      # -- case ---------------------------------------------------------------

      # The `then`, newline or semicolon after a when or in clause's
      # conditions; answers the `then`, if there is one.
      def parse_clause_then(error)
        if accept(:NEWLINE, :SEMICOLON)
          accept(:KEYWORD_THEN) ? previous_token : NOT_PROVIDED
        else
          expect(:KEYWORD_THEN, error)
          previous_token
        end
      end

      # The conditions of a when clause.
      def parse_when_conditions(literals, depth)
        conditions = []

        loop do
          if accept(:USTAR)
            operator = previous_token
            expression = parse_value_expression(BINDING_POWER_DEFINED, ACCEPTS_DO_BLOCK, :expect_expression_after_star, depth + 1)

            conditions << splat_node(operator, expression)
            break if error_recovery_node_missing?(expression)
          else
            condition = parse_value_expression(BINDING_POWER_DEFINED, ACCEPTS_DO_BLOCK, :case_expression_after_when, depth + 1)
            conditions << condition
            break if error_recovery_node_missing?(condition)

            # A string in a when clause is frozen.
            if condition.is_a?(StringNode)
              condition.flag_set(StringFlags::FROZEN | NodeFlags::STATIC_LITERAL)
            elsif condition.is_a?(SourceFileNode) && @version < Options::VERSION_CRUBY_4_1
              condition.flag_set(NodeFlags::STATIC_LITERAL)
            end

            when_clause_static_literals_add(literals, condition)
          end

          break unless accept(:COMMA)
        end

        conditions
      end

      # The when clauses of a case.
      def parse_when_clauses(opening_newline_index, case_keyword, depth)
        clauses = []
        literals = StaticLiterals.new(self)

        while @current_type == :KEYWORD_WHEN
          warn_indentation_mismatch(opening_newline_index, case_keyword, false, true)
          lex

          when_keyword = previous_token
          conditions = parse_when_conditions(literals, depth)
          then_keyword = parse_clause_then(:expect_when_delimiter)
          statements = parse_statements(:case_when, depth + 1) unless match?(:KEYWORD_WHEN, :KEYWORD_ELSE, :KEYWORD_END)

          clauses << when_node(when_keyword, conditions, then_keyword, statements)
          statements = nil
        end

        clauses
      end

      # The pattern of an in clause, with its guard.
      def parse_in_pattern(depth)
        pattern = parse_pattern([], PARSE_PATTERN_TOP | PARSE_PATTERN_MULTI, :pattern_expression_after_in, depth + 1)

        if accept(:KEYWORD_IF_MODIFIER)
          keyword = previous_token
          guard = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, :conditional_if_predicate, depth + 1)
          if_node_modifier(pattern, keyword, guard)
        elsif accept(:KEYWORD_UNLESS_MODIFIER)
          keyword = previous_token
          guard = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, :conditional_unless_predicate, depth + 1)
          unless_node_modifier(pattern, keyword, guard)
        else
          pattern
        end
      end

      # The in clauses of a case.
      def parse_in_clauses(opening_newline_index, case_keyword, depth)
        clauses = []

        while @current_type == :KEYWORD_IN
          warn_indentation_mismatch(opening_newline_index, case_keyword, false, true)

          previous_in_keyword_arg = @in_keyword_arg
          @in_keyword_arg = true

          @lex_state = STATE_BEG | STATE_LABEL
          @command_start = false
          lex

          in_keyword = previous_token
          pattern = parse_in_pattern(depth)
          @in_keyword_arg = previous_in_keyword_arg

          then_keyword = parse_clause_then(:expect_in_delimiter)
          statements = match?(:KEYWORD_IN, :KEYWORD_ELSE, :KEYWORD_END) ? nil : parse_statements(:case_in, depth + 1)

          clauses << in_node(pattern, statements, in_keyword, then_keyword)
        end

        clauses
      end

      # parse_case
      def parse_case(depth)
        opening_newline_index = token_newline_index
        lex

        case_keyword = previous_token
        predicate = nil
        previous_block_exits = push_block_exits

        if accept(:NEWLINE, :SEMICOLON)
          nil while accept(:NEWLINE, :SEMICOLON)
        elsif !match?(:KEYWORD_WHEN, :KEYWORD_IN, :KEYWORD_END) && token_begins_expression?(@current_type)
          predicate = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, :case_expression_after_case, depth + 1)
          nil while accept(:NEWLINE, :SEMICOLON)
        end

        if @current_type == :KEYWORD_END
          warn_indentation_mismatch(opening_newline_index, case_keyword, false, false)
          lex

          pop_block_exits(previous_block_exits)

          err_token(case_keyword, :case_missing_conditions)
          return case_node(case_keyword, predicate, [], nil, previous_token)
        end

        case_when = @current_type == :KEYWORD_WHEN
        if case_when
          conditions = parse_when_clauses(opening_newline_index, case_keyword, depth)
        else
          # Pattern matching needs a value.
          err_token(case_keyword, :case_match_missing_predicate) if predicate.nil?
          conditions = parse_in_clauses(opening_newline_index, case_keyword, depth)
        end

        err_token(case_keyword, :case_missing_conditions) if conditions.empty?

        accept(:NEWLINE, :SEMICOLON)
        else_clause = nil
        if accept(:KEYWORD_ELSE)
          else_keyword = previous_token
          statements = @current_type == :KEYWORD_END ? nil : parse_statements(:else, depth + 1)
          else_clause = else_node(else_keyword, statements, current_token)
        end

        warn_indentation_mismatch(opening_newline_index, case_keyword, false, false)
        expect_opening(:KEYWORD_END, :case_term, case_keyword)

        node =
          if case_when
            case_node(case_keyword, predicate, conditions, else_clause, previous_token)
          else
            case_match_node(case_keyword, predicate, conditions, else_clause, previous_token)
          end

        pop_block_exits(previous_block_exits)
        node
      end

      # -- class and module ---------------------------------------------------

      # `class << expression`
      def parse_singleton_class(opening_newline_index, class_keyword, depth)
        operator = previous_token
        expression = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, :expect_expression_after_less_less, depth + 1)

        previous_block_exits = push_block_exits
        do_loop_stack_push(false)
        scope_push(true)

        err_current(:expect_singleton_class_delimiter, token_human(@current_type)) unless accept(:NEWLINE, :SEMICOLON)

        statements = parse_body(:sclass, opening_newline_index, class_keyword, depth + 1)
        do_loop_stack_pop
        expect_opening(:KEYWORD_END, :class_term, class_keyword)

        locals = locals_order(false)
        scope_pop
        flush_block_exits(previous_block_exits)

        singleton_class_node(locals, class_keyword, operator, expression, statements, previous_token)
      end

      # parse_class
      def parse_class(flags, depth)
        opening_newline_index = token_newline_index
        lex

        class_keyword = previous_token
        return parse_singleton_class(opening_newline_index, class_keyword, depth) if accept(:LESS_LESS)

        previous_block_exits = push_block_exits
        constant_path = parse_expression(BINDING_POWER_INDEX, flags & ACCEPTS_DO_BLOCK, :class_name, depth + 1)
        name = previous_token
        err_token(name, :class_name) if name.type != :CONSTANT && !constant_path.is_a?(ErrorRecoveryNode)

        if @current_type == :LESS
          inheritance_operator = current_token
          @lex_state = STATE_BEG
          @command_start = true
          lex

          superclass = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, :class_superclass, depth + 1)
        else
          inheritance_operator = NOT_PROVIDED
          superclass = nil
        end

        do_loop_stack_push(false)
        scope_push(true)
        expect(:NEWLINE, :SEMICOLON, :class_unexpected_end) if inheritance_operator.provided?

        statements = parse_body(:class, opening_newline_index, class_keyword, depth + 1)
        do_loop_stack_pop
        expect_opening(:KEYWORD_END, :class_term, class_keyword)

        err_token(class_keyword, :class_in_method) if context_def?

        locals = locals_order(false)
        scope_pop

        unless constant_path.is_a?(ConstantPathNode) || constant_path.is_a?(ConstantReadNode)
          err_node(constant_path, :class_name) if name.type == :CONSTANT
          constant_path = error_recovery_node_unexpected(constant_path) unless constant_path.is_a?(ErrorRecoveryNode)
        end

        pop_block_exits(previous_block_exits)

        class_node(locals, class_keyword, constant_path, name, inheritance_operator, superclass, statements, previous_token)
      end

      # parse_module
      def parse_module(flags, depth)
        previous_block_exits = push_block_exits

        opening_newline_index = token_newline_index
        lex

        module_keyword = previous_token
        constant_path = parse_expression(BINDING_POWER_INDEX, flags & ACCEPTS_DO_BLOCK, :module_name, depth + 1)

        # Without a name there is no module to parse the body of.
        if constant_path.is_a?(ErrorRecoveryNode)
          pop_block_exits(previous_block_exits)

          missing = Token.new(:MISSING, @previous_end, @previous_end)
          return module_node(nil, module_keyword, constant_path, missing, nil, missing)
        end

        while accept(:COLON_COLON)
          double_colon = previous_token
          expect(:CONSTANT, :constant_path_colon_colon_constant)
          constant_path = constant_path_node(constant_path, double_colon, previous_token)
        end

        name = previous_token
        err_token(name, :module_name) if name.type != :CONSTANT

        unless constant_path.is_a?(ConstantReadNode) || constant_path.is_a?(ConstantPathNode) || constant_path.is_a?(ErrorRecoveryNode)
          err_node(constant_path, :module_name) if name.type == :CONSTANT
          constant_path = error_recovery_node_unexpected(constant_path)
        end

        do_loop_stack_push(false)
        scope_push(true)

        statements = parse_body(:module, opening_newline_index, module_keyword, depth + 1)

        locals = locals_order(false)
        scope_pop
        do_loop_stack_pop

        expect_opening(:KEYWORD_END, :module_term, module_keyword)

        err_token(module_keyword, :module_in_method) if context_def?

        pop_block_exits(previous_block_exits)

        module_node(locals, module_keyword, constant_path, name, statements, previous_token)
      end

      # -- def ----------------------------------------------------------------

      # parse_endless_rescues: `def f = a rescue b rescue c` rescues within
      # the body, to the left.
      def parse_endless_rescues(body, flags, depth)
        while accept(:KEYWORD_RESCUE_MODIFIER)
          keyword = previous_token

          context_push(:rescue_modifier)
          value = parse_expression(BINDING_POWER_DEFINED, flags & ACCEPTS_DO_BLOCK, :rescue_modifier_value, depth + 1)
          context_pop

          body = rescue_modifier_node(body, keyword, value)
        end
        body
      end

      DEF_RECEIVERS = {
        CONSTANT: :constant_read_node, INSTANCE_VARIABLE: :instance_variable_read_node,
        CLASS_VARIABLE: :class_variable_read_node, GLOBAL_VARIABLE: :global_variable_read_node,
        KEYWORD_NIL: :nil_node, KEYWORD_SELF: :self_node, KEYWORD_TRUE: :true_node, KEYWORD_FALSE: :false_node,
        KEYWORD___FILE__: :source_file_node, KEYWORD___LINE__: :source_line_node,
        KEYWORD___ENCODING__: :source_encoding_node
      }

      # The name of a method definition and its receiver, up to its
      # parameters. Answers [receiver, operator, name], in the method's own
      # scope and in the context of its parameters.
      def parse_def_name(depth)
        case @current_type
        when *CASE_OPERATOR
          scope_push(true)
          @lex_state = STATE_ENDFN
          lex

          [nil, NOT_PROVIDED, previous_token]
        when :IDENTIFIER
          lex

          if match?(:DOT, :COLON_COLON)
            err_previous(:def_receiver_setter) if @source.getbyte(@previous_end - 1) == 0x3D # =
            receiver = parse_variable_call

            scope_push(true)
            @lex_state = STATE_FNAME
            lex

            operator = previous_token
            [receiver, operator, parse_method_definition_name]
          else
            refute_numbered_parameter_at(@previous_start, @previous_end)
            scope_push(true)

            [nil, NOT_PROVIDED, previous_token]
          end
        when *DEF_RECEIVERS.keys
          valid_name = !match?(:INSTANCE_VARIABLE, :CLASS_VARIABLE, :GLOBAL_VARIABLE)

          scope_push(true)
          lex

          identifier = previous_token

          if match?(:DOT, :COLON_COLON)
            @lex_state = STATE_FNAME
            lex
            operator = previous_token

            receiver = send(DEF_RECEIVERS.fetch(identifier.type), identifier)
            [receiver, operator, parse_method_definition_name]
          else
            err_token(identifier, :def_name, token_human(identifier.type)) unless valid_name
            [nil, NOT_PROVIDED, identifier]
          end
        when :PARENTHESIS_LEFT
          parse_def_expression_receiver(depth)
        else
          scope_push(true)
          [nil, NOT_PROVIDED, parse_method_definition_name]
        end
      end

      # `def (expression).name`
      def parse_def_expression_receiver(depth)
        # The receiver's expression is not among parameters.
        context_pop
        @lex_state = STATE_BEG
        lex

        lparen = previous_token
        expression = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, :def_receiver, depth + 1)

        accept(:NEWLINE)
        expect(:PARENTHESIS_RIGHT, :expect_rparen)
        rparen = previous_token

        @lex_state = STATE_FNAME
        expect(:DOT, :COLON_COLON, :def_receiver_term)

        operator = previous_token
        receiver = parentheses_node(lparen, expression, rparen, 0)

        scope_push(true)
        context_push(:def_params)
        [receiver, operator, parse_method_definition_name]
      end

      # The parameters of a method definition; ends their context. Answers
      # [lparen, parameters, rparen].
      def parse_def_parameters(depth)
        case @current_type
        when :PARENTHESIS_LEFT
          lex
          lparen = previous_token
          params = nil

          unless @current_type == :PARENTHESIS_RIGHT
            params = parse_parameters(BINDING_POWER_DEFINED, true, true, true, true, false, :argument_no_forwarding_ellipses, depth + 1)
          end

          @lex_state = STATE_BEG
          @command_start = true

          context_pop
          unless accept(:PARENTHESIS_RIGHT)
            err_current(:def_params_term_paren, token_human(@current_type))
            @previous_start = @previous_end
            @previous_type = :MISSING
          end

          [lparen, params, previous_token]
        when *CASE_PARAMETER
          previous_in_keyword_arg = @in_keyword_arg
          @in_keyword_arg = true

          # A label's newline is ignored.
          @lex_state |= STATE_LABEL if @current_type == :LABEL

          params = parse_parameters(BINDING_POWER_DEFINED, false, true, true, true, false, :argument_no_forwarding_ellipses, depth + 1)

          @in_keyword_arg = previous_in_keyword_arg
          context_pop
          [NOT_PROVIDED, params, NOT_PROVIDED]
        else
          context_pop
          [NOT_PROVIDED, nil, NOT_PROVIDED]
        end
      end

      # The body of `def name = expression`. Answers its statements and the
      # kind of the whole definition.
      def parse_def_endless_body(binding_power, flags, depth)
        context_push(:def)
        do_loop_stack_push(false)

        # `def foo = puts "Hello"`, and `private def foo = puts "Hello"` from
        # 4.0 on.
        accepts_command_body = binding_power == BINDING_POWER_STATEMENT || binding_power == BINDING_POWER_ASSIGNMENT ||
                               (flags.anybits?(CALL_ARGUMENT) && @version >= Options::VERSION_CRUBY_4_0)
        command_flags = accepts_command_body ? flags & ACCEPTS_COMMAND_CALL : 0

        # In the body, `do` lexes as KEYWORD_DO; a command's arguments make
        # it KEYWORD_DO_BLOCK, which the outer context takes. The frame spans
        # the rescue modifiers too.
        accepts_block_stack_push(true)
        body = parse_expression(BINDING_POWER_DEFINED + 1, command_flags | IN_ENDLESS_DEF, :def_endless, depth + 1)
        body_kind = @kind
        brace_command_do = body_kind == :brace_command && @current_type == :KEYWORD_DO_BLOCK

        statement = parse_endless_rescues(body, flags, depth)

        # `def f = 1 do end`
        if brace_command_do || @current_type == :KEYWORD_DO
          lex
          err_node(parse_block(depth + 1), :def_endless_do_block)
        end
        accepts_block_stack_pop

        kind = :default
        case body_kind
        when :command, :brace_command, :jump
          kind = :command_assignment
        when :command_assignment
          # `def f = def g = foo bar`
          err_node(body, :expect_eol_after_statement, token_human(@current_type))
        end

        statements = statements_node_single(statement, false)
        do_loop_stack_pop
        context_pop

        [statements, kind]
      end

      # parse_def
      def parse_def(binding_power, flags, depth)
        block_default = block_parameter_default?(binding_power)
        previous_block_exits = push_block_exits

        def_keyword = current_token
        opening_newline_index = token_newline_index

        # `...` lexes as parameters from the first token on.
        context_push(:def_params)
        lex

        receiver, operator, name = parse_def_name(depth)

        # `def * = 1` is ambiguous with an optional parameter.
        accept_endless_def = !CASE_PARAMETER.include?(@current_type)
        lparen, params, rparen = parse_def_parameters(depth)
        kind = :default

        if accept(:EQUAL)
          err_token(name, :def_endless_setter) if token_setter_name?(name)
          err_previous(:def_endless_parameters) unless accept_endless_def
          err(def_keyword.start, @previous_end, :unexpected_parameter_default_value, "endless method definition") if block_default

          equal = previous_token
          statements, kind = parse_def_endless_body(binding_power, flags, depth)
          end_keyword = NOT_PROVIDED
        else
          equal = NOT_PROVIDED

          unless lparen.provided?
            @lex_state = STATE_BEG
            @command_start = true
            expect(:NEWLINE, :SEMICOLON, :def_params_term)
          end

          accepts_block_stack_push(true)
          do_loop_stack_push(false)
          statements = parse_body(:def, opening_newline_index, def_keyword, depth + 1)
          accepts_block_stack_pop
          do_loop_stack_pop

          expect_opening(:KEYWORD_END, :def_term, def_keyword)
          end_keyword = previous_token
        end

        locals = locals_order(false)
        scope_pop

        # `def -@` names `-@`, but `def ~@` names `~`.
        name_symbol = location_name(name.start, operator_symbol_name_end(name))

        flush_block_exits(previous_block_exits)

        node = def_node(name_symbol, name, receiver, params, statements, locals, def_keyword, operator, lparen, rparen, equal, end_keyword)
        reduction(node, kind)
      end

      # -- parentheses, arrays and hashes -------------------------------------

      # The terminators after the first statement in parentheses. Answers
      # nil when there are none, and otherwise the flags they set.
      def parse_parentheses_terminators
        return unless match?(:SEMICOLON, :NEWLINE)

        flags = 0
        loop do
          if accept(:SEMICOLON)
            flags = ParenthesesNodeFlags::MULTIPLE_STATEMENTS
          elsif !accept(:NEWLINE)
            break
          end
        end
        flags
      end

      # `(a, b)`, `(*a)` or `((a, b))` as the target of a multiple write.
      def parse_parentheses_target(opening, statement, binding_power, depth)
        if statement.is_a?(MultiTargetNode) && !loc_present?(statement.lparen_loc)
          multi_target = statement
          multi_target.lparen_loc = opening.location
          multi_target.rparen_loc = previous_token.location
          multi_target.location = loc(opening.start, @previous_end)
        else
          targets = MultiTargets.new
          multi_targets_append(targets, statement)
          multi_target = multi_target_node(targets, opening, previous_token)
        end

        result = multi_target
        if @current_type == :COMMA && binding_power == BINDING_POWER_STATEMENT
          result = parse_targets(multi_target, BINDING_POWER_INDEX, depth + 1)
        end

        parse_target_terminator(result, binding_power == BINDING_POWER_STATEMENT)
        result
      end

      # The statements in parentheses after `statement`, the first.
      def parse_parentheses_statements(statement, statement_flags, terminator_found, depth)
        body = Statements.new
        body.flags = statement_flags
        statements_body_append(body, statement, true)

        err_current(:expect_eol_after_statement, token_human(@current_type)) if !terminator_found && @current_type != :EOF

        loop do
          node = parse_statement(depth + 1)
          statements_body_append(body, node, true)

          if @recovering
            @recovering = false if @current_type == :PARENTHESIS_RIGHT
            break
          end
          break if node.is_a?(ErrorRecoveryNode)

          if accept(:NEWLINE, :SEMICOLON)
            nil while accept(:NEWLINE, :SEMICOLON)
            break if @current_type == :PARENTHESIS_RIGHT
          elsif @current_type == :PARENTHESIS_RIGHT
            break
          elsif @current_type != :EOF
            err_current(:expect_eol_after_statement, token_human(@current_type))
          end
        end

        body
      end

      # A target as the last of several statements, which is no target: it
      # becomes a write of a missing value.
      def parenthesized_statements_target(statements)
        statement = statements.body.last

        if statement.is_a?(SplatNode)
          targets = MultiTargets.new
          multi_targets_append(targets, statement)
          statement = multi_target_node(targets, NOT_PROVIDED, NOT_PROVIDED)
          statements.body[-1] = statement
        end
        return unless statement.is_a?(MultiTargetNode)

        offset = statement.end_offset
        operator = Token.new(:EQUAL, offset, offset)
        statement = multi_write_node(statement, operator, error_recovery_node(offset, offset))
        statements.body[-1] = statement

        err_node(statement, :write_target_unexpected)
      end

      # parse_parentheses
      def parse_parentheses(binding_power, depth)
        opening = current_token
        previous_block_exits = push_block_exits
        lex

        statement_flags = parse_statements_leading_terminators
        paren_flags = statement_flags == 0 ? 0 : ParenthesesNodeFlags::MULTIPLE_STATEMENTS

        if match?(:PARENTHESIS_RIGHT, :EOF)
          @lex_state = STATE_ENDARG if @current_type == :PARENTHESIS_RIGHT && opening.type == :PARENTHESIS_LEFT_PARENTHESES
          expect(:PARENTHESIS_RIGHT, :expect_rparen)

          pop_block_exits(previous_block_exits)
          return parentheses_node(opening, nil, previous_token, paren_flags)
        end

        context_push(:parens)
        statement = parse_statement(depth + 1)
        context_pop

        bare_target = statement.is_a?(MultiTargetNode) || statement.is_a?(SplatNode)
        err_node(statement, :write_target_unexpected) if paren_flags != 0 && bare_target

        terminator_flags = parse_parentheses_terminators
        paren_flags |= terminator_flags if terminator_flags

        if @current_type == :PARENTHESIS_RIGHT
          # One statement.
          @lex_state = STATE_ENDARG if opening.type == :PARENTHESIS_LEFT_PARENTHESES
          lex

          pop_block_exits(previous_block_exits)

          if bare_target
            return parse_parentheses_target(opening, statement, binding_power, depth) if opening.type == :PARENTHESIS_LEFT_GROUPING

            err(opening.start, @previous_end, :write_target_unexpected)
            statement = error_recovery_node_unexpected(statement)
          end

          statements = statements_node_single(statement, true)
          statements.flag_set(statement_flags)
          return parentheses_node(opening, statements, previous_token, paren_flags)
        end

        context_push(:parens)
        paren_flags |= ParenthesesNodeFlags::MULTIPLE_STATEMENTS
        body = parse_parentheses_statements(statement, statement_flags, !terminator_flags.nil?, depth)
        context_pop

        @lex_state = STATE_ENDARG if opening.type == :PARENTHESIS_LEFT_PARENTHESES && @current_type == :PARENTHESIS_RIGHT
        expect(:PARENTHESIS_RIGHT, :expect_rparen)

        statements = statements_node(body)
        parenthesized_statements_target(statements)

        pop_block_exits(previous_block_exits)
        void_statements_check(statements, true)
        parentheses_node(opening, statements, previous_token, paren_flags)
      end

      # parse_splat: a splat in a target, whose `*` is the previous token.
      def parse_splat(flags, depth)
        operator = previous_token
        name = nil
        if token_begins_expression?(@current_type)
          name = parse_expression(BINDING_POWER_INDEX, flags & ACCEPTS_DO_BLOCK, :expect_expression_after_star, depth + 1)
        end
        splat_node(operator, name)
      end

      # parse_array_keyword_hash: the `key => value` pairs that end an
      # array, after the first key.
      def parse_array_keyword_hash(key, flags, depth)
        elements = []
        hash_keys = StaticLiterals.new(self)
        hash_key_static_literals_add(hash_keys, key)

        operator = @previous_type == :EQUAL_GREATER ? previous_token : NOT_PROVIDED
        value = parse_value_expression(BINDING_POWER_DEFINED, flags & ACCEPTS_DO_BLOCK, :hash_value, depth + 1)
        elements << assoc_node(key, operator, value)

        parse_assocs(hash_keys, elements, depth + 1) if accept(:COMMA) && @current_type != :BRACKET_RIGHT

        keyword_hash_node(elements)
      end

      # One element of an array; `parsed_bare_hash` is whether pairs without
      # braces came before it.
      def parse_array_element(parsed_bare_hash, flags, depth)
        if accept(:USTAR)
          operator = previous_token
          expression = nil

          if match?(:BRACKET_RIGHT, :COMMA, :EOF)
            scope_forwarding_positionals_check(operator)
          else
            expression = parse_value_expression(BINDING_POWER_DEFINED, flags & ACCEPTS_DO_BLOCK, :array_expression_after_star, depth + 1)
          end

          return splat_node(operator, expression)
        end

        if match?(:LABEL, :USTAR_STAR)
          err_current(:expression_bare_hash) if parsed_bare_hash

          elements = []
          parse_assocs(StaticLiterals.new(self), elements, depth + 1)
          return keyword_hash_node(elements)
        end

        element = parse_value_expression(BINDING_POWER_DEFINED, (flags & ACCEPTS_DO_BLOCK) | ACCEPTS_LABEL, :array_expression, depth + 1)
        if symbol_node_label?(element) || accept(:EQUAL_GREATER)
          err_previous(:expression_bare_hash) if parsed_bare_hash
          element = parse_array_keyword_hash(element, flags, depth)
        end
        element
      end

      # parse_array: [ elements ]
      def parse_array(flags, depth)
        opening = current_token
        lex

        elements = []
        parsed_bare_hash = false

        until match?(:BRACKET_RIGHT, :EOF)
          accepted_newline = accept(:NEWLINE)

          # A newline before the right bracket without a comma.
          break if accepted_newline && @current_type == :BRACKET_RIGHT

          unless elements.empty?
            if accept(:COMMA)
              err_previous(:invalid_comma) if accepted_newline
            else
              location = @previous_end
              err(location, location, :array_separator, token_human(@current_type))

              @previous_start = location
              @previous_type = :MISSING
            end
          end

          # A trailing comma.
          break if @current_type == :BRACKET_RIGHT

          element = parse_array_element(parsed_bare_hash, flags, depth)
          parsed_bare_hash = true if element.is_a?(KeywordHashNode)

          elements << element
          break if error_recovery_node_missing?(element)
        end

        accept(:NEWLINE)
        unless accept(:BRACKET_RIGHT)
          err_current(:array_term, token_human(@current_type))
          finish = @current_type == :EOF ? @current_end : @previous_end
          @previous_start = finish
          @previous_end = finish
          @previous_type = :MISSING
        end

        array_node(opening, elements, previous_token)
      end

      # parse_hash: { key => value }
      def parse_hash(depth)
        opening = current_token
        lex

        elements = []
        unless match?(:BRACE_RIGHT, :EOF)
          parse_assocs(StaticLiterals.new(self), elements, depth + 1)
          accept(:NEWLINE)
        end

        expect_opening(:BRACE_RIGHT, :hash_term, opening)
        hash_node(opening, elements, previous_token)
      end

      # -- heredocs -----------------------------------------------------------

      # parse_heredoc. Answers the node and, when a string may follow it, the
      # encoding of its last part.
      def parse_heredoc(depth)
        return parse_resource_recovery if depth >= DEPTH_MAXIMUM

        mode = @lex_mode
        common_whitespace = mode.common_whitespace = CommonWhitespace.new(COMMON_WHITESPACE_UNSET)
        encoding = nil

        lex
        opening = previous_token

        if match?(:HEREDOC_END, :EOF)
          node = parse_heredoc_empty(mode, opening)
        elsif (part = parse_string_part(depth + 1)).nil?
          # parse_string_part reported the error.
          node = error_recovery_node(@previous_start, @previous_end)
        elsif part.is_a?(StringNode) && match?(:HEREDOC_END, :EOF)
          node = parse_heredoc_line(mode, common_whitespace, opening, part)
        else
          node, encoding = parse_heredoc_parts(mode, common_whitespace, opening, part, depth)
        end

        # What is left of the heredoc, after an error, has no indentation to
        # measure.
        mode.common_whitespace = nil

        # The token before what follows the heredoc's opening is the opening.
        @previous_type = opening.type
        @previous_start = opening.start
        @previous_end = opening.end

        return parse_strings(node, encoding, false, depth + 1) if @current_type == :STRING_BEGIN

        node
      end

      # A heredoc with no lines.
      def parse_heredoc_empty(mode, opening)
        expect_heredoc_term(mode.ident_start, mode.ident_length)
        content = Token.new(:STRING_CONTENT, @previous_start, @previous_start)

        node =
          if mode.quote == 0x60 # `
            xstring_node_unescaped(opening, content, previous_token, "".b)
          else
            string_node_unescaped(opening, content, previous_token, "".b)
          end

        node.end_offset = opening.end
        node
      end

      # A heredoc of one line of plain content.
      def parse_heredoc_line(mode, common_whitespace, opening, part)
        part.flag_set(parse_unescaped_encoding)

        part.opening_loc = opening.location
        part.closing_loc = current_token.location
        part.location = part.opening_loc

        if mode.quote == 0x60 # `
          part = retype(part, XStringNode)
          part.flag_unset(NodeFlags::STATIC_LITERAL)
        end

        if mode.indent == :tilde && common_whitespace.columns != 0
          part.unescaped = parse_heredoc_dedent_string(part.unescaped, common_whitespace.columns)
        end

        expect_heredoc_term(mode.ident_start, mode.ident_length)
        part
      end

      # A heredoc of several parts, of which `part` is the first.
      def parse_heredoc_parts(mode, common_whitespace, opening, part, depth)
        parts = StringParts.new

        loop do
          if part
            # Lines that lose their indentation are joined after they do.
            if mode.indent == :tilde && common_whitespace.columns != 0
              parts.list << part
            else
              string_parts_append(parts, part)
            end
          end
          break if match?(:HEREDOC_END, :EOF)

          part = parse_string_part(depth + 1)
        end

        expect_heredoc_term(mode.ident_start, mode.ident_length)
        parts.dedent = mode.indent == :tilde && common_whitespace.columns != 0

        if mode.quote == 0x60 # `
          node = interpolated_xstring_node(opening, parts.list, previous_token, parts.dedent)
        else
          node = string_parts_to_string(opening, parts, previous_token)
          node.location = opening.location
        end

        if parts.dedent
          valid, parts.encoding = parse_heredoc_dedent(node.parts, common_whitespace.columns, parts.encoding)
          interpolated_string_node_static_flags_clear(node) if !valid && node.is_a?(InterpolatedStringNode)
        end

        [node, node.is_a?(InterpolatedStringNode) ? parts.encoding : nil]
      end

      # -- begin, defined?, for and lambdas -----------------------------------

      # parse_begin
      def parse_begin(depth)
        begin_keyword = current_token
        opening_newline_index = token_newline_index
        lex

        previous_block_exits = push_block_exits
        begin_statements = nil

        unless match?(:KEYWORD_RESCUE, :KEYWORD_ENSURE, :KEYWORD_ELSE, :KEYWORD_END)
          accepts_block_stack_push(true)
          begin_statements = parse_statements(:begin, depth + 1)
          accepts_block_stack_pop
          accept(:NEWLINE, :SEMICOLON)
        end

        node = begin_node(begin_keyword, begin_statements)
        parse_rescues(opening_newline_index, begin_keyword, node, :begin, depth + 1)
        expect_opening(:KEYWORD_END, :begin_term, begin_keyword)

        begin_node_end_keyword_set(node, previous_token)
        pop_block_exits(previous_block_exits)
        node
      end

      # parse_defined
      def parse_defined(block_default, flags, depth)
        keyword = current_token
        lex

        lparen = NOT_PROVIDED
        rparen = NOT_PROVIDED

        context_push(:defined)
        newline = accept(:NEWLINE)

        if !newline && accept(:PARENTHESIS_LEFT, :PARENTHESIS_LEFT_GROUPING)
          lparen = previous_token
          expression = parse_expression(BINDING_POWER_COMPOSITION, ACCEPTS_COMMAND_CALL | ACCEPTS_DO_BLOCK, :defined_expression, depth + 1)

          unless @recovering
            accept(:NEWLINE)
            expect(:PARENTHESIS_RIGHT, :expect_rparen)
            rparen = previous_token
          end
        else
          err_token(keyword, :unexpected_parameter_default_value, "bare defined?") if block_default
          expression = parse_expression(BINDING_POWER_DEFINED, flags & ACCEPTS_DO_BLOCK, :defined_expression, depth + 1)
        end

        context_pop
        defined_node(lparen, expression, rparen, keyword)
      end

      # The index of a for loop.
      def parse_for_index(for_keyword, flags, depth)
        context_push(:for_index)
        leading_splat = accept(:USTAR)

        if leading_splat
          index = parse_splat(flags, depth)
        elsif token_begins_expression?(@current_type)
          index = parse_expression(BINDING_POWER_INDEX, flags & ACCEPTS_DO_BLOCK, :expect_expression_after_comma, depth + 1)
        else
          err_token(for_keyword, :for_index)
          index = error_recovery_node(for_keyword.start, for_keyword.end)
        end

        index =
          if leading_splat || @current_type == :COMMA
            parse_targets(index, BINDING_POWER_INDEX, depth + 1)
          else
            parse_target(index, false, false)
          end

        context_pop
        index
      end

      # parse_for
      def parse_for(flags, depth)
        for_keyword = current_token
        opening_newline_index = token_newline_index
        lex

        index = parse_for_index(for_keyword, flags, depth)

        do_loop_stack_push(true)
        expect(:KEYWORD_IN, :for_in)
        in_keyword = previous_token

        collection = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, :for_collection, depth + 1)
        do_loop_stack_pop

        do_keyword = NOT_PROVIDED
        if accept(:KEYWORD_DO_LOOP)
          do_keyword = previous_token
        elsif !accept(:SEMICOLON, :NEWLINE)
          err_current(:expect_for_delimiter, token_human(@current_type))
        end

        statements = @current_type == :KEYWORD_END ? nil : parse_statements(:for, depth + 1)

        warn_indentation_mismatch(opening_newline_index, for_keyword, false, false)
        expect_opening(:KEYWORD_END, :for_term, for_keyword)

        for_node(index, collection, statements, for_keyword, in_keyword, do_keyword, previous_token)
      end

      # The parameters of a lambda, or nil.
      def parse_lambda_parameters(depth)
        case @current_type
        when :PARENTHESIS_LEFT
          opening = current_token
          lex

          block_parameters =
            if @current_type == :PARENTHESIS_RIGHT
              block_parameters_node(nil, opening, [])
            else
              parse_block_parameters(false, opening, true, true, depth + 1)
            end

          accept(:NEWLINE)
          expect(:PARENTHESIS_RIGHT, :expect_rparen)

          block_parameters_node_closing_set(block_parameters, previous_token)
          block_parameters
        when *CASE_PARAMETER
          parse_block_parameters(false, NOT_PROVIDED, true, false, depth + 1)
        end
      end

      # The body of a lambda between `do` and `end`.
      def parse_lambda_do_body(opening_newline_index, operator, previous_lambda_enclosure_nesting, depth)
        # The lexer manages the frame of a `{ }` body; a `do end` body pushes
        # its own before the `do` lexes the body's first token.
        enclosure_frame_push
        expect(:KEYWORD_DO_LAMBDA, :lambda_open)
        opening = previous_token

        # No token in the body is at the start of a lambda, also when the
        # `do` is missing.
        @lambda_enclosure_nesting = -1

        body = nil
        body = parse_statements(:lambda_do_end, depth + 1) unless match?(:KEYWORD_END, :KEYWORD_RESCUE, :KEYWORD_ENSURE)

        if match?(:KEYWORD_RESCUE, :KEYWORD_ENSURE)
          body = parse_implicit_begin(opening_newline_index, operator, opening.start, body, :lambda_do_end, depth + 1)
        else
          warn_indentation_mismatch(opening_newline_index, operator, false, false)
        end

        enclosure_frame_pop
        @lambda_enclosure_nesting = previous_lambda_enclosure_nesting
        expect_opening(:KEYWORD_END, :lambda_term_end, operator)
        [opening, body]
      end

      # parse_lambda
      def parse_lambda(depth)
        previous_lambda_enclosure_nesting = @lambda_enclosure_nesting
        @lambda_enclosure_nesting = @enclosure_nesting

        operator = current_token
        opening_newline_index = token_newline_index
        lex

        scope_push(false)
        block_parameters = parse_lambda_parameters(depth)

        if accept(:LAMBDA_BEGIN)
          opening = previous_token
          body = @current_type == :BRACE_RIGHT ? nil : parse_statements(:lambda_braces, depth + 1)

          warn_indentation_mismatch(opening_newline_index, operator, false, false)

          # The token after the `}` lexes in the enclosing lambda's nesting.
          @lambda_enclosure_nesting = previous_lambda_enclosure_nesting
          expect_opening(:BRACE_RIGHT, :lambda_term_brace, opening)
        else
          opening, body = parse_lambda_do_body(opening_newline_index, operator, previous_lambda_enclosure_nesting, depth)
        end

        locals = locals_order(scope_toplevel?)
        parameters = parse_blocklike_parameters(block_parameters, operator, previous_token)
        scope_pop

        lambda_node(locals, operator, opening, previous_token, parameters, body)
      end

      # -- regexps and commands -----------------------------------------------

      # The token that closes a literal, which at the end of the input is
      # missing.
      def parse_literal_close(opening, type, term_error)
        closing = current_token
        if @current_type == :EOF
          err_token(opening, term_error)
          closing = Token.new(:MISSING, @previous_end, @previous_end)
        else
          expect(type, term_error)
        end
        closing
      end

      # The rest of the parts of a literal that `type` closes.
      def parse_literal_parts(parts, type, depth)
        until match?(type, :EOF)
          part = parse_string_part(depth + 1)
          parts << part if part
        end
        parts
      end

      # parse_regexp
      def parse_regexp(depth)
        opening = current_token
        lex

        if @current_type == :REGEXP_END
          # //
          content = Token.new(:STRING_CONTENT, @previous_end, @previous_end)
          lex

          node = regular_expression_node(opening, content, previous_token)
          node.flag_set(regexp_parse(node, nil))
          return node
        end

        parts = []
        if @current_type == :STRING_CONTENT
          unescaped = @current_string
          offsets = @current_regexp_offsets
          content = current_token
          lex

          if accept(:REGEXP_END)
            node = regular_expression_node_unescaped(opening, content, previous_token, unescaped)
            node.flag_set(regexp_parse(node, offsets))
            return node
          end

          part = string_node_unescaped(NOT_PROVIDED, previous_token, NOT_PROVIDED, unescaped)

          # The first part of a regexp in a US-ASCII file is always binary.
          part.flag_set(StringFlags::FORCED_BINARY_ENCODING) if @encoding == Encodings::US_ASCII
          parts << part
        end

        parse_literal_parts(parts, :REGEXP_END, depth)
        closing = parse_literal_close(opening, :REGEXP_END, :regexp_term)

        interpolated = interpolated_regular_expression_node(opening, parts, closing)
        regexp_parse_interpolated(interpolated)
        interpolated
      end

      # parse_xstring
      def parse_xstring(depth)
        opening = current_token
        lex

        if @current_type == :STRING_END
          content = Token.new(:STRING_CONTENT, @previous_end, @previous_end)
          lex
          return xstring_node(opening, content, previous_token)
        end

        parts = []
        if @current_type == :STRING_CONTENT
          unescaped = @current_string
          content = current_token
          lex

          if @current_type == :STRING_END
            node = xstring_node_unescaped(opening, content, current_token, unescaped)
            node.flag_set(parse_unescaped_encoding)
            lex
            return node
          end

          part = string_node_unescaped(NOT_PROVIDED, previous_token, NOT_PROVIDED, unescaped)
          part.flag_set(parse_unescaped_encoding)
          parts << part
        end

        parse_literal_parts(parts, :STRING_END, depth)
        closing = parse_literal_close(opening, :STRING_END, :xstring_term)
        interpolated_xstring_node(opening, parts, closing)
      end

      # -- keywords that take names or statements -----------------------------

      GLOBAL_VARIABLE_NODES = [BackReferenceReadNode, NumberedReferenceReadNode, GlobalVariableReadNode].freeze

      # parse_alias
      def parse_alias(binding_power, depth)
        misplaced = binding_power != BINDING_POWER_STATEMENT
        err_current(:statement_alias) if misplaced

        keyword = current_token
        lex

        new_name = parse_alias_argument(true, depth + 1)
        old_name = parse_alias_argument(false, depth + 1)

        case new_name
        when *GLOBAL_VARIABLE_NODES
          case old_name
          when NumberedReferenceReadNode
            err_node(old_name, :alias_argument_numbered_reference)
          when *GLOBAL_VARIABLE_NODES, ErrorRecoveryNode
            nil
          else
            err_node(old_name, :alias_argument)
            old_name = error_recovery_node_unexpected(old_name)
          end

          node = alias_global_variable_node(keyword, new_name, old_name)
        else
          if (new_name.is_a?(SymbolNode) || new_name.is_a?(InterpolatedSymbolNode)) &&
             !old_name.is_a?(SymbolNode) && !old_name.is_a?(InterpolatedSymbolNode) && !old_name.is_a?(ErrorRecoveryNode)
            err_node(old_name, :alias_argument)
            old_name = error_recovery_node_unexpected(old_name)
          end

          node = alias_method_node(keyword, new_name, old_name)
        end

        statement_reduction(node, misplaced)
      end

      # pm_statement_reduction, or the recovery from a statement where an
      # expression belongs.
      def statement_reduction(node, misplaced)
        misplaced ? reduction(error_recovery_node_unexpected(node)) : reduction(node, :statement)
      end

      # parse_while, parse_until
      def parse_loop(type, depth)
        keyword = current_token
        opening_newline_index = token_newline_index

        context_push(:loop_predicate)
        do_loop_stack_push(true)
        lex

        predicate_error = type == :while ? :conditional_while_predicate : :conditional_until_predicate
        predicate = parse_value_expression(BINDING_POWER_COMPOSITION, ACCEPTS_DO_BLOCK | ACCEPTS_COMMAND_CALL, predicate_error, depth + 1)

        do_loop_stack_pop
        context_pop

        do_keyword = NOT_PROVIDED
        if accept(:KEYWORD_DO_LOOP)
          do_keyword = previous_token
        else
          expect(:NEWLINE, :SEMICOLON, predicate_error)
        end

        statements = nil
        unless @current_type == :KEYWORD_END
          accepts_block_stack_push(true)
          statements = parse_statements(type, depth + 1)
          accepts_block_stack_pop
          accept(:NEWLINE, :SEMICOLON)
        end

        warn_indentation_mismatch(opening_newline_index, keyword, false, false)

        if type == :while
          expect_opening(:KEYWORD_END, :while_term, keyword)
          while_node(keyword, do_keyword, previous_token, predicate, statements, 0)
        else
          expect_opening(:KEYWORD_END, :until_term, keyword)
          until_node(keyword, do_keyword, previous_token, predicate, statements, 0)
        end
      end

      # parse_postexe: END { }
      def parse_postexe(binding_power, depth)
        misplaced = binding_power != BINDING_POWER_STATEMENT
        err_current(:statement_postexe_end) if misplaced

        keyword = current_token
        lex
        warn_token(keyword, :end_in_method) if context_def?

        expect(:BRACE_LEFT, :end_upcase_brace)
        opening = previous_token

        previous_block_exits = push_block_exits
        statements = parse_statements(:postexe, depth + 1)

        expect_opening(:BRACE_RIGHT, :end_upcase_term, opening)
        flush_block_exits(previous_block_exits)

        statement_reduction(post_execution_node(keyword, opening, statements, previous_token), misplaced)
      end

      # parse_undef
      def parse_undef(binding_power, depth)
        misplaced = binding_power != BINDING_POWER_STATEMENT
        err_current(:statement_undef) if misplaced

        lex
        keyword = previous_token
        names = []
        name = parse_undef_argument(depth + 1)

        unless name.is_a?(ErrorRecoveryNode)
          names << name

          while @current_type == :COMMA
            @lex_state = STATE_FNAME | STATE_FITEM
            lex
            name = parse_undef_argument(depth + 1)
            break if name.is_a?(ErrorRecoveryNode)

            names << name
          end
        end

        statement_reduction(undef_node(keyword, names), misplaced)
      end

      # -- variables and calls ------------------------------------------------

      # parse_multi_target: the node of a variable, or the targets of a
      # multiple write when it starts a statement and a comma follows.
      def parse_multi_target(node, binding_power, depth, kind = :default)
        if binding_power == BINDING_POWER_STATEMENT && @current_type == :COMMA && kind != :block_call
          return reduction(parse_targets_validate(node, BINDING_POWER_INDEX, depth + 1))
        end

        reduction(node, kind)
      end

      # parse_identifier: a local or a call.
      def parse_identifier(binding_power, flags, depth)
        identifier = current_token
        lex

        followed = (flags.anybits?(ACCEPTS_COMMAND_CALL) && token_begins_argument?(@current_type)) ||
                   match?(:KEYWORD_DO, :BRACE_LEFT)

        node =
          if followed && name_numbered_parameter?(token_slice(identifier))
            call_node_variable_call(identifier)
          else
            parse_variable_call
          end
        kind = :default

        if node.is_a?(CallNode)
          arguments = Arguments.new

          if parse_arguments_list(arguments, :method, flags, depth + 1)
            node.flag_unset(CallNodeFlags::VARIABLE_CALL)
            node.opening_loc = arguments.opening_loc
            node.arguments = arguments_node(arguments)
            node.closing_loc = arguments.closing_loc
            node.block = arguments.block
            node.end_offset = arguments_end(arguments) || loc_end(node.message_loc)
            kind = arguments.kind
          end
        elsif followed
          # An identifier with arguments is a call, also where a local has
          # its name.
          arguments = Arguments.new
          parse_arguments_list(arguments, :method, flags, depth + 1)

          call = call_node_fcall(identifier, arguments)
          if node.is_a?(ItLocalVariableReadNode)
            node_unreference(node)
          else
            @locals.unread(constant_id_of(node.name))
          end

          return reduction(call, arguments.kind)
        end

        parse_multi_target(node, binding_power, depth, kind)
      end

      # parse_constant
      def parse_constant(binding_power, flags, depth)
        constant = current_token
        lex

        if @current_type == :PARENTHESIS_LEFT || match?(:KEYWORD_DO, :BRACE_LEFT) ||
           (flags.anybits?(ACCEPTS_COMMAND_CALL) && token_begins_argument?(@current_type))
          arguments = Arguments.new
          parse_arguments_list(arguments, :method, flags, depth + 1)
          return reduction(call_node_fcall(constant, arguments), arguments.kind)
        end

        parse_multi_target(constant_read_node(previous_token), binding_power, depth)
      end

      # parse_constant_path_prefix: ::Constant
      def parse_constant_path_prefix(binding_power, depth)
        delimiter = current_token
        lex
        expect(:CONSTANT, :constant_path_colon_colon_constant)
        parse_multi_target(constant_path_node(nil, delimiter, previous_token), binding_power, depth)
      end

      # parse_super
      def parse_super(flags, depth)
        keyword = current_token
        lex

        arguments = Arguments.new
        parse_arguments_list(arguments, :super, flags, depth + 1)

        if !loc_present?(arguments.opening_loc) && arguments.list.empty? &&
           (arguments.block.nil? || arguments.block.is_a?(BlockNode))
          return reduction(forwarding_super_node(keyword, arguments))
        end

        reduction(super_node(keyword, arguments), arguments.kind)
      end

      # parse_yield
      def parse_yield(flags, depth)
        keyword = current_token
        lex

        arguments = Arguments.new
        parse_arguments_list(arguments, :yield, flags, depth + 1)

        # A yield takes no block.
        if arguments.block
          err_node(arguments.block, :unexpected_block_argument)
          node_unreference(arguments.block)
          arguments.block = nil
        end

        node = yield_node(keyword, arguments.opening_loc, arguments_node(arguments), arguments.closing_loc)
        if !@parsing_eval && !@partial_script && !@contexts.include?(:defined) && !context_def?
          err_node(node, :invalid_yield)
        end

        reduction(node, arguments.kind)
      end

      # parse_jump_block: a `do` block after `return foo bar`, which is the
      # argument's.
      def parse_jump_block(argument, depth)
        block = parse_block(depth)

        unless argument.is_a?(CallNode) || argument.is_a?(SuperNode)
          err_node(block, :argument_unexpected_block)
          node_unreference(block)
          return
        end

        attached = argument.block
        values = argument.arguments
        if attached || values&.flag?(ArgumentsNodeFlags::CONTAINS_FORWARDING)
          err_node(block, :argument_block_multi)
          argument.arguments = arguments_node_extend(values, attached) if attached
        end

        argument.block = block
        argument.end_offset = block.end_offset
      end

      # The arguments of return, break or next. Answers the kind they make it.
      def parse_jump_arguments(arguments, flags, depth)
        kind = :default
        following = current_token

        accepts_block_stack_push(true)
        argument_flags = flags.anybits?(CALL_ARGUMENT) ? flags & ACCEPTS_DO_BLOCK : 0
        argument_kind = parse_arguments(arguments, false, :EOF, argument_flags, depth + 1)
        kind = :jump unless arguments.list.empty?

        if flags.anybits?(ACCEPTS_DO_BLOCK) && argument_kind == :command && accept(:KEYWORD_DO_BLOCK)
          argument = arguments.list.last
          parse_jump_block(argument, depth + 1)
          arguments.list_end = argument.end_offset
          kind = :block_call

          if accept(:COMMA)
            err_previous(:invalid_comma)
            parse_arguments(arguments, false, :EOF, 0, depth + 1)
          end
        end
        accepts_block_stack_pop

        kind = :brace_command if argument_kind == :brace_command && @current_type == :KEYWORD_DO_BLOCK

        # `foo && return bar`
        if !flags.anybits?(ACCEPTS_COMMAND_CALL) && !arguments.list.empty?
          err_token(following, :expect_eol_after_statement, token_human(following.type))
        end

        # `return a,` at the end of the input. The arguments take a trailing
        # comma only before the terminator, here EOF.
        err_previous(:expect_argument, token_human(@current_type)) if @previous_type == :COMMA && @current_type == :EOF
        kind
      end

      # parse_jump: return, break or next.
      def parse_jump(flags, depth)
        lex

        keyword = previous_token
        arguments = Arguments.new
        kind = :default

        if token_begins_expression?(@current_type) || match?(:USTAR, :USTAR_STAR)
          binding_power = BINDING_POWERS[@current_type].left
          if binding_power == BINDING_POWER_UNSET || binding_power >= BINDING_POWER_RANGE
            kind = parse_jump_arguments(arguments, flags, depth)
          end

          # A block argument has no place in a jump.
          if arguments.block
            err_node(arguments.block, :unexpected_block_argument)
            node_unreference(arguments.block)
            arguments.block = nil
          end
        end

        values = arguments_node(arguments)

        case keyword.type
        when :KEYWORD_BREAK
          node = break_node(keyword, values)
          ensure_valid_jump(node) unless @partial_script
        when :KEYWORD_NEXT
          node = next_node(keyword, values)
          ensure_valid_jump(node) unless @partial_script
        else
          node = return_node(keyword, values)
          ensure_valid_return(node)
        end

        reduction(node, kind)
      end

      # -- unary operators ----------------------------------------------------

      # pm_unary_reduction: a unary operator on a command, before a binary
      # operator.
      def unary_reduction(node)
        if BINDING_POWERS[@current_type].left > BINDING_POWER_COMPOSITION && command_call_value?(node)
          return reduction(node, :command)
        end

        reduction(node)
      end

      # parse_not
      def parse_not(binding_power, flags, depth)
        message = current_token
        lex

        arguments = Arguments.new
        kind = :default
        in_endless_def = flags.anybits?(IN_ENDLESS_DEF)

        # `foo not x` takes `not` only with parentheses right after it.
        if binding_power > BINDING_POWER_NOT && !in_endless_def && @current_type != :PARENTHESIS_LEFT
          if @current_type == :PARENTHESIS_LEFT_PARENTHESES
            err(@previous_end, @previous_end + 1, :expect_lparen_after_not_lparen)
          else
            accept(:NEWLINE)
            err_current(:expect_lparen_after_not_other)
          end

          return reduction(error_recovery_node(@previous_end, @previous_end))
        end

        newline = accept(:NEWLINE)

        if !newline && accept(:PARENTHESIS_LEFT, :PARENTHESIS_LEFT_GROUPING)
          lparen = previous_token

          if accept(:PARENTHESIS_RIGHT)
            receiver = parentheses_node(lparen, nil, previous_token, 0)
          else
            arguments.opening_loc = lparen.location
            receiver = parse_expression(BINDING_POWER_COMPOSITION, ACCEPTS_COMMAND_CALL | ACCEPTS_DO_BLOCK, :not_expression, depth + 1)

            unless @recovering
              accept(:NEWLINE)
              expect(:PARENTHESIS_RIGHT, :expect_rparen)
              arguments.closing_loc = previous_token.location
            end
          end
        elsif in_endless_def
          operand_flags = flags & (IN_ENDLESS_DEF | ACCEPTS_COMMAND_CALL | ACCEPTS_DO_BLOCK)
          operand = parse_expression(BINDING_POWER_DEFINED, operand_flags, :not_expression, depth + 1)
          kind = @kind
          receiver = parse_endless_rescues(operand, flags, depth)
        else
          receiver = parse_expression(BINDING_POWER_NOT, (flags & ACCEPTS_DO_BLOCK) | ACCEPTS_COMMAND_CALL, :not_expression, depth + 1)
          kind = :expression
        end

        node = call_node_not(receiver, message, arguments)
        case kind
        when :default then unary_reduction(node)
        when :expression then logical_expression_reduction(node, binding_power)
        else reduction(node, kind)
        end
      end

      # parse_bang
      def parse_bang(binding_power, flags, depth)
        err_prefix(:unary_disallowed) if binding_power > BINDING_POWER_UNARY

        operator = current_token
        lex

        command_flags = binding_power < BINDING_POWER_MATCH ? ACCEPTS_COMMAND_CALL : 0
        receiver = parse_expression(BINDING_POWERS[:BANG].right, (flags & ACCEPTS_DO_BLOCK) | command_flags, :unary_receiver, depth + 1)
        kind = @kind

        receiver = conditional_predicate(receiver, :not)
        node = call_node_unary(operator, receiver, "!")

        case kind
        when :command, :brace_command, :block_call, :jump then logical_expression_reduction(node, binding_power)
        else unary_reduction(node)
        end
      end

      # parse_unary_call: ~, unary - and unary +.
      def parse_unary_call(binding_power, flags, depth, name)
        err_prefix(:unary_disallowed) if binding_power > BINDING_POWER_UNARY

        operator = current_token
        lex

        receiver = parse_expression(BINDING_POWERS[operator.type].right, flags & ACCEPTS_DO_BLOCK, :unary_receiver, depth + 1)
        unary_reduction(call_node_unary(operator, receiver, name))
      end

      # parse_unary_minus_number: -1, where -2 ** 2 is -(2 ** 2).
      def parse_unary_minus_number(binding_power, flags, depth)
        block_default = block_parameter_default?(binding_power)
        operator = current_token
        lex

        node = parse_expression(BINDING_POWERS[@previous_type].right, flags & ACCEPTS_DO_BLOCK, :unary_receiver, depth + 1)

        if binding_power != BINDING_POWER_MAX && accept(:STAR_STAR)
          exponent_operator = previous_token
          err_token(exponent_operator, :unexpected_parameter_default_value, "exponentiation") if block_default

          exponent = parse_expression(BINDING_POWERS[exponent_operator.type].right, flags & ACCEPTS_DO_BLOCK, :expect_argument, depth + 1)
          node = call_node_binary(node, exponent_operator, exponent, 0)
          return call_node_unary(operator, node, "-@")
        end

        case node
        when IntegerNode, FloatNode, RationalNode, ImaginaryNode
          parse_negative_numeric(node)
          node
        else
          call_node_unary(operator, node, "-@")
        end
      end

      # parse_unary_star: a splat at the start of a statement is a target.
      def parse_unary_star(binding_power, flags, diag_id, depth)
        lex

        # `* *` is syntactically invalid.
        if binding_power != BINDING_POWER_STATEMENT
          err_prefix(diag_id)
          return error_recovery_node(@previous_start, @previous_end)
        end

        splat = parse_splat(flags, depth)
        return parse_targets_validate(splat, BINDING_POWER_INDEX, depth + 1) if @current_type == :COMMA

        target = parse_target(splat, true, false)
        parse_target_terminator(target, true)
        target
      end

      # -- %i, %I, %w and %W --------------------------------------------------

      # A symbol of %i as the string it is once more content follows it.
      def parse_list_symbol_string(symbol)
        content = Token.new(:STRING_CONTENT, loc_start(symbol.content_loc), loc_end(symbol.content_loc))
        string_node_unescaped(NOT_PROVIDED, content, NOT_PROVIDED, symbol.unescaped)
      end

      # parse_uninterpolated_symbol_array: %i[ ]
      def parse_uninterpolated_symbol_array
        opening = current_token
        lex
        elements = []

        until match?(:STRING_END, :EOF)
          nil while accept(:WORDS_SEP)
          break if @current_type == :STRING_END

          current = nil
          parts = []

          # Heredoc content after an escaped newline splits an element.
          while @current_type == :STRING_CONTENT
            if !parts.empty?
              string = string_node_current_string(NOT_PROVIDED, current_token, NOT_PROVIDED)
              lex
              parts << string
            elsif current.nil?
              current = symbol_node_current_string(NOT_PROVIDED, current_token, NOT_PROVIDED)
              lex
            else
              first_string = parse_list_symbol_string(current)
              second_string = string_node_current_string(NOT_PROVIDED, current_token, NOT_PROVIDED)
              lex
              parts << first_string << second_string
              current = nil
            end
          end

          if !parts.empty?
            elements << interpolated_symbol_node(NOT_PROVIDED, nil, parts, NOT_PROVIDED)
          elsif current
            elements << current
          else
            expect(:STRING_CONTENT, :list_i_lower_element)
          end
        end

        closing = parse_literal_close(opening, :STRING_END, :list_i_lower_term)
        array_node(opening, elements, closing)
      end

      # parse_interpolated_symbol_array_element: a symbol whose encoding
      # nothing fixed must be valid in the file's.
      def parse_interpolated_symbol_array_element(elements, element)
        if element.is_a?(SymbolNode) && !element.flag?(SymbolFlags::FORCED_BINARY_ENCODING | SymbolFlags::FORCED_US_ASCII_ENCODING)
          content = Token.new(:STRING_CONTENT, loc_start(element.content_loc), loc_end(element.content_loc))
          encoding = element.flag?(SymbolFlags::FORCED_UTF8_ENCODING) ? Encodings::UTF_8 : @encoding
          symbol_encoding_validate(content, element.unescaped, encoding)
        end
        elements << element
      end

      # parse_interpolated_symbol_array: %I[ ]
      def parse_interpolated_symbol_array(depth)
        lex
        opening = previous_token
        elements = []
        current = nil
        parts = StringParts.new

        until match?(:STRING_END, :EOF)
          if @current_type == :WORDS_SEP
            # Each element has its own encoding.
            @explicit_encoding = nil

            if !parts.list.empty?
              elements << string_parts_to_symbol(NOT_PROVIDED, parts, NOT_PROVIDED)
              parts = StringParts.new
            elsif current
              parse_interpolated_symbol_array_element(elements, current)
              current = nil
            end
            lex
          elsif @current_type == :STRING_CONTENT && parts.list.empty? && current.nil?
            current = symbol_node_current_string(NOT_PROVIDED, current_token, NOT_PROVIDED)
            lex
          elsif match?(:STRING_CONTENT, :EMBVAR, :EMBEXPR_BEGIN)
            if current
              string_parts_append(parts, symbol_node_to_string_node(current))
              current = nil
            end
            string_parts_append(parts, parse_string_part(depth + 1))
          else
            expect(:STRING_CONTENT, :list_i_upper_element)
            parse_discard_token(depth)
          end
        end

        if !parts.list.empty?
          elements << string_parts_to_symbol(NOT_PROVIDED, parts, NOT_PROVIDED)
        elsif current
          parse_interpolated_symbol_array_element(elements, current)
        end

        closing = parse_literal_close(opening, :STRING_END, :list_i_upper_term)
        array_node(opening, elements, closing)
      end

      # parse_uninterpolated_string_array: %w[ ]
      def parse_uninterpolated_string_array
        opening = current_token
        lex
        elements = []

        until match?(:STRING_END, :EOF)
          nil while accept(:WORDS_SEP)
          break if @current_type == :STRING_END

          parts = []
          while @current_type == :STRING_CONTENT
            parts << string_node_current_string(NOT_PROVIDED, current_token, NOT_PROVIDED)
            lex
          end

          case parts.size
          when 0 then expect(:STRING_CONTENT, :list_w_lower_element)
          when 1 then elements << parts.first
          else elements << interpolated_string_node(NOT_PROVIDED, parts, NOT_PROVIDED)
          end
        end

        closing = parse_literal_close(opening, :STRING_END, :list_w_lower_term)
        array_node(opening, elements, closing)
      end

      # parse_interpolated_string_array: %W[ ]
      def parse_interpolated_string_array(depth)
        opening = current_token
        lex
        elements = []
        current = nil
        parts = StringParts.new

        until match?(:STRING_END, :EOF)
          if @current_type == :WORDS_SEP
            # Each element has its own encoding.
            @explicit_encoding = nil

            if !parts.list.empty?
              elements << string_parts_to_string(NOT_PROVIDED, parts, NOT_PROVIDED)
              parts = StringParts.new
            elsif current
              elements << current
              current = nil
            end
            lex
          elsif @current_type == :STRING_CONTENT && parts.list.empty? && current.nil?
            current = parse_string_part(depth + 1)
          elsif match?(:STRING_CONTENT, :EMBVAR, :EMBEXPR_BEGIN)
            if current
              string_parts_append(parts, current)
              current = nil
            end
            string_parts_append(parts, parse_string_part(depth + 1))
          else
            expect(:STRING_CONTENT, :list_w_upper_element)
            parse_discard_token(depth)
          end
        end

        if !parts.list.empty?
          elements << string_parts_to_string(NOT_PROVIDED, parts, NOT_PROVIDED)
        elsif current
          elements << current
        end

        closing = parse_literal_close(opening, :STRING_END, :list_w_upper_term)
        array_node(opening, elements, closing)
      end

      # -- the start of an expression -----------------------------------------

      # parse_char: ?a
      def parse_char(depth)
        opening = Token.new(:STRING_BEGIN, @current_start, @current_start + 1)
        content = Token.new(:STRING_CONTENT, @current_start + 1, @current_end)

        node = string_node_current_string(opening, content, NOT_PROVIDED)
        node.flag_set(parse_unescaped_encoding)
        lex

        # `?a "b"` is one string.
        return parse_strings(node, nil, false, depth + 1) if @current_type == :STRING_BEGIN

        node
      end

      # `if` at the start of an expression.
      def parse_if(depth)
        warn_token_content(current_token, :keyword_eol) if end_of_line?

        opening_newline_index = token_newline_index
        if_after_else = @previous_type == :KEYWORD_ELSE
        lex
        parse_conditional(:if, opening_newline_index, if_after_else, depth + 1)
      end

      # A token that starts no expression: report it, and recover to the
      # context it closes when there is one.
      def parse_unexpected(diag_id)
        recoverable = context_recoverable(@current_type)
        generic_error = diag_id == :cannot_parse_expression

        # A specific error adds context to the recovery's own.
        err_prefix(diag_id) unless generic_error

        if recoverable
          if recoverable != :rescue_header || (generic_error && !@recovering)
            err_current(:unexpected_token_close_context, token_human(@current_type), context_human(recoverable))
          end
          @recovering = true
        elsif generic_error
          err_current(:unexpected_token_ignore, token_human(@current_type))
        end

        error_recovery_node(@previous_start, @previous_end)
      end

      # The tokens that are a whole expression, with the method that makes the
      # node of each.
      PREFIX_TOKEN_NODES = {
        FLOAT: :float_node, FLOAT_IMAGINARY: :float_node_imaginary, FLOAT_RATIONAL: :float_node_rational,
        FLOAT_RATIONAL_IMAGINARY: :float_node_rational_imaginary,
        KEYWORD___ENCODING__: :source_encoding_node, KEYWORD___FILE__: :source_file_node, KEYWORD___LINE__: :source_line_node,
        KEYWORD_FALSE: :false_node, KEYWORD_NIL: :nil_node, KEYWORD_SELF: :self_node, KEYWORD_TRUE: :true_node
      }

      # The same of the integers, whose nodes have a base too.
      PREFIX_INTEGER_NODES = {
        INTEGER: :integer_node, INTEGER_IMAGINARY: :integer_node_imaginary, INTEGER_RATIONAL: :integer_node_rational,
        INTEGER_RATIONAL_IMAGINARY: :integer_node_rational_imaginary
      }

      # The variables, which can start a multiple write.
      PREFIX_VARIABLE_NODES = {
        CLASS_VARIABLE: :class_variable_read_node, NUMBERED_REFERENCE: :numbered_reference_read_node,
        GLOBAL_VARIABLE: :global_variable_read_node, BACK_REFERENCE: :back_reference_read_node,
        INSTANCE_VARIABLE: :instance_variable_read_node
      }

      # parse_expression_prefix: an expression up to its first infix operator.
      def parse_expression_prefix(binding_power, flags, diag_id, depth)
        case @current_type
        when :IDENTIFIER, :METHOD_NAME then parse_identifier(binding_power, flags, depth)
        when :CONSTANT then parse_constant(binding_power, flags, depth)
        when :STRING_BEGIN then reduction(parse_strings(nil, nil, flags.anybits?(ACCEPTS_LABEL), depth + 1))
        when :SYMBOL_BEGIN then reduction(parse_symbol(STATE_END, depth + 1))
        when *PREFIX_INTEGER_NODES.keys
          type = @current_type
          base = @integer_base
          lex
          reduction(send(PREFIX_INTEGER_NODES.fetch(type), base, previous_token))
        when *PREFIX_TOKEN_NODES.keys
          type = @current_type
          lex
          reduction(send(PREFIX_TOKEN_NODES.fetch(type), previous_token))
        when *PREFIX_VARIABLE_NODES.keys
          type = @current_type
          lex
          parse_multi_target(send(PREFIX_VARIABLE_NODES.fetch(type), previous_token), binding_power, depth)
        when :BRACKET_LEFT_ARRAY then reduction(parse_array(flags, depth))
        when :PARENTHESIS_LEFT_GROUPING then reduction(parse_parentheses(binding_power, depth))
        when :PARENTHESIS_LEFT_PARENTHESES then reduction(parse_parentheses(binding_power, depth), :parenthesized_argument)
        when :BRACE_LEFT_HASH then reduction(parse_hash(depth))
        when :CHARACTER_LITERAL then reduction(parse_char(depth))
        when :UCOLON_COLON then parse_constant_path_prefix(binding_power, depth)
        when :UDOT_DOT, :UDOT_DOT_DOT
          err_current(:unexpected_parameter_default_value, "beginless range") if block_parameter_default?(binding_power)
          lex
          reduction(parse_range(flags, depth))
        when :HEREDOC_START then reduction(parse_heredoc(depth))
        when :REGEXP_BEGIN then reduction(parse_regexp(depth))
        when :XSTRING_BEGIN, :PERCENT_LOWER_X then reduction(parse_xstring(depth))
        when :PERCENT_LOWER_I then reduction(parse_uninterpolated_symbol_array)
        when :PERCENT_UPPER_I then reduction(parse_interpolated_symbol_array(depth))
        when :PERCENT_LOWER_W then reduction(parse_uninterpolated_string_array)
        when :PERCENT_UPPER_W then reduction(parse_interpolated_string_array(depth))
        when :USTAR then reduction(parse_unary_star(binding_power, flags, diag_id, depth))
        when :BANG then parse_bang(binding_power, flags, depth)
        when :TILDE then parse_unary_call(binding_power, flags, depth, "~")
        when :UMINUS then parse_unary_call(binding_power, flags, depth, "-@")
        when :UPLUS then parse_unary_call(binding_power, flags, depth, "+@")
        when :UMINUS_NUM then reduction(parse_unary_minus_number(binding_power, flags, depth))
        when :MINUS_GREATER then reduction(parse_lambda(depth))
        else parse_expression_keyword(binding_power, flags, diag_id, depth)
        end
      end

      # The keywords of parse_expression_prefix.
      def parse_expression_keyword(binding_power, flags, diag_id, depth)
        case @current_type
        when :KEYWORD_ALIAS then parse_alias(binding_power, depth)
        when :KEYWORD_CASE then reduction(parse_case(depth))
        when :KEYWORD_BEGIN then reduction(parse_begin(depth))
        when :KEYWORD_BEGIN_UPCASE then reduction(parse_preexe(false, depth))
        when :KEYWORD_BREAK, :KEYWORD_NEXT, :KEYWORD_RETURN then parse_jump(flags, depth)
        when :KEYWORD_SUPER then parse_super(flags, depth)
        when :KEYWORD_YIELD then parse_yield(flags, depth)
        when :KEYWORD_CLASS then reduction(parse_class(flags, depth))
        when :KEYWORD_DEF then parse_def(binding_power, flags, depth)
        when :KEYWORD_DEFINED then reduction(parse_defined(block_parameter_default?(binding_power), flags, depth))
        when :KEYWORD_END_UPCASE then parse_postexe(binding_power, depth)
        when :KEYWORD_FOR then reduction(parse_for(flags, depth))
        when :KEYWORD_IF then reduction(parse_if(depth))
        when :KEYWORD_UNDEF then parse_undef(binding_power, depth)
        when :KEYWORD_NOT then parse_not(binding_power, flags, depth)
        when :KEYWORD_UNLESS
          opening_newline_index = token_newline_index
          lex
          reduction(parse_conditional(:unless, opening_newline_index, false, depth + 1))
        when :KEYWORD_MODULE then reduction(parse_module(flags, depth))
        when :KEYWORD_REDO
          lex
          node = redo_node(previous_token)
          ensure_valid_jump(node) unless @partial_script
          reduction(node)
        when :KEYWORD_RETRY
          lex
          node = retry_node(previous_token)
          ensure_valid_retry(node)
          reduction(node)
        when :KEYWORD_UNTIL then reduction(parse_loop(:until, depth))
        when :KEYWORD_WHILE then reduction(parse_loop(:while, depth))
        else reduction(parse_unexpected(diag_id))
        end
      end
    end
  end
end
