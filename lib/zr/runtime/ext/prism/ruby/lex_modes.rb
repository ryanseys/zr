# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # The parser's lex buffer and a token's cursor in it: the bytes of a
    # string token whose escapes are read. Until the first escape the cursor
    # is nil and the token is a slice of the source. After that, `bytes`
    # contains the token up to the cursor.
    class TokenBuffer
      attr_reader :bytes
      attr_accessor :cursor

      # The source from `start` to `finish`, into the buffer.
      def append(source, start, finish)
        (@bytes ||= "".b) << source.byteslice(start, finish - start)
      end

      def push(byte) = @bytes << byte
    end

    # pm_regexp_token_buffer_t: the source a regexp's engine reads, and
    # pm_regexp_offsets_t, the places where it stops lining up with the
    # program's source, as pairs of an offset in each. The regexp's own errors
    # use them to say where they are.
    class RegexpTokenBuffer < TokenBuffer
      attr_reader :offsets

      def initialize(base)
        @offsets = RegexpOffsets.new(base)
      end

      # pm_regexp_token_buffer_resume: the content goes on at `cursor` in the
      # source.
      def cursor=(cursor)
        super
        @offsets.record(@bytes.bytesize, cursor)
      end
    end

    # pm_regexp_offsets_t, with the offset in the source of its content's
    # start.
    class RegexpOffsets
      def initialize(base)
        @base = base
        @contents = []
        @sources = []
      end

      # pm_regexp_offsets_record: `content` is at `source` when their distance
      # changed. Text that is dropped leaves two places at one offset, and only
      # the second counts.
      def record(content, source)
        previous = @contents.empty? ? @base : @sources.last - @contents.last
        return if source - content == previous

        if @contents.last == content
          @sources[-1] = source
        else
          @contents << content
          @sources << source
        end
      end

      # pm_regexp_offsets_map: where the content's offset is in the source,
      # as the start of a range or as its end. The escape before a place wrote
      # nothing at that offset, so a range that starts there starts at the
      # escape.
      def map(content, start)
        low = @contents.bsearch_index { |place| place > content } || @contents.size
        from = low
        from -= 1 if start && from > 0 && @contents[from - 1] == content

        source = from == 0 ? @base + content : @sources[from - 1] + (content - @contents[from - 1])
        from < @contents.size && source > @sources[from] ? @sources[from] : source
      end
    end

    # The size_t that a <<~ heredoc's lexer keeps its least indentation in; the
    # parser reads it after the lexer has left the heredoc.
    CommonWhitespace = Struct.new(:columns)

    # parser_lex's string, list, regexp and heredoc modes.
    class Parser
      # The punctuation a regexp keeps its backslash on, also as the regexp's
      # terminator.
      REGEXP_KEPT_ESCAPES = "$)*+.>?]^|}".bytes.freeze

      private

      # -- the token buffer -------------------------------------------------

      # pm_token_buffer_escape: the token up to the backslash before
      # @current_end goes into the buffer.
      def token_buffer_escape(buffer)
        finish = @current_end - 1
        buffer.append(@source, buffer.cursor || @current_start, finish)
        buffer.cursor = finish
      end

      # pm_token_buffer_copy: the buffer is the token's string.
      def token_buffer_copy(buffer)
        @current_string = owned_string(buffer.bytes)
        @current_regexp_offsets = buffer.offsets if buffer.is_a?(RegexpTokenBuffer)
      end

      # pm_token_buffer_flush: the token's string, a slice of the source when
      # nothing was escaped.
      def token_buffer_flush(buffer)
        if buffer.cursor.nil?
          @current_string = shared_string(@current_start, @current_end)
          @current_regexp_offsets = buffer.offsets if buffer.is_a?(RegexpTokenBuffer)
        else
          buffer.append(@source, buffer.cursor, @current_end)
          token_buffer_copy(buffer)
        end
      end

      # A STRING_CONTENT token that ends at `finish`.
      def lex_content(buffer, finish = @current_end)
        @current_end = finish
        token_buffer_flush(buffer)
        lex_token(:STRING_CONTENT)
      end

      # An escape that ended in a newline inside the line a heredoc starts on
      # ends its token, and the lexer goes on after the heredoc's body.
      def lex_escaped_content(buffer)
        token_buffer_copy(buffer)
        :STRING_CONTENT
      end

      # An escaped newline, with @current_end at the \n. Inside the line a
      # heredoc starts on, the token ends there (:STRING_CONTENT) and the
      # lexer goes on after the heredoc's body; elsewhere the newline counts.
      def escaped_newline(buffer)
        if @heredoc_end
          flush_heredoc_end
          return lex_escaped_content(buffer)
        end

        newline_append(@current_end)
        @current_end += 1
        nil
      end

      # lex_interpolation: at the # at `pound`, the token it gives. That is
      # :EMBEXPR_BEGIN or :EMBVAR with the embedded mode pushed,
      # :STRING_CONTENT for the content before it, or nil when no
      # interpolation starts here and the content goes on.
      def lex_interpolation(pound)
        if pound + 1 >= @end
          @current_end = pound + 1
          return :STRING_CONTENT
        end

        case @source.getbyte(pound + 1)
        when 0x40 # #@ #@@
          if pound + 2 >= @end
            @current_end = pound + 1
            return :STRING_CONTENT
          end

          variable = pound + 2
          variable += 1 if @source.getbyte(variable) == 0x40 && pound + 3 < @end
          return lex_embedded_variable(pound) if identifier_start_width(variable) != 0
        when 0x24 # #$ #$-
          if pound + 2 >= @end
            @current_end = pound + 1
            return :STRING_CONTENT
          end

          name = @source.getbyte(pound + 2)
          dash = name == 0x2D
          if dash && pound + 3 >= @end
            @current_end = pound + 2
            return :STRING_CONTENT
          end

          if identifier_start_width(dash ? pound + 3 : pound + 2) != 0 ||
             (!dash && (decimal_digit?(name) || global_name_punctuation?(name)))
            return lex_embedded_variable(pound)
          end
        when 0x7B # #{
          if pound > @current_start
            @current_end = pound
            return :STRING_CONTENT
          end

          @enclosure_nesting += 1
          lex_mode_push(LexMode.new(:embexpr))
          @current_end = pound + 2
          @command_start = true
          enclosure_frame_push
          return :EMBEXPR_BEGIN
        end

        @current_end = pound + 1
        nil
      end

      # #@ivar #@@cvar #$gvar: the content before it first, then :EMBVAR.
      def lex_embedded_variable(pound)
        if pound > @current_start
          @current_end = pound
          return :STRING_CONTENT
        end

        lex_mode_push(LexMode.new(:embvar))
        @current_end = pound + 1
        :EMBVAR
      end

      # -- PM_LEX_LIST ------------------------------------------------------

      # The elements of %w %W %i %I, and the whitespace between them.
      def lex_list
        if @next_start
          @current_end = @next_start
          @next_start = nil
        end
        @current_start = @current_end

        mode = @lex_mode
        whitespace =
          if @heredoc_end && mode.terminator != 0x0A
            inline = strspn_inline_whitespace(@current_end, @end)
            peek_offset(inline) == 0x0A ? inline + 1 : inline
          elsif mode.terminator == 0x0A
            # A newline delimiter ends the list; it separates no words.
            strspn_inline_whitespace(@current_end, @end)
          else
            strspn_whitespace_newlines(@current_end, @end)
          end

        if whitespace > 0
          @current_end += whitespace
          flush_heredoc_end if peek_offset(-1) == 0x0A
          mode.started = true
          mode.separated = true
          return lex_token(:WORDS_SEP)
        end

        return lex_token(:EOF) if @current_end >= @source_end

        # A list that starts with no whitespace still has a separator after
        # its opener; it goes to the lex callback alone.
        unless mode.started
          mode.started = true
          mode.separated = true
          @current_type = :WORDS_SEP_IMPLICIT
          lex_callback
        end

        breakpoints = mode.breakpoints
        breakpoint = strpbrk(@current_end, breakpoints, :string)
        buffer = TokenBuffer.new

        while breakpoint
          byte = @source.getbyte(breakpoint)

          # Whitespace ends an element, which must have content by now; a
          # newline delimiter is the terminator instead.
          if whitespace?(byte) && byte != mode.terminator
            mode.separated = false
            return lex_content(buffer, breakpoint)
          end

          if byte == mode.terminator
            if mode.nesting > 0
              @current_end = breakpoint + 1
              breakpoint = strpbrk(@current_end, breakpoints, :string)
              mode.nesting -= 1
              next
            end

            if breakpoint > @current_start
              mode.separated = false
              return lex_content(buffer, breakpoint)
            end

            # So does a list that ends with no whitespace before its
            # terminator.
            unless mode.separated
              mode.separated = true
              @current_end = breakpoint
              @current_type = :WORDS_SEP_IMPLICIT
              lex_callback
            end

            @current_end = breakpoint + 1
            # A newline delimiter still starts a line.
            if byte == 0x0A
              @heredoc_end ? flush_heredoc_end : newline_append(breakpoint)
            end
            lex_mode_pop
            @lex_state = STATE_END
            return lex_token(:STRING_END)
          end

          case byte
          when 0x00
            breakpoint = strpbrk(breakpoint + 1, breakpoints, :string)
          when 0x5C
            @current_end = breakpoint + 1
            break if @current_end == @end

            token_buffer_escape(buffer)
            newline = [0x0D, 0x0A].include?(peek)
            type = list_escape(buffer, mode)
            if type
              mode.separated = false unless newline
              return lex_token(type)
            end

            buffer.cursor = @current_end
            breakpoint = strpbrk(@current_end, breakpoints, :string)
          when 0x23
            type = lex_interpolation(breakpoint)
            if type.nil?
              breakpoint = strpbrk(@current_end, breakpoints, :string)
              next
            end

            token_buffer_flush(buffer) if type == :STRING_CONTENT
            mode.separated = false
            return lex_token(type)
          else # the incrementor
            @current_end = breakpoint + 1
            breakpoint = strpbrk(@current_end, breakpoints, :string)
            mode.nesting += 1
          end
        end

        lex_content(buffer, @end)
      end

      # The escape after a backslash in a list: its bytes into the buffer, or
      # the token type when an escaped newline ends the token.
      def list_escape(buffer, mode)
        case (peeked = peek)
        when 0x20, 0x0C, 0x09, 0x0B, 0x5C
          buffer.push(peeked)
          @current_end += 1
        when 0x0D, 0x0A
          if peeked == 0x0D && peek_offset(1) != 0x0A
            buffer.push(0x0D)
            @current_end += 1
            return
          end

          @current_end += 1 if peeked == 0x0D
          buffer.push(0x0A)
          return escaped_newline(buffer)
        else
          if peeked == mode.incrementor || peeked == mode.terminator
            buffer.push(peeked)
            @current_end += 1
          elsif mode.interpolation
            escape_read(buffer.bytes, ESCAPE_FLAG_NONE)
            return lex_escaped_content(buffer) if @next_start
          else
            buffer.push(0x5C)
          end
        end
        nil
      end

      # -- PM_LEX_STRING and PM_LEX_REGEXP ------------------------------------

      # The content of a string, symbol, xstring or regexp. The two modes
      # differ in how they end, in their escapes, and in that a regexp's
      # bytes are not checked against the source's encoding.
      def lex_literal
        if @next_start.nil?
          @current_start = @current_end
        else
          @current_start = @current_end = @next_start
          @next_start = nil
        end

        return lex_token(:EOF) if @current_end >= @source_end

        mode = @lex_mode
        regexp = mode.mode == :regexp
        validate = regexp ? :regexp : :string
        breakpoints = mode.breakpoints
        breakpoint = strpbrk(@current_end, breakpoints, validate)
        buffer = regexp ? RegexpTokenBuffer.new(@current_start) : TokenBuffer.new

        while breakpoint
          byte = @source.getbyte(breakpoint)

          if mode.incrementor != 0 && byte == mode.incrementor
            mode.nesting += 1
            @current_end = breakpoint + 1
            breakpoint = strpbrk(@current_end, breakpoints, validate)
            next
          end

          if terminator_at?(breakpoint, mode.terminator)
            if mode.nesting > 0
              @current_end = breakpoint + 1
              breakpoint = strpbrk(@current_end, breakpoints, validate)
              mode.nesting -= 1
              next
            end

            return lex_content(buffer, breakpoint) if breakpoint > @current_start

            # The terminator, and the newline it may be.
            eol_length = match_eol_at(breakpoint)
            if eol_length == 0
              @current_end = breakpoint + 1
            else
              @current_end = breakpoint + eol_length
              if @heredoc_end.nil?
                newline_append(@current_end - 1)
              elsif regexp
                flush_heredoc_end
              end
            end

            return regexp ? lex_regexp_end : lex_string_end(mode)
          end

          case byte
          when 0x00
            @current_end = breakpoint + 1
            breakpoint = strpbrk(@current_end, breakpoints, validate)
          when 0x0D, 0x0A
            if byte == 0x0D
              if peek_at(breakpoint + 1) != 0x0A
                @current_end = breakpoint + 1
                breakpoint = strpbrk(@current_end, breakpoints, validate)
                next
              end

              # A \r\n is content as its \n alone.
              breakpoint += 1
              @current_end = breakpoint
              token_buffer_escape(buffer)
              buffer.cursor = breakpoint
            end

            if @heredoc_end
              flush_heredoc_end
              return lex_content(buffer, breakpoint + 1)
            end

            newline_append(breakpoint)
            @current_end = breakpoint + 1
            breakpoint = strpbrk(@current_end, breakpoints, validate)
          when 0x5C
            @current_end = breakpoint + 1
            if @current_end == @end
              if regexp
                token_buffer_escape(buffer)
                buffer.cursor = @end
              end
              break
            end

            if regexp && regexp_escape_kept?(peek, mode.terminator)
              @current_end += 1
              breakpoint = strpbrk(@current_end, breakpoints, validate)
              next
            end

            token_buffer_escape(buffer)
            type = regexp ? regexp_escape(buffer, mode) : string_escape(buffer, mode)
            return lex_token(type) if type

            buffer.cursor = @current_end
            breakpoint = strpbrk(@current_end, breakpoints, validate)
          when 0x23
            type = lex_interpolation(breakpoint)
            if type.nil?
              breakpoint = strpbrk(@current_end, breakpoints, validate)
              next
            end

            token_buffer_flush(buffer) if type == :STRING_CONTENT
            return lex_token(type)
          end
        end

        mode.joined_at_eof = @current_end > @current_start && @current_end < @end
        lex_content(buffer, @end)
      end

      # Whether the byte at `breakpoint` is the terminator. A \r\n counts as a
      # \n, and so is never a \r.
      def terminator_at?(breakpoint, terminator)
        if @source.getbyte(breakpoint) == 0x0D && peek_at(breakpoint + 1) == 0x0A
          return true if terminator == 0x0A
          return false if terminator == 0x0D
        end
        @source.getbyte(breakpoint) == terminator
      end

      # A string's end, which may be a label's `":`.
      def lex_string_end(mode)
        if mode.label_allowed && peek == 0x3A && peek_offset(1) != 0x3A
          @current_end += 1
          @lex_state = STATE_ARG | STATE_LABELED
          lex_mode_pop
          return lex_token(:LABEL_END)
        end

        # A newline terminator is past the place heredocs flush.
        flush_heredoc_end if mode.terminator == 0x0A && @heredoc_end

        @lex_state = STATE_END
        lex_mode_pop
        lex_token(:STRING_END)
      end

      # A regexp's end, with its option letters.
      def lex_regexp_end
        if @next_start.nil?
          @current_end += strspn_regexp_option(@current_end, @end)
        elsif (options = strspn_regexp_option(@next_start, @end)) > 0
          # The options are after the body of the heredoc on this line.
          @current_start = @next_start - 1
          @current_end = @next_start + options
          @next_start = nil
        end
        lex_mode_pop
        @lex_state = STATE_END
        lex_token(:REGEXP_END)
      end

      # The escape after a backslash in a string: its bytes into the buffer,
      # or the token type when an escaped newline ends the token.
      def string_escape(buffer, mode)
        case (peeked = peek)
        when 0x5C
          buffer.push(0x5C)
          @current_end += 1
        when 0x0D, 0x0A
          if peeked == 0x0D && peek_offset(1) != 0x0A
            buffer.push(0x5C) unless mode.interpolation || mode.terminator == 0x0D
            buffer.push(0x0D)
            @current_end += 1
            return
          end

          @current_end += 1 if peeked == 0x0D
          buffer.bytes << 0x5C << 0x0A unless mode.interpolation
          return escaped_newline(buffer)
        else
          if (mode.incrementor != 0 && peeked == mode.incrementor) || (mode.terminator != 0 && peeked == mode.terminator)
            buffer.push(peeked)
            @current_end += 1
          elsif mode.interpolation
            escape_read(buffer.bytes, ESCAPE_FLAG_NONE)
            return lex_escaped_content(buffer) if @next_start
          else
            buffer.push(0x5C)
          end
        end
        nil
      end

      # pm_regexp_escape_kept_p: whether the regexp's source keeps the escape
      # as it is written.
      def regexp_escape_kept?(peeked, terminator)
        case peeked
        when 0x0D, 0x0A, 0x63, 0x43, 0x4D, 0x75, 0x78 then false # \r \n c C M u x
        when *REGEXP_KEPT_ESCAPES then true
        else peeked < 0x80 && peeked != terminator
        end
      end

      # The escape after a backslash in a regexp: the regexp's source into the
      # buffer, or the token type when an escaped newline ends the token. A
      # character past ASCII loses its backslash.
      def regexp_escape(buffer, mode)
        case (peeked = peek)
        when 0x0D, 0x0A
          if peeked == 0x0D && peek_offset(1) != 0x0A
            buffer.push(0x5C) if mode.terminator != 0x0D
            buffer.push(0x0D)
            @current_end += 1
            return
          end

          @current_end += 1 if peeked == 0x0D
          return escaped_newline(buffer)
        when 0x63, 0x43, 0x4D, 0x75, 0x78 # c C M u x
          if peeked == 0x75 && peek_offset(1) == 0x7B
            regexp_braced_unicode(buffer, mode.terminator)
          else
            escape_read(buffer.bytes, ESCAPE_FLAG_REGEXP)
          end
          return lex_escaped_content(buffer) if @next_start
        else
          if peeked == mode.terminator
            buffer.push(peeked)
            @current_end += 1
          end
        end
        nil
      end

      # pm_regexp_lex_braced_unicode: a \u{...} in a regexp goes to its end as
      # it is written, for the regexp's own check to read.
      def regexp_braced_unicode(buffer, terminator)
        start = @current_end - 1
        cursor = @current_end + 2
        stops = breakpoints([0x7D, 0x5C, 0x0A, terminator].uniq.pack("C*"))

        while cursor < @end
          cursor = strpbrk(cursor, stops, :regexp)
          if cursor.nil?
            cursor = @end
            break
          end

          byte = @source.getbyte(cursor)
          if byte == 0x7D
            cursor += 1
            break
          end
          break if byte == terminator

          cursor += 1 if byte == 0x5C && cursor + 1 < @end && @source.getbyte(cursor + 1) < 0x80
          byte = @source.getbyte(cursor)
          cursor += 1
          if byte == 0x0A
            escape_consume_newline(cursor - @current_end)
            break
          end
        end

        buffer.bytes << @source.byteslice(start, cursor - start)
        cursor -= 1 if terminator == 0x0A && @source.getbyte(cursor - 1) == 0x0D && peek_at(cursor) == 0x0A
        @current_end = cursor
      end

      # -- PM_LEX_HEREDOC ---------------------------------------------------

      # A heredoc's body: its content line by line, and its terminator.
      def lex_heredoc
        if @next_start.nil?
          @current_start = @current_end
        else
          @current_start = @current_end = @next_start
          @heredoc_end = nil
          @next_start = nil
        end

        mode = @lex_mode
        line_continuation = mode.line_continuation
        mode.line_continuation = false

        # No terminator: an error, and the code after the heredoc's start
        # still lexes.
        if @current_end >= @source_end
          err_heredoc_term(mode.ident_start, mode.ident_length)
          @next_start = mode.next_start
          @heredoc_end = @current_end
          @lex_state = STATE_END
          lex_mode_pop
          return lex_token(:HEREDOC_END)
        end

        if current_token_starts_line?
          start = @current_start

          if !line_continuation && start + mode.ident_length <= @end
            newline = next_newline(start)
            if heredoc_terminator?(mode, start, newline)
              newline_append(newline) if newline
              @current_end = newline ? newline + 1 : @end

              @next_start = mode.next_start
              @heredoc_end = @current_end

              @lex_state = STATE_END
              lex_mode_pop
              return lex_token(:HEREDOC_END)
            end
          end

          heredoc_common_whitespace(mode, start) if mode.indent == :tilde
        end

        single_quote = mode.quote == 0x27
        breakpoints = single_quote ? Breakpoints::HEREDOC_SINGLE_QUOTE : Breakpoints::HEREDOC
        validate = single_quote ? :raw : :string
        breakpoint = strpbrk(@current_end, breakpoints, validate)
        buffer = TokenBuffer.new
        continued = false

        while breakpoint
          # Whether a line continuation came right before this breakpoint.
          after_continuation = continued
          continued = false # rubocop:disable Lint/UselessAssignment -- the next pass of the loop reads it

          case @source.getbyte(breakpoint)
          when 0x00
            @current_end = breakpoint + 1
            breakpoint = strpbrk(@current_end, breakpoints, validate)
          when 0x0D, 0x0A
            if @source.getbyte(breakpoint) == 0x0D
              @current_end = breakpoint + 1
              if peek_at(breakpoint + 1) != 0x0A
                breakpoint = strpbrk(@current_end, breakpoints, validate)
                next
              end

              # A \r\n is content as its \n alone.
              breakpoint += 1
              token_buffer_escape(buffer)
              buffer.cursor = breakpoint
            end

            # The line a later heredoc starts on ends inside this one.
            if @heredoc_end && @heredoc_end > breakpoint
              flush_heredoc_end
              mode.line_continuation = after_continuation
              return lex_content(buffer, breakpoint + 1)
            end

            newline_append(breakpoint)
            start = breakpoint + 1

            # The line ends before the terminator, which lexes next.
            if !after_continuation && start + mode.ident_length <= @end && heredoc_terminator?(mode, start, next_newline(start))
              return lex_content(buffer, breakpoint + 1)
            end

            # A <<~ heredoc gives each line as a token, to remove its
            # indentation from.
            return lex_content(buffer, breakpoint + 1) if mode.indent == :tilde

            @current_end = breakpoint + 1
            breakpoint = strpbrk(@current_end, breakpoints, validate)
          when 0x5C
            @current_end = breakpoint + 1
            break if @current_end == @end

            token_buffer_escape(buffer)
            peeked = peek

            if peeked == 0x0D && peek_offset(1) != 0x0A
              buffer.push(0x5C) if single_quote
              buffer.push(0x0D)
              @current_end += 1
            elsif peeked == 0x0D || peeked == 0x0A
              # An escaped newline: the loop stops at the newline, where the
              # terminator may follow.
              @current_end += 1 if peeked == 0x0D

              if single_quote
                buffer.bytes << 0x5C << 0x0A
              elsif mode.indent == :tilde
                return lex_heredoc_line_continuation(buffer, mode, breakpoint)
              else
                continued = true
              end

              buffer.cursor = @current_end + 1
              breakpoint = @current_end
              next
            elsif single_quote
              buffer.push(0x5C)
            else
              escape_read(buffer.bytes, ESCAPE_FLAG_NONE)
              if @next_start
                unless mode.indent == :tilde
                  mode.line_continuation = true
                  return lex_token(lex_escaped_content(buffer))
                end

                @current_end = @next_start
                @next_start = nil
              end
            end

            buffer.cursor = @current_end
            breakpoint = strpbrk(@current_end, breakpoints, validate, @source_end)
          when 0x23
            type = lex_interpolation(breakpoint)
            if type.nil?
              breakpoint = strpbrk(@current_end, breakpoints, validate)
              next
            end

            token_buffer_flush(buffer) if type == :STRING_CONTENT
            return lex_token(type)
          end
        end

        lex_content(buffer, @source_end)
      end

      # A line continuation in a <<~ heredoc: the content up to the
      # backslash, with the token past the newline, and the next line not a
      # terminator.
      def lex_heredoc_line_continuation(buffer, mode, backslash)
        newline = @current_end
        @heredoc_end ? flush_heredoc_end : newline_append(newline)

        @current_end = backslash
        token_buffer_flush(buffer)
        @current_end = newline + 1
        mode.line_continuation = true
        lex_token(:STRING_CONTENT)
      end

      # Whether the line at `start`, ending at the \n at `newline` (nil at
      # the end of the source), is the heredoc's terminator: its identifier,
      # after indentation for <<- and <<~, then a \r\n, a \n or the end.
      def heredoc_terminator?(mode, start, newline)
        ident_end =
          if newline.nil? then @end
          elsif @source.getbyte(newline - 1) == 0x0D then newline - 1
          else newline
          end
        terminator_start = ident_end - mode.ident_length

        cursor = start
        if mode.indent != :none
          cursor += 1 while cursor < terminator_start && inline_whitespace?(@source.getbyte(cursor))
        end

        cursor == terminator_start &&
          @source.byteslice(terminator_start, mode.ident_length) == @source.byteslice(mode.ident_start, mode.ident_length)
      end

      # pm_heredoc_update_common_whitespace: a <<~ heredoc's least indentation
      # so far, in columns (a tab goes to the next multiple of 8), which blank
      # lines do not count toward. The parser sets it before the body lexes;
      # nil until then.
      def heredoc_common_whitespace(mode, cursor)
        common_whitespace = mode.common_whitespace
        return if common_whitespace.nil? || common_whitespace.columns == 0

        columns = 0
        while (byte = peek_at(cursor)) == 0x20 || byte == 0x09
          columns = byte == 0x09 ? (columns / TAB_WHITESPACE_SIZE + 1) * TAB_WHITESPACE_SIZE : columns + 1
          cursor += 1
        end

        common_whitespace.columns = columns if columns < common_whitespace.columns && match_eol_at(cursor) == 0
      end
    end
  end
end
