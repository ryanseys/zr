# frozen_string_literal: true

# Derived from CRuby's re.c (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.
#
# What Ruby does to a pattern around its engine (re.c): the preprocess
# that decodes the escapes naming characters (rb_reg_preprocess), the
# encoding a pattern takes and a match reads it in, a compile again
# for a subject of another encoding, and the pattern as messages,
# inspect and to_s show it. `Regexp#source` keeps the text as written.
# Plain Ruby: it loads under CRuby too, for
# test/support/harness/regexp_diff.rb.
class Regexp
  module Pattern
    BYTE_ESCAPES = { "n" => 0x0a, "t" => 0x09, "r" => 0x0d, "f" => 0x0c, "v" => 0x0b, "a" => 0x07, "e" => 0x1b, "\\" => 0x5c }.freeze

    module_function

    # The option bits, with Regexp's names for them; regexp.rb, which
    # defines those, loads after this file.
    IGNORECASE = 1
    EXTENDED = 2
    MULTILINE = 4
    FIXEDENCODING = 16
    NOENCODING = 32
    ENGINE_OPTIONS = IGNORECASE | EXTENDED | MULTILINE
    # The encodings whose characters the engine reads as UTF-8.
    WIDE = %w[UTF-8 UTF8-MAC UTF8-DoCoMo UTF8-KDDI UTF8-SoftBank].freeze

    # The engine for a pattern of `enc`: the Onigmo encoding ruby reads
    # it with.
    def engine_for(enc) = Onig::Enc.for(enc)

    # rb_reg_initialize_str and rb_reg_initialize: `source` compiled under
    # the option `bits`, as [encoding, bits, compiled, warnings]: the
    # pattern's encoding, the bits with the flags that ruby keeps next to
    # them (FIXEDENCODING when a character, an escape or the option fixed
    # the encoding), and the result of Regexp::Onig.compile. Ruby
    # preprocesses under the source's own encoding (BINARY under /n), and
    # the engine reads the text under the pattern's. RegexpError gives
    # the reason, then the pattern as written (rb_reg_raise_str).
    def compile(source, bits)
      enc = source.encoding
      if bits & NOENCODING != 0 && enc != Encoding::BINARY
        raise RegexpError, +"/.../n has a non escaped non ASCII character in non ASCII-8BIT script" unless source.ascii_only?

        enc = Encoding::BINARY
      end
      raise RegexpError, +"can't make regexp with dummy encoding" if enc.dummy?

      text, fixed = preprocess(source, enc, bits & EXTENDED != 0)
      encoding, fixed_bits = fixed_encoding(enc, fixed, bits)
      compiled, warnings = Onig.compile(text, fixed_bits & ENGINE_OPTIONS, engine_for(encoding))
      [encoding, fixed_bits, compiled, warnings]
    rescue RegexpError => e
      message = error_desc(e.message, source, source.encoding, bits)
      raise Onig::Failure.new(message, e.warnings) if e.is_a?(Onig::Failure)

      raise RegexpError, message
    end

    # The encoding a pattern read in `enc` takes when its preprocess
    # `fixed` one (or nil), and the option `bits` with FIXEDENCODING
    # where the encoding is fixed.
    def fixed_encoding(enc, fixed, bits)
      if fixed
        if (fixed != enc && bits & FIXEDENCODING != 0) || (fixed != Encoding::BINARY && bits & NOENCODING != 0)
          raise RegexpError, +"incompatible character encoding"
        end

        [fixed == Encoding::BINARY ? enc : fixed, bits | FIXEDENCODING]
      elsif bits & FIXEDENCODING == 0
        [Encoding::US_ASCII, bits]
      else
        [enc, bits]
      end
    end

    # rb_reg_prepare_enc: the encoding a match of a subject of
    # `text_encoding` (`ascii`: all its bytes below 128) reads a pattern
    # in, when the pattern's own is `encoding`, and the warning ruby gives
    # of a /n pattern read as characters: [encoding, warning or nil]. For a subject the pattern
    # cannot read, [nil, the Encoding::CompatibilityError]: the match
    # raises it from its own frame (this file is plain Ruby, so it has no
    # frame to hide).
    def prepared_encoding(encoding, bits, text_encoding, ascii)
      return [encoding, nil] if encoding == text_encoding
      return [encoding, nil] if ascii && encoding == Encoding::US_ASCII

      return [nil, incompatible(encoding, text_encoding)] unless text_encoding.ascii_compatible?
      if bits & FIXEDENCODING != 0
        return [nil, incompatible(encoding, text_encoding)] unless encoding.ascii_compatible? && ascii

        return [encoding, nil]
      end
      if bits & NOENCODING != 0 && text_encoding != Encoding::BINARY && !ascii
        return [text_encoding, "historical binary regexp match /.../n against #{text_encoding} string"]
      end

      [text_encoding, nil]
    end

    def incompatible(encoding, text_encoding)
      Encoding::CompatibilityError.new(
        "incompatible encoding regexp match (#{inspect_name(encoding)} regexp with #{inspect_name(text_encoding)} string)"
      )
    end

    # rb_enc_inspect_name.
    def inspect_name(enc) = enc == Encoding::BINARY ? +"BINARY (ASCII-8BIT)" : enc.name

    # rb_reg_prepare_re: the pattern `source` (of a Regexp with the
    # option `bits`) compiled again for a subject read in `enc`, as
    # [compiled, warnings]. A text that refuses is an ArgumentError, and
    # a text the engine refuses a RegexpError naming the Regexp
    # (rb_reg_raise).
    def recompile(source, bits, encoding, enc)
      begin
        text, = preprocess(source, enc, bits & EXTENDED != 0)
      rescue RegexpError => e
        raise ArgumentError, "regexp preprocess failed: #{e.message}"
      end
      begin
        Onig.compile(text, bits & ENGINE_OPTIONS, engine_for(enc))
      rescue RegexpError => e
        shown = desc(source, encoding, bits)
        raise RegexpError, (c_text(e.message) << ": " << shown.b).force_encoding(shown.encoding)
      end
    end

    # An engine message as ruby formats it, a C string: up to its first NUL.
    def c_text(message) = message.b[/\A[^\0]*/]

    # The encoding a reader of messages and inspect sees.
    def result_encoding = Encoding.default_internal || Encoding.default_external

    # rb_enc_reg_error_desc: `message`, then the pattern `source` (read in
    # `enc`) as written between slashes with its option letters, in
    # `enc`.
    def error_desc(message, source, enc, bits)
      out = c_text(message)
      out << ": /" << expr_str(source, enc, result_encoding, "/") << "/" << option_letters(bits)
      out.force_encoding(enc)
    end

    # rb_reg_desc: what Regexp#inspect shows of a pattern `source` of
    # `encoding` with the option `bits`.
    def desc(source, encoding, bits)
      out = "/".b
      out << expr_str(source, encoding, result_encoding, "/") << "/" << option_letters(bits)
      out << "n" if bits & NOENCODING != 0
      out.force_encoding(encoding.ascii_compatible? ? encoding : Encoding::US_ASCII)
    end

    # option_to_str.
    def option_letters(bits)
      "#{bits & MULTILINE != 0 ? 'm' : ''}#{bits & IGNORECASE != 0 ? 'i' : ''}#{bits & EXTENDED != 0 ? 'x' : ''}"
    end

    OPTION_BITS = { "m" => MULTILINE, "i" => IGNORECASE, "x" => EXTENDED }.freeze

    # rb_reg_str_with_term: Regexp#to_s of a pattern `source` of `encoding`
    # with the option `bits`. A source that is one `(?opts-opts:...)`
    # group (or starts with `(?opts)` runs) folds its letters into the
    # options when the engine takes the group's body alone. The last of
    # the letters `a`, `d` and `u` stays a letter of the result.
    def str_with_term(source, encoding, bits, term)
      bytes = source.b
      options = bits
      range_letter = nil
      at = 0
      len = bytes.bytesize
      while len >= 4 && bytes.getbyte(at) == 0x28 && bytes.getbyte(at + 1) == 0x3f && encoding.ascii_compatible?
        folded = options
        at += 2
        len -= 2
        while len > 0
          letter = bytes.getbyte(at).chr
          if (bit = OPTION_BITS[letter])
            folded |= bit
          elsif RANGE_LETTERS.include?(letter)
            range_letter = letter
          else
            break
          end
          at += 1
          len -= 1
        end
        if len > 1 && bytes.getbyte(at) == 0x2d
          at += 1
          len -= 1
          while len > 0 && (bit = OPTION_BITS[bytes.getbyte(at).chr])
            folded &= ~bit
            at += 1
            len -= 1
          end
        end
        if bytes.getbyte(at) == 0x29
          len -= 1
          at += 1
          options = folded
          next
        end
        ok = false
        if bytes.getbyte(at) == 0x3a && bytes.getbyte(at + len - 1) == 0x29
          at += 1
          len -= 2
          begin
            text, fixed = preprocess(bytes.byteslice(at, len), encoding, folded & EXTENDED != 0)
            if fixed.nil? || fixed == encoding
              Onig.compile(text, folded & ENGINE_OPTIONS, engine_for(encoding))
              ok = true
            end
          rescue RegexpError
            ok = false
          end
        end
        if ok
          options = folded
        else
          options = bits
          range_letter = nil
          at = 0
          len = bytes.bytesize
        end
        break
      end
      head = +"(?"
      head << option_letters(options)
      head << range_letter if range_letter
      head << "-" << option_letters(~options) if options & ENGINE_OPTIONS != ENGINE_OPTIONS
      head << ":"
      # rb_str_buf_cat2 writes the ASCII around the source as characters
      # of the pattern's encoding, two or four bytes each in UTF-16 or
      # UTF-32.
      wide = !encoding.ascii_compatible?
      out = (wide ? head.encode(encoding) : head).b
      # A comment that the end of the pattern ends would take the `)`.
      body = bytes.byteslice(at, len)
      comment = trailing_comment_start(body, encoding, options)
      out << expr_str(body.byteslice(0, comment), encoding, nil, term)
      if comment < len
        out << expr_str(body.byteslice(comment, len - comment), encoding, nil, term)
        out << (wide ? "\n".encode(encoding).b : "\n")
      end
      out << (wide ? ")".encode(encoding).b : ")")
      out.force_encoding(encoding)
    end

    # The letters that choose which characters `\w`, `\d`, `\s` and the
    # POSIX brackets match.
    RANGE_LETTERS = %w[a d u].freeze

    # embeddable_option_p
    def group_letter?(char, inverse) = OPTION_BITS.key?(char) || (!inverse && RANGE_LETTERS.include?(char))

    # rb_reg_trailing_comment_start: the index in `bytes` (the source of a
    # pattern of `encoding` with the option `bits`) of a `#` comment that
    # no line end closes, or the length of `bytes`. The `x` option of
    # each group decides where a `#` starts a comment.
    def trailing_comment_start(bytes, encoding, bits)
      reader = TrailingComment.new(bytes, encoding)
      reader.start(bits & EXTENDED != 0)
    end

    # The walk of rb_reg_trailing_comment_start over the characters of a
    # pattern.
    class TrailingComment
      def initialize(bytes, encoding)
        @s = bytes
        @size = bytes.bytesize
        @reader = Onig::Enc.reader(encoding)
        @p = 0
      end

      def start(extended)
        groups = []
        depth = 0
        first = 0
        while @p < @size
          from = @p
          c = shift
          if c == "\\"
            escape
            first = 0
          elsif depth > 0
            if c == "["
              depth += 1
              first = 1
            elsif c == "]" && first == 0
              depth -= 1
            elsif c == "^" && first == 1
              first = 2
            else
              first = 0
            end
          elsif c == "["
            depth = 1
            first = 1
          elsif c == "#"
            next unless extended

            loop do
              return from if @p >= @size
              break if shift == "\n"
            end
          elsif c == "("
            inner = group(extended)
            next if inner == :comment
            if inner.is_a?(Array)
              extended = inner[0]
              next
            end
            groups << extended
            extended = inner
          elsif c == ")" && !groups.empty?
            extended = groups.pop
          end
        end
        @size
      end

      # next_char: the character at @p when it is ASCII, else nil.
      def shift
        len = @reader.precise_mbclen(@s, @p)
        if len <= 0
          @p += 1
          return nil
        end
        code = @reader.mbc_to_code(@s, @p, @size)
        @p += len
        code < 0x80 ? code.chr : nil
      end

      # The rest of an escape, whose backslash was just read: `\\cX`,
      # `\\C-X` and `\\M-X` can contain another escape.
      def escape
        while @p < @size
          c = shift
          if c == "c" || (c == "C" || c == "M") && shift == "-"
            next if shift == "\\"
          end
          break
        end
      end

      # What follows a `(`: :comment for a `(?#...)`, an Array of the new
      # `x` option for an `(?opts)`, else the `x` option in the group.
      def group(extended)
        back = @p
        if shift == "?" && @p < @size
          case (c = shift)
          when "#"
            while @p < @size && (c = shift) != ")"
              shift if c == "\\" && @p < @size
            end
            return :comment
          when "<"
            unless @p < @size && ["=", "!"].include?(shift)
              nil while @p < @size && shift != ">"
              back = @p
            end
          when "'"
            nil while @p < @size && shift != "'"
            back = @p
          else
            inner = letters(c, extended)
            return inner unless inner.nil?
          end
        end
        @p = back
        extended
      end

      # The option letters of a group from `c` on: the group's `x` option
      # as `group` gives it, or nil for a group of another kind.
      def letters(c, extended)
        inverse = false
        any = false
        while c == "-" || Pattern.group_letter?(c, inverse)
          any = true
          inverse = true if c == "-"
          extended = !inverse if c == "x"
          break if @p >= @size

          c = shift
        end
        return extended if c == ":"

        [extended] if c == ")" && any
      end
    end

    # rb_reg_expr_str: `text` as a message or inspect shows it between
    # `term`s. It is read under `enc`; `resenc` is the encoding that the
    # reader sees (nil for none). Text that is in a valid ASCII-compatible
    # encoding, all printable, with no bare `term` and no non-ASCII
    # character that a reader cannot show, goes as it is. Otherwise an
    # escape keeps its next character, a bare `term` gets a backslash, a
    # character past ASCII is written as \uXXXX (or \xHH) when there is a
    # reader, a character that is not printable and not a space as \xHH,
    # and the others as they are. "Printable" and "space" are the
    # encoding's own classes. The result is bytes; the caller sets the encoding.
    # A nil `term` escapes nothing for it.
    def expr_str(text, enc, resenc, term)
      term_byte = term ? term.ord : -1
      bytes = text.b
      onig = Onig::Enc.reader(enc)
      compat = enc.ascii_compatible?
      n = bytes.bytesize
      need_escape = !(compat && bytes.dup.force_encoding(enc).valid_encoding?)
      i = 0
      while !need_escape && i < n
        c = bytes.getbyte(i)
        if c >= 0x80
          need_escape = true unless enc == resenc
          i += onig.mbclen(bytes, i)
        elsif c != term_byte && onig.code_ctype?(c, Onig::CType::PRINT)
          i += 1
        else
          need_escape = true
        end
      end
      return bytes unless need_escape
    
      out = "".b
      i = 0
      while i < n
        c, clen = onig.ascget(bytes, i, compat)
        if c == 0x5c && i + clen < n
          m = clen + onig.mbclen(bytes, i + clen)
          out << bytes.byteslice(i, m)
          i += m
          next
        elsif c.nil?
          clen = onig.precise_mbclen(bytes, i)
          if clen <= 0
            out << format("\\x%02X", bytes.getbyte(i))
            clen = 1
          elsif resenc
            out << escaped_char(onig.mbc_to_code(bytes, i, n), onig.unicode?)
          else
            out << bytes.byteslice(i, clen)
          end
        elsif c == term_byte
          out << "\\" << bytes.byteslice(i, clen)
        elsif onig.code_ctype?(c, Onig::CType::PRINT)
          out << bytes.byteslice(i, clen)
        elsif !onig.code_ctype?(c, Onig::CType::SPACE)
          out << format("\\x%02X", c)
        else
          out << bytes.byteslice(i, clen)
        end
        i += clen
      end
      out
    end
    
    # rb_str_buf_cat_escaped_char, for a character past ASCII.
    def escaped_char(code, unicode)
      if unicode
        code < 0x10000 ? format("\\u%04X", code) : format("\\u{%X}", code)
      else
        code < 0x100 ? format("\\x%02X", code) : format("\\x{%X}", code)
      end
    end
    
    # rb_reg_preprocess: the text that the engine compiles for `source`
    # read in `enc`, and the encoding that its characters and escapes fix,
    # or nil: [text (BINARY), fixed]. Ruby decodes the `\u` escapes and the
    # byte escapes that give a character past ASCII, writes each comment as
    # an empty `(?#)`, and keeps the rest as written. RegexpError contains
    # only the reason.
    def preprocess(source, enc, extended)
      scan = Preprocess.new(source.b, enc)
      scan.walk(extended, false)
      fixed = scan.fixed
      fixed = enc if scan.property && fixed.nil?
      [scan.buf, fixed]
    end

    # unescape_nonascii0 and the escapes it reads, over a pattern's bytes.
    class Preprocess
      attr_reader :buf, :fixed, :property

      def initialize(bytes, enc)
        @s = bytes
        @b = bytes.bytes
        @end = @b.size
        @enc = enc
        @fixed = enc.ascii_compatible? ? nil : enc
        @property = false
        @p = 0
        @buf = "".b
      end

      # The pattern from @p on; with `recurse`, only up to the `)` that
      # closes the group whose `(` was just read.
      def walk(extended, recurse)
        in_class = 0
        parens = 1
        while @p < @end
          len = char_len(@p)
          if len > 1 || @b[@p] >= 0x80
            multibyte(@p, len)
            next
          end
          c = @b[@p]
          @p += 1
          case c
          when 0x5c then escape
          when 0x23
            if extended && in_class.zero?
              while @p < @end
                c = @b[@p]
                @p += 1
                break if c == 0x0a

                fix(@enc, "non ASCII character in UTF-8 regexp") if c >= 0x80
              end
              @buf << "(?#)"
            else
              @buf << c
            end
          when 0x5b
            in_class += 1
            @buf << c
          when 0x5d
            in_class -= 1 if in_class.positive?
            @buf << c
          when 0x29
            @buf << c
            return if in_class.zero? && recurse && (parens -= 1).zero?
          when 0x28
            if in_class.zero? && @p + 1 < @end && @b[@p] == 0x3f
              if @b[@p + 1] == 0x23
                comment
                next
              end
              parens += 1 if recurse
              changed = option_group(extended)
              if changed == :group
                @buf << c
                walk(!extended, true)
                parens -= 1 if recurse
                next
              end
              extended = changed unless changed.nil?
            elsif in_class.zero? && recurse
              parens += 1
            end
            @buf << c
          else
            @buf << c
          end
        end
      end

      # `(?opts:` or `(?opts)` at @p - 1 flipping the extended flag:
      # :group for a group that flips it until its `)`, the new flag for
      # the rest of the pattern, or nil for no change.
      def option_group(extended)
        invert = false
        local = 0
        s = @p + 1
        while s < @end
          case @b[s]
          when 0x78 then local = invert ? -1 : 1
          when 0x2d then invert = true
          when 0x3a, 0x29
            return nil if local.zero? || (local == -1 && !extended) || (local == 1 && extended)
            return :group if @b[s] == 0x3a

            return local == 1
          else return nil unless Pattern.group_letter?(@b[s].chr, invert)
          end
          s += 1
        end
        nil
      end

      # `(?#...)`, written as `(?#)`; one without its `)` is kept, so the
      # engine reports the error.
      def comment
        orig = @p
        while @p < @end
          c = @b[@p]
          @p += 1
          if c == 0x29
            @buf << "(?#)"
            return
          elsif c >= 0x80 || c == 0x5c
            @p -= 1 if c >= 0x80
            len = char_len(@p)
            fix(@enc, "non ASCII character in UTF-8 regexp") if @p < @end && @b[@p] >= 0x80
            @p += len
          end
        end
        @p = orig
        @buf << 0x28
      end

      def multibyte(at, len)
        @buf << @s.byteslice(at, len)
        @p = at + len
        fix(@enc, "non ASCII character in UTF-8 regexp")
      end

      def escape
        raise RegexpError, +"too short escape sequence" if @p == @end

        len = char_len(@p)
        # A backslash before a character past ASCII keeps both.
        return multibyte(@p - 1, len + 1) if len > 1 || @b[@p] >= 0x80

        c = @b[@p]
        @p += 1
        case c
        when 0x31..0x37
          # A backreference or an octal escape of ASCII stays as written.
          digits = @b[@p - 1, 3].take_while { |x| x.between?(0x30, 0x37) }
          return asis(c) if digits.pack("C*").to_i(8) <= 0o177

          escaped_nonascii
        when 0x30, 0x78, 0x63, 0x43, 0x4d then escaped_nonascii
        when 0x75 then unicode
        when 0x70, 0x50
          @property = true if @fixed.nil?
          asis(c)
        else asis(c)
        end
      end

      def asis(c)
        @buf << 0x5c << c
      end

      # The byte escape at @p - 2: kept as written in a US-ASCII pattern,
      # else the character of the encoding it names.
      def escaped_nonascii
        @p -= 2
        if @enc == Encoding::US_ASCII
          start = @p
          _, @p = Pattern.escaped_byte(@b, @p)
          @buf << @s.byteslice(start, @p - start)
          return
        end
        max = Pattern.mbmaxlen(@enc)
        byte, @p = Pattern.escaped_byte(@b, @p)
        bytes = [byte]
        while bytes.size < max && Pattern.needs_more?(bytes, @enc)
          byte, @p = Pattern.escaped_byte(@b, @p)
          bytes << byte
        end
        raise RegexpError, +"invalid multibyte escape" if Pattern.invalid?(bytes, @enc)

        if bytes.size > 1 || bytes[0] >= 0x80
          @buf << bytes.pack("C*")
          fix(@enc, "escaped non ASCII character in UTF-8 regexp")
        else
          @buf << format("\\x%02X", bytes[0])
        end
      end

      # `\uHHHH` and `\u{H HH ...}`.
      def unicode
        raise RegexpError, +"too short escape sequence" if @p == @end

        if @b[@p] == 0x7b
          @p += 1
          unicode_list
          raise RegexpError, +"invalid Unicode list" if @p == @end || @b[@p] != 0x7d

          @p += 1
        else
          raise RegexpError, +"invalid Unicode escape" if @end < @p + 4 || !@b[@p, 4].all? { |x| Pattern.hex_byte?(x) }

          utf8(@s.byteslice(@p, 4).to_i(16))
          @p += 4
        end
      end

      def unicode_list
        p = @p
        p += 1 while p < @end && space?(@b[p])
        any = false
        loop do
          start = p
          p += 1 while p < @end && Pattern.hex_byte?(@b[p])
          break if p == start
          raise RegexpError, +"invalid Unicode range" if p - start > 6

          utf8(@s.byteslice(start, p - start).to_i(16))
          any = true
          p += 1 while p < @end && space?(@b[p])
        end
        raise RegexpError, +"invalid Unicode list" unless any

        @p = p
      end

      # append_utf8: a code point below 128 as `\xHH`, any other as its
      # UTF-8 bytes, which fix the pattern to UTF-8.
      def utf8(code)
        raise RegexpError, +"invalid Unicode range" if code.between?(0xd800, 0xdfff) || code > 0x10ffff

        if code < 0x80
          @buf << format("\\x%02X", code)
        else
          @buf << [code].pack("U").b
          if @fixed.nil?
            @fixed = Encoding::UTF_8
          elsif @fixed != Encoding::UTF_8
            raise RegexpError, +"UTF-8 character in non UTF-8 regexp"
          end
        end
      end

      def fix(encoding, message)
        if @fixed.nil?
          @fixed = encoding
        elsif @fixed != encoding
          raise RegexpError, message
        end
      end

      # rb_enc_precise_mbclen at `at`, refused when no character starts there.
      def char_len(at)
        len = Onig::Enc.reader(@enc).precise_mbclen(@s, at)
        raise RegexpError, +"invalid multibyte character" if len <= 0

        len
      end

      def space?(x) = x == 0x20 || x.between?(0x09, 0x0d)
    end

    # rb_enc_mbmaxlen
    def mbmaxlen(enc) = Onig::Enc.reader(enc).max_len

    # MBCLEN_NEEDMORE_P: whether `bytes` are the start of a character of
    # `enc` that more bytes complete.
    def needs_more?(bytes, enc) = Onig::Enc.reader(enc).precise_mbclen(bytes.pack("C*"), 0) < -1

    # MBCLEN_INVALID_P: `bytes` are neither a character nor the start of one.
    def invalid?(bytes, enc) = Onig::Enc.reader(enc).precise_mbclen(bytes.pack("C*"), 0) == -1

    # One `\M-X` / `\C-X` / `\cX` run at `i` as [byte, index past it].
    def escaped_byte(b, i)
      raise RegexpError, +"too short escaped multibyte character" unless b[i] == 0x5c

      i += 1
      meta = false
      ctrl = false
      code = nil
      while code.nil?
        c = b[i]
        raise RegexpError, +"too short escape sequence" if c.nil?

        i += 1
        ch = c.chr
        if BYTE_ESCAPES.key?(ch)
          code = BYTE_ESCAPES[ch]
        elsif ch >= +"0" && ch <= +"7"
          i -= 1
          code = 0
          n = 0
          while n < 3 && b[i] && b[i] >= 0x30 && b[i] <= 0x37
            code = code * 8 + (b[i] - 0x30)
            i += 1
            n += 1
          end
        elsif ch == +"x"
          code = 0
          n = 0
          while n < 2 && b[i] && hex_byte?(b[i])
            code = code * 16 + b[i].chr.to_i(16)
            i += 1
            n += 1
          end
          raise RegexpError, +"invalid hex escape" if n < 1
        elsif ch == +"M"
          raise RegexpError, +"duplicate meta escape" if meta

          meta = true
          following = b[i + 1]
          raise RegexpError, +"too short meta escape" unless b[i] == 0x2d && following && following < 0x80

          i += 1
          if following == 0x5c
            i += 1
          else
            i += 1
            code = following
          end
        elsif ch == +"C" || ch == +"c"
          if ch == +"C"
            raise RegexpError, +"too short control escape" unless b[i] == 0x2d

            i += 1
          end
          raise RegexpError, +"duplicate control escape" if ctrl

          ctrl = true
          following = b[i]
          raise RegexpError, +"too short control escape" unless following && following < 0x80

          i += 1
          code = following unless following == 0x5c
        else
          raise RegexpError, +"unexpected escape sequence"
        end
      end
      raise RegexpError, +"invalid escape code" if code > 0xff

      code &= 0x1f if ctrl
      code |= 0x80 if meta
      [code, i]
    end

    def hex_byte?(x)
      (x >= 0x30 && x <= 0x39) || (x >= 0x41 && x <= 0x46) || (x >= 0x61 && x <= 0x66)
    end

  end
  private_constant :Pattern
end
