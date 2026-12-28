# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # prism.c's escape sequences: escape_read reads one after a backslash
    # into a buffer of bytes, or for a regexp into the source its engine
    # sees; lex_question_mark reads a character literal.
    class Parser
      ESCAPE_FLAG_NONE = 0x0
      ESCAPE_FLAG_CONTROL = 0x1
      ESCAPE_FLAG_META = 0x2
      ESCAPE_FLAG_SINGLE = 0x4
      ESCAPE_FLAG_REGEXP = 0x8

      # ascii_printable_chars
      ASCII_PRINTABLE = Array.new(128) { |b| (b >= 0x09 && b <= 0x0D) || (b >= 0x20 && b <= 0x7E && b != 0x5C) }.freeze

      # The bytes that the simple escapes represent.
      SIMPLE_ESCAPES = {
        0x5C => 0x5C, 0x27 => 0x27, 0x61 => 0x07, 0x62 => 0x08, 0x65 => 0x1B, 0x66 => 0x0C,
        0x6E => 0x0A, 0x72 => 0x0D, 0x73 => 0x20, 0x74 => 0x09, 0x76 => 0x0B
      }

      private

      # char_is_ascii_printable
      def ascii_printable?(byte) = byte < 0x80 && ASCII_PRINTABLE[byte]

      # escape_hexadecimal_digit
      def escape_hexadecimal_digit(byte) = byte <= 0x39 ? byte - 0x30 : (byte & 0x7) + 9

      # escape_unicode: the code point of `length` hexadecimal digits, or
      # U+FFFD with an error for a surrogate. In a regexp the error waits for
      # the regexp's own check, which words it for a regexp.
      def escape_unicode(from, length, error_start = nil, error_end = nil, flags = 0)
        value = 0
        length.times do |index|
          value <<= 4 if index != 0
          value |= escape_hexadecimal_digit(@source.getbyte(from + index))
        end

        if value >= 0xD800 && value <= 0xDFFF
          if flags.anybits?(ESCAPE_FLAG_REGEXP)
            # The regexp's check reports it.
          elsif error_start
            err(error_start, error_end, :escape_invalid_unicode)
          else
            err(from, from + length, :escape_invalid_unicode)
          end
          return 0xFFFD
        end
        value
      end

      # escape_byte
      def escape_byte(value, flags)
        value &= 0x9F if flags.anybits?(ESCAPE_FLAG_CONTROL)
        value |= 0x80 if flags.anybits?(ESCAPE_FLAG_META)
        value
      end

      # pm_buffer_append_unicode_codepoint: false past U+10FFFF.
      def append_codepoint(buffer, value)
        if value <= 0x7F
          buffer << value
        elsif value <= 0x7FF
          buffer << (0xC0 | ((value >> 6) & 0x3F)) << (0x80 | (value & 0x3F))
        elsif value <= 0xFFFF
          buffer << (0xE0 | ((value >> 12) & 0x3F)) << (0x80 | ((value >> 6) & 0x3F)) << (0x80 | (value & 0x3F))
        elsif value <= 0x10FFFF
          buffer << (0xF0 | ((value >> 18) & 0x3F)) << (0x80 | ((value >> 12) & 0x3F)) << (0x80 | ((value >> 6) & 0x3F)) << (0x80 | (value & 0x3F))
        else
          return false
        end
        true
      end

      # escape_write_unicode: a \u escape past ASCII, or any in a character
      # literal, makes the string UTF-8. A regexp keeps its source, so its
      # own check reports a mixed or an invalid escape.
      def escape_write_unicode(buffer, flags, start, finish, value)
        regexp = flags.anybits?(ESCAPE_FLAG_REGEXP)
        if value >= 0x80 || flags.anybits?(ESCAPE_FLAG_SINGLE)
          if @explicit_encoding && @explicit_encoding != Encodings::UTF_8 && !regexp
            err(start, finish, :mixed_encoding, @explicit_encoding.name)
          end
          @explicit_encoding = Encodings::UTF_8
        end

        return if regexp || append_codepoint(buffer, value)

        err(start, finish, :escape_invalid_unicode)
        buffer << 0xEF << 0xBF << 0xBD
      end

      # pm_parser_explicit_encoding_set: the source's encoding is the
      # literal's from here on.
      def explicit_encoding_set(start, finish)
        err(start, finish, :mixed_encoding, @encoding.name) if @explicit_encoding && @explicit_encoding != @encoding
        @explicit_encoding = @encoding
      end

      # escape_write_byte_encoded: a byte past ASCII fixes the encoding. A
      # regexp's buffer has the escape itself, not its byte.
      def escape_write_byte_encoded(buffer, flags, byte)
        regexp = flags.anybits?(ESCAPE_FLAG_REGEXP)
        if byte >= 0x80
          if regexp
            @explicit_encoding = @encoding
          else
            explicit_encoding_set(@current_start, @current_end)
          end
        end
        buffer << byte unless regexp
      end

      # escape_write_byte: the byte, or for a regexp its \xNN spelling.
      def escape_write_byte(buffer, flags, byte)
        buffer << format("\\x%02X", byte) if flags.anybits?(ESCAPE_FLAG_REGEXP)
        escape_write_byte_encoded(buffer, flags, byte)
      end

      # escape_consume_newline: an escaped newline still starts a line, and
      # ends the line of a heredoc's opening, whose body comes next.
      def escape_consume_newline(width)
        if @heredoc_end.nil?
          newline_append(@current_end + width - 1)
        else
          flush_heredoc_end
        end
      end

      # escape_write_invalid: what stands for an invalid escape.
      def escape_write_invalid(buffer, flags) = escape_write_byte(buffer, flags, escape_byte(0, flags))

      # escape_skip_char: past the character an error blames.
      def escape_skip_char
        return if @current_end >= @end

        if (eol_length = match_eol) > 0
          escape_consume_newline(eol_length)
          @current_end += eol_length
          return
        end

        width = @encoding.char_width(@source, @current_end, @end - @current_end)
        @current_end += width == 0 ? 1 : width
      end

      # An invalid escape: past the character it stops at, with an error.
      def escape_skip_invalid(buffer, flags, id)
        escape_skip_char
        escape_invalid(buffer, flags, id)
      end

      def escape_invalid(buffer, flags, id)
        err_current(id)
        escape_write_invalid(buffer, flags)
      end

      # escape_write_escape_encoded: the character after the backslash as it
      # is.
      def escape_write_escape_encoded(buffer, flags)
        width = @encoding_changed ? @encoding.char_width(@source, @current_end, @end - @current_end) : Encodings::UTF_8.char_width(@source, @current_end, @end - @current_end)

        if width == 1
          byte = @source.getbyte(@current_end)
          escape_consume_newline(1) if byte == 0x0A
          @current_end += 1
          escape_write_byte(buffer, flags, escape_byte(byte, flags))
        elsif width > 1
          # A valid multibyte character: the escape means nothing.
          explicit_encoding_set(@current_end, @current_end + width) if @encoding_changed
          buffer << @source.byteslice(@current_end, width)
          @current_end += width
        else
          # Not a character: skip the byte and report it.
          @current_end += 1
          err_current(:escape_invalid_control)
        end
      end

      # escape_write_modifier: how a control or meta escape is spelled.
      def escape_modifier(flags)
        flags.nobits?(ESCAPE_FLAG_CONTROL | ESCAPE_FLAG_META) ? "" : flags.anybits?(ESCAPE_FLAG_CONTROL) ? "\\C-" : "\\M-"
      end

      # escape_read_warn: a space inside \c, \C- or \M-, with the escape to
      # use for it.
      def escape_read_warn(flags, flag, letter)
        warn_current(:invalid_character, "#{escape_modifier(flags)}#{escape_modifier(flag)}\\#{letter}")
      end

      # The letters of the escapes for the white space that
      # escape_consume_modified_byte warns about.
      MODIFIED_WHITESPACE = { 0x0A => "n", 0x09 => "t", 0x0B => "v", 0x0C => "f", 0x0D => "r" }

      # escape_consume_modified_byte: the byte \c, \C- or \M- applies to,
      # where a newline of two bytes is one.
      def escape_consume_modified_byte(byte, flags, flag)
        if (eol_length = match_eol) > 0
          escape_consume_newline(eol_length)
          @current_end += eol_length
          byte = 0x0A
        else
          @current_end += 1
        end

        letter = MODIFIED_WHITESPACE[byte]
        escape_read_warn(flags, flag, letter) if letter
        byte
      end

      # escape_read: the escape after a backslash at @current_end - 1. For a
      # regexp the buffer gets the source its engine reads.
      def escape_read(buffer, flags)
        peeked = peek
        if (simple = SIMPLE_ESCAPES[peeked])
          @current_end += 1
          return escape_write_byte(buffer, flags, escape_byte(simple, flags))
        end

        case peeked
        when 0x30..0x37 then escape_read_octal(buffer, flags)
        when 0x78 then escape_read_hexadecimal(buffer, flags)
        when 0x75 then escape_read_unicode(buffer, flags)
        when 0x63 then escape_read_control(buffer, flags)
        when 0x43
          @current_end += 1
          return escape_skip_invalid(buffer, flags, :escape_invalid_control) if peek != 0x2D

          escape_read_control(buffer, flags)
        when 0x4D then escape_read_meta(buffer, flags)
        else
          if peeked == 0x0D && peek_offset(1) == 0x0A
            escape_consume_newline(2)
            @current_end += 2
            return escape_write_byte(buffer, flags, escape_byte(0x0A, flags))
          end

          wrapped = flags.anybits?(ESCAPE_FLAG_CONTROL | ESCAPE_FLAG_META)
          if @current_end >= @end
            err_current(:invalid_escape_character)
            escape_write_invalid(buffer, flags) if wrapped
          elsif wrapped && peeked >= 0x80
            escape_skip_invalid(buffer, flags, :escape_invalid_meta)
          else
            escape_write_escape_encoded(buffer, flags)
          end
        end
      end

      # \0 through \777
      def escape_read_octal(buffer, flags)
        value = @source.getbyte(@current_end) - 0x30
        @current_end += 1

        if octal_digit?(peek)
          value = ((value << 3) & 0xFF) | (@source.getbyte(@current_end) - 0x30)
          @current_end += 1

          if octal_digit?(peek)
            value = ((value << 3) & 0xFF) | (@source.getbyte(@current_end) - 0x30)
            @current_end += 1
          end
        end

        escape_write_byte(buffer, flags, escape_byte(value, flags))
      end

      # \xN and \xNN
      def escape_read_hexadecimal(buffer, flags)
        start = @current_end - 1
        @current_end += 1
        byte = peek
        kept = flags.anybits?(ESCAPE_FLAG_REGEXP) && flags.nobits?(ESCAPE_FLAG_CONTROL | ESCAPE_FLAG_META)

        unless hexadecimal_digit?(byte)
          err_current(:escape_invalid_hexadecimal)
          escape_write_invalid(buffer, flags) unless kept
          return
        end

        value = escape_hexadecimal_digit(byte)
        @current_end += 1
        byte = peek
        if hexadecimal_digit?(byte)
          value = ((value << 4) | escape_hexadecimal_digit(byte)) & 0xFF
          @current_end += 1
        end

        value = escape_byte(value, flags)
        return escape_write_byte(buffer, flags, value) unless kept

        buffer << @source.byteslice(start, @current_end - start)
        escape_write_byte_encoded(buffer, flags, value)
      end

      # \uNNNN and \u{N ...}
      def escape_read_unicode(buffer, flags)
        start = @current_end - 1
        @current_end += 1
        regexp = flags.anybits?(ESCAPE_FLAG_REGEXP)

        if @current_end == @end
          return buffer << @source.byteslice(start, @current_end - start) if regexp

          short = @current_end - 2
          return err(short, @current_end, :escape_invalid_unicode_short, @source.byteslice(short, 2))
        end

        if peek == 0x7B
          codepoints_start = @current_end - 2
          @current_end += 1
          @current_end += strspn_inline_whitespace(@current_end, @end)

          extra_codepoints_start = nil
          count = 0

          while @current_end < @end && @source.getbyte(@current_end) != 0x7D
            unicode_start = @current_end
            length = strspn_hexadecimal_digit(@current_end, @end)

            if length > 6
              err(unicode_start, unicode_start + length, :escape_invalid_unicode_long) unless regexp
            elsif length == 0
              if regexp
                buffer << @source.byteslice(start, @current_end - start)
              else
                err(@current_end, @current_end, :escape_invalid_unicode)
                err(@current_end, @current_end, :escape_invalid_unicode_term)
              end
              return
            end

            @current_end += length
            count += 1
            extra_codepoints_start = unicode_start if flags.anybits?(ESCAPE_FLAG_SINGLE) && count == 2

            value = escape_unicode(unicode_start, length, nil, nil, flags)
            escape_write_unicode(buffer, flags, unicode_start, @current_end, value)
            @current_end += strspn_inline_whitespace(@current_end, @end)
          end

          if flags.anybits?(ESCAPE_FLAG_SINGLE) && count > 1
            err(extra_codepoints_start, @current_end, :escape_invalid_unicode_literal)
          end

          if @current_end == @end
            err(start, @current_end, :escape_invalid_unicode_list, @source.byteslice(start, @current_end - start)) unless regexp
          elsif peek == 0x7D
            @current_end += 1
          elsif regexp
            buffer << @source.byteslice(start, @current_end - start)
          else
            err(codepoints_start, @current_end, :escape_invalid_unicode_term)
          end

          buffer << @source.byteslice(codepoints_start, @current_end - codepoints_start) if regexp
        else
          length = strspn_hexadecimal_digit(@current_end, [@end, @current_end + 4].min)

          if length == 0
            if regexp
              buffer << @source.byteslice(start, @current_end - start)
            else
              short = @current_end - 2
              err(short, @current_end, :escape_invalid_unicode_short, @source.byteslice(short, 2))
            end
          elsif length == 4
            value = escape_unicode(@current_end, 4, nil, nil, flags)
            buffer << @source.byteslice(start, @current_end + 4 - start) if regexp
            escape_write_unicode(buffer, flags, start, @current_end + 4, value)
            @current_end += 4
          else
            @current_end += length
            if regexp
              buffer << @source.byteslice(start, @current_end - start)
            else
              err_current(:escape_invalid_unicode)
            end
          end
        end
      end

      # \cx and \C-x, from the `c` or the dash.
      def escape_read_control(buffer, flags)
        @current_end += 1
        return escape_invalid(buffer, flags, :escape_invalid_control_repeat) if flags.anybits?(ESCAPE_FLAG_CONTROL)
        return escape_invalid(buffer, flags, :escape_invalid_control) if @current_end == @end

        peeked = peek
        case peeked
        when 0x3F
          @current_end += 1
          escape_write_byte(buffer, flags, escape_byte(0x7F, flags))
        when 0x5C
          @current_end += 1
          return escape_invalid(buffer, flags, :invalid_escape_character) if match(0x75) || match(0x55)

          escape_read(buffer, flags | ESCAPE_FLAG_CONTROL)
        when 0x20
          @current_end += 1
          escape_read_warn(flags, ESCAPE_FLAG_CONTROL, "s")
          escape_write_byte(buffer, flags, escape_byte(peeked, flags | ESCAPE_FLAG_CONTROL))
        else
          return escape_skip_invalid(buffer, flags, :escape_invalid_control) unless ascii_printable?(peeked)

          byte = escape_consume_modified_byte(peeked, flags, 0)
          escape_write_byte(buffer, flags, escape_byte(byte, flags | ESCAPE_FLAG_CONTROL))
        end
      end

      # \M-x
      def escape_read_meta(buffer, flags)
        @current_end += 1
        return escape_invalid(buffer, flags, :escape_invalid_meta_repeat) if flags.anybits?(ESCAPE_FLAG_META)
        return escape_skip_invalid(buffer, flags, :escape_invalid_meta) if peek != 0x2D

        @current_end += 1
        return escape_invalid(buffer, flags, :escape_invalid_meta) if @current_end == @end

        peeked = peek
        case peeked
        when 0x5C
          @current_end += 1
          return escape_invalid(buffer, flags, :invalid_escape_character) if match(0x75) || match(0x55)

          escape_read(buffer, flags | ESCAPE_FLAG_META)
        when 0x20
          @current_end += 1
          escape_read_warn(flags, ESCAPE_FLAG_META, "s")
          escape_write_byte(buffer, flags, escape_byte(peeked, flags | ESCAPE_FLAG_META))
        else
          return escape_skip_invalid(buffer, flags, :escape_invalid_meta) unless ascii_printable?(peeked)

          byte = escape_consume_modified_byte(peeked, flags & ~ESCAPE_FLAG_CONTROL, ESCAPE_FLAG_META)
          escape_write_byte(buffer, flags, escape_byte(byte, flags | ESCAPE_FLAG_META))
        end
      end

      # lex_question_mark: a character literal, or the ? of a ternary. The
      # literal's bytes go to @current_string, as a slice of the source or
      # as owned bytes.
      def lex_question_mark
        if lex_state_end?
          @lex_state = STATE_BEG
          return :QUESTION_MARK
        end

        # A character literal takes its encoding from its own contents, and
        # it is lexed inline, with no lex mode to clear the encoding.
        @explicit_encoding = nil

        if @current_end >= @end
          err_current(:incomplete_question_mark)
          @current_string = shared_string(@current_start + 1, @current_end)
          return :CHARACTER_LITERAL
        end

        @lex_state = STATE_BEG
        return :QUESTION_MARK if whitespace?(@source.getbyte(@current_end))

        if match(0x5C)
          @lex_state = STATE_END
          buffer = "".b
          escape_read(buffer, ESCAPE_FLAG_SINGLE)
          @current_string = owned_string(buffer)
          return :CHARACTER_LITERAL
        end

        width = @encoding.char_width(@source, @current_end, @end - @current_end)
        if identifier_width(@current_end) == 0 || @current_end + width >= @end || identifier_width(@current_end + width) == 0
          @lex_state = STATE_END
          @current_end += width
          @current_string = shared_string(@current_start + 1, @current_end)
          return :CHARACTER_LITERAL
        end

        :QUESTION_MARK
      end

      # pm_string_shared_init: a slice of the source, which remembers where
      # it starts for Prism.dump.
      def shared_string(start, finish)
        string = @source.byteslice(start, finish - start)
        @shared_strings[string] = start
        string
      end

      # pm_string_owned_init: bytes the parser made.
      def owned_string(bytes) = bytes
    end
  end
end
