# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

using Prism::Ruby::Mutation

module Prism
  module Ruby
    # static_literals.c: the literal hash keys and `when` values seen so far,
    # to warn about duplicates. Equal literals have equal keys.
    class StaticLiterals
      # `parser` supplies the keys.
      def initialize(parser)
        @parser = parser
        @nodes = {}
      end

      # pm_static_literals_add: the earlier equal literal, or nil; with
      # `replace` the new node takes its place.
      def add(node, replace)
        key = @parser.static_literal_key(node)
        return if key.nil?

        duplicated = @nodes[key]
        @nodes[key] = node if duplicated.nil? || replace
        duplicated
      end
    end

    class Parser
      # nodes_equal in static_literals.c: what makes a literal equal another,
      # or nil for a node that is no static literal.
      def static_literal_key(node)
        case node
        when IntegerNode then negative_zero?(node) ? :negative_zero : node.value
        when SourceLineNode then newline_line(node.start_offset, @start_line)
        when FloatNode then [:float, node.value + 0.0]
        when RationalNode
          [:rational, negative_zero?(node) ? :negative_zero : node.numerator, node.denominator]
        when ImaginaryNode then [:imaginary, static_literal_key(node.numeric)]
        when StringNode then [:string, node.unescaped.b, static_literal_string_flags(node)]
        when SourceFileNode then [:string, node.filepath.b, 0]
        when SymbolNode then [:symbol, node.unescaped.b, static_literal_symbol_flags(node)]
        when RegularExpressionNode
          # The once flag only controls how often the regexp is compiled.
          [:regexp, node.unescaped.b, node.flags & ~RegularExpressionFlags::ONCE]
        when TrueNode then :true
        when FalseNode then :false
        when NilNode then :nil
        when SourceEncodingNode then :encoding
        end
      end

      private

      # The flags that decide a string's encoding. A `\u` escape forces UTF-8
      # also in a UTF-8 source, where it makes the same string as the
      # character itself, so there it does not count.
      def static_literal_string_flags(node)
        mask = StringFlags::FORCED_BINARY_ENCODING
        mask |= StringFlags::FORCED_UTF8_ENCODING unless @encoding == Encodings::UTF_8
        node.flags & mask
      end

      def static_literal_symbol_flags(node)
        mask = SymbolFlags::FORCED_BINARY_ENCODING | SymbolFlags::FORCED_US_ASCII_ENCODING
        mask |= SymbolFlags::FORCED_UTF8_ENCODING unless @encoding == Encodings::UTF_8
        node.flags & mask
      end

      # Whether an integer node contains a negated zero (`-0`).
      def negative_zero?(node) = @negative_zeros.include?(node.node_id)

      # pm_hash_key_static_literals_add: a warning when a literal key repeats,
      # at the earlier key.
      def hash_key_static_literals_add(literals, node)
        duplicated = literals.add(node, true)
        hash_key_duplicated_warn(duplicated, node) if duplicated
      end

      # pm_hash_key_duplicated_warn
      def hash_key_duplicated_warn(duplicated, node)
        warn_node(duplicated, :duplicated_hash_key, static_literal_inspect(duplicated), newline_line(node.start_offset, @start_line))
      end

      # pm_hash_key_static_literals_merge: the keys of a hash literal
      # splatted with `**` join the outer hash's, as if written in place. A
      # pair that is all inside the splatted hash (from `boundary` on) was
      # warned about already.
      def hash_key_static_literals_merge(literals, hash, boundary)
        hash.elements.each do |element|
          case element
          when AssocNode
            duplicated = literals.add(element.key, true)
            hash_key_duplicated_warn(duplicated, element.key) if duplicated && duplicated.start_offset < boundary
          when AssocSplatNode
            hash_key_static_literals_merge(literals, element.value, boundary) if element.value.is_a?(HashNode)
          end
        end
      end

      # pm_when_clause_static_literals_add
      def when_clause_static_literals_add(literals, node)
        previous = literals.add(node, false)
        return if previous.nil?

        warn_node(node, :duplicated_when_clause, newline_line(node.start_offset, @start_line),
                  newline_line(previous.start_offset, @start_line))
      end

      # pm_static_literal_inspect: the literal as Ruby would show it.
      def static_literal_inspect(node)
        case node
        when FalseNode then "false"
        when FloatNode then static_literal_float(node.value)
        when ImaginaryNode
          numeric = node.numeric
          text = static_literal_inspect(numeric)
          # Rational and non-finite coefficients end in a non-digit.
          "(0#{"+" if static_literal_positive?(numeric)}#{text}#{"*" unless text.match?(/\d\z/)}i)"
        when IntegerNode then "#{"-" if negative_zero?(node)}#{node.value}"
        when NilNode then "nil"
        when RationalNode then "(#{"-" if negative_zero?(node)}#{node.numerator}/#{node.denominator})"
        when RegularExpressionNode
          options = +""
          options << "m" if node.flag?(RegularExpressionFlags::MULTI_LINE)
          options << "i" if node.flag?(RegularExpressionFlags::IGNORE_CASE)
          options << "x" if node.flag?(RegularExpressionFlags::EXTENDED)
          options << "n" if node.flag?(RegularExpressionFlags::ASCII_8BIT)
          "/#{escape_ruby(node.unescaped)}/#{options}"
        when SourceEncodingNode then "#<Encoding:#{@encoding.name}>"
        when SourceFileNode then "\"#{escape_ruby(node.filepath)}\""
        when SourceLineNode then newline_line(node.start_offset, @start_line).to_s
        when StringNode then "\"#{escape_ruby(node.unescaped)}\""
        when SymbolNode then ":#{escape_ruby(node.unescaped)}"
        when TrueNode then "true"
        end.b
      end

      # pm_double_string, which writes a value from 10**15 with an exponent, one
      # digit earlier than Float#to_s.
      def static_literal_float(value)
        text = value.to_s
        return text unless text.end_with?(".0") && text.delete_prefix("-").size == 18

        digits = text.delete_suffix(".0")
        sign = digits.start_with?("-") ? "-" : ""
        digits = digits.delete_prefix("-")
        fraction = digits[1..].sub(/0+\z/, "")
        "#{sign}#{digits[0]}.#{fraction.empty? ? "0" : fraction}e+15"
      end

      # pm_static_literal_positive_p
      def static_literal_positive?(node)
        case node
        when FloatNode then node.value.to_s[0] != "-"
        when IntegerNode then !node.value.negative? && !negative_zero?(node)
        when RationalNode then !node.numerator.negative? && !negative_zero?(node)
        when ImaginaryNode then static_literal_positive?(node.numeric)
        end
      end

      # The escapes pm_buffer_append_source writes with Ruby escaping.
      RUBY_ESCAPES = { 0x07 => "\\a", 0x08 => "\\b", 0x09 => "\\t", 0x0A => "\\n", 0x0B => "\\v", 0x0C => "\\f",
                       0x0D => "\\r", 0x22 => "\\\"", 0x5C => "\\\\" }.freeze

      # pm_buffer_append_source with PM_BUFFER_ESCAPING_RUBY
      def escape_ruby(bytes)
        bytes = bytes.b
        escaped = "".b
        bytes.each_byte.with_index do |byte, index|
          if byte <= 0x06 || (byte >= 0x0E && byte <= 0x1F) || byte >= 0x7F
            escaped << format("\\x%02X", byte)
          elsif (escape = RUBY_ESCAPES[byte])
            escaped << escape
          elsif byte == 0x23 && [0x7B, 0x40, 0x24].include?(bytes.getbyte(index + 1))
            escaped << "\\#"
          else
            escaped << byte
          end
        end
        escaped
      end
    end
  end
end
