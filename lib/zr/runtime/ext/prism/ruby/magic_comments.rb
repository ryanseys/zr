# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # prism.c's magic comments: `# encoding: x`, `# frozen_string_literal:`,
    # `# warn_indent:`, `# shareable_constant_value:`, in the plain and the
    # emacs (`-*- key: value -*-`) forms.
    class Parser
      private

      # pm_memcasecmp's equality over `length` bytes of the source at `at`.
      def memcasecmp?(at, text, length) = @source.byteslice(at, length).casecmp?(text.b)

      # parser_encoding_set: whether the name is an encoding prism knows, which
      # then becomes the source's.
      def encoding_set(bytes)
        encoding = Encodings.find(bytes)
        return false if encoding.nil?

        if encoding != @encoding
          @encoding = encoding
          @encoding_changed_callback&.call
        end
        @encoding_changed = encoding != Encodings::UTF_8
        true
      end

      # parser_lex_magic_comment_encoding_value: the name may end in the line
      # ending Emacs reads the file with, except in `utf8-mac`, an encoding.
      def magic_comment_encoding_value(bytes)
        length = bytes.bytesize
        if length > 5 && bytes.byteslice(length - 5, 5).casecmp?("-unix")
          bytes = bytes.byteslice(0, length - 5)
        elsif length > 4 && (suffix = bytes.byteslice(length - 4, 4)) &&
              (suffix.casecmp?("-dos") || (suffix.casecmp?("-mac") && !(length == 8 && bytes.casecmp?("utf8-mac"))))
          bytes = bytes.byteslice(0, length - 4)
        end

        encoding_set(bytes)
      end

      def magic_comment_encoding_value_at(start, finish) = magic_comment_encoding_value(@source.byteslice(start, finish - start))

      # parser_lex_magic_comment_encoding: `coding` followed by `:` or `=` and
      # a name, anywhere in a first-line comment the key/value pass missed.
      def magic_comment_encoding
        cursor = @current_start + 1
        finish = @current_end
        separator = false

        loop do
          return if finish - cursor <= 6

          case @source.getbyte(cursor + 6)
          when 0x43, 0x63 then cursor += 6
          when 0x4F, 0x6F then cursor += 5
          when 0x44, 0x64 then cursor += 4
          when 0x49, 0x69 then cursor += 3
          when 0x4E, 0x6E then cursor += 2
          when 0x47, 0x67 then cursor += 1
          when 0x3D, 0x3A
            separator = true
            cursor += 6
            break if memcasecmp?(cursor - 6, "coding", 6)

            separator = false
          else
            cursor += 6
            if whitespace?(@source.getbyte(cursor))
              break if memcasecmp?(cursor - 6, "coding", 6)

              separator = false
            end
          end
        end

        loop do
          loop do
            cursor += 1
            return if cursor >= finish
            break unless whitespace?(@source.getbyte(cursor))
          end

          break if separator
          return unless [0x3D, 0x3A].include?(@source.getbyte(cursor))

          separator = true
          cursor += 1
        end

        value_start = cursor
        while (byte = @source.getbyte(cursor)) == 0x2D || byte == 0x5F || byte == 0 || ascii_alnum?(byte)
          cursor += 1
          break unless cursor < finish
        end

        # An unknown name keeps the encoding, with an error.
        err(value_start, cursor, :invalid_encoding_magic_comment) unless magic_comment_encoding_value_at(value_start, cursor)
      end

      # parser_lex_magic_comment_boolean_value: :true, :false or :invalid.
      def magic_comment_boolean(start, length)
        if length == 4 && memcasecmp?(start, "true", 4)
          :true
        elsif length == 5 && memcasecmp?(start, "false", 5)
          :false
        else
          :invalid
        end
      end

      # pm_char_is_magic_comment_key_delimiter
      def magic_comment_key_delimiter?(byte) = byte == 0x27 || byte == 0x22 || byte == 0x3A || byte == 0x3B

      # parser_lex_magic_comment_emacs_marker: the offset of `-*-` in
      # [cursor, finish), or nil. The first byte is never a marker's `*`.
      def magic_comment_emacs_marker(cursor, finish)
        while finish - cursor >= 3 && (cursor = @source.byteindex("*", cursor + 1)) && cursor < finish
          return cursor - 1 if @source.getbyte(cursor - 1) == 0x2D && cursor + 1 < finish && @source.getbyte(cursor + 1) == 0x2D
        end
        nil
      end

      # parser_lex_magic_comment: reads the comment as `key: value` pairs,
      # acts on the keys it knows, and records every pair. It returns false
      # when the comment is not a magic comment as a whole.
      def magic_comment(semantic_token_seen, accepts_encoding)
        start = @current_start + 1
        finish = @current_end
        finish += 1 if finish < @end
        return false if finish - start <= 7

        indicator = false
        if (cursor = magic_comment_emacs_marker(start, finish))
          start = cursor + 3
          return false unless (cursor = magic_comment_emacs_marker(start, finish))

          finish = cursor
          indicator = true
        elsif !accepts_encoding
          # Any other magic comment is `key: value`, so it has a colon.
          colon = @source.byteindex(":", start)
          return false if colon.nil? || colon >= finish
        end

        cursor = start
        while cursor < finish
          cursor += 1 while cursor < finish && (magic_comment_key_delimiter?(@source.getbyte(cursor)) || whitespace?(@source.getbyte(cursor)))

          key_start = cursor
          cursor += 1 while cursor < finish && !magic_comment_key_delimiter?(@source.getbyte(cursor)) && !whitespace?(@source.getbyte(cursor))
          key_end = cursor

          cursor += 1 while cursor < finish && whitespace?(@source.getbyte(cursor))
          break if cursor == finish

          if @source.getbyte(cursor) == 0x3A
            cursor += 1
          else
            return false unless indicator

            next
          end

          cursor += 1 while cursor < finish && whitespace?(@source.getbyte(cursor))
          break if cursor == finish

          if @source.getbyte(cursor) == 0x22
            value_start = cursor += 1
            while cursor < finish && @source.getbyte(cursor) != 0x22
              if @source.getbyte(cursor) == 0x5C
                cursor += 1
                return false if cursor == @end
              end
              cursor += 1
            end
            value_end = cursor
            cursor += 1 if cursor < finish && @source.getbyte(cursor) == 0x22
          else
            value_start = cursor
            cursor += 1 while cursor < finish && @source.getbyte(cursor) != 0x22 && @source.getbyte(cursor) != 0x3B && !whitespace?(@source.getbyte(cursor))
            value_end = cursor
          end

          if indicator
            cursor += 1 while cursor < finish && (@source.getbyte(cursor) == 0x3B || whitespace?(@source.getbyte(cursor)))
          else
            cursor += 1 while cursor < finish && whitespace?(@source.getbyte(cursor))
            return false if cursor != finish
          end

          value_length = value_end - value_start

          case magic_comment_key(key_start, key_end)
          when :coding, :encoding
            # An unknown name keeps the encoding, with an error.
            if accepts_encoding && !magic_comment_encoding_value_at(value_start, value_end)
              err(value_start, value_end, :invalid_encoding_magic_comment)
            end
          when :warn_indent
            magic_comment_warn_indent("warn_indent", value_start, value_length)
          when :frozen_string_literal
            magic_comment_frozen_string_literal("frozen_string_literal", value_start, value_length, semantic_token_seen)
          when :shareable_constant_value
            magic_comment_shareable_constant_value("shareable_constant_value", value_start, value_length)
          end

          @magic_comments << [key_start, key_end - key_start, value_start, value_length]
        end

        true
      end

      # The keys parser_lex_magic_comment knows, as parser_magic_comment_key_p
      # compares them: without case, and with dashes read as underscores.
      MAGIC_COMMENT_KEYS = %w[coding encoding warn_indent frozen_string_literal shareable_constant_value].to_h { |key| [key, key.to_sym] }.freeze

      def magic_comment_key(start, finish)
        length = finish - start
        MAGIC_COMMENT_KEYS[@source.byteslice(start, length).b.tr("-", "_").downcase(:ascii)] if length >= 6 && length <= 24
      end

      def invalid_magic_comment_value(key, value_start, value_length)
        warn_current(:invalid_magic_comment_value, key, @source.byteslice(value_start, value_length))
      end

      def magic_comment_warn_indent(key, value_start, value_length)
        case magic_comment_boolean(value_start, value_length)
        when :invalid then invalid_magic_comment_value(key, value_start, value_length)
        when :false then @warn_mismatched_indentation = false
        when :true then @warn_mismatched_indentation = true
        end
      end

      def magic_comment_frozen_string_literal(key, value_start, value_length, semantic_token_seen)
        # Only before the first token that means something.
        return warn_current(:ignored_frozen_string_literal) if semantic_token_seen

        case magic_comment_boolean(value_start, value_length)
        when :invalid then invalid_magic_comment_value(key, value_start, value_length)
        when :false then @frozen_string_literal = Options::FROZEN_STRING_LITERAL_DISABLED
        when :true then @frozen_string_literal = Options::FROZEN_STRING_LITERAL_ENABLED
        end
      end

      # pm_parser_scope_shareable_constant_set, over every open scope.
      SHAREABLE_CONSTANT_VALUES = {
        "none" => 0, "literal" => 1 << 2, "experimental_everything" => 1 << 3, "experimental_copy" => 1 << 4
      }

      def magic_comment_shareable_constant_value(key, value_start, value_length)
        cursor = @current_start
        cursor -= 1 while cursor > 0 && (@source.getbyte(cursor - 1) == 0x20 || @source.getbyte(cursor - 1) == 0x09)

        unless cursor == 0 || @source.getbyte(cursor - 1) == 0x0A
          return warn_current(:shareable_constant_value_line)
        end

        name, value = SHAREABLE_CONSTANT_VALUES.find { |text, _| value_length == text.bytesize && memcasecmp?(value_start, text, value_length) }
        return invalid_magic_comment_value(key, value_start, value_length) if name.nil?

        scope_shareable_constant_set(value)
      end
    end
  end
end
