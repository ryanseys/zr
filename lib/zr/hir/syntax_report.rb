# frozen_string_literal: true
# typed: false

module Zr
  module Hir
    # A SyntaxError about the file at `path`, whose `path` gives that file
    # as the one from ruby's compiler does.
    #: (String message, String path) -> SyntaxError
    def self.syntax_error(message, path)
      SyntaxError.new(message).tap { |e| e.instance_variable_set(:@path, path) }
    end

    # The error for a source that does not parse, built as CRuby builds it
    # from prism's diagnostics (`pm_parse_process_error` in
    # prism_compile.c). It is a SyntaxError whose message gives the first
    # error's line, then shows each line with an error, the lines around
    # it, and one caret line per diagnostic. A diagnostic about an
    # argument (an unknown encoding comment) is an ArgumentError, and one
    # about a load is a LoadError.
    class SyntaxReport
      # @rbs @result: Prism::ParseResult
      # @rbs @file: String
      # @rbs @bytes: String
      # @rbs @offsets: Array[Integer]
      # @rbs @start_line: Integer

      # A line is cut this many bytes after its last caret, or before the
      # first caret if it is this far in.
      TRUNCATE = 30

      # The columns of a line that errors show under before the line shows
      # again. A line around an error is cut at the same width.
      WINDOW = 80

      # @rbs skip -- typed in sig/zr/hir/syntax_report.rbs
      Row = Data.define(:error, :line, :column_start, :column_end)

      #: (Prism::ParseResult result, String file) -> Exception
      def self.error(result, file) = new(result, file).error

      #: (Prism::ParseResult result, String file) -> void
      def initialize(result, file)
        @result = result
        @file = file
        @bytes = result.source.source.b
        @offsets = result.source.offsets
        @start_line = result.source.start_line
      end

      #: () -> Exception
      def error
        errors = @result.errors
        errors.each do |e|
          case e.level
          when :argument then return snippet_error(ArgumentError, e)
          when :stack then return snippet_error(SystemStackError, e)
          when :load then return LoadError.new(e.message)
          end
        end

        # A syntax error comes before the strings are joined.
        syntax = errors.reject { |e| e.level == :encoding_compatibility }
        return Encoding::CompatibilityError.new(errors.first.message) if syntax.empty?

        rows = sorted(syntax)
        text = summary(syntax.first.location.start_line, "syntax error#{"s" if syntax.size > 1} found\n")
        if utf8?(rows)
          text << annotated(rows, inline: true)
        else
          # A source line that is not UTF-8 cannot go in the message, so
          # each error is its own line of text instead.
          text << rows.map { |row| summary(number_of(row.line), row.error.message) }.join("\n").b
        end
        Hir.syntax_error(text.force_encoding(@result.encoding), @file)
      end

      private

      # The message that names the file and `line` of an error.
      #: (Integer line, String message) -> String
      def summary(line, message) = "#{@file}:#{line}: ".b << message.b

      # An error that stops the parse, shown alone. Its message is bytes,
      # as CRuby's `rb_exc_new` makes it.
      #: (Class type, Prism::ParseError e) -> Exception
      def snippet_error(type, e)
        text = summary(e.location.start_line, e.message)
        rows = sorted([e])
        text << "\n" << annotated(rows, inline: false) if utf8?(rows)
        type.new(text)
      end

      # The number that line `index` of the source, from 0, shows.
      #: (Integer index) -> Integer
      def number_of(index) = @start_line + index

      # The last line that shows. The empty line after a final newline
      # does not.
      #: () -> Integer
      def final_line
        line = @offsets.size - 1
        line.positive? && @offsets[line] == @bytes.bytesize ? line - 1 : line
      end

      # The first and last line that show around an error on `line`.
      #: (Integer line) -> [Integer, Integer]
      def context(line) = [[line - 2, 0].max, [[line + 2, final_line].min, line].max]

      # Whether every line that shows for `rows` is valid UTF-8.
      #: (Array[Row] rows) -> bool
      def utf8?(rows)
        rows.map(&:line).uniq.all? do |line|
          first, last = context(line)
          from = @offsets[first]
          to = @offsets[last + 1] || @bytes.bytesize
          slice = @bytes.byteslice(from, to - from) #: String
          slice.force_encoding(Encoding::UTF_8).valid_encoding?
        end
      end

      # The errors in source order, each with its line, from 0, and its
      # byte columns. An error at the same position as an earlier one goes
      # before it.
      #: (Array[Prism::ParseError] errors) -> Array[Row]
      def sorted(errors)
        errors.each_with_object([]) do |e, rows|
          loc = e.location
          line = loc.start_line - @start_line
          column_end = loc.end_line == loc.start_line ? loc.end_column : @offsets[line + 1] - @offsets[line] - 1
          column_end += 1 if column_end == loc.start_column
          at = rows.bsearch_index { |r| r.error.location.start_offset >= loc.start_offset }
          rows.insert(at || rows.size, Row.new(e, line, loc.start_column, column_end))
        end
      end

      # The source lines of `rows`, the lines around them, and one caret
      # line per error. The errors of one line show in windows of at most
      # WINDOW columns, each under its own part of the line.
      #: (Array[Row] rows, inline: bool) -> String
      def annotated(rows, inline:)
        ends = [context(rows.first.line).first, context(rows.last.line).last]
        digits = ends.map { |line| number_of(line).to_s.size }.max #: Integer
        divider = "  #{"~" * (digits + 4)}\n"

        out = "".b
        last_line = 0
        window_start = 0
        window_end = 0
        shown = 0
        rows.each_with_index do |row, index|
          # Up to two source lines before the error, and a divider if some
          # lines are not shown.
          first = [row.line - 2, 0].max
          unless index.zero?
            out << divider if row.line - last_line > 3
            first = last_line >= row.line ? row.line : [first, last_line + 1].max
          end
          (first...row.line).each { |line| out << context_line(digits, line) }

          if index == shown
            window_start = row.column_start >= TRUNCATE ? row.column_start : 0
            limit = window_start + WINDOW
            following = rows.drop(index + 1).take_while { |r| r.line == row.line && r.column_start < limit }
            shown = index + 1 + following.size
            window_end = [[row, *following].map(&:column_end).max, limit].min
            out << "> " << source_line(digits, row.line, row.column_start, window_end)
          end

          start = @offsets[row.line]
          out << "\n" if start == @bytes.bytesize
          out << "  " << " " * (digits + 1) << "| " << carets(row, start, window_start, window_end)
          out << " " << row.error.message.b if inline
          out << "\n"

          # Up to two lines after it, before the next error's lines.
          last_line = row.line
          following_row = rows[index + 1]
          last = following_row ? [following_row.line - 1, last_line].max : final_line
          2.times do
            break unless last_line < last

            out << context_line(digits, last_line += 1)
          end
        end
        out
      end

      # A space for each character before the error, a caret for its
      # first, a tilde for each after, up to the end of the window.
      #: (Row row, Integer start, Integer window_start, Integer window_end) -> String
      def carets(row, start, window_start, window_end)
        out = "".b
        column = window_start
        out << "    " if window_start.positive?
        while column < row.column_start
          out << " "
          column += step(start + column)
        end
        out << "^"
        column += step(start + column)
        while column < [row.column_end, window_end].min
          out << "~"
          column += step(start + column)
        end
        out
      end

      #: (Integer digits, Integer line) -> String
      def context_line(digits, line) = "  ".b << source_line(digits, line, 0, WINDOW)

      # Line `line` of the source with its number, cut after `column_end`
      # and before `column_start` if either is far into the line.
      #: (Integer digits, Integer line, Integer column_start, Integer column_end) -> String
      def source_line(digits, line, column_start, column_end)
        start = @offsets[line]
        finish = @offsets[line + 1] || @bytes.bytesize
        out = "#{number_of(line).to_s.rjust(digits)} | ".b
        cut = finish - (start + column_end) >= TRUNCATE
        candidate = start + column_end + TRUNCATE
        if column_start >= TRUNCATE
          out << "... "
          start += column_start
        end
        if cut
          at = start
          while at < candidate
            width = char_width(at)
            break if width.zero?

            if at + width > candidate
              candidate = at
              break
            end
            at += width
          end
          finish = candidate
        end
        text = @bytes.byteslice(start, finish - start) #: String
        out << text
        if cut
          out << " ...\n"
        elsif finish == @bytes.bytesize && finish.positive? && @bytes.getbyte(finish - 1) != 10
          out << "\n"
        end
        out
      end

      #: (Integer at) -> Integer
      def step(at) = [char_width(at), 1].max

      # The byte count of the character at `at` in the source's encoding,
      # or 0 if there is none or it is not valid.
      #: (Integer at) -> Integer
      def char_width(at)
        return 0 if at >= @bytes.bytesize

        bytes = @bytes.byteslice(at, 4) #: String
        char = bytes.force_encoding(@result.encoding)[0] #: String
        char.valid_encoding? ? char.bytesize : 0
      end
    end
  end
end
