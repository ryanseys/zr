# frozen_string_literal: true
# shareable_constant_value: literal

using Prism::Ruby::Mutation

module Prism
  module Ruby
    class Parser
      # PM_CASE_KEYWORD
      CASE_KEYWORD = %i[
        KEYWORD___ENCODING__ KEYWORD___FILE__ KEYWORD___LINE__ KEYWORD_ALIAS KEYWORD_AND KEYWORD_BEGIN
        KEYWORD_BEGIN_UPCASE KEYWORD_BREAK KEYWORD_CASE KEYWORD_CLASS KEYWORD_DEF KEYWORD_DEFINED KEYWORD_DO
        KEYWORD_DO_BLOCK KEYWORD_DO_LAMBDA KEYWORD_DO_LOOP KEYWORD_ELSE KEYWORD_ELSIF KEYWORD_END KEYWORD_END_UPCASE KEYWORD_ENSURE KEYWORD_FALSE
        KEYWORD_FOR KEYWORD_IF KEYWORD_IN KEYWORD_MODULE KEYWORD_NEXT KEYWORD_NIL KEYWORD_NOT KEYWORD_OR
        KEYWORD_REDO KEYWORD_RESCUE KEYWORD_RETRY KEYWORD_RETURN KEYWORD_SELF KEYWORD_SUPER KEYWORD_THEN
        KEYWORD_TRUE KEYWORD_UNDEF KEYWORD_UNLESS KEYWORD_UNTIL KEYWORD_WHEN KEYWORD_WHILE KEYWORD_YIELD
      ]

      # PM_CASE_OPERATOR
      CASE_OPERATOR = %i[
        AMPERSAND BACKTICK BANG_EQUAL BANG_TILDE BANG BRACKET_LEFT_RIGHT_EQUAL BRACKET_LEFT_RIGHT CARET
        EQUAL_EQUAL_EQUAL EQUAL_EQUAL EQUAL_TILDE GREATER_EQUAL GREATER_GREATER GREATER LESS_EQUAL_GREATER
        LESS_EQUAL LESS_LESS LESS MINUS PERCENT PIPE PLUS SLASH STAR_STAR STAR TILDE UAMPERSAND UMINUS
        UMINUS_NUM UPLUS USTAR USTAR_STAR
      ]

      # PM_CASE_PRIMITIVE
      CASE_PRIMITIVE = %i[
        INTEGER INTEGER_IMAGINARY INTEGER_RATIONAL INTEGER_RATIONAL_IMAGINARY FLOAT FLOAT_IMAGINARY
        FLOAT_RATIONAL FLOAT_RATIONAL_IMAGINARY SYMBOL_BEGIN REGEXP_BEGIN XSTRING_BEGIN PERCENT_LOWER_X
        PERCENT_LOWER_I PERCENT_LOWER_W PERCENT_UPPER_I PERCENT_UPPER_W STRING_BEGIN KEYWORD_NIL KEYWORD_SELF
        KEYWORD_TRUE KEYWORD_FALSE KEYWORD___FILE__ KEYWORD___LINE__ KEYWORD___ENCODING__ MINUS_GREATER
        HEREDOC_START UMINUS_NUM CHARACTER_LITERAL
      ]

      # PM_CASE_PARAMETER
      CASE_PARAMETER = %i[
        UAMPERSAND AMPERSAND UDOT_DOT_DOT IDENTIFIER LABEL USTAR STAR STAR_STAR USTAR_STAR CONSTANT
        INSTANCE_VARIABLE GLOBAL_VARIABLE CLASS_VARIABLE
      ]

      # The tokens a symbol or alias may name without quotes.
      SYMBOL_NAMES = (%i[
        IDENTIFIER CONSTANT INSTANCE_VARIABLE METHOD_NAME CLASS_VARIABLE GLOBAL_VARIABLE NUMBERED_REFERENCE
        BACK_REFERENCE
      ] + CASE_KEYWORD).freeze

      private

      # parse_unescaped_encoding: the encoding flag a string's escapes force.
      def parse_unescaped_encoding(explicit = @explicit_encoding)
        return 0 if explicit.nil?
        return StringFlags::FORCED_UTF8_ENCODING if explicit == Encodings::UTF_8
        return StringFlags::FORCED_BINARY_ENCODING if @encoding == Encodings::US_ASCII

        0
      end

      # parse_string_part: string content, `#{...}` or `#@var`; nil (with an
      # error) for anything else.
      def parse_string_part(depth)
        case @current_type
        when :STRING_CONTENT
          node = string_node_current_string(NOT_PROVIDED, current_token, NOT_PROVIDED)
          node.flag_set(parse_unescaped_encoding)

          lex
          node
        when :EMBEXPR_BEGIN
          # Ruby does not see an encoding across an interpolation.
          @explicit_encoding = nil

          state = @lex_state
          brace_nesting = @brace_nesting

          @brace_nesting = 0
          @lex_state = STATE_BEG
          lex

          opening = previous_token
          statements = nil

          unless match?(:EMBEXPR_END, :HEREDOC_END, :EOF)
            statements = parse_statements(:embexpr, depth + 1)
          end

          @brace_nesting = brace_nesting
          @lex_state = state

          expect(:EMBEXPR_END, :embexpr_end)
          closing = previous_token

          # A single statement emits no line event.
          statements.body[0].flag_unset(NodeFlags::NEWLINE) if statements && statements.body.size == 1

          embedded_statements_node(opening, statements, closing)
        when :EMBVAR
          @explicit_encoding = nil

          @lex_state = STATE_BEG
          lex

          operator = previous_token
          variable =
            case @current_type
            when :BACK_REFERENCE
              lex
              back_reference_read_node(previous_token)
            when :NUMBERED_REFERENCE
              lex
              numbered_reference_read_node(previous_token)
            when :GLOBAL_VARIABLE
              lex
              global_variable_read_node(previous_token)
            when :INSTANCE_VARIABLE
              lex
              instance_variable_read_node(previous_token)
            when :CLASS_VARIABLE
              lex
              class_variable_read_node(previous_token)
            else
              expect(:IDENTIFIER, :embvar_invalid)
              error_recovery_node(@previous_end, @previous_end)
            end

          embedded_variable_node(operator, variable)
        else
          parse_discard_token(depth)
          err_previous(:cannot_parse_string_part)
          nil
        end
      end

      # parse_operator_symbol_name: `~@` and `!@` name `~` and `!`.
      def operator_symbol_name_end(name)
        if (name.type == :TILDE || name.type == :BANG) && @source.getbyte(name.end - 1) == 0x40
          name.end - 1
        else
          name.end
        end
      end

      # parse_operator_symbol
      def parse_operator_symbol(opening, next_state)
        symbol = symbol_node(opening, current_token, NOT_PROVIDED)
        finish = operator_symbol_name_end(current_token)

        @lex_state = next_state if next_state != STATE_NONE
        lex

        symbol.unescaped = shared_string(@previous_start, finish)
        symbol.flag_set(SymbolFlags::FORCED_US_ASCII_ENCODING)
        symbol
      end

      # parse_symbol: a symbol or interpolated symbol, from its opening.
      def parse_symbol(next_state, depth)
        lex_mode = @lex_mode
        lex
        opening = previous_token

        unless lex_mode.mode == :string
          @lex_state = next_state == STATE_NONE ? STATE_END : next_state

          case @current_type
          when *CASE_OPERATOR
            return parse_operator_symbol(opening, STATE_NONE)
          when *SYMBOL_NAMES
            lex
          else
            expect(:IDENTIFIER, :METHOD_NAME, :symbol_invalid)
          end

          return parse_named_symbol(opening)
        end

        return parse_interpolated_symbol(opening, next_state, depth) if lex_mode.interpolation

        if @current_type == :STRING_CONTENT
          content = current_token
          unescaped = @current_string
          lex

          # Heredoc content inside the symbol splits it in two: `<<A; :'a` then
          # `b'` after the heredoc's body.
          if @current_type == :STRING_CONTENT
            parts = [string_node_unescaped(NOT_PROVIDED, content, NOT_PROVIDED, unescaped),
                     string_node_unescaped(NOT_PROVIDED, current_token, NOT_PROVIDED, @current_string)]

            @lex_state = next_state if next_state != STATE_NONE

            lex
            expect(:STRING_END, :symbol_term_dynamic)

            return interpolated_symbol_node(opening, opening, parts, previous_token)
          end
        else
          content = Token.new(:STRING_CONTENT, @previous_end, @previous_end)
          unescaped = shared_string(content.start, content.end)
        end

        @lex_state = next_state if next_state != STATE_NONE

        closing = NOT_PROVIDED
        if @current_type == :EOF
          err_token(opening, :symbol_term_dynamic)
        else
          expect(:STRING_END, :symbol_term_dynamic)
          closing = previous_token
        end

        flags = symbol_encoding(content, unescaped, false, @explicit_encoding)
        symbol_node_unescaped(opening, content, closing, unescaped, flags)
      end

      # The part of parse_symbol for `:"..."` and `%s`'s interpolating kin,
      # after the opening.
      def parse_interpolated_symbol(opening, next_state, depth)
        # :""
        if @current_type == :STRING_END
          @lex_state = next_state if next_state != STATE_NONE
          lex

          # Its content is empty, at the closing quote.
          return symbol_node(opening, Token.new(:STRING_CONTENT, @previous_start, @previous_start), previous_token)
        end

        part = parse_string_part(depth + 1)

        # :"abc" is a plain symbol.
        if part.is_a?(StringNode) && match?(:STRING_END, :EOF)
          @lex_state = next_state if next_state != STATE_NONE
          expect(:STRING_END, :symbol_term_interpolated)

          return string_node_to_symbol_node(part, opening, previous_token)
        end

        parts = StringParts.new
        string_parts_append(parts, part) if part

        until match?(:STRING_END, :EOF)
          part = parse_string_part(depth + 1)
          string_parts_append(parts, part) if part
        end

        @lex_state = next_state if next_state != STATE_NONE
        if @current_type == :EOF
          err_token(opening, :symbol_term_interpolated)
          return string_parts_to_symbol(opening, parts, NOT_PROVIDED)
        end

        expect(:STRING_END, :symbol_term_interpolated)
        string_parts_to_symbol(opening, parts, previous_token)
      end

      # The previous token, a name, as a symbol after `opening`.
      def parse_named_symbol(opening)
        symbol = symbol_node(opening, previous_token, NOT_PROVIDED)
        symbol.unescaped = shared_string(@previous_start, @previous_end)
        symbol.flag_set(symbol_encoding(previous_token, symbol.unescaped, false, @explicit_encoding))
        symbol
      end

      # parse_undef_argument
      def parse_undef_argument(depth)
        case @current_type
        when *CASE_OPERATOR
          parse_operator_symbol(NOT_PROVIDED, STATE_NONE)
        when *CASE_KEYWORD, :CONSTANT, :IDENTIFIER, :METHOD_NAME
          lex
          parse_named_symbol(NOT_PROVIDED)
        when :SYMBOL_BEGIN
          parse_symbol(STATE_NONE, depth + 1)
        else
          err_current(:undef_argument)
          error_recovery_node(@previous_end, @previous_end)
        end
      end

      # parse_alias_argument: after the first name, the state lexes the
      # second as a method name.
      def parse_alias_argument(first, depth)
        case @current_type
        when *CASE_OPERATOR
          parse_operator_symbol(NOT_PROVIDED, first ? STATE_FNAME | STATE_FITEM : STATE_NONE)
        when *CASE_KEYWORD, :CONSTANT, :IDENTIFIER, :METHOD_NAME
          @lex_state = STATE_FNAME | STATE_FITEM if first
          lex
          parse_named_symbol(NOT_PROVIDED)
        when :SYMBOL_BEGIN
          parse_symbol(first ? STATE_FNAME | STATE_FITEM : STATE_NONE, depth + 1)
        when :BACK_REFERENCE
          lex
          back_reference_read_node(previous_token)
        when :NUMBERED_REFERENCE
          lex
          numbered_reference_read_node(previous_token)
        when :GLOBAL_VARIABLE
          lex
          global_variable_read_node(previous_token)
        else
          err_current(:alias_argument)
          error_recovery_node(@previous_end, @previous_end)
        end
      end

      # The names in pm_numbered_parameter_names.
      NUMBERED_PARAMETER_NAMES = (1..9).map { |number| "_#{number}".b.freeze }.freeze

      # parse_variable: the identifier `name` as a local variable read, a
      # numbered parameter, or `it`; nil when it is none of them.
      def parse_variable(name = previous_token)
        name_id = constant_id_location(name.start, name.end)
        numbered = numbered_parameter?(name.start, name.end)

        if !numbered && (depth = local_depth_constant_id(name_id)) != -1
          return local_variable_read_node_constant_id(name, name_id, depth, false)
        end

        scope = @current_scope
        return if scope.closed? || scope.parameters.anybits?(Scope::IMPLICIT_DISALLOWED)

        if numbered
          # _2 implies _1.
          maximum = @source.getbyte(name.start + 1) - 0x30
          (1..maximum).each { |number| local_add_constant(NUMBERED_PARAMETER_NAMES[number - 1]) }

          scope.parameters |= Scope::NUMBERED_FOUND unless @current_type == :EQUAL

          node = local_variable_read_node_constant_id(name, name_id, 0, false)
          scope.implicit_parameters << node
          node
        elsif @version >= Options::VERSION_CRUBY_3_4 && token_it?(name.start, name.end)
          node = it_local_variable_read_node(name)
          scope.implicit_parameters << node
          node
        end
      end

      # parse_variable_call: the previous identifier as a local variable read
      # or a method call.
      def parse_variable_call
        flags = 0
        last = @source.getbyte(@previous_end - 1)

        if @current_type != :PARENTHESIS_LEFT && last != 0x21 && last != 0x3F
          node = parse_variable
          return node if node

          flags |= CallNodeFlags::VARIABLE_CALL
        end

        node = call_node_variable_call(previous_token)
        node.flag_set(flags)
        node
      end

      # parse_method_definition_name: the name after `def`, or a missing token
      # with an error.
      def parse_method_definition_name
        case @current_type
        when *CASE_KEYWORD, :CONSTANT, :METHOD_NAME
          lex
          previous_token
        when :IDENTIFIER
          refute_numbered_parameter_at(@current_start, @current_end)
          lex
          previous_token
        when *CASE_OPERATOR
          @lex_state = STATE_ENDFN
          lex
          previous_token
        else
          err_current(:def_name, token_human(@current_type))
          Token.new(:MISSING, @previous_end, @previous_end)
        end
      end

      # parse_heredoc_dedent_string: the string without up to
      # `common_whitespace` columns of indentation. It is always a copy, as
      # pm_string_ensure_owned makes it.
      def parse_heredoc_dedent_string(string, common_whitespace)
        cursor = 0
        trimmed_whitespace = 0

        while trimmed_whitespace < common_whitespace && ((byte = string.getbyte(cursor)) == 0x20 || byte == 0x09)
          if byte == 0x09
            trimmed_whitespace = (trimmed_whitespace / TAB_WHITESPACE_SIZE + 1) * TAB_WHITESPACE_SIZE
            break if trimmed_whitespace > common_whitespace
          else
            trimmed_whitespace += 1
          end
          cursor += 1
        end

        owned_string(string.byteslice(cursor..))
      end

      # pm_string_parts_t: the parts of a string, and the encoding of what is
      # not ASCII in the literals since the last interpolation.
      class StringParts
        attr_reader :list
        attr_accessor :encoding, :invalid_encoding, :dedent

        def initialize(encoding = nil)
          @list = []
          @encoding = encoding
          @invalid_encoding = false
          @dedent = false
        end
      end

      # Marks a value whose encoding is only known when it runs.
      UNKNOWN_ENCODING = :unknown

      # pm_string_concat_literal_encoding: the encoding of what is not ASCII in
      # a string literal, nil when it is all ASCII, or UNKNOWN_ENCODING.
      def string_concat_literal_encoding(value)
        case value
        when StringNode
          value.unescaped.ascii_only? ? nil : string_node_encoding(value, @encoding)
        when InterpolatedStringNode
          if value.flag?(STRING_CONCAT_ENCODING_ASCII_ONLY) then nil
          elsif value.flag?(STRING_CONCAT_ENCODING_SOURCE) then @encoding
          elsif value.flag?(STRING_CONCAT_ENCODING_UTF8) then Encodings::UTF_8
          elsif value.flag?(STRING_CONCAT_ENCODING_BINARY) then Encodings::ASCII_8BIT
          else UNKNOWN_ENCODING
          end
        else
          UNKNOWN_ENCODING
        end
      end

      # pm_string_concat_encoding: joins `part` to the encoding `left`.
      # Returns whether the part was :neutral, :significant or :invalid, and
      # the new encoding.
      def string_concat_encoding(part, left)
        value = part.is_a?(EmbeddedStatementsNode) ? statements_node_single_expression_unwrap(part.statements) : part

        right = string_concat_literal_encoding(value)
        return [:significant, nil] if right == UNKNOWN_ENCODING
        return [:neutral, left] if right.nil?

        joined = Encodings.concat(left, right)
        return [:significant, joined] if joined

        err_node(part, :string_concatenation_encoding, left.name, right.name)
        [:invalid, nil]
      end

      # heredoc_dedent_discard_string_node: a part that dedenting left empty
      # goes, unless it is a line continuation.
      def heredoc_dedent_discard_string_node?(node)
        node.unescaped.empty? && !location_slice(node.content_loc).include?("\\")
      end

      # parse_heredoc_dedent: the indentation of a <<~ heredoc's lines, which
      # are the string parts at the start or after another string part.
      # Returns whether the parts' encodings go together, and the encoding.
      def parse_heredoc_dedent(nodes, common_whitespace, encoding)
        valid_encoding = true
        dedent_next = true

        nodes.select! do |node|
          if @encoding_changed && valid_encoding
            result, encoding = string_concat_encoding(node, encoding)
            valid_encoding = result != :invalid
          end

          unless node.is_a?(StringNode)
            dedent_next = false
            next true
          end

          node.unescaped = parse_heredoc_dedent_string(node.unescaped, common_whitespace) if dedent_next
          dedent_next = true
          !heredoc_dedent_discard_string_node?(node)
        end

        [valid_encoding, encoding]
      end

      # pm_string_parts_append_operand: appends a part whose first and last
      # significant literals are given (nil for an unknown encoding).
      def string_parts_append_operand(parts, part, first, last)
        result = :neutral

        if @encoding_changed
          result, parts.encoding = string_concat_encoding(first, parts.encoding) if first

          if result == :invalid
            parts.invalid_encoding = true
          elsif first.nil? || !first.equal?(last)
            parts.encoding = nil
            _, parts.encoding = string_concat_encoding(last, nil) if last
          end
        end

        parts.list << part
        result
      end

      # pm_string_parts_append
      def string_parts_append(parts, part) = string_parts_append_operand(parts, part, part, part)

      # pm_interpolated_string_node_static_flags_clear
      def interpolated_string_node_static_flags_clear(node)
        node.flag_unset(NodeFlags::STATIC_LITERAL | INTERPOLATED_STRING_FLAGS_STATIC_VALUE |
                        InterpolatedStringNodeFlags::FROZEN | InterpolatedStringNodeFlags::MUTABLE)
      end

      # pm_string_parts_to_string
      def string_parts_to_string(opening, parts, closing)
        node = interpolated_string_node(opening, parts.list, closing, parts.dedent)
        interpolated_string_node_static_flags_clear(node) if parts.invalid_encoding
        node
      end

      # pm_string_parts_to_symbol
      def string_parts_to_symbol(opening, parts, closing)
        error_token = closing.provided? ? opening : nil
        error_token = previous_token unless opening.provided?

        node = interpolated_symbol_node(opening, error_token, parts.list, closing)
        node.flag_unset(NodeFlags::STATIC_LITERAL) if parts.invalid_encoding
        node
      end

      # parse_strings: string literals, joined when adjacent (`"a" 'b'`), or
      # a symbol from a label (`"a":`). `current` is a string before them, or
      # nil, and `current_encoding` what is known of its encoding.
      def parse_strings(current, current_encoding, accepts_label, depth)
        container = StringParts.new(current_encoding)
        current_tail = current
        plain_literals = true

        while @current_type == :STRING_BEGIN
          node, first_part, last_part = parse_string_literal(accepts_label, depth)

          if current.nil?
            # A symbol cannot be joined to anything.
            return node if node.is_a?(SymbolNode) || node.is_a?(InterpolatedSymbolNode)

            current = node
            current_tail = last_part
            next
          end

          unless node.is_a?(StringNode)
            plain_literals = false
            unless node.is_a?(InterpolatedStringNode)
              err_node(node, :string_concatenation)
              first_part = nil
              last_part = nil
            end
          end

          if container.list.empty?
            unless current.is_a?(StringNode)
              plain_literals = false
              err_node(current, :string_concatenation) unless current.is_a?(InterpolatedStringNode)
            end

            if @encoding_changed && container.encoding.nil? && current_tail
              _, container.encoding = string_concat_encoding(current_tail, nil)
            end

            container.list << current
          end

          string_parts_append_operand(container, node, first_part, last_part)
        end

        return current if container.list.empty?

        node = string_parts_to_string(NOT_PROVIDED, container, NOT_PROVIDED)
        node.flag_set(string_concat_encoding_flag(container.encoding)) if @encoding_changed && plain_literals
        node
      end

      # What a string joined from plain ones keeps of their encoding.
      def string_concat_encoding_flag(encoding)
        if encoding.nil? then STRING_CONCAT_ENCODING_ASCII_ONLY
        elsif encoding == Encodings::UTF_8 then STRING_CONCAT_ENCODING_UTF8
        elsif encoding == Encodings::ASCII_8BIT then STRING_CONCAT_ENCODING_BINARY
        else STRING_CONCAT_ENCODING_SOURCE
        end
      end

      # The body of parse_strings' loop: one literal, and its first and last
      # parts whose encodings matter (the literal itself without parts).
      def parse_string_literal(accepts_label, depth)
        lex_mode = @lex_mode
        label_allowed = lex_mode.label_allowed && accepts_label

        opening = current_token
        lex

        # The content's encoding, before the next token lexes another.
        explicit = @explicit_encoding

        if match?(:STRING_END, :EOF)
          expect(:STRING_END, :string_literal_eof)

          # An empty string.
          content = Token.new(:STRING_CONTENT, @previous_start, @previous_start)
          node = string_node(opening, content, previous_token)
          node.unescaped = shared_string(content.start, content.end)
        elsif accept(:LABEL_END)
          # "": has no content token, and C gives its content the location
          # at offset 0, of no length.
          node = symbol_node(opening, Token.new(:STRING_CONTENT, 0, 0), previous_token)
          node.unescaped = shared_string(@previous_start, @previous_start)

          err_node(node, :unexpected_label) unless label_allowed
        elsif !lex_mode.interpolation
          node = parse_plain_string_literal(opening, label_allowed, explicit)
        elsif @current_type == :STRING_CONTENT
          content = current_token
          unescaped = @current_string
          joined_at_eof = lex_mode.joined_at_eof
          lex

          if match?(:STRING_END, :EOF)
            node = string_node_unescaped(opening, content, current_token, unescaped)
            node.flag_set(parse_unescaped_encoding(explicit))
            string_literal_eof_error(opening, joined_at_eof) unless accept(:STRING_END)
          elsif accept(:LABEL_END)
            flags = symbol_encoding(content, unescaped, true, explicit)
            node = symbol_node_unescaped(opening, content, previous_token, unescaped, flags)
            err_node(node, :unexpected_label) unless label_allowed
          else
            # Interpolation.
            part = string_node_unescaped(NOT_PROVIDED, previous_token, NOT_PROVIDED, unescaped)
            part.flag_set(parse_unescaped_encoding(explicit))
            return parse_string_literal_parts(opening, part, label_allowed, depth)
          end
        else
          # Interpolation from the start.
          return parse_string_literal_parts(opening, nil, label_allowed, depth)
        end

        [node, node, node]
      end

      # An unterminated string of only content: the error is at the end of
      # its last line, unless a line continuation ended it.
      def string_literal_eof_error(opening, joined_at_eof)
        if joined_at_eof
          err_token(opening, :string_interpolated_term)
        else
          location = @previous_end
          location -= 1 if location > 0 && @source.getbyte(location - 1) == 0x0A
          err(location, location, :string_literal_eof)
        end

        @previous_start = @previous_end
        @previous_type = :MISSING
      end

      # A string without interpolation, after its opening.
      def parse_plain_string_literal(opening, label_allowed, explicit)
        if @current_type == :EOF
          unescaped = "".b
          content = Token.new(:STRING_CONTENT, 0, 0)
        else
          unescaped = @current_string
          expect(:STRING_CONTENT, :expect_string_content)
          content = previous_token
        end

        if @current_type == :STRING_CONTENT
          # Heredoc content in the middle: `<<-END+'b` ... `c'`.
          parts = [string_node_unescaped(NOT_PROVIDED, content, NOT_PROVIDED, unescaped)]

          loop do
            parts << string_node_current_string(NOT_PROVIDED, current_token, NOT_PROVIDED)
            lex
            break unless @current_type == :STRING_CONTENT
          end

          if accept(:LABEL_END)
            node = interpolated_symbol_node(opening, opening, parts, previous_token)
            err_node(node, :unexpected_label) unless label_allowed
            node
          else
            expect(:STRING_END, :string_literal_eof)
            interpolated_string_node(opening, parts, previous_token)
          end
        elsif accept(:LABEL_END)
          flags = symbol_encoding(content, unescaped, true, explicit)
          node = symbol_node_unescaped(opening, content, previous_token, unescaped, flags)
          err_node(node, :unexpected_label) unless label_allowed
          node
        elsif @current_type == :EOF
          err_token(opening, :string_literal_eof)
          string_node_unescaped(opening, content, current_token, unescaped)
        elsif accept(:STRING_END)
          string_node_unescaped(opening, content, previous_token, unescaped)
        else
          err_previous(:string_literal_term, token_human(@previous_type))
          @previous_start = @previous_end
          @previous_type = :MISSING
          string_node_unescaped(opening, content, previous_token, unescaped)
        end
      end

      # The rest of a string with interpolation, or a symbol from a label.
      def parse_string_literal_parts(opening, first_part, label_allowed, depth)
        parts = StringParts.new

        first_part = nil if first_part && string_parts_append(parts, first_part) == :neutral
        last_part = first_part

        until match?(:STRING_END, :LABEL_END, :EOF)
          part = parse_string_part(depth + 1)
          next if part.nil? || string_parts_append(parts, part) == :neutral

          first_part ||= part
          last_part = part
        end

        if first_part.nil? && !parts.list.empty?
          first_part = parts.list.last
          last_part = first_part
        end

        if parts.invalid_encoding
          first_part = nil
          last_part = nil if parts.encoding.nil?
        end

        if accept(:LABEL_END)
          node = string_parts_to_symbol(opening, parts, previous_token)
          err_node(node, :unexpected_label) unless label_allowed
        elsif @current_type == :EOF
          err_token(opening, :string_interpolated_term)
          node = string_parts_to_string(opening, parts, current_token)
        else
          expect(:STRING_END, :string_interpolated_term)
          node = string_parts_to_string(opening, parts, previous_token)
        end

        [node, first_part, last_part]
      end
    end
  end
end
