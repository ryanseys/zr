# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # errors_format.c: the message of the error a parse with the
    # `raise_error` option raises, with source snippets as CRuby shows
    # syntax errors.
    module ErrorsFormat
      # pm_errors_format_type_t
      PLAIN = 1
      STYLE = 2
      COLOR = 3

      BOLD = "\e[1m"
      GRAY = "\e[2m"
      RED = "\e[1;31m"
      RESET = "\e[m"
      TRUNCATE = 30

      # The columns of a line that errors show under before the line shows
      # again. A line of context is cut at the same width.
      WINDOW = 80

      # pm_rich_error_t. The line is an index into the line offsets, from 0.
      RichError = Struct.new(:diagnostic, :line, :column_start, :column_end)

      # pm_error_line_format_t: the format, and the columns of the widest
      # line number.
      LineFormat = Struct.new(:type, :width)

      module_function

      # pm_errors_format: the message bytes, and the level of the error to
      # raise.
      def format(parser, type)
        buffer = "".b
        rich_errors = []
        first_line = nil
        encoding_error = nil

        parser.errors.each do |diagnostic|
          case diagnostic.level
          when :syntax
            # In source order; at one offset, the later error first.
            error = rich_error(parser, diagnostic)
            first_line ||= error.line
            position = rich_errors.size
            position -= 1 while position > 0 && rich_errors[position - 1].diagnostic.start >= diagnostic.start
            rich_errors.insert(position, error)
          when :argument, :stack
            # The error alone, with its snippet when that is UTF-8.
            error = rich_error(parser, diagnostic)
            append_summary(parser, buffer, error.line, diagnostic.message)
            if rich_errors_utf8?(parser, [error])
              buffer << "\n"
              rich_errors_format(parser, buffer, type, [error], false)
            end
            return [buffer, diagnostic.level]
          when :load
            return [buffer << diagnostic.message.b, :load]
          when :encoding_compatibility
            encoding_error ||= diagnostic
          end
        end

        # A syntax error comes before the strings are joined.
        return [buffer << encoding_error.message.b, :encoding_compatibility] if rich_errors.empty?

        # The header names the line of the first error in parse order.
        append_summary(parser, buffer, first_line, "syntax error#{"s" if rich_errors.size > 1} found\n")

        if rich_errors_utf8?(parser, rich_errors)
          rich_errors_format(parser, buffer, type, rich_errors, true)
        else
          # No snippets of a source that is not UTF-8.
          rich_errors.each_with_index do |error, index|
            buffer << "\n" if index > 0
            append_summary(parser, buffer, error.line, error.diagnostic.message)
          end
        end

        [buffer, :syntax]
      end

      # pm_error_append_summary
      def append_summary(parser, buffer, line, message)
        buffer << parser.filepath << ":#{line_number(parser, line)}: " << message.b
      end

      # pm_line_offset_list_line_number: a 32-bit number that wraps.
      def line_number(parser, index)
        line = (index + parser.start_line) & 0xFFFF_FFFF
        line > 0x7FFF_FFFF ? line - 0x1_0000_0000 : line
      end

      # pm_line_offset_list_line_column: the line, from 0, and column of an
      # offset.
      def line_column(parser, offset)
        offsets = parser.newlines
        index = (offsets.bsearch_index { |line_start| line_start > offset } || offsets.size) - 1
        [index, offset - offsets[index]]
      end

      # lines_are_utf8: whether the lines from one index to another are
      # valid UTF-8.
      def lines_utf8?(parser, first, last)
        offsets = parser.newlines
        from = offsets[first]
        to = last + 1 == offsets.size ? parser.source.bytesize : offsets[last + 1]
        parser.source.byteslice(from, to - from).dup.force_encoding(::Encoding::UTF_8).valid_encoding?
      end

      # pm_rich_errors_final_line: the last line that can show. The empty
      # line after a final newline does not.
      def final_line(parser)
        offsets = parser.newlines
        line = offsets.size - 1
        line > 0 && offsets[line] == parser.source.bytesize ? line - 1 : line
      end

      # pm_rich_error_context: the lines that show around an error's line.
      def context(line, final_line) = [[line - 2, 0].max, [[line + 2, final_line].min, line].max]

      # rich_errors_are_utf8
      def rich_errors_utf8?(parser, rich_errors)
        final = final_line(parser)
        rich_errors.map(&:line).uniq.all? { |line| lines_utf8?(parser, *context(line, final)) }
      end

      # pm_rich_error_init
      def rich_error(parser, diagnostic)
        offsets = parser.newlines
        line, column_start = line_column(parser, diagnostic.start)
        end_line, end_column = line_column(parser, diagnostic.end)
        column_end = line == end_line ? end_column : offsets[line + 1] - offsets[line] - 1

        # At least one column.
        column_end += 1 if column_start == column_end

        RichError.new(diagnostic, line, column_start, column_end)
      end

      # pm_error_line_format_init: the widest number is that of the first or
      # last line, or the least 32-bit number when the lines pass it.
      def line_format(parser, type, first_line, last_line)
        first_width, last_width = [first_line, last_line].map { |line| line_number(parser, line).to_s.size }
        wrap = 0x7FFF_FFFF - parser.start_line
        last_width = 11 if first_line <= wrap && last_line > wrap
        LineFormat.new(type, [first_width, last_width].max)
      end

      # The text in gray, unless the format is plain.
      def gray(format, text) = format.type > PLAIN ? "#{GRAY}#{text}#{RESET}" : text

      # pm_error_line_format_number, _blank and _divider
      def number_prefix(parser, format, line) = gray(format, "#{line_number(parser, line).to_s.rjust(format.width)} | ")
      def blank_prefix(format) = gray(format, "#{" " * (format.width + 1)}| ")
      def divider(format) = "#{gray(format, "  #{"~" * (format.width + 4)}")}\n"

      def char_width(parser, at)
        source = parser.source
        parser.encoding.char_width(source, at, source.bytesize - at)
      end

      # pm_error_advance_columns: the column at or after `limit` where a
      # character starts, and how many characters it took.
      def advance_columns(parser, start, column, limit)
        source = parser.source
        count = 0
        while column < limit
          byte = source.getbyte(start + column)
          width = byte && byte >= 0x80 ? char_width(parser, start + column) : 1
          column += width == 0 ? 1 : width
          count += 1
        end
        [column, count]
      end

      # pm_error_format_line: a line of the source, cut to the part around
      # the columns when it is long.
      def format_line(parser, buffer, format, line, column_start, column_end)
        source = parser.source
        offsets = parser.newlines
        start = offsets[line]
        finish = line >= offsets.size - 1 ? source.bytesize : offsets[line + 1]

        buffer << number_prefix(parser, format, line)

        truncate_start = column_start >= TRUNCATE
        display_start = truncate_start ? start + column_start : start

        truncate_end = false
        if column_end != 0 && (finish - start) - column_end >= TRUNCATE
          candidate = start + column_end + TRUNCATE
          cursor = display_start
          while cursor < candidate
            width = char_width(parser, cursor)
            break if width == 0

            if cursor + width > candidate
              candidate = cursor
              break
            end
            cursor += width
          end

          finish = candidate
          truncate_end = true
        end

        buffer << "... " if truncate_start
        buffer << source.byteslice(display_start, finish - display_start).b

        if truncate_end
          buffer << " ...\n"
        elsif finish == source.bytesize && finish > 0 && source.getbyte(finish - 1) != 0x0A
          buffer << "\n"
        end
      end

      # pm_error_format_context_line
      def format_context_line(parser, buffer, format, line)
        buffer << "  "
        format_line(parser, buffer, format, line, 0, WINDOW)
      end

      # pm_rich_errors_format: each error under its line, with up to two
      # lines around it. The errors of one line show in windows of at most
      # WINDOW columns, each under its own part of the line.
      def rich_errors_format(parser, buffer, type, rich_errors, inline_messages)
        final = final_line(parser)
        first_displayed, = context(rich_errors.first.line, final)
        _, last_displayed = context(rich_errors.last.line, final)
        format = line_format(parser, type, first_displayed, last_displayed)
        mark = { PLAIN => "", STYLE => BOLD, COLOR => RED }.fetch(type)
        reset = type == PLAIN ? "" : RESET
        source = parser.source
        offsets = parser.newlines
        last_line = 0
        window_start = window_column_end = window_end = 0

        rich_errors.each_with_index do |error, index|
          line = error.line
          first_context = [line - 2, 0].max
          if index != 0
            buffer << divider(format) if line - last_line > 3
            first_context = last_line >= line ? line : [first_context, last_line + 1].max
          end
          (first_context...line).each { |context_line| format_context_line(parser, buffer, format, context_line) }

          # The line of the errors, once for each window.
          if index == window_end
            buffer << "#{mark}> #{reset}"

            window_start = error.column_start >= TRUNCATE ? error.column_start : 0
            limit = window_start + WINDOW

            window_column_end = error.column_end
            window_end = index + 1
            while (following = rich_errors[window_end])
              break if following.line != line || following.column_start >= limit

              window_column_end = following.column_end if following.column_end > window_column_end
              window_end += 1
            end

            window_column_end = limit if window_column_end > limit
            format_line(parser, buffer, format, line, error.column_start, window_column_end)
          end

          start = offsets[line]
          buffer << "\n" if start == source.bytesize
          buffer << "  " << blank_prefix(format)

          column = window_start
          buffer << "    " if window_start > 0
          column, count = advance_columns(parser, start, column, error.column_start)
          buffer << " " * count << mark << "^"

          column, = advance_columns(parser, start, column, column + 1)
          _, count = advance_columns(parser, start, column, [error.column_end, window_column_end].min)
          buffer << "~" * count << reset
          buffer << " " << error.diagnostic.message.b if inline_messages
          buffer << "\n"

          # Up to two lines after the error, before the next one.
          last_line = line
          following = rich_errors[index + 1]
          last_context = following ? [following.line - 1, last_line].max : final
          2.times { format_context_line(parser, buffer, format, last_line += 1) if last_line < last_context }
        end
      end
    end
  end
end
