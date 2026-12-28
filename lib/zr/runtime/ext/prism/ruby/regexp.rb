# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

using Prism::Ruby::Mutation

module Prism
  module Ruby
    # pm_regexp_t: the bytes the regexp's engine would read, the encoding they
    # are in, and the node's flags and location, which its errors show.
    # `unlexed` is set for bytes that come from a string inside `#{}`, which
    # the lexer has not checked as a regexp.
    class RegexpSource
      attr_reader :source, :encoding, :flags, :start, :finish

      # `on_error` receives [start, end, diagnostic id, arguments...] in the
      # program's source.
      def initialize(source, encoding, flags, start, finish, unlexed, on_error)
        @source = source.b
        @encoding = encoding
        @flags = flags
        @start = start
        @finish = finish
        @unlexed = unlexed
        @on_error = on_error
      end

      def unlexed? = @unlexed

      # The same bytes read in another encoding.
      def with_encoding(encoding) = RegexpSource.new(@source, encoding, @flags, @start, @finish, @unlexed, @on_error)

      # The same bytes with the flags and the location of the whole regexp.
      def with_node(flags, start, finish) = RegexpSource.new(@source, @encoding, flags, start, finish, @unlexed, @on_error)

      # pm_regexp_error_with_content: "message: /source/flags".
      def error_with_content(start, finish, message)
        @on_error.call(start, finish, :regexp_parse_error, "#{message}: /".b << formatted << "/" << option_letters)
      end

      # A message with no regexp in it.
      def error_plain(start, finish, message) = @on_error.call(start, finish, :regexp_parse_error, message)

      # pm_regexp_preprocess_error
      def error(message) = error_with_content(@start, @finish, message)

      # pm_regexp_error_kind_with_content
      def error_kind(id) = @on_error.call(@start, @finish, id, formatted, option_letters)

      def error_with(id, *arguments) = @on_error.call(@start, @finish, id, *arguments)

      # pm_regexp_option_letters
      def option_letters
        letters = +""
        letters << "m" if @flags.anybits?(RegularExpressionFlags::MULTI_LINE)
        letters << "i" if @flags.anybits?(RegularExpressionFlags::IGNORE_CASE)
        letters << "x" if @flags.anybits?(RegularExpressionFlags::EXTENDED)
        letters
      end

      # pm_regexp_non_ascii_p
      def non_ascii?
        return false if @source.ascii_only?
        return true if @unlexed

        size = @source.bytesize
        size.times.any? { |at| @source.getbyte(at) >= 0x80 && @encoding.char_width(@source, at, size - at) > 0 }
      end

      # pm_regexp_format_for_error: the source as Ruby shows it in the
      # message of a RegexpError.
      def formatted
        return @source if verbatim_content?

        buffer = +"".b
        cursor = 0
        size = @source.bytesize
        while cursor < size
          byte = @source.getbyte(cursor)
          if byte == 0x5C && cursor + 1 < size
            width = [@encoding.char_width(@source, cursor + 1, size - cursor - 1), 1].max
            buffer << @source.byteslice(cursor, width + 1)
            cursor += width + 1
          elsif byte >= 0x80
            width = @encoding.char_width(@source, cursor, size - cursor)
            if width == 0
              buffer << format("\\x%02X", byte)
              cursor += 1
              next
            end

            codepoint = @encoding.unicode_codepoint(@source, cursor, width)
            buffer <<
              if codepoint >= 0x10000 then format("\\u{%X}", codepoint)
              elsif codepoint >= 0 then format("\\u%04X", codepoint)
              elsif width == 1 then format("\\x%02X", byte)
              else "\\x{#{@source.byteslice(cursor, width).unpack1("H*").upcase}}"
              end
            cursor += width
          else
            buffer <<
              if byte == 0x2F then "\\/"
              elsif verbatim?(byte) || byte == 0x20 || (byte >= 0x09 && byte <= 0x0D) then byte
              else format("\\x%02X", byte)
              end
            cursor += 1
          end
        end
        buffer
      end

      private

      # pm_regexp_format_verbatim_p
      def verbatim?(byte) = byte >= 0x20 && byte < 0x7F && byte != 0x2F

      # pm_regexp_format_verbatim_content_p
      def verbatim_content?
        cursor = 0
        size = @source.bytesize
        while cursor < size
          byte = @source.getbyte(cursor)
          if byte < 0x80
            return false unless verbatim?(byte)

            cursor += 1
          else
            return false unless @encoding == Encodings::UTF_8

            width = @encoding.char_width(@source, cursor, size - cursor)
            return false if width == 0

            cursor += width
          end
        end
        true
      end
    end

    # The digits both of the regexp's readers read.
    module RegexpDigits
      private

      # pm_regexp_hex_digit_value
      def hex_digit(value)
        case value
        when 0x30..0x39 then value - 0x30
        when 0x61..0x66 then value - 0x61 + 10
        when 0x41..0x46 then value - 0x41 + 10
        end
      end

      # pm_regexp_scan_digits: the value of up to `maximum` digits of `base`
      # at `cursor`, and how many there are.
      def scan_digits(cursor, maximum, base)
        value = 0
        length = 0
        while (maximum.nil? || length < maximum) && cursor + length < @end
          digit = hex_digit(@source.getbyte(cursor + length))
          break if digit.nil? || digit >= base

          value = value * base + digit
          length += 1
        end
        [value, length]
      end
    end

    # pm_regexp_preprocessor_t: rb_reg_preprocess. It checks the escapes and
    # the encoding of a regexp's bytes, and makes the pattern that the engine
    # parses: with escaped characters past ASCII as bytes, and without
    # comments.
    class RegexpPreprocessor
      include RegexpDigits

      # pm_regexp_preprocess_stops
      STOPS = "\\#[]()".bytes.freeze

      SIMPLE_ESCAPES = {
        0x5C => 0x5C, 0x6E => 0x0A, 0x74 => 0x09, 0x72 => 0x0D, 0x66 => 0x0C, 0x76 => 0x0B, 0x61 => 0x07, 0x65 => 0x1B
      }.freeze

      # pm_regexp_preprocess_needed_p
      def self.needed?(source)
        cursor = 0
        size = source.bytesize
        while cursor < size
          byte = source.getbyte(cursor)
          cursor += 1
          case byte
          when 0x5C
            return true if cursor == size

            byte = source.getbyte(cursor)
            cursor += 1
            case byte
            when 0x30..0x37, 0x78, 0x75, 0x70, 0x50 then return true # 0-7 x u p P
            end
          when 0x23
            return true
          end
          return true if byte >= 0x80
        end
        false
      end

      # The pattern's offsets in the regexp's bytes, or nil when they are the
      # same.
      attr_reader :fixed_encoding, :offsets, :pattern

      def initialize(regexp, encoding)
        @regexp = regexp
        @source = regexp.source
        @end = @source.bytesize
        @encoding = encoding
        @fixed_encoding = nil
        @has_property = false
        @pattern = @source
        @buffer = +"".b
        @written = 0
        @offsets = nil
        @cursor = 0
      end

      # Whether the bytes are a valid regexp as far as this reads them.
      def run(extended)
        return true unless RegexpPreprocessor.needed?(@source)
        return false unless scan(extended, false, 0)

        @fixed_encoding = @encoding if @has_property && @fixed_encoding.nil?
        if @offsets
          replace(@end)
          @pattern = @buffer
        end
        true
      end

      private

      # pm_regexp_preprocess_replace: the bytes up to `from` are the
      # pattern's, and something else follows them.
      def replace(from)
        @buffer << @source.byteslice(@written, from - @written)
        @written = from
      end

      # pm_regexp_preprocess_resume
      def resume(to)
        @written = to
        (@offsets ||= RegexpOffsets.new(0)).record(@buffer.bytesize, to)
      end

      # pm_regexp_preprocess_fix_encoding: whether the regexp can have the
      # encoding, which an earlier character may have settled.
      def fix_encoding(encoding)
        @fixed_encoding ||= encoding
        @fixed_encoding == encoding
      end

      def fail_with(message)
        @regexp.error(message)
        false
      end

      def fail_kind(id)
        @regexp.error_kind(id)
        false
      end

      # pm_regexp_preprocess_escaped_byte: unescape_escaped_nonascii's byte,
      # or false after an error.
      def escaped_byte
        return fail_with("too short escaped multibyte character") if @cursor == @end || @source.getbyte(@cursor) != 0x5C

        @cursor += 1
        return fail_with("too short escape sequence") if @cursor == @end

        byte = @source.getbyte(@cursor)
        @cursor += 1
        code = SIMPLE_ESCAPES[byte]
        return code if code

        case byte
        when 0x30..0x37
          code, length = scan_digits(@cursor - 1, 3, 8)
          @cursor += length - 1
        when 0x78
          code, length = scan_digits(@cursor, 2, 16)
          return fail_with("invalid hex escape") if length == 0

          @cursor += length
        else
          return fail_with("unexpected escape sequence")
        end

        code > 0xFF ? fail_with("invalid escape code") : code
      end

      # pm_regexp_preprocess_escaped_char: the bytes of escapes that make one
      # character of the encoding.
      def escaped_char
        return escaped_byte ? true : false if @encoding == Encodings::US_ASCII

        start = @cursor
        bytes = +"".b
        width = 0
        prefix = false
        loop do
          byte = escaped_byte
          return false unless byte

          bytes << byte
          width = @encoding.char_width(bytes, 0, bytes.bytesize)
          prefix = @encoding.char_prefix?(bytes, 0, bytes.bytesize)
          break unless bytes.bytesize < 8 && width == 0 && prefix
        end

        return fail_kind(:invalid_multibyte_escape) if width == 0 && !prefix

        if bytes.bytesize > 1 || bytes.getbyte(0) >= 0x80
          return fail_kind(:regexp_escaped_non_ascii_in_utf8) unless fix_encoding(@encoding)

          replace(start)
          @buffer << bytes
          resume(@cursor)
        end
        true
      end

      # pm_regexp_preprocess_code_point
      def code_point(value)
        return fail_kind(:regexp_invalid_unicode_range) if (value >= 0xD800 && value <= 0xDFFF) || value > 0x10FFFF

        if value < 0x80
          @buffer << format("\\x%02X", value)
          return true
        end

        return fail_kind(:regexp_utf8_char_non_utf8_regexp) unless fix_encoding(Encodings::UTF_8)

        @buffer << [value].pack("U").b
        true
      end

      # pm_regexp_preprocess_space_p
      def skip_spaces
        @cursor += 1 while @cursor < @end && ((byte = @source.getbyte(@cursor)) == 0x20 || (byte >= 0x09 && byte <= 0x0D))
      end

      # pm_regexp_preprocess_code_point_list: the inside of \u{}
      def code_point_list
        found = false
        skip_spaces
        loop do
          value, length = scan_digits(@cursor, nil, 16)
          break if length == 0
          return fail_kind(:regexp_invalid_unicode_range) if length > 6

          @cursor += length
          return false unless code_point(value)

          found = true
          skip_spaces
        end

        return fail_with("invalid Unicode list") if !found || @cursor == @end || @source.getbyte(@cursor) != 0x7D

        @cursor += 1
        true
      end

      # pm_regexp_preprocess_scan, over the whole regexp or a group whose
      # options change x (`nested`), with @cursor as its parent cursor.
      def scan(extended, nested, depth)
        return true if depth >= RegexpScanner::DEPTH_MAX

        classes = 0
        parentheses = 1

        while @cursor < @end
          byte = @source.getbyte(@cursor)
          @cursor += 1
          next if byte < 0x80 && !STOPS.include?(byte)

          case byte
          when 0x5C
            return false unless scan_escape
          when 0x23 # #
            return false if extended && classes == 0 && !scan_comment
          when 0x5B # [
            classes += 1
          when 0x5D # ]
            classes -= 1 if classes > 0
          when 0x29 # )
            return true if classes == 0 && nested && (parentheses -= 1) == 0
          when 0x28 # (
            next if classes > 0

            option = @cursor + 1 < @end && @source.getbyte(@cursor) == 0x3F
            if option && @source.getbyte(@cursor + 1) == 0x23
              return false unless scan_group_comment
            elsif option
              parentheses += 1 if nested
              change, plain = extended_change(extended)
              if change && plain
                return false unless scan(!extended, true, depth + 1)
              elsif change
                extended = !extended
              end
            elsif nested
              parentheses += 1
            end
          else
            width = @encoding.char_width(@source, @cursor - 1, @end - @cursor + 1)
            if width == 0
              return fail_with("invalid multibyte character") if @regexp.unlexed?

              next
            end

            @cursor += width - 1
            return fail_with("non ASCII character in UTF-8 regexp") unless fix_encoding(@encoding)
          end
        end
        true
      end

      # What follows a backslash.
      def scan_escape
        return fail_with("too short escape sequence") if @cursor == @end

        byte = @source.getbyte(@cursor)
        if byte >= 0x80
          width = @encoding.char_width(@source, @cursor, @end - @cursor)
          if width == 0
            return fail_with("invalid multibyte character") if @regexp.unlexed?

            @cursor += 1
            return true
          elsif width > 1
            @cursor += width
            return fix_encoding(@encoding) || fail_with("non ASCII character in UTF-8 regexp")
          end
        end

        @cursor += 1
        case byte
        when 0x31..0x37
          return true if scan_digits(@cursor - 1, 3, 8)[0] <= 0x7F

          @cursor -= 2
          escaped_char
        when 0x30, 0x78 # 0 x
          @cursor -= 2
          escaped_char
        when 0x75 then scan_unicode_escape
        when 0x70, 0x50 # p P
          @has_property = true if @fixed_encoding.nil?
          true
        else
          true
        end
      end

      def scan_unicode_escape
        return fail_with("too short escape sequence") if @cursor == @end

        replace(@cursor - 2)
        if @source.getbyte(@cursor) == 0x7B
          @cursor += 1
          return false unless code_point_list
        else
          value, length = scan_digits(@cursor, 4, 16)
          return fail_with("invalid Unicode escape") if length != 4

          @cursor += 4
          return false unless code_point(value)
        end
        resume(@cursor)
        true
      end

      # A comment to the end of the line, in an extended regexp.
      def scan_comment
        replace(@cursor - 1)
        while @cursor < @end && (byte = @source.getbyte(@cursor)) != 0x0A
          return fail_with("non ASCII character in UTF-8 regexp") if byte >= 0x80 && !fix_encoding(@encoding)

          @cursor += 1
        end
        @cursor += 1 if @cursor < @end
        resume(@cursor)
        true
      end

      # (?#...), with the cursor at the question mark.
      def scan_group_comment
        comment = @cursor
        closed = false
        while !closed && @cursor < @end
          byte = @source.getbyte(@cursor)
          @cursor += 1
          if byte == 0x29
            closed = true
          elsif byte == 0x5C || byte >= 0x80
            @cursor -= 1 if byte >= 0x80
            next unless @cursor < @end

            width = @encoding.char_width(@source, @cursor, @end - @cursor)
            return fail_with("invalid multibyte character") if width == 0 && @regexp.unlexed?
            if @source.getbyte(@cursor) >= 0x80 && !fix_encoding(@encoding)
              return fail_with("non ASCII character in UTF-8 regexp")
            end

            @cursor += width == 0 ? 1 : width
          end
        end

        if closed
          replace(comment - 1)
          resume(@cursor)
        else
          @cursor = comment
        end
        true
      end

      # Whether the options after `(?` change x, and whether they are a
      # group's, `(?x:`, and not `(?x)`.
      def extended_change(extended)
        change = nil
        invert = false
        ((@cursor + 1)...@end).each do |at|
          case (byte = @source.getbyte(at))
          when 0x78 then change = !invert
          when 0x2D then invert = true
          when 0x69, 0x6D, 0x61, 0x64, 0x75 # i m a d u
          when 0x3A, 0x29 then return [!change.nil? && change != extended, byte == 0x3A]
          else return [false, false]
          end
        end
        [false, false]
      end
    end

    # regexp.c's parser over the preprocessed pattern: the errors that the
    # regexp's engine would report, and the names of its groups. Offsets are
    # into the pattern.
    class RegexpScanner
      include RegexpDigits

      # PM_REGEXP_PARSE_DEPTH_MAX
      DEPTH_MAX = 4096
      # PM_REGEXP_INTERVAL_MAXIMUM
      INTERVAL_MAXIMUM = 100_000
      # PM_REGEXP_BACKREF_MAXIMUM
      BACKREF_MAXIMUM = 1000
      # The errors that show the whole regexp; later ones are short.
      QUOTED_ERRORS_MAX = 8
      INT32_MAX = 2**31 - 1

      # pm_regexp_classify_property: the property names that are not
      # Unicode-only, by their lower-case name. A POSIX property is valid in
      # every encoding, a script property in EUC-JP, Windows-31J and UTF-8.
      PROPERTIES = {
        "han" => :script, "word" => :posix, "alnum" => :posix, "alpha" => :posix, "ascii" => :posix,
        "blank" => :posix, "cntrl" => :posix, "digit" => :posix, "graph" => :posix, "greek" => :script,
        "lower" => :posix, "latin" => :script, "print" => :posix, "punct" => :posix, "space" => :posix,
        "upper" => :posix, "xdigit" => :posix, "hiragana" => :script, "katakana" => :script,
        "cyrillic" => :script
      }

      # pm_regexp_posix_bracket_names
      POSIX_BRACKETS = %w[alnum alpha blank cntrl digit graph lower print punct space upper xdigit ascii word]

      # The escapes that stand for one character in a character class.
      CLASS_ESCAPES = {
        0x6E => 0x0A, 0x74 => 0x09, 0x72 => 0x0D, 0x66 => 0x0C, 0x61 => 0x07, 0x62 => 0x08, 0x65 => 0x1B, 0x76 => 0x0B
      }

      # pm_regexp_quoted_error_t
      INVALID_PROPERTY_NAME = ["invalid character property name {", "}"]
      INVALID_GROUP_NAME = ["invalid group name <", ">"]
      INVALID_CHAR_IN_GROUP_NAME = ["invalid char in group name <", ">"]
      UNDEFINED_GROUP = ["undefined group <", "> reference"]
      UNDEFINED_NAME = ["undefined name <", "> reference"]
      MULTIPLEX_NAME = ["multiplex definition name <", "> call"]

      NUMBERED_REFERENCE = "numbered backref/call is not allowed. (use name)"
      INVALID_REFERENCE = "invalid backref number/name"

      # pm_regexp_reference_t: a group's name or its number, 0 for a name.
      Reference = Struct.new(:start, :finish, :number)
      # pm_regexp_deferred_t: a reference to check when all the groups are
      # known.
      Deferred = Struct.new(:type, :start, :finish, :number)
      # pm_regexp_class_token_t
      ClassToken = Struct.new(:type, :start, :value, :escaped)
      # pm_regexp_class_t
      CharacterClass = Struct.new(:state, :set, :value, :start)

      # The first property name that is not POSIX (for /n), and the first
      # that is Unicode-only (for /e and /s), or nil.
      attr_reader :property_name, :unicode_property_name
      # Each named group's name, as [start, end].
      attr_reader :names
      attr_reader :encoding, :source

      # `source_offset` maps an offset of the pattern to the program's source;
      # its second argument is whether it starts a range.
      def initialize(regexp, pattern, extended_mode, encoding, version, source_offset)
        @regexp = regexp
        @source = pattern
        @cursor = 0
        @end = pattern.bytesize
        @extended_mode = extended_mode
        @encoding = encoding
        @version = version
        @source_offset = source_offset
        @property_name = nil
        @unicode_property_name = nil
        @quoted_errors = 0
        @groups = 0
        @names = []
        @name_counts = Hash.new(0)
        @deferreds = []
      end

      # pm_regexp_parse_pattern and pm_regexp_check_deferreds
      def parse
        parse_pattern
        check_deferreds
      end

      private

      def parse_pattern
        loop do
          skip_ignored
          return if eof?
          return unless parse_expression
          return unless accept(0x7C) # |
        end
      end

      # pm_regexp_parse_error
      def error(start, finish, message)
        source_start = @source_offset.call(start, true)
        source_finish = @source_offset.call(finish, false)

        if @quoted_errors == QUOTED_ERRORS_MAX
          @regexp.error_plain(source_start, source_finish, message)
        else
          @quoted_errors += 1
          @regexp.error_with_content(source_start, source_finish, message)
        end
        false
      end

      # pm_regexp_parse_quoted_error: `quote` is what goes around the text,
      # and a NUL ends the message.
      def quoted_error(start, finish, quote)
        message = quote[0].b << @source.byteslice(start, finish - start) << quote[1]
        error(start, finish, message[/\A[^\0]*/n])
      end

      def byte = @source.getbyte(@cursor)

      # pm_regexp_char_is_eof
      def eof? = @cursor >= @end

      # pm_regexp_char_accept, pm_regexp_char_expect
      def accept(value)
        return false if @source.getbyte(@cursor) != value

        @cursor += 1
        true
      end

      # pm_regexp_skip_ignored: the space and the comments of an extended
      # regexp.
      def skip_ignored
        return unless @extended_mode

        while @cursor < @end
          case byte
          when 0x20, 0x09, 0x0A, 0x0D, 0x0C
            @cursor += 1
          when 0x23
            newline = @source.byteindex("\n", @cursor)
            @cursor = newline ? newline + 1 : @end
          else
            return
          end
        end
      end

      # The width of the character at `at`, 1 for a byte that is none.
      def width_at(at)
        return 1 if at >= @end || @source.getbyte(at) < 0x80

        width = @encoding.char_width(@source, at, @end - at)
        width == 0 ? 1 : width
      end

      # pm_regexp_skip_char
      def skip_char = @cursor += width_at(@cursor)

      # pm_regexp_digit: the width and the value of the decimal digit at `at`,
      # which can be any of Unicode's, or nil.
      def digit_at(at)
        value = @source.getbyte(at)
        return if value.nil?
        return [1, value - 0x30] if value >= 0x30 && value <= 0x39
        return if value < 0x80

        width = @encoding.char_width(@source, at, @end - at)
        return if width == 0

        codepoint = @encoding.unicode_codepoint(@source, at, width)
        [width, codepoint - 0x30] if codepoint >= 0 && Encodings.unicode_digit?(codepoint, @version)
      end

      # pm_regexp_number_append: nil when the number does not fit.
      def number_append(number, digit) = (INT32_MAX - digit) / 10 < number ? nil : number * 10 + digit

      # pm_regexp_parse_interval_bound: the bound at `at`, nil when it is too
      # big, and where it ends.
      def interval_bound(at)
        value = 0
        while at < @end && (digit = digit_at(at))
          value = number_append(value, digit[1])
          return [nil, at] if value.nil?

          at += digit[0]
        end
        [value <= INTERVAL_MAXIMUM ? value : nil, at]
      end

      # pm_regexp_parse_interval: {n}, {n,}, {n,m} or {,m}, with the cursor
      # after the brace. :none when it is plain characters, which leaves the
      # cursor there.
      def parse_interval
        start = @cursor - 1
        lower, cursor = interval_bound(@cursor)
        return interval_too_big(start, cursor) if lower.nil?

        has_lower = cursor != @cursor
        upper = lower
        if cursor < @end && @source.getbyte(cursor) == 0x2C
          digits = cursor + 1
          upper, cursor = interval_bound(digits)
          return interval_too_big(start, cursor) if upper.nil?

          if cursor == digits
            return :none unless has_lower

            upper = nil
          end
        elsif !has_lower
          return :none
        end

        return :none if cursor == @end || @source.getbyte(cursor) != 0x7D

        cursor += 1
        if upper && lower > upper
          error(start, cursor, "upper is smaller than lower in repeat range")
          return :invalid
        end

        @cursor = cursor
        :valid
      end

      def interval_too_big(start, finish)
        error(start, finish, "too big number for repeat range")
        :invalid
      end

      # pm_regexp_parse_quantifier
      def parse_quantifier
        loop do
          skip_ignored
          return true if eof?

          case byte
          when 0x2A, 0x2B, 0x3F # * + ?
            @cursor += 1
          when 0x7B # {
            @cursor += 1
            case parse_interval
            when :invalid then return false
            when :none
              @cursor -= 1
              return true
            end
          else
            return true
          end
        end
      end

      # pm_regexp_parse_property_escape: \p{...} or \P{...}, with the cursor
      # at the p. False when it is only that letter.
      def parse_property_escape
        if @cursor + 1 >= @end || @source.getbyte(@cursor + 1) != 0x7B
          @cursor += 1
          return false
        end

        @cursor += 2
        accept(0x5E)
        start = previous = @cursor
        while @cursor < @end
          previous = @cursor
          current = byte
          skip_char
          if current == 0x7D
            break if previous == start

            property_seen(@source.byteslice(start, previous - start))
            return true
          end
          break if [0x28, 0x29, 0x7B, 0x7C].include?(current)
        end

        quoted_error(start, previous, INVALID_PROPERTY_NAME)
        true
      end

      # A property that is not POSIX, and one that is Unicode-only, is kept
      # for the encoding check.
      def property_seen(name)
        type = PROPERTIES.fetch(name.delete_prefix("^").downcase(:ascii), :unicode)
        @property_name ||= name unless type == :posix
        @unicode_property_name ||= name if type == :unicode
      end

      # pm_regexp_parse_unicode_escape, with the cursor after the u.
      def parse_unicode_escape
        if accept(0x7B)
          @cursor += 1 while @cursor < @end && byte != 0x7D
          accept(0x7D)
        else
          @cursor += scan_digits(@cursor, 4, 16)[1]
        end
      end

      # -- references ---------------------------------------------------------

      # pm_regexp_word_char_p
      def word_char?
        current = byte
        current >= 0x80 || Encodings.ascii_alnum?(current) || current == 0x5F
      end

      # pm_regexp_reference_number: nil when it is too big.
      def reference_number(start, finish)
        number = 0
        while start < finish && (digit = digit_at(start))
          number = number_append(number, digit[1])
          return if number.nil?

          start += digit[0]
        end
        number
      end

      # The kind of the name at the cursor, and where its digits start.
      def reference_kind
        if digit_at(@cursor) then [:number, @cursor]
        elsif byte == 0x2D then [:sign, @cursor + 1]
        else [:name, @cursor]
        end
      end

      # A reference with no name, or nil.
      def reference_empty?(close)
        return false if @cursor < @end && byte != close

        error(@cursor, @cursor, "group name is empty")
        true
      end

      # pm_regexp_parse_reference: fetch_name without a level, up to `close`;
      # nil after an error.
      def parse_reference(close)
        return if reference_empty?(close)

        start = @cursor
        kind, digits = reference_kind
        skip_char

        name_end = @end
        quote = nil
        closed = false
        while @cursor < @end
          name_end = @cursor
          current = byte
          if current == close || current == 0x29
            skip_char
            if kind == :sign then quote = INVALID_GROUP_NAME
            else closed = current == close
            end
            break
          end

          if kind != :name
            if (digit = digit_at(@cursor))
              kind = :number
              @cursor += digit[0]
              next
            end

            quote = word_char? ? INVALID_GROUP_NAME : INVALID_CHAR_IN_GROUP_NAME
            skip_char
            break
          end
          skip_char
        end

        if quote
          while @cursor < @end
            name_end = @cursor
            current = byte
            skip_char
            break if current == close || current == 0x29
          end
          name_end = @end if @cursor >= @end
          return quoted_error(start, name_end, quote) || nil
        end
        return quoted_error(start, @end, INVALID_GROUP_NAME) || nil unless closed

        number = 0
        if kind != :name
          number = reference_number(digits, name_end)
          return error(start, name_end, "too big number") || nil if number.nil?
          return quoted_error(start, name_end, INVALID_GROUP_NAME) || nil if number == 0
        end

        number = -number if @source.getbyte(start) == 0x2D
        Reference.new(start, name_end, number)
      end

      # pm_regexp_parse_reference_with_level: fetch_name_with_level, where +n
      # or -n can follow the name.
      def parse_reference_with_level(close)
        return if reference_empty?(close)

        start = @cursor
        kind, digits = reference_kind
        negative = kind == :sign
        skip_char

        name_end = @end
        quote = nil
        terminator = nil
        while @cursor < @end
          name_end = @cursor
          current = byte
          if [close, 0x29, 0x2B, 0x2D].include?(current)
            skip_char
            terminator = current
            quote = INVALID_GROUP_NAME if kind == :sign
            break
          end

          if kind != :name
            if (digit = digit_at(@cursor))
              kind = :number
              @cursor += digit[0]
              next
            end

            quote = INVALID_GROUP_NAME
            kind = :name
          end
          skip_char
        end

        if quote.nil? && terminator != close
          case parse_level(start, name_end, terminator, close)
          when :failed then return
          when false then return quoted_error(start, @end, INVALID_GROUP_NAME) || nil
          end
        end
        return quoted_error(start, name_end, quote) || nil if quote

        number = 0
        if kind == :number
          number = reference_number(digits, name_end)
          return error(start, name_end, "too big number") || nil if number.nil?
          return quoted_error(start, @end, INVALID_GROUP_NAME) || nil if number == 0
        end

        Reference.new(start, name_end, negative ? -number : number)
      end

      # The level after the name: whether it is valid, or :failed after an
      # error.
      def parse_level(start, name_end, terminator, close)
        return false unless terminator == 0x2B || terminator == 0x2D

        if eof?
          quoted_error(start, name_end, INVALID_CHAR_IN_GROUP_NAME)
          return :failed
        end
        return false unless digit_at(@cursor)

        level = 0
        while @cursor < @end && (digit = digit_at(@cursor))
          level = number_append(level, digit[1])
          if level.nil?
            error(start, @cursor, "too big number")
            return :failed
          end
          @cursor += digit[0]
        end
        return false if eof?

        current = byte
        skip_char
        current == close
      end

      # pm_regexp_name_count: how many groups have the name so far.
      def name_count(start, finish) = @name_counts[@source.byteslice(start, finish - start)]

      # pm_regexp_check_reference
      def check_reference(reference)
        if reference.number == 0
          return name_count(reference.start, reference.finish) > 0 ||
                 quoted_error(reference.start, reference.finish, UNDEFINED_NAME)
        end
        return true unless reference.number < 0 && @groups + 1 + reference.number <= 0

        error(reference.start, reference.finish, INVALID_REFERENCE)
      end

      # pm_regexp_check_relative_call
      def check_relative_call(reference, forward)
        return true if reference.number >= 0 && !forward

        number = reference.number > 0 ? reference.number - 1 : reference.number
        @groups + 1 + number > 0 || error(reference.start, reference.finish, INVALID_REFERENCE)
      end

      # pm_regexp_defer_reference
      def defer_reference(reference, type)
        number = reference.number
        return if number == 0

        number += @groups + 1 if number < 0
        @deferreds << Deferred.new(type, reference.start, reference.finish, number)
      end

      # pm_regexp_check_deferreds
      def check_deferreds
        named = !@names.empty?
        @deferreds.each do |deferred|
          start = deferred.start
          finish = deferred.finish
          out_of_range = deferred.number > @groups

          case deferred.type
          when :number, :condition_number
            remap_error = deferred.type == :condition_number && @groups > @names.size && out_of_range
            if named && !remap_error then error(start, finish, NUMBERED_REFERENCE)
            elsif out_of_range then error(start, finish, INVALID_REFERENCE)
            end
          when :named_number
            error(start, finish, INVALID_REFERENCE) if out_of_range
          when :call_number
            if named then error(start, finish, NUMBERED_REFERENCE)
            elsif out_of_range then quoted_error(start, finish, UNDEFINED_GROUP)
            end
          when :call_name
            count = name_count(start, finish)
            if count == 0 then quoted_error(start, finish, UNDEFINED_NAME)
            elsif count > 1 then quoted_error(start, finish, MULTIPLEX_NAME)
            end
          end
        end
      end

      # pm_regexp_parse_numbered_backref: \1, which past the groups so far is
      # an octal escape.
      def parse_numbered_backref
        start = @cursor
        number = 0
        while @cursor < @end && (digit = digit_at(@cursor))
          number &&= number_append(number, digit[1])
          @cursor += digit[0]
        end

        if number && number <= BACKREF_MAXIMUM && (number <= 9 || number <= @groups)
          @deferreds << Deferred.new(:number, start, @cursor, number)
          return
        end

        @cursor = start
        if byte == 0x38 || byte == 0x39
          @cursor += 1
        else
          @cursor += scan_digits(@cursor, 3, 8)[1]
        end
      end

      # The close of the reference at the cursor, `<name>` or `'name'`, or
      # nil when it is none.
      def reference_close
        if accept(0x3C) then 0x3E
        elsif accept(0x27) then 0x27
        end
      end

      # pm_regexp_parse_backslash_escape, with the cursor after the backslash.
      def parse_backslash_escape
        return if eof?

        case byte
        when 0x75 # u
          @cursor += 1
          parse_unicode_escape
        when 0x70, 0x50 # p P
          parse_property_escape
        when 0x78 # x
          @cursor += 1
          @cursor += scan_digits(@cursor, 2, 16)[1]
        when 0x31..0x39
          parse_numbered_backref
        when 0x6B # k
          @cursor += 1
          close = reference_close
          return if close.nil?

          reference = parse_reference_with_level(close)
          defer_reference(reference, :number) if reference && check_reference(reference)
        when 0x67 # g
          @cursor += 1
          parse_group_call
        else
          @cursor += 1
        end
      end

      # \g<name>
      def parse_group_call
        close = reference_close
        return if close.nil?

        forward = false
        if accept(0x30)
          return if accept(close)
        else
          forward = accept(0x2B)
        end

        reference = parse_reference(close)
        return unless reference && check_relative_call(reference, forward)

        number = reference.number
        if number == 0 && !forward
          @deferreds << Deferred.new(:call_name, reference.start, reference.finish, 0)
          return
        end

        if forward || number < 0
          number -= 1 if number > 0
          number += @groups + 1
        end
        @deferreds << Deferred.new(:call_number, reference.start, reference.finish, number)
      end

      # -- character classes ----------------------------------------------------

      # pm_regexp_parse_char_value: the character's bytes as one number.
      def parse_char_value
        width = width_at(@cursor)
        value = 0
        width.times { |index| value = ((value << 8) | @source.getbyte(@cursor + index)) & 0xFFFF_FFFF }
        @cursor += width
        value
      end

      # pm_regexp_posix_bracket_close_p: whether `:]` closes the bracket.
      def posix_bracket_close?(at)
        escaped = false
        while at < @end
          current = @source.getbyte(at)
          if escaped then escaped = false
          elsif current == 0x3A
            return true if @source.getbyte(at + 1) == 0x5D
          elsif current == 0x5D then return false
          elsif current == 0x5C then escaped = true
          end
          at += width_at(at)
        end
        false
      end

      # pm_regexp_class_token_escape
      def class_token_escape(token)
        token.type = :char
        token.escaped = true
        if eof?
          token.value = 0x5C
          return token
        end

        case (current = byte)
        when 0x77, 0x57, 0x64, 0x44, 0x73, 0x53, 0x68, 0x48 # w W d D s S h H
          @cursor += 1
          token.type = :set
        when 0x70, 0x50 # p P
          if parse_property_escape then token.type = :set
          else token.value = current
          end
        when 0x78 # x
          @cursor += 1
          token.value, length = scan_digits(@cursor, 2, 16)
          @cursor += length
        when 0x30..0x37
          token.value, length = scan_digits(@cursor, 3, 8)
          @cursor += length
        else
          if (value = CLASS_ESCAPES[current])
            @cursor += 1
            token.value = value
          else
            token.value = parse_char_value
          end
        end
        token
      end

      # pm_regexp_class_token_fetch
      def class_token
        token = ClassToken.new(:eof, @cursor, nil, false)
        return token if eof?

        case byte
        when 0x5D # ]
          @cursor += 1
          token.type = :close
          return token
        when 0x2D # -
          @cursor += 1
          token.type = :range
          return token
        when 0x26 # &
          if @source.getbyte(@cursor + 1) == 0x26
            @cursor += 2
            token.type = :and
            return token
          end
        when 0x5B # [
          @cursor += 1
          token.type = :open
          if @cursor < @end && byte == 0x3A && posix_bracket_close?(@cursor + 1)
            @cursor += 1
            token.type = :posix_open
          end
          return token
        when 0x5C
          @cursor += 1
          return class_token_escape(token)
        end

        token.type = :char
        token.value = parse_char_value
        token
      end

      # pm_regexp_parse_posix_bracket: [:alpha:], with the cursor after the
      # colon. :none when it is no bracket.
      def parse_posix_bracket(start)
        cursor = @cursor
        cursor += 1 if @source.getbyte(cursor) == 0x5E

        characters = 0
        count = cursor
        while count < @end && characters < 7
          count += width_at(count)
          characters += 1
        end

        if characters >= 7
          POSIX_BRACKETS.each do |name|
            next unless @source.byteslice(cursor, name.bytesize) == name

            cursor += name.bytesize
            unless @source.byteslice(cursor, 2) == ":]"
              error(start, cursor, "invalid POSIX bracket type")
              return :invalid
            end
            @cursor = cursor + 2
            return :valid
          end
        end

        count = 0
        while cursor < @end && ![0x3A, 0x5D].include?(@source.getbyte(cursor)) && count < 20
          count += 1
          cursor += width_at(cursor)
        end
        return :none unless @source.byteslice(cursor, 2) == ":]"

        error(start, cursor + 2, "invalid POSIX bracket type")
        :invalid
      end

      # pm_regexp_class_add_char
      def class_add_char(klass, value, start)
        case klass.state
        when :range
          return error(klass.start, @cursor, "empty range in char class") if klass.value > value

          klass.state = :complete
        when :start, :complete
          klass.state = :value
        end
        klass.set = false
        klass.value = value
        klass.start = start
        true
      end

      # pm_regexp_class_add_set
      def class_add_set(klass, start)
        return error(klass.start, @cursor, "char-class value at end of range") if klass.state == :range

        klass.state = :value
        klass.set = true
        klass.start = start
        true
      end

      # Whether another `]` can close the class, which makes a first `]` a
      # character of it (pm_memchr_boundary).
      def class_close_ahead?
        at = @cursor
        multibyte = @encoding.multibyte? && @encoding != Encodings::UTF_8
        return !@source.byteindex("]", at).nil? unless multibyte

        while at < @end
          return true if @source.getbyte(at) == 0x5D

          width = @encoding.char_width(@source, at, @end - at)
          return false if width == 0

          at += width
        end
        false
      end

      # pm_regexp_parse_character_class, with the cursor after the bracket.
      def parse_character_class(depth)
        open = @cursor - 1
        return error(0, @end, "parse depth limit over") if depth >= DEPTH_MAX

        token = class_token
        token = class_token if token.type == :char && token.value == 0x5E && !token.escaped
        if token.type == :close
          return error(token.start, @cursor, "empty char-class") unless class_close_ahead?

          token.type = :char
          token.value = 0x5D
        end

        klass = CharacterClass.new(:start, false, 0, token.start)
        until token.type == :close
          following = nil
          case token.type
          when :eof
            return error(open, @end, "premature end of char-class")
          when :char
            return false unless class_add_char(klass, token.value, token.start)
          when :set
            return false unless class_add_set(klass, token.start)
          when :posix_open
            case parse_posix_bracket(token.start)
            when :invalid then return false
            when :valid then return false unless class_add_set(klass, token.start)
            else
              @cursor = token.start + 1
              return false unless class_add_char(klass, 0x5B, token.start)
            end
          when :range
            following = class_token unless klass.state == :range
            if klass.state != :value || following.type == :close || following.type == :and
              return false unless class_add_char(klass, 0x2D, token.start)
            elsif klass.set
              return error(klass.start, @cursor, "unmatched range specifier in char-class")
            else
              klass.state = :range
            end
          when :open
            return false unless parse_character_class(depth + 1)
          when :and
            klass.state = :start
          end
          token = following || class_token
        end
        true
      end

      # -- groups -----------------------------------------------------------

      # pm_regexp_parse_group_name: a named group's name, up to `close`.
      def parse_group_name(close)
        start = @cursor
        return error(start, @cursor, "group name is empty") if eof?

        if accept(close)
          error(start, start, "group name is empty")
          return true
        end

        invalid = byte == 0x2D || !digit_at(@cursor).nil?
        skip_char
        skip_char while @cursor < @end && byte != close && byte != 0x29

        if invalid
          quoted_error(start, @cursor, INVALID_GROUP_NAME)
          return false unless accept(close)

          @groups += 1
          return true
        end

        return quoted_error(start, @end, INVALID_GROUP_NAME) if eof? || byte != close

        @groups += 1
        @names << [start, @cursor]
        @name_counts[@source.byteslice(start, @cursor - start)] += 1
        @cursor += 1
        true
      end

      # pm_regexp_parse_condition: (?(cond)yes|no), with the cursor after the
      # second parenthesis.
      def parse_condition(group_start)
        return error(group_start, @cursor, "undefined group option") if eof?

        if digit_at(@cursor)
          reference = parse_reference(0x29)
          return false if reference.nil?

          defer_reference(reference, :condition_number)
          return true
        end

        close = reference_close
        return error(@cursor, @cursor + 1, "invalid conditional pattern") if close.nil?

        reference = parse_reference_with_level(close)
        return false unless reference && check_reference(reference)

        defer_reference(reference, :named_number)
        accept(0x29) || error(@cursor, @cursor, "undefined group option")
      end

      # (?#...), with the cursor at the hash.
      def parse_group_comment(group_start)
        @cursor += 1
        while @cursor < @end
          current = byte
          skip_char
          return true if current == 0x29

          skip_char if current == 0x5C && @cursor < @end
        end
        error(group_start, @cursor, "end pattern in group")
      end

      # The options of `(?imx-imx)` or `(?imx-imx:...)`: false after an error,
      # or whether x is on, off or (nil) as before; the cursor stops at the
      # colon or the parenthesis.
      def parse_group_options(group_start)
        negated = false
        extended = nil
        loop do
          if eof?
            error(group_start, @cursor, "end pattern in group")
            return :invalid
          end

          case (option = byte)
          when 0x3A, 0x29 then return extended
          when 0x2D then negated = true
          when 0x78 then extended = !negated
          when 0x69, 0x6D # i m
          else
            if negated || ![0x61, 0x64, 0x75].include?(option) # a d u
              error(@cursor, @cursor + 1, "undefined group option")
              return :invalid
            end
          end
          @cursor += 1
        end
      end

      # A group whose end the scan has not reached.
      Group = Struct.new(:start, :conditional, :outer_extended_mode, :alternatives)
      private_constant :Group

      # The start of pm_regexp_parse_group, with the cursor after the
      # parenthesis: :group when a group joins the `open` ones, false after
      # an error, :options for `(?i)`, which takes no quantifier.
      def parse_group(open)
        group_start = @cursor
        extended = nil
        conditional = false

        if !accept(0x3F)
          @groups += 1
        elsif eof?
          return error(group_start, @cursor, "end pattern in group")
        else
          case byte
          when 0x23
            return parse_group_comment(group_start)
          when 0x3A, 0x3D, 0x21, 0x3E, 0x7E # : = ! > ~
            @cursor += 1
          when 0x3C # <
            @cursor += 1
            return error(group_start, @cursor, "end pattern with unmatched parenthesis") if eof?

            return false unless accept(0x3D) || accept(0x21) || parse_group_name(0x3E)
          when 0x27 # '
            @cursor += 1
            return false unless parse_group_name(0x27)
          when 0x28 # (
            @cursor += 1
            return false unless parse_condition(group_start)

            conditional = true
          when 0x69, 0x6D, 0x78, 0x61, 0x64, 0x75, 0x2D # i m x a d u -
            extended = parse_group_options(group_start)
            return false if extended == :invalid

            if accept(0x29)
              @extended_mode = extended unless extended.nil?
              return :options
            end
            @cursor += 1
          else
            @cursor += 1
            error(@cursor - 1, @cursor, "undefined group option")
          end
        end

        open << Group.new(group_start, conditional, @extended_mode, 1)
        @extended_mode = extended unless extended.nil?
        :group
      end

      # The next expression of the innermost group, true, or its end: then
      # what parse_quantifier returns for the group, or false.
      def next_alternative(open)
        skip_ignored
        return :start unless eof? || byte == 0x29

        group = open.pop
        @extended_mode = group.outer_extended_mode
        return false unless accept(0x29) || error(group.start, @cursor, "end pattern with unmatched parenthesis")

        parse_quantifier
      end

      # An expression of the innermost group ended, maybe at a `|`.
      def alternative_ended(group)
        return unless accept(0x7C) && group.conditional

        group.alternatives += 1
        error(@cursor - 1, @cursor, "invalid conditional pattern") if group.alternatives == 3
      end

      # pm_regexp_parse_item, which returns at the start of a group: :group.
      def parse_item(open)
        case (current = byte)
        when 0x5E, 0x24 # ^ $
          @cursor += 1
        when 0x5C
          @cursor += 1
          parse_backslash_escape
        when 0x28 # (
          @cursor += 1
          group = parse_group(open)
          return true if group == :options
          return group unless group == true
        when 0x5B # [
          @cursor += 1
          return false unless parse_character_class(open.size)
        when 0x2A, 0x3F, 0x2B # * ? +
          @cursor += 1
          error(@cursor - 1, @cursor, "target of repeat operator is not specified")
          return true
        when 0x7B # {
          start = @cursor
          @cursor += 1
          case parse_interval
          when :invalid then return false
          when :valid
            error(start, @cursor, "target of repeat operator is not specified")
            return true
          end
        when 0x29 # )
          @cursor += 1
          error(@cursor - 1, @cursor, "unmatched close parenthesis")
          return true
        else
          if current < 0x80
            @cursor += 1
          else
            width = @encoding.char_width(@source, @cursor, @end - @cursor)
            return false if width == 0 && @encoding == Encodings::UTF_8

            @cursor += width == 0 ? 1 : width
          end
        end
        parse_quantifier
      end

      # pm_regexp_parse_expression, from the top of the pattern. C calls it
      # again for each group. Here the groups that are open are a list, so
      # DEPTH_MAX of them take no stack: ruby's has no room for so many.
      def parse_expression
        open = []
        starts = true

        loop do
          if starts
            return error(0, @end, "parse depth limit over") if open.size >= DEPTH_MAX

            ends = byte == 0x7C
          else
            skip_ignored
            ends = eof? || byte == 0x7C || (byte == 0x29 && !open.empty?)
          end

          if ends && !starts
            return true if open.empty?

            alternative_ended(open.last)
            result = next_alternative(open)
          elsif ends
            starts = false
            next
          else
            result = parse_item(open)
            result = next_alternative(open) if result == :group
          end
          return false unless result

          starts = result == :start
        end
      end
    end

    # pm_regexp_joined_t: strings joined into one regexp's source, with the
    # encoding of the result.
    class RegexpJoined
      # The encoding of the parts past ASCII so far, and the first that does
      # not go with it, or nil.
      attr_reader :source, :encoding, :incompatible

      def initialize(parser_encoding)
        @parser_encoding = parser_encoding
        @source = +"".b
        @first_encoding = nil
        @encoding = nil
        @incompatible = nil
        @interpolated = false
      end

      # Whether an `#{}` inside one of the strings was joined.
      def interpolated? = @interpolated
      def interpolated! = @interpolated = true

      # pm_regexp_joined_encoding
      def result_encoding = @encoding || @first_encoding || @parser_encoding

      # pm_regexp_join
      def join(bytes, encoding)
        bytes = bytes.b
        @first_encoding ||= encoding
        if @encoding != encoding && @incompatible.nil? && !bytes.ascii_only?
          joined = Encodings.concat(@encoding, encoding)
          joined ? @encoding = joined : @incompatible = encoding
        end
        @source << bytes
      end
    end

    # The parser's checks of its regexps.
    class Parser
      # pm_regexp_match_t: the regexp with named groups that a `=~` right
      # after it makes a match write of, with [name, location] for each group.
      RegexpMatch = Struct.new(:receiver, :captures)

      # The encodings whose engine knows a property that is not Unicode-only
      # (pm_encoding_kind_t EUC_JP and SHIFT_JIS), and all properties.
      REGEXP_SCRIPT_KINDS = %i[EUC_JP SHIFT_JIS]
      REGEXP_UNICODE_KINDS = %i[UTF_8 CESU_8]

      private

      # pm_regexp_parse: the flags of the regexp's encoding, after its errors.
      # `offsets` is where the lexer's content stops lining up with the
      # source, or nil.
      def regexp_parse(node, offsets)
        regexp = regexp_source(node.unescaped, @encoding, node.flags, node.start_offset, node.end_offset, false)
        regexp_validate(regexp, offsets, node)
      end

      def regexp_source(source, encoding, flags, start, finish, unlexed)
        RegexpSource.new(source, encoding, flags, start, finish, unlexed, method(:err))
      end

      # pm_regexp_encoding_option: the option's letter and its encoding.
      def regexp_encoding_option(flags)
        if flags.anybits?(RegularExpressionFlags::ASCII_8BIT) then ["n", Encodings::ASCII_8BIT]
        elsif flags.anybits?(RegularExpressionFlags::UTF_8) then ["u", Encodings::UTF_8]
        elsif flags.anybits?(RegularExpressionFlags::EUC_JP) then ["e", Encodings::EUC_JP]
        elsif flags.anybits?(RegularExpressionFlags::WINDOWS_31J) then ["s", Encodings::WINDOWS_31J]
        end
      end

      # pm_regexp_check_option: the encoding the content is read in.
      def regexp_check_option(regexp, letter, option_encoding)
        content = regexp.encoding
        return content == Encodings::US_ASCII ? Encodings::ASCII_8BIT : content if option_encoding.nil?
        return option_encoding if content == option_encoding || !regexp.non_ascii?

        regexp.error_with(:regexp_encoding_option_mismatch, letter, content.name)
        content
      end

      # pm_regexp_resolve_encoding: nil after an error.
      def regexp_resolve_encoding(regexp, letter, encoding, fixed_encoding)
        if fixed_encoding.nil?
          return letter && letter != "n" ? encoding : Encodings::US_ASCII
        end

        if letter && fixed_encoding != (letter == "n" ? Encodings::ASCII_8BIT : encoding)
          regexp.error_kind(:regexp_incompat_char_encoding)
          return
        end
        fixed_encoding
      end

      # pm_regexp_encoding_flags
      def regexp_encoding_flags(flags, encoding)
        implied = regexp_encoding_option(flags)&.last || @encoding
        return 0 if encoding == implied

        case encoding
        when Encodings::UTF_8 then RegularExpressionFlags::FORCED_UTF8_ENCODING
        when Encodings::ASCII_8BIT then RegularExpressionFlags::FORCED_BINARY_ENCODING
        when Encodings::US_ASCII then RegularExpressionFlags::FORCED_US_ASCII_ENCODING
        else 0
        end
      end

      # pm_regexp_check_properties
      def regexp_check_properties(regexp, scanner)
        kind = Encodings.kind(scanner.encoding)
        return if REGEXP_UNICODE_KINDS.include?(kind)

        name = REGEXP_SCRIPT_KINDS.include?(kind) ? scanner.unicode_property_name : scanner.property_name
        return if name.nil?

        regexp.error_with(:regexp_invalid_char_property, name, regexp.formatted, regexp.option_letters)
      end

      # pm_regexp_validate: `match_receiver` is the node whose named groups a
      # `=~` can write, or nil.
      def regexp_validate(regexp, offsets, match_receiver)
        flags = regexp.flags
        extended = flags.anybits?(RegularExpressionFlags::EXTENDED)
        letter, option_encoding = regexp_encoding_option(flags)

        read_encoding = regexp.encoding
        if !regexp.unlexed?
          read_encoding = regexp_check_option(regexp, letter, option_encoding)
        elsif letter == "n" && read_encoding != option_encoding && !regexp.non_ascii?
          read_encoding = option_encoding
        end

        if letter == "n" && read_encoding != option_encoding
          regexp.error_kind(:regexp_non_escaped_mbc)
          return 0
        end

        preprocessor = RegexpPreprocessor.new(regexp, read_encoding)
        return 0 unless preprocessor.run(extended)

        encoding = regexp_resolve_encoding(regexp, letter, read_encoding, preprocessor.fixed_encoding)
        return 0 if encoding.nil?

        pattern_offsets = preprocessor.offsets
        source_offset = lambda do |position, start|
          next start ? regexp.start : regexp.finish if offsets.nil?

          position = pattern_offsets.map(position, false) if pattern_offsets
          offsets.map(position, start)
        end

        scanner = RegexpScanner.new(regexp, preprocessor.pattern, extended, encoding, @version, source_offset)
        scanner.parse
        regexp_check_properties(regexp, scanner)
        regexp_match_set(scanner, source_offset, match_receiver) if match_receiver
        regexp_encoding_flags(flags, encoding)
      end

      # The end of pm_regexp_validate: the named groups, when a `=~` may
      # follow.
      def regexp_match_set(scanner, source_offset, receiver)
        return if scanner.names.empty?
        return unless @current_type == :EQUAL_TILDE || @contexts.include?(:parens)

        captures = scanner.names.filter_map do |start, finish|
          name = scanner.source.byteslice(start, finish - start)
          next if scanner.encoding != @encoding && !name.ascii_only?

          [name, loc(source_offset.call(start, true), source_offset.call(finish, false))]
        end
        @regexp_match = RegexpMatch.new(receiver, captures)
      end

      # pm_regexp_join_string_parts: the parts of an interpolated string whose
      # value is known.
      def regexp_join_string_parts(joined, node)
        node.parts.each do |part|
          if part.is_a?(EmbeddedStatementsNode)
            joined.interpolated! unless node.flag?(INTERPOLATED_STRING_FLAGS_DEDENTED)
            part = part.statements.body[0]
          end

          case part
          when StringNode then joined.join(part.unescaped, string_node_encoding(part, @encoding))
          when InterpolatedStringNode then regexp_join_string_parts(joined, part)
          end
        end
      end

      # pm_regexp_part_init: the source of one part, or of adjacent strings,
      # with their RegexpJoined; nil for a part whose value is not known.
      def regexp_part(flags, nodes)
        node = nodes[0]
        joined = RegexpJoined.new(@encoding)
        unlexed = false
        if node.is_a?(EmbeddedStatementsNode)
          node = statements_node_single_expression_unwrap(node.statements)
          return if node.nil?

          unlexed = true
        end

        if nodes.size == 1 && node.is_a?(StringNode)
          source = node.unescaped
          encoding = string_node_encoding(node, @encoding)
        else
          if nodes.size > 1
            nodes.each { |string| joined.join(string.unescaped, string_node_encoding(string, @encoding)) }
          elsif node.is_a?(InterpolatedStringNode) && node.flag?(INTERPOLATED_STRING_FLAGS_STATIC_VALUE)
            regexp_join_string_parts(joined, node)
          else
            return
          end
          source = joined.source
          encoding = joined.result_encoding
        end

        flags &= ~(RegularExpressionFlags::MULTI_LINE | RegularExpressionFlags::IGNORE_CASE | RegularExpressionFlags::EXTENDED)
        finish = nodes.size > 1 ? nodes.last.end_offset : node.end_offset
        [regexp_source(source, encoding, flags, node.start_offset, finish, unlexed), joined]
      end

      # pm_regexp_error_incompatible
      def regexp_error_incompatible(start, finish, joined)
        err(start, finish, :regexp_interpolation_encoding, joined.encoding.name, joined.incompatible.name)
      end

      # pm_regexp_parse_interpolated: each part is checked as Ruby's own
      # parser would, and the joined regexp when all its parts are known.
      def regexp_parse_interpolated(node)
        flags = node.flags
        parts = node.parts
        validate_joined = node.flag?(NodeFlags::STATIC_LITERAL)
        match_receiver = node.flag?(RegularExpressionFlags::CONTAINS_INTERPOLATION) ? nil : node
        letter, option_encoding = regexp_encoding_option(flags)

        joined = RegexpJoined.new(@encoding)
        valid = true
        index = 0
        while index < parts.size && (valid || option_encoding)
          first = index
          index += 1
          index += 1 while parts[first].is_a?(StringNode) && parts[index].is_a?(StringNode)

          regexp, part_joined = regexp_part(flags, parts[first...index])
          next if regexp.nil?

          if part_joined.interpolated?
            node.flag_unset(NodeFlags::STATIC_LITERAL)
            if part_joined.incompatible || RegexpPreprocessor.needed?(regexp.source)
              validate_joined = false
            elsif valid && validate_joined
              joined.join(regexp.source, regexp.encoding)
            end
            next
          end

          sole_string = regexp.unlexed? && parts.size == 1
          regexp = regexp.with_encoding(Encodings::ASCII_8BIT) if option_encoding.nil? && @encoding == Encodings::US_ASCII && !sole_string

          if part_joined.incompatible
            regexp_error_incompatible(regexp.start, regexp.finish, part_joined) if valid
            valid = false
          elsif sole_string || (first == 0 && index > 1 && index == parts.size)
            regexp_validate(regexp.with_node(flags, node.start_offset, node.end_offset), nil, match_receiver)
            return
          else
            encoding = regexp_check_option(regexp, letter, option_encoding)
            if option_encoding && encoding != option_encoding
              valid = false
            elsif valid && !RegexpPreprocessor.new(regexp, encoding).run(false)
              valid = false
            elsif valid && validate_joined
              joined.join(regexp.source, regexp.encoding)
            end
          end
        end
        return unless valid && validate_joined

        if joined.incompatible
          regexp_error_incompatible(node.start_offset, node.end_offset, joined)
        else
          regexp = regexp_source(joined.source, joined.result_encoding, flags, node.start_offset, node.end_offset, false)
          regexp_validate(regexp, nil, match_receiver)
        end
      end
    end
  end
end
