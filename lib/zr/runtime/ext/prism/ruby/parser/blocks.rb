# frozen_string_literal: true
# shareable_constant_value: literal

using Prism::Ruby::Mutation

module Prism
  module Ruby
    class Parser
      # pm_parameters_order_t: where a parameter list is, from NONE (nothing
      # yet) down to NOTHING_AFTER; a parameter may not move back up.
      PARAMETERS_NO_CHANGE = 0
      PARAMETERS_ORDER_NOTHING_AFTER = 1
      PARAMETERS_ORDER_KEYWORDS_REST = 2
      PARAMETERS_ORDER_KEYWORDS = 3
      PARAMETERS_ORDER_REST = 4
      PARAMETERS_ORDER_AFTER_OPTIONAL = 5
      PARAMETERS_ORDER_OPTIONAL = 6
      PARAMETERS_ORDER_NAMED = 7
      PARAMETERS_ORDER_NONE = 8

      # parameters_ordering
      PARAMETERS_ORDERING = Hash.new(PARAMETERS_NO_CHANGE).merge!(
        UAMPERSAND: PARAMETERS_ORDER_NOTHING_AFTER, AMPERSAND: PARAMETERS_ORDER_NOTHING_AFTER,
        UDOT_DOT_DOT: PARAMETERS_ORDER_NOTHING_AFTER, IDENTIFIER: PARAMETERS_ORDER_NAMED,
        PARENTHESIS_LEFT_GROUPING: PARAMETERS_ORDER_NAMED, EQUAL: PARAMETERS_ORDER_OPTIONAL, LABEL: PARAMETERS_ORDER_KEYWORDS,
        USTAR: PARAMETERS_ORDER_REST, STAR: PARAMETERS_ORDER_REST,
        USTAR_STAR: PARAMETERS_ORDER_KEYWORDS_REST, STAR_STAR: PARAMETERS_ORDER_KEYWORDS_REST
      ).freeze

      # The errors for a parameter named like a constant or a variable.
      FORMAL_ARGUMENT_ERRORS = {
        CONSTANT: :argument_formal_constant, INSTANCE_VARIABLE: :argument_formal_ivar,
        GLOBAL_VARIABLE: :argument_formal_global, CLASS_VARIABLE: :argument_formal_class
      }

      private

      # parse_required_destructured_parameter: `(a, *b, (c, d))` among
      # parameters.
      def parse_required_destructured_parameter(depth)
        return parse_resource_recovery if depth >= DEPTH_MAXIMUM

        expect(:PARENTHESIS_LEFT_GROUPING, :expect_lparen_req_parameter)
        lparen = previous_token

        targets = MultiTargets.new

        loop do
          # A trailing comma is not allowed here.
          if !targets.nodes.empty? && (targets.rest.nil? || targets.rest_index > 0) && @current_type == :PARENTHESIS_RIGHT
            multi_targets_append(targets, implicit_rest_node(previous_token))
            err_current(:parameter_wild_loose_comma)
            break
          end

          if @current_type == :PARENTHESIS_LEFT_GROUPING
            param = parse_required_destructured_parameter(depth + 1)
          elsif accept(:USTAR)
            star = previous_token
            value = nil

            if accept(:IDENTIFIER)
              name = previous_token
              value = required_parameter_node(name)
              flag_repeated_parameter(value) if parameter_name_check(name)
              local_add_token(name, 1)
            end

            param = splat_node(star, value)
          else
            expect(:IDENTIFIER, :expect_ident_req_parameter)
            name = previous_token

            param = required_parameter_node(name)
            flag_repeated_parameter(param) if parameter_name_check(name)
            local_add_token(name, 1)
          end

          multi_targets_append(targets, param)
          break unless accept(:COMMA)
        end

        accept(:NEWLINE)
        expect(:PARENTHESIS_RIGHT, :expect_rparen_req_parameter)
        multi_target_node(targets, lparen, previous_token)
      end

      # update_parameter_state: the order after the parameter that starts with
      # `token`, or an error when it is out of order. Returns the new order
      # and whether the parameter was in order.
      def update_parameter_state(token, current)
        state = PARAMETERS_ORDERING[token.type]
        return [current, true] if state == PARAMETERS_NO_CHANGE

        # Named parameters may follow optional ones, until something else.
        return [PARAMETERS_ORDER_AFTER_OPTIONAL, true] if current == PARAMETERS_ORDER_OPTIONAL && state == PARAMETERS_ORDER_NAMED

        if current == PARAMETERS_ORDER_AFTER_OPTIONAL || current == PARAMETERS_ORDER_REST
          return [current, true] if state == PARAMETERS_ORDER_NAMED

          if state == PARAMETERS_ORDER_REST
            err_token(token, :parameter_star)
            return [current, false]
          end
        end

        if token.type == :UDOT_DOT_DOT && current >= PARAMETERS_ORDER_KEYWORDS_REST && current <= PARAMETERS_ORDER_REST
          err_token(token, current == PARAMETERS_ORDER_REST ? :parameter_forwarding_after_rest : :parameter_order)
          return [current, false]
        elsif current == PARAMETERS_ORDER_NOTHING_AFTER || state > current
          err_token(token, :parameter_order)
          return [current, false]
        end

        [[state, current].min, true]
      end

      # parse_parameters_handle_trailing_comma: a comma after the last
      # parameter. In a block it stands for an implicit rest after a named
      # parameter; from 4.1 (Feature #19107) a method may end its parameters
      # with one, but not after `...`.
      def parse_parameters_handle_trailing_comma(params, order, in_block, allows_trailing_comma)
        return err_previous(:parameter_wild_loose_comma) unless allows_trailing_comma

        if in_block
          return err_previous(:parameter_wild_loose_comma) unless order >= PARAMETERS_ORDER_NAMED

          param = implicit_rest_node(previous_token)
          if params.rest.nil?
            parameters_rest_set(params, param)
          else
            err_node(param, :parameter_splat_multi)
            parameters_posts_append(params, param)
          end
        elsif @version < Options::VERSION_CRUBY_4_1 || order == PARAMETERS_ORDER_NOTHING_AFTER
          err_previous(:parameter_wild_loose_comma)
        end
      end

      # parse_parameters: a method's, block's or lambda's parameters; nil
      # when there are none.
      def parse_parameters(binding_power, uses_parentheses, allows_trailing_comma, allows_forwarding_parameters,
                           accepts_blocks_in_defaults, in_block, diag_id_forwarding, depth)
        do_loop_stack_push(false)

        params = Parameters.new
        order = PARAMETERS_ORDER_NONE

        loop do
          parsing = true

          case @current_type
          when :PARENTHESIS_LEFT_GROUPING
            order, = update_parameter_state(current_token, order)
            param = parse_required_destructured_parameter(depth + 1)

            if order > PARAMETERS_ORDER_AFTER_OPTIONAL
              parameters_requireds_append(params, param)
            else
              parameters_posts_append(params, param)
            end
          when :UAMPERSAND, :AMPERSAND
            order, = update_parameter_state(current_token, order)
            lex

            operator = previous_token
            if @version >= Options::VERSION_CRUBY_4_1 && accept(:KEYWORD_NIL)
              # &nil: the method takes no block.
              param = no_block_parameter_node(operator, previous_token)
            else
              repeated = false
              if accept(:IDENTIFIER)
                name = previous_token
                repeated = parameter_name_check(name)
                local_add_token(name, 1)
              else
                name = NOT_PROVIDED
                @current_scope.parameters |= Scope::FORWARDING_BLOCK
              end

              param = block_parameter_node(name, operator)
              flag_repeated_parameter(param) if repeated
            end

            if params.block.nil?
              parameters_block_set(params, param)
            else
              err_node(param, :parameter_block_multi)
              parameters_posts_append(params, error_recovery_node_unexpected(param))
            end
          when :UDOT_DOT_DOT
            err_current(diag_id_forwarding) unless allows_forwarding_parameters

            order, succeeded = update_parameter_state(current_token, order)
            lex

            @current_scope.parameters |= Scope::FORWARDING_ALL
            param = forwarding_parameter_node(previous_token)

            if params.keyword_rest
              # The forwarding takes the keyword rest's place, which moves to
              # the posts.
              parameters_posts_append(params, error_recovery_node_unexpected(params.keyword_rest))
              err_previous(:parameter_unexpected_fwd) if succeeded
              params.keyword_rest = nil
            end

            parameters_keyword_rest_set(params, param)
          when :CLASS_VARIABLE, :IDENTIFIER, :CONSTANT, :INSTANCE_VARIABLE, :GLOBAL_VARIABLE, :METHOD_NAME
            lex
            if (id = FORMAL_ARGUMENT_ERRORS[@previous_type])
              err_previous(id)
            elsif @previous_type == :METHOD_NAME
              err_previous(:parameter_method_name)
            end

            order, = update_parameter_state(@current_type == :EQUAL ? current_token : previous_token, order)

            name = previous_token
            repeated = parameter_name_check(name)
            local_add_token(name, 1)

            if @current_type == :EQUAL
              operator = current_token
              context_push(:default_params)
              lex

              name_id = constant_id_location(name.start, name.end)
              reads = before_3_4? ? @locals.reads(name_id) : 0

              accepts_block_stack_push(true) if accepts_blocks_in_defaults
              value = parse_value_expression(binding_power, ACCEPTS_DO_BLOCK, :parameter_no_default, depth + 1)
              accepts_block_stack_pop if accepts_blocks_in_defaults

              param = optional_parameter_node(name, operator, value)
              flag_repeated_parameter(param) if repeated
              parameters_optionals_append(params, param)

              # A default that reads its own parameter is circular.
              if before_3_4? && @locals.reads(name_id) != reads
                err_token_content(name, :parameter_circular)
              end

              context_pop

              parsing = false if @recovering
            else
              param = required_parameter_node(name)
              flag_repeated_parameter(param) if repeated

              if order > PARAMETERS_ORDER_AFTER_OPTIONAL
                parameters_requireds_append(params, param)
              else
                parameters_posts_append(params, param)
              end
            end
          when :LABEL
            @in_keyword_arg = true if !uses_parentheses && !in_block
            order, = update_parameter_state(current_token, order)

            context_push(:default_params)

            name = current_token
            local = Token.new(name.type, name.start, name.end - 1)

            last = @source.getbyte(local.end - 1)
            encoding = @encoding_changed ? @encoding : Encodings::UTF_8
            if encoding.isupper_char(@source, local.start, local.end - local.start, @version)
              err(local.start, local.end, :argument_formal_constant)
            elsif last == 0x21 || last == 0x3F
              err_token_content(local, :invalid_local_variable_write)
            end

            repeated = parameter_name_check(local)
            local_add_token(local, 1)
            lex

            case @current_type
            when :COMMA, :NEWLINE, :PARENTHESIS_RIGHT, :PIPE
              context_pop

              param = required_keyword_parameter_node(name)
              flag_repeated_parameter(param) if repeated
              parameters_keywords_append(params, param)
            when :SEMICOLON
              context_pop

              if uses_parentheses
                parsing = false
              else
                param = required_keyword_parameter_node(name)
                flag_repeated_parameter(param) if repeated
                parameters_keywords_append(params, param)
              end
            else
              if token_begins_expression?(@current_type)
                name_id = constant_id_location(local.start, local.end)
                reads = before_3_4? ? @locals.reads(name_id) : 0

                accepts_block_stack_push(true) if accepts_blocks_in_defaults
                value = parse_value_expression(binding_power, ACCEPTS_DO_BLOCK, :parameter_no_default_kw, depth + 1)
                accepts_block_stack_pop if accepts_blocks_in_defaults

                if before_3_4? && @locals.reads(name_id) != reads
                  err_token_content(local, :parameter_circular)
                end

                param = optional_keyword_parameter_node(name, value)
              else
                param = required_keyword_parameter_node(name)
              end

              flag_repeated_parameter(param) if repeated

              context_pop
              parameters_keywords_append(params, param)

              parsing = false if @recovering
            end

            @in_keyword_arg = false
          when :USTAR, :STAR
            order, = update_parameter_state(current_token, order)
            lex

            operator = previous_token
            repeated = false

            if accept(:IDENTIFIER)
              name = previous_token
              repeated = parameter_name_check(name)
              local_add_token(name, 1)
            else
              name = NOT_PROVIDED
              @current_scope.parameters |= Scope::FORWARDING_POSITIONALS
            end

            param = rest_parameter_node(operator, name)
            flag_repeated_parameter(param) if repeated

            if params.rest.nil?
              parameters_rest_set(params, param)
            else
              err_node(param, :parameter_splat_multi)
              parameters_posts_append(params, param)
            end
          when :STAR_STAR, :USTAR_STAR
            previous_order = order
            order, = update_parameter_state(current_token, order)
            lex

            operator = previous_token

            if accept(:KEYWORD_NIL)
              err_previous(:parameter_unexpected_no_kw) if previous_order <= PARAMETERS_ORDER_KEYWORDS

              param = no_keywords_parameter_node(operator, previous_token)
            else
              repeated = false
              if accept(:IDENTIFIER)
                name = previous_token
                repeated = parameter_name_check(name)
                local_add_token(name, 1)
              else
                name = NOT_PROVIDED
                @current_scope.parameters |= Scope::FORWARDING_KEYWORDS
              end

              param = keyword_rest_parameter_node(operator, name)
              flag_repeated_parameter(param) if repeated
            end

            if params.keyword_rest.nil?
              parameters_keyword_rest_set(params, param)
            else
              err_node(param, :parameter_assoc_splat_multi)
              parameters_posts_append(params, error_recovery_node_unexpected(param))
            end
          else
            parse_parameters_handle_trailing_comma(params, order, in_block, allows_trailing_comma) if @previous_type == :COMMA

            parsing = false
          end

          break unless parsing

          accepted_newline = uses_parentheses && accept(:NEWLINE)

          break unless accept(:COMMA)

          err_previous(:invalid_comma) if accepted_newline
        end

        do_loop_stack_pop

        # No parameters: nil rather than an empty node.
        return unless loc_present?(params.location)

        parameters_node(params)
      end

      # token_newline_index: the line index the current token is on.
      def token_newline_index
        @heredoc_end.nil? ? @newlines.size - 1 : newline_line(@current_start, 0)
      end

      # token_column: the token's column, with tabs to the next multiple of
      # 8; with `break_on_non_space`, -1 when anything but spaces and tabs
      # comes before it on its line.
      def token_column(newline_index, token, break_on_non_space)
        cursor = @newlines[newline_index]
        cursor += 3 if newline_index == 0 && @source.getbyte(0) == 0xEF && @source.getbyte(1) == 0xBB && @source.getbyte(2) == 0xBF

        column = 0
        while cursor < token.start
          case @source.getbyte(cursor)
          when 0x09 then column = (column / TAB_WHITESPACE_SIZE + 1) * TAB_WHITESPACE_SIZE
          when 0x20 then column += 1
          else
            column += 1
            return -1 if break_on_non_space
          end
          cursor += 1
        end
        column
      end

      # parser_warn_indentation_mismatch: a warning when the current token
      # (an `end`, `else` and the like) is indented differently from the
      # token that opened it.
      def warn_indentation_mismatch(opening_newline_index, opening_token, if_after_else, allow_indent)
        return unless @warn_mismatched_indentation

        closing_newline_index = token_newline_index
        return if opening_newline_index == closing_newline_index

        opening_column = token_column(opening_newline_index, opening_token, !if_after_else)
        return if !if_after_else && opening_column == -1

        closing_token = current_token
        closing_column = token_column(closing_newline_index, closing_token, true)
        return if closing_column == -1 || opening_column == closing_column
        return if allow_indent && closing_column > opening_column

        warn(closing_token.start, closing_token.end, :indentation_mismatch, token_slice(closing_token),
             token_slice(opening_token), line_number(opening_newline_index, @start_line))
      end

      # parse_rescues: the rescue, else and ensure clauses and the end of
      # `parent_node`, a begin node. `opening` (or nil) is the token whose
      # indentation the clauses should match; `owner` is the context of the
      # body they belong to.
      def parse_rescues(opening_newline_index, opening, parent_node, owner, depth)
        # The owner's terminators do not apply here, but its scope does.
        context_push_scope_only(owner)
        current = nil

        while @current_type == :KEYWORD_RESCUE
          warn_indentation_mismatch(opening_newline_index, opening, false, false) if opening
          accepts_block_stack_push(true)
          lex

          rescue_keyword = previous_token
          exceptions = []
          operator = NOT_PROVIDED
          reference = nil
          then_keyword = NOT_PROVIDED
          statements = nil

          unless match?(:NEWLINE, :SEMICOLON, :KEYWORD_THEN)
            context_push(:rescue_header)

            if token_begins_expression?(@current_type) || @current_type == :USTAR
              loop do
                exceptions << parse_starred_expression(BINDING_POWER_DEFINED, 0, :rescue_expression, depth + 1)
                break unless accept(:COMMA)
              end
            end

            if accept(:EQUAL_GREATER)
              operator = previous_token
              reference = parse_expression(BINDING_POWER_INDEX, ACCEPTS_DO_BLOCK, :rescue_variable, depth + 1)
              reference = parse_target(reference, false, false)
            end

            @recovering = false if @recovering && context_terminator?(:rescue_header, @current_type)
            context_pop
          end

          if accept(:NEWLINE, :SEMICOLON)
            then_keyword = previous_token if accept(:KEYWORD_THEN)
          else
            expect(:KEYWORD_THEN, :rescue_term)
            then_keyword = previous_token
          end

          unless match?(:KEYWORD_ELSE, :KEYWORD_ENSURE, :KEYWORD_END)
            statements = parse_statements(:rescue, depth + 1)
            accept(:NEWLINE, :SEMICOLON)
          end

          accepts_block_stack_pop

          rescue_clause = rescue_node(rescue_keyword, exceptions, operator, reference, then_keyword, statements)

          if current.nil?
            begin_node_rescue_clause_set(parent_node, rescue_clause)
          else
            rescue_node_subsequent_set(current, rescue_clause)
          end

          current = rescue_clause
        end

        # Every rescue clause ends where the last one does.
        if current
          end_to_set = current.end_offset
          clause = parent_node.rescue_clause
          until clause.nil?
            clause.end_offset = end_to_set
            clause = clause.subsequent
          end
        end

        if @current_type == :KEYWORD_ELSE
          warn_indentation_mismatch(opening_newline_index, opening, false, false) if opening
          opening_newline_index = token_newline_index

          else_keyword = current_token
          opening = else_keyword

          lex

          else_statements = nil
          unless match?(:KEYWORD_END, :KEYWORD_ENSURE)
            accepts_block_stack_push(true)
            else_statements = parse_statements(:rescue_else, depth + 1)
            accepts_block_stack_pop

            accept(:NEWLINE, :SEMICOLON)
          end

          else_clause = else_node(else_keyword, else_statements, current_token)
          begin_node_else_clause_set(parent_node, else_clause)

          # An else with no rescue clause is an error.
          err_node(else_clause, :begin_lonely_else) if current.nil?
        end

        if @current_type == :KEYWORD_ENSURE
          warn_indentation_mismatch(opening_newline_index, opening, false, false) if opening
          ensure_keyword = current_token

          lex

          ensure_statements = nil
          unless @current_type == :KEYWORD_END
            accepts_block_stack_push(true)
            ensure_statements = parse_statements(:ensure, depth + 1)
            accepts_block_stack_pop

            accept(:NEWLINE, :SEMICOLON)
          end

          ensure_clause = ensure_node(ensure_keyword, ensure_statements, current_token)
          begin_node_ensure_clause_set(parent_node, ensure_clause)
        end

        if @current_type == :KEYWORD_END
          warn_indentation_mismatch(opening_newline_index, opening, false, false) if opening
          begin_node_end_keyword_set(parent_node, current_token)
        else
          begin_node_end_keyword_set(parent_node, Token.new(:KEYWORD_END, @previous_end, @previous_end))
        end

        context_pop
      end

      # parse_implicit_begin: rescue clauses on a body without `begin` (a
      # def, class, block, ...), from `start`.
      def parse_implicit_begin(opening_newline_index, opening, start, statements, owner, depth)
        node = begin_node(NOT_PROVIDED, statements)

        parse_rescues(opening_newline_index, opening, node, owner, depth + 1)
        node.start_offset = start
        # It ends at the current token, `end` or what stands for it.
        node.end_offset = @current_end

        node
      end

      # parse_body: the body of a class, module or def and its rescue
      # clauses, nil when it is empty.
      def parse_body(context, opening_newline_index, opening, depth)
        statements = nil

        unless match?(:KEYWORD_RESCUE, :KEYWORD_ENSURE, :KEYWORD_ELSE, :KEYWORD_END)
          accepts_block_stack_push(true)
          statements = parse_statements(context, depth)
          accepts_block_stack_pop
        end

        lonely_else = (context == :def || context == :module) && @current_type == :KEYWORD_ELSE
        if lonely_else || match?(:KEYWORD_RESCUE, :KEYWORD_ENSURE)
          return parse_implicit_begin(opening_newline_index, opening, opening.start, statements, context, depth)
        end

        warn_indentation_mismatch(opening_newline_index, opening, false, false)
        statements
      end

      # parse_block_parameters: a block's or lambda's parameters and its
      # block locals after `;`.
      def parse_block_parameters(allows_trailing_comma, opening, is_lambda_literal, accepts_blocks_in_defaults, depth)
        parameters = nil
        unless @current_type == :SEMICOLON
          context_push(is_lambda_literal ? :lambda_parameters : :block_parameters)
          parameters = parse_parameters(is_lambda_literal ? BINDING_POWER_DEFINED : BINDING_POWER_INDEX,
                                        false, allows_trailing_comma, false, accepts_blocks_in_defaults, true,
                                        is_lambda_literal ? :argument_no_forwarding_ellipses_lambda : :argument_no_forwarding_ellipses_block,
                                        depth + 1)
          context_pop
        end

        locals = []
        accept(:NEWLINE) if opening.provided?
        return block_parameters_node(parameters, opening, locals) unless opening.provided? && accept(:SEMICOLON)

        loop do
          if (id = FORMAL_ARGUMENT_ERRORS[@current_type])
            err_current(id)
            lex
          else
            expect(:IDENTIFIER, :block_param_local_variable)
          end

          name = previous_token
          repeated = parameter_name_check(name)
          local_add_token(name, 1)

          local = block_local_variable_node(name)
          flag_repeated_parameter(local) if repeated

          locals << local
          break unless accept(:COMMA)
        end

        block_parameters_node(parameters, opening, locals)
      end

      # outer_scope_using_numbered_parameters_p
      def outer_scope_using_numbered_parameters?
        scope = @current_scope.previous
        until scope.nil? || scope.closed?
          return true if scope.parameters.anybits?(Scope::NUMBERED_FOUND)

          scope = scope.previous
        end
        false
      end

      # parse_blocklike_parameters: a block's or lambda's parameters node,
      # its numbered parameters, or `it`.
      def parse_blocklike_parameters(parameters, opening, closing)
        implicit_parameters = @current_scope.implicit_parameters

        if parameters
          # Ordinary parameters with implicit ones are an error.
          case (node = implicit_parameters.first)
          when LocalVariableReadNode then err_node(node, :numbered_parameter_ordinary)
          when ItLocalVariableReadNode then err_node(node, :it_not_allowed_ordinary)
          end

          return parameters
        end

        return if implicit_parameters.empty?

        # Numbered parameters or `it`, but not both.
        numbered_parameter = 0
        it_parameter = false

        implicit_parameters.each do |node|
          case node
          when LocalVariableReadNode
            if it_parameter
              err_node(node, :numbered_parameter_it)
            elsif outer_scope_using_numbered_parameters?
              err_node(node, :numbered_parameter_outer_block)
            elsif @current_scope.parameters.anybits?(Scope::NUMBERED_INNER)
              err_node(node, :numbered_parameter_inner_block)
            else
              numbered_parameter = [numbered_parameter, @source.getbyte(node.start_offset + 1) - 0x30].max
            end
          when ItLocalVariableReadNode
            if numbered_parameter > 0
              err_node(node, :it_not_allowed_numbered)
            else
              it_parameter = true
            end
          end
        end

        if numbered_parameter > 0
          # The scopes around this one cannot use numbered parameters after this.
          scope = @current_scope.previous
          until scope.nil? || scope.closed?
            scope.parameters |= Scope::NUMBERED_INNER
            scope = scope.previous
          end

          return numbered_parameters_node(loc(opening.start, closing.end), numbered_parameter)
        end

        return it_parameters_node(opening, closing) if it_parameter

        nil
      end

      # parse_block: a `{ }` or `do end` block, after its opening token. The
      # lexer manages the block-accepting frame of a brace block; a `do`
      # block pushes its own over its parameters and body, and pops it
      # before its `end`, as parse.y's `do_body`.
      def parse_block(depth)
        opening = previous_token
        accept(:NEWLINE)

        do_block = opening.type != :BRACE_LEFT && opening.type != :BRACE_LEFT_ARGUMENT
        accepts_block_stack_push(true) if do_block
        scope_push(false)

        block_parameters = nil

        if accept(:PIPE)
          block_parameters_opening = previous_token
          if @current_type == :PIPE
            block_parameters = block_parameters_node(nil, block_parameters_opening, [])
            @command_start = true
            lex
          else
            block_parameters = parse_block_parameters(true, block_parameters_opening, false, true, depth + 1)
            accept(:NEWLINE)
            @command_start = true
            expect(:PIPE, :block_param_pipe_term)
          end

          block_parameters_node_closing_set(block_parameters, previous_token)
        end

        accept(:NEWLINE)
        statements = nil

        if do_block
          unless @current_type == :KEYWORD_END
            statements = parse_statements(:block_keywords, depth + 1) unless match?(:KEYWORD_RESCUE, :KEYWORD_ELSE, :KEYWORD_ENSURE)

            if match?(:KEYWORD_RESCUE, :KEYWORD_ENSURE)
              statements = parse_implicit_begin(0, nil, opening.start, statements, :block_keywords, depth + 1)
            end
          end

          # The token after the block lexes in the enclosing context.
          accepts_block_stack_pop
          expect_opening(:KEYWORD_END, :block_term_end, opening)
        else
          statements = parse_statements(:block_braces, depth + 1) unless @current_type == :BRACE_RIGHT

          expect_opening(:BRACE_RIGHT, :block_term_brace, opening)
        end

        locals = locals_order(scope_toplevel?)
        parameters = parse_blocklike_parameters(block_parameters, opening, previous_token)

        scope_pop
        block_node(locals, opening, parameters, statements, previous_token)
      end

      # parse_unexpected_command_block: a brace block after a command argument
      # inside parentheses or brackets (`foo(bar 1 { })`), which is an error.
      # Only a super keeps the block.
      def parse_unexpected_command_block(node, depth)
        block = parse_block(depth)
        err_node(block, :argument_unexpected_block)

        return unless node.is_a?(SuperNode) && node.block.nil?

        node.block = block
        node.end_offset = block.end_offset
      end

      # parse_range: a beginless range, after its operator.
      def parse_range(flags, depth)
        operator = previous_token
        right = parse_expression(BINDING_POWERS[operator.type].left, flags & ACCEPTS_DO_BLOCK,
                                 :expect_expression_after_operator, depth + 1)

        err_current(:unexpected_range_operator) if match?(:DOT_DOT, :DOT_DOT_DOT)

        range_node(nil, operator, right)
      end

      # Tokens that may start a call's arguments though they begin no
      # expression.
      ARGUMENTS_LIST_STARTS = %i[PARENTHESIS_LEFT KEYWORD_DO KEYWORD_DO_BLOCK USTAR USTAR_STAR UAMPERSAND].freeze

      # The opening delimiters whose frame the lexer has pushed when the
      # first command argument starts with one.
      ARGUMENT_DELIMITERS = %i[PARENTHESIS_LEFT PARENTHESIS_LEFT_GROUPING PARENTHESIS_LEFT_PARENTHESES BRACKET_LEFT
                               BRACKET_LEFT_ARRAY].freeze

      # parse_delimited_arguments_flags: the flags for arguments between
      # delimiters, where `foo bar do end` is an argument from 3.4 on (as an
      # index only up to 4.0).
      def parse_delimited_arguments_flags(flags, index)
        if @version >= Options::VERSION_CRUBY_3_4 && (!index || @version <= Options::VERSION_CRUBY_4_0)
          flags | ACCEPTS_DO_BLOCK
        else
          flags & ~ACCEPTS_DO_BLOCK
        end
      end

      # parse_paren_args: arguments between parentheses, after the opening one.
      def parse_paren_args(arguments, full_arguments, flags, depth)
        arguments.opening_loc = previous_token.location

        unless accept(:PARENTHESIS_RIGHT)
          parse_arguments(arguments, full_arguments, :PARENTHESIS_RIGHT, parse_delimited_arguments_flags(flags, false), depth + 1)

          err_previous(:expect_argument, token_human(@current_type)) if !full_arguments && @previous_type == :COMMA

          unless accept(:PARENTHESIS_RIGHT)
            err_current(:argument_term_paren, token_human(@current_type))
            @previous_start = @previous_end
            @previous_type = :MISSING
          end
        end

        arguments.closing_loc = previous_token.location
      end

      # parse_command_args: arguments without parentheses; returns the
      # reduction of a sole argument.
      def parse_command_args(arguments, full_arguments, flags, depth)
        # The command arguments' frame accepts no block, so that a `do`
        # after them binds to this command. As parse.y's `command_args`, it
        # goes under the frame that the lexer pushed for a delimiter that
        # starts the first argument.
        lookahead_delimiter = match?(*ARGUMENT_DELIMITERS)
        accepts_block_stack_pop if lookahead_delimiter
        accepts_block_stack_push(false)
        accepts_block_stack_push(true) if lookahead_delimiter

        argument_kind = parse_arguments(arguments, full_arguments, :EOF, flags, depth + 1)

        # A trailing comma, unless a semicolon follows.
        if @previous_type == :COMMA && @current_type != :SEMICOLON
          err_previous(:expect_argument, token_human(@current_type))
        end

        # The same for the frame of a brace block after the arguments.
        lookahead_brace = match?(:BRACE_LEFT, :BRACE_LEFT_ARGUMENT)
        accepts_block_stack_pop if lookahead_brace
        accepts_block_stack_pop
        accepts_block_stack_push(true) if lookahead_brace

        argument_kind
      end

      # parse_arguments_list: a call's arguments, with or without parentheses,
      # and its block; whether any were found. `kind` is what they belong to:
      # :method, :super or :yield, whose arguments take neither a block nor a
      # trailing comma. `arguments.kind` is the reduction of the call.
      def parse_arguments_list(arguments, kind, flags, depth)
        full_arguments = kind != :yield
        return false unless token_begins_expression?(@current_type) || match?(*ARGUMENTS_LIST_STARTS)

        found = false

        if accept(:PARENTHESIS_LEFT)
          found = true
          parse_paren_args(arguments, full_arguments, flags, depth)
        elsif flags.anybits?(ACCEPTS_COMMAND_CALL) && token_begins_argument?(@current_type) && @current_type != :BRACE_LEFT
          found = true
          argument_kind = parse_command_args(arguments, full_arguments, 0, depth)
          arguments.kind = :command if !arguments.list.empty? || (full_arguments && arguments.block)

          # A `do` block after an argument that is a command with a brace
          # block (`foo bar { } do end`).
          if argument_kind == :brace_command && @current_type == :KEYWORD_DO_BLOCK
            accepts = accepts_block_stack?
            flags &= ~ACCEPTS_DO_BLOCK if accepts
            arguments.kind = :brace_command if accepts || kind != :method
          end
        end

        found = true if full_arguments && parse_arguments_list_block(arguments, kind, flags, depth)
        found
      end

      # The block of parse_arguments_list; whether there is one.
      def parse_arguments_list_block(arguments, kind, flags, depth)
        block = nil
        has_command = arguments.kind != :default

        if kind == :method && has_command && accept(:BRACE_LEFT_ARGUMENT)
          arguments.kind = :brace_command
          block = parse_block(depth + 1)
        elsif accept(:BRACE_LEFT)
          block = parse_block(depth + 1)
          arguments.kind = has_command ? error_recovery_block_call_kind : :default
          arguments_validate_block(arguments, block)
        elsif !has_command && accept(:KEYWORD_DO)
          block = parse_block(depth + 1)
        elsif has_command && flags.anybits?(ACCEPTS_DO_BLOCK) && accept(:KEYWORD_DO_BLOCK)
          arguments.kind = :block_call
          block = parse_block(depth + 1)
        end
        return false if block.nil?

        if arguments.block || arguments.has_forwarding
          err_node(block, :argument_block_multi)
          parse_arguments_append(arguments, arguments.block) if arguments.block
        end
        arguments.block = block
        true
      end

      # The contexts a return may be in (:valid), may not be in (:invalid), or
      # that make it one in a singleton class body; it sees through the rest.
      RETURN_CONTEXTS = {
        sclass: :sclass, class: :invalid, module: :invalid,
        block_braces: :valid, block_keywords: :valid, block_parameters: :valid, def_params: :valid, def: :valid,
        lambda_braces: :valid, lambda_do_end: :valid, lambda_parameters: :valid
      }

      # ensure_valid_return: an error for a return in a class or module body,
      # or from 3.4 in a singleton class body outside a method.
      def ensure_valid_return(node)
        (@contexts.size - 1).downto(0) do |index|
          case RETURN_CONTEXTS[@contexts[index]]
          when :valid then return
          when :invalid
            err_node(node, :return_invalid)
            return
          when :sclass
            err_node(node, :return_invalid) if @version >= Options::VERSION_CRUBY_3_4 && !context_def?(index - 1)
            return
          end
        end
      end

      # The contexts a block exit may be in (:valid) or may not be in unless
      # a while or until modifier follows (:invalid); it sees through the
      # rest. END's body (:postexe) takes one only before 4.1 (#20409).
      BLOCK_EXIT_CONTEXTS = {
        block_braces: :valid, block_keywords: :valid, block_parameters: :valid, defined: :valid, for: :valid,
        for_index: :valid, lambda_braces: :valid, lambda_do_end: :valid, lambda_parameters: :valid,
        loop_predicate: :valid, until: :valid, while: :valid, postexe: :postexe,
        def: :invalid, def_params: :invalid, main: :invalid, preexe: :invalid, sclass: :invalid
      }

      # ensure_valid_jump: a break, next or redo outside a block may still be
      # valid inside a while or until modifier, so it waits in the block
      # exits.
      def ensure_valid_jump(node)
        @contexts.reverse_each do |context|
          type = BLOCK_EXIT_CONTEXTS[context]
          next if type.nil?
          return if type == :valid || (type == :postexe && @version < Options::VERSION_CRUBY_4_1)

          @current_block_exits << node unless @contexts.include?(:defined)
          return
        end
      end

      # push_block_exits: a new list of block exits; returns the one before.
      def push_block_exits(current_block_exits = [])
        previous_block_exits = @current_block_exits
        @current_block_exits = current_block_exits
        previous_block_exits
      end

      # flush_block_exits: an error for each block exit left.
      def flush_block_exits(previous_block_exits)
        @current_block_exits.each do |block_exit|
          type = case block_exit
                 when BreakNode then "break"
                 when NextNode then "next"
                 when RedoNode then "redo"
                 end
          err_node(block_exit, :invalid_block_exit, type)
        end

        @current_block_exits = previous_block_exits
      end

      # pop_block_exits: the block exits left move to the list around.
      def pop_block_exits(previous_block_exits)
        previous_block_exits.concat(@current_block_exits)
        @current_block_exits = previous_block_exits
      end

      # parse_predicate: an if's or unless's predicate and what closes it;
      # returns the predicate and the `then` keyword (or NOT_PROVIDED).
      def parse_predicate(binding_power, context, then_keyword, depth)
        context_push(:predicate)
        error_id = context == :if ? :conditional_if_predicate : :conditional_unless_predicate
        predicate = parse_value_expression(binding_power, ACCEPTS_COMMAND_CALL | ACCEPTS_DO_BLOCK, error_id, depth + 1)

        predicate_closed = accept(:NEWLINE, :SEMICOLON)

        if accept(:KEYWORD_THEN)
          predicate_closed = true
          then_keyword = previous_token
        end

        err_current(:conditional_predicate_term) unless predicate_closed

        context_pop
        [predicate, then_keyword]
      end

      # parse_conditional: an if (with its elsif and else clauses) or an
      # unless, after its keyword.
      def parse_conditional(context, opening_newline_index, if_after_else, depth)
        previous_block_exits = push_block_exits([])

        keyword = previous_token
        predicate, then_keyword = parse_predicate(BINDING_POWER_COMPOSITION, context, NOT_PROVIDED, depth + 1)
        statements = nil

        unless match?(:KEYWORD_ELSIF, :KEYWORD_ELSE, :KEYWORD_END)
          statements = parse_statements(context, depth + 1)
          accept(:NEWLINE, :SEMICOLON)
        end

        parent =
          if context == :if
            if_node(keyword, predicate, then_keyword, statements, nil, NOT_PROVIDED)
          else
            unless_node(keyword, predicate, then_keyword, statements)
          end

        current = parent

        if context == :if
          while @current_type == :KEYWORD_ELSIF
            warn_token_content(current_token, :keyword_eol) if end_of_line?

            warn_indentation_mismatch(opening_newline_index, keyword, false, false)
            elsif_keyword = current_token
            lex

            elsif_predicate, then_keyword = parse_predicate(BINDING_POWER_COMPOSITION, :elsif, then_keyword, depth + 1)

            elsif_statements = parse_statements(:elsif, depth + 1)
            accept(:NEWLINE, :SEMICOLON)

            elsif_node = if_node(elsif_keyword, elsif_predicate, then_keyword, elsif_statements, nil, NOT_PROVIDED)
            current.subsequent = elsif_node
            current = elsif_node
          end
        end

        if @current_type == :KEYWORD_ELSE
          warn_indentation_mismatch(opening_newline_index, keyword, false, false)
          opening_newline_index = token_newline_index

          lex
          else_keyword = previous_token

          else_statements = parse_statements(:else, depth + 1)

          accept(:NEWLINE, :SEMICOLON)
          warn_indentation_mismatch(opening_newline_index, else_keyword, false, false)
          expect_opening(:KEYWORD_END, :conditional_term_else, keyword)

          else_clause = else_node(else_keyword, else_statements, previous_token)

          if context == :if
            current.subsequent = else_clause
          else
            parent.else_clause = else_clause
          end
        else
          warn_indentation_mismatch(opening_newline_index, keyword, if_after_else, false)
          expect_opening(:KEYWORD_END, :conditional_term, keyword)
        end

        # Every node in the chain ends at the end keyword.
        if context == :if
          node = parent
          loop do
            case node
            when IfNode
              end_keyword_loc_set(node, previous_token)
              node = node.subsequent
              break if node.nil?
            when ElseNode
              end_keyword_loc_set(node, previous_token)
              break
            else
              break
            end
          end
        else
          end_keyword_loc_set(parent, previous_token)
        end

        pop_block_exits(previous_block_exits)

        parent
      end
    end
  end
end
