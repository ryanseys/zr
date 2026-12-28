# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # A lex mode's breakpoints, pm_strpbrk's charset: the bytes a scan stops
    # at, and NUL, which strchr finds as the charset's own terminator, with
    # the patterns that find the next stop with or without the bytes past
    # ASCII. Frozen, so that every Ractor shares the heredoc charsets.
    class Breakpoints
      def initialize(bytes)
        stops = bytes.bytes | [0]
        @mask = stops.sum { |byte| 1 << byte }
        set = stops.map { |byte| format("\\x%02X", byte) }.join
        @ascii = Regexp.new("[#{set}]", Regexp::NOENCODING).freeze
        @past_ascii = Regexp.new("[#{set}\\x80-\\xFF]", Regexp::NOENCODING).freeze
        freeze
      end

      def include?(byte) = @mask[byte] == 1

      def pattern(past_ascii) = past_ascii ? @past_ascii : @ascii

      HEREDOC = new("\r\n\\#")
      HEREDOC_SINGLE_QUOTE = new("\r\n\\")
    end

    # util/pm_strpbrk.c
    class Parser
      private

      # The Breakpoints of a charset, made once per parse.
      def breakpoints(bytes) = @breakpoints[bytes] ||= Breakpoints.new(bytes)

      # pm_strpbrk: the offset of the first breakpoint at or after `from` and
      # before `limit`, or nil. A character past ASCII is stepped over whole in
      # the source's encoding, so a breakpoint byte inside it does not stop the
      # scan. Bytes that form no character are an error, except in :raw (a
      # heredoc with a single-quoted identifier): in a :string one for the
      # whole run of them, in a :regexp one for each. A :string's character past
      # ASCII, in an encoding other than UTF-8, fixes its encoding.
      def strpbrk(from, breakpoints, mode, limit = @end)
        utf8 = !@encoding_changed
        binary = !utf8 && @encoding == Encodings::ASCII_8BIT
        explicit = !utf8 && mode == :string
        single_byte = !utf8 && !binary && !@encoding.multibyte?
        pattern = breakpoints.pattern(binary || single_byte ? mode != :raw : true)
        encoding = utf8 ? Encodings::UTF_8 : @encoding
        index = from

        while index < limit
          index = @source.byteindex(pattern, index)
          return if index.nil? || index >= limit
          return index if breakpoints.include?(@source.getbyte(index))

          # A byte past ASCII.
          if binary
            explicit_encoding_set(index, index + 1) if explicit
            index += 1
            next
          end

          width = encoding.char_width(@source, index, limit - index)
          explicit_encoding_set(index, index + (width == 0 ? 1 : width)) if explicit

          if width > 0
            index += width
          elsif mode == :raw
            index += 1
          elsif mode == :regexp
            err(index, index + 1, :invalid_multibyte_char, encoding.name)
            index += 1
          else
            start = index
            index += 1
            index += 1 while index < limit && encoding.char_width(@source, index, limit - index) == 0
            err(start, index, :invalid_multibyte_character, @source.getbyte(start))
          end
        end
        nil
      end
    end
  end
end
