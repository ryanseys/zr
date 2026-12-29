# frozen_string_literal: true

# Array#pack and String#unpack: a template of directives, each with
# an optional count or `*`, over bytes.
#
# kernel/pack.rb packs and unpacks a template of plain directives over
# elements that are what a directive wants. The methods here go through a
# template that needs more: a conversion of an element, an error, or one of
# the directives `M`, `u`, `p`, `P`, `R`, `r`, `x!` and `@!`.
module Packing
  Primitive.attr! :hidden

  # The directives of pack that take a number for each count.
  INTEGERS = "cCsSiIlLqQjJnNvVUw".freeze
  FLOATS = "dDEGfFeg".freeze
  private_constant :INTEGERS, :FLOATS

  # The bytes a space is written with, the modifiers that follow a
  # directive, and the star and the digits a count is written in.
  SPACE = [32, 9, 10, 11, 12, 13].freeze
  NATIVE = "sSiIlLqQjJ".freeze
  MODIFIERS = [60, 62, 95, 33].freeze     # < > _ !
  STAR = 42
  LONG_MAX = 0x7FFF_FFFF_FFFF_FFFF
  DIGIT_0 = 48
  DIGIT_9 = 57
  private_constant :SPACE, :NATIVE, :MODIFIERS, :STAR, :LONG_MAX, :DIGIT_0, :DIGIT_9

  # pack_alignof on this machine: the alignment of each type that `x!`
  # and `@!` take, and of a native `l` or `L` (a C long).
  ALIGNMENTS = { "c" => 1, "C" => 1, "s" => 2, "S" => 2, "i" => 4, "I" => 4, "l" => 4, "L" => 4, "q" => 8, "Q" => 8,
                 "j" => 8, "J" => 8, "n" => 2, "v" => 2, "N" => 4, "V" => 4, "f" => 4, "F" => 4, "e" => 4, "g" => 4,
                 "d" => 8, "D" => 8, "E" => 8, "G" => 8, "p" => 8, "P" => 8 }.freeze
  NATIVE_LONG = 8
  ULONG_MAX = 0xFFFF_FFFF_FFFF_FFFF
  private_constant :ALIGNMENTS, :NATIVE_LONG, :ULONG_MAX

  # Yields each directive of the template as it reads it, as
  # pack_pack and pack_unpack do: a directive, its count (nil for none,
  # :all for `*`), big?, and its text in the template for kernel/pack.rb, with
  # the byte after it. A bad modifier or count raises only once the directives
  # before it are done, and the caller refuses an unknown directive where it
  # is.
  #
  # Read by its bytes, as `template[i]` would make a String of every byte.
  def self.each_directive(template)
    must_be_ascii(template)
    # The bytes as they were: the caller sees a conversion that changes
    # the template.
    template = template.dup unless template.frozen?
    i = 0
    size = template.bytesize
    while i < size
      b = template.getbyte(i)
      i += 1
      next if Primitive.zr_table_member_p(SPACE, b)
      # skip_blank: `#` starts a comment to the end of the line.
      if b == 35
        i += 1 while i < size && template.getbyte(i) != 10
        next
      end

      # The directive's byte: a byte of a multibyte character is no directive.
      start = i - 1
      c = template.byteslice(start, 1)
      # `x!` and `@!` (ruby 4.1) align the position to a number of bytes,
      # or to a type's alignment, and take no count.
      if (b == 120 || b == 64) && i < size && template.getbyte(i) == 33
        alignment, i = alignment_at(template, i + 1, size)
        yield b == 120 ? +"x!" : +"@!", alignment, nil, template.byteslice(start, i - start + 1)
        next
      end
      big = nil
      native = false
      # pack_modifiers checks each modifier against the directive first.
      while i < size && Primitive.zr_table_member_p(MODIFIERS, template.getbyte(i))
        m = template.getbyte(i)
        raise ArgumentError, "'#{m.chr}' allowed only after types #{NATIVE}" unless NATIVE.include?(c)
        if m == 62 || m == 60
          raise RangeError, +"Can't use both '<' and '>'" unless big.nil?

          big = m == 62
        end
        native = true if m == 95 || m == 33
        i += 1
      end
      raise ArgumentError, +"% is not supported" if c == +"%"
      c = c == +"L" ? +"Q" : +"q" if native && (c == +"L" || c == +"l")
      count = nil
      if i < size && template.getbyte(i) == STAR
        count = :all
        i += 1
      elsif i < size && template.getbyte(i) >= DIGIT_0 && template.getbyte(i) <= DIGIT_9
        count = 0
        while i < size && template.getbyte(i) >= DIGIT_0 && template.getbyte(i) <= DIGIT_9
          count = (count * 10) + (template.getbyte(i) - DIGIT_0)
          i += 1
        end
        # STRTOUL into a long: a count past LONG_MAX is out of range.
        raise RangeError, +"pack length too big" if count > LONG_MAX
      end
      yield c, count, big, template.byteslice(start, i - start + 1)
    end
    nil
  end

  # rb_must_asciicompat: pack_pack and pack_unpack read the template as ASCII.
  def self.must_be_ascii(template)
    return if template.encoding.ascii_compatible?

    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{template.encoding}"
  end

  # pack_alignment_size: the alignment after `x!` or `@!`, as digits or
  # as a type with its modifiers, and the index after it.
  def self.alignment_at(template, i, size)
    if i < size && template.getbyte(i) >= DIGIT_0 && template.getbyte(i) <= DIGIT_9
      n = 0
      while i < size && template.getbyte(i) >= DIGIT_0 && template.getbyte(i) <= DIGIT_9
        n = (n * 10) + (template.getbyte(i) - DIGIT_0)
        i += 1
      end
      raise RangeError, +"invalid alignment" if n.zero? || n > ULONG_MAX

      return [n, i]
    end
    raise ArgumentError, +"missing alignment" if i >= size

    type = template.getbyte(i)
    i += 1
    native = false
    endian = false
    while i < size && Primitive.zr_table_member_p(MODIFIERS, template.getbyte(i))
      m = template.getbyte(i)
      raise ArgumentError, "'#{m.chr}' allowed only after types #{NATIVE}" unless NATIVE.include?(type.chr)
      if m == 62 || m == 60
        raise RangeError, +"Can't use both '<' and '>'" if endian

        endian = true
      else
        native = true
      end
      i += 1
    end
    raise ArgumentError, +"endian modifier is not allowed for alignment" if endian

    alignment = native && (type == 108 || type == 76) ? NATIVE_LONG : ALIGNMENTS[type.chr]
    raise ArgumentError, unknown_directive("alignment", type, template) unless alignment

    [alignment, i]
  end

  # pack_align_pad: the bytes that move `pos` to the next multiple of
  # `alignment` counted from `base`.
  def self.align_pad(pos, base, alignment)
    return 0 if alignment <= 1
    raise RangeError, +"alignment too big" if alignment > LONG_MAX

    mod = (pos - base) % alignment
    mod.zero? ? 0 : alignment - mod
  end

  # The LEB128 bytes of `n` (R, r), as pack_pack writes them: as many
  # 7-bit groups as the magnitude takes, one more for a signed value
  # whose top group is full, in two's complement over the groups.
  def self.leb128(n, signed)
    raise ArgumentError, +"can't encode negative numbers in ULEB128" if !signed && n.negative?

    bits = n.abs.bit_length
    groups = (bits + 6) / 7
    if groups.zero?
      groups = 1
    elsif signed && (bits % 7).zero?
      groups += 1
    end
    value = n % (1 << (7 * groups))
    out = "".b
    groups.times do |g|
      byte = (value >> (7 * g)) & 0x7F
      out << (g < groups - 1 ? byte | 0x80 : byte)
    end
    out
  end

  # The value of the LEB128 bytes of `bytes` from `from` up to `to`.
  def self.leb128_value(bytes, from, to, signed)
    value = 0
    (from...to).each_with_index { |at, g| value |= (bytes.getbyte(at) & 0x7F) << (7 * g) }
    width = 7 * (to - from)
    signed && value[width - 1] == 1 ? value - (1 << width) : value
  end

  # NOT_BUFFER: a String to pack that is the buffer itself.
  def self.not_buffer(value, buffer)
    raise ArgumentError, +"cannot pack buffer object into itself" if value.equal?(buffer)

    value
  end

  # Quoted printable, as CRuby's qpencode writes it: a byte outside the
  # printable ASCII range, but for tab and newline, and `=` itself,
  # become `=XX`; a space or tab before a newline takes a soft break; a
  # line past `count` characters breaks after the one that passed it;
  # a last line with anything on it ends with a soft break.
  # unknown_directive: a printable directive as itself, any other byte as
  # `\xNN`; a template with an unprintable character quoted as
  # rb_str_quote_unprintable quotes it: as inspect does, but NUL as `\0`
  # and DEL as `\c?`.
  def self.unknown_directive(kind, byte, template)
    shown = byte.between?(32, 126) ? byte.chr : format("\\x%02x", byte)
    # A template in an encoding that a message cannot show is quoted too.
    foreign = !template.ascii_only? && template.encoding != (Encoding.default_internal || Encoding.default_external)
    if foreign || template.each_char.any? { |ch| !ch.match?(/[[:print:]]/) }
      template = template.inspect[1..-2].split("\\u0000", -1).join("\\0").split("\\u007F", -1).join("\\c?")
    end
    message = "unknown #{kind} directive '#{shown}' in '#{template}'"
    message.ascii_only? ? message.b : message
  end

  def self.quoted_printable(bytes, count)
    len = count.nil? || count == :all || count <= 1 ? 72 : count
    out = "".b
    n = 0
    prev = nil
    bytes.each_byte do |byte|
      if byte > 126 || (byte < 32 && byte != 10 && byte != 9) || byte == 61
        out << format("=%02X", byte)
        n += 3
        prev = nil
      elsif byte == 10
        out << "=\n" if prev == 32 || prev == 9
        out << "\n"
        n = 0
        prev = byte
      else
        out << byte.chr
        n += 1
        prev = byte
      end
      if n > len
        out << "=\n"
        n = 0
        prev = 10
      end
    end
    out << "=\n" if n > 0
    out
  end

  # unpack's `M`: `=XX` is a byte, `=` before a line end (LF or CRLF) a
  # soft break. At the first `=` that is neither, the rest of the text,
  # from that `=`, is kept as it is.
  def self.decode_quoted_printable(text)
    out = "".b
    size = text.bytesize
    i = 0
    kept = 0
    while i < size
      if text.getbyte(i) == 61
        i += 1
        break if i == size

        i += 1 if i + 1 < size && text.getbyte(i) == 13 && text.getbyte(i + 1) == 10
        if text.getbyte(i) != 10
          high = hex_digit(text.getbyte(i))
          break if high.nil?

          i += 1
          break if i == size

          low = hex_digit(text.getbyte(i))
          break if low.nil?

          out << ((high << 4) | low)
        end
      else
        out << text.getbyte(i)
      end
      i += 1
      kept = i
    end
    out << text.byteslice(kept, size - kept)
  end

  def self.hex_digit(b)
    n = b.chr.to_i(36)
    n = -1 if n.zero? && b != 48
    n.between?(0, 15) ? n : nil
  end
  private_class_method :quoted_printable, :decode_quoted_printable

  # The byte that an unpack starts at. A negative offset counts back from
  # the end (ruby 4.1).
  def self.from(text, offset)
    offset += text.bytesize if offset < 0
    raise ArgumentError, +"offset outside of string" if offset < 0 || offset > text.bytesize

    offset
  end

  # `n` bytes of `bytes` from `at` as a binary String of their own.
  def self.chunk(bytes, at, n)
    (bytes.byteslice(at, n) || "".b).force_encoding(Encoding::BINARY)
  end

  # Uuencoding: a line contains `count` bytes rounded down to a multiple
  # of three, and starts with its own length; each three bytes become
  # four characters of six bits over a space, with a zero as a
  # backquote.
  def self.uuencode(bytes, count)
    line = count.nil? || count == :all || count <= 2 ? 45 : (count < 63 ? count : 63) / 3 * 3
    out = +""
    i = 0
    while i < bytes.bytesize
      chunk = bytes.byteslice(i, line)
      out << uuchar(chunk.bytesize)
      j = 0
      while j < chunk.bytesize
        a = chunk.getbyte(j)
        b = chunk.getbyte(j + 1) || 0
        c = chunk.getbyte(j + 2) || 0
        out << uuchar(a >> 2) << uuchar(((a & 3) << 4) | (b >> 4)) << uuchar(((b & 15) << 2) | (c >> 6)) << uuchar(c & 63)
        j += 3
      end
      out << "\n"
      i += line
    end
    out
  end

  def self.uuchar(value)
    (value.zero? ? 0x60 : value + 0x20).chr
  end

  # pack.c's 'u': each line's length character, then groups of four
  # characters, until a byte that is no length character. A short group
  # reads as zeros; a checksum byte and the line end are skipped.
  # The decoded bytes, and how many bytes of `text` the decoding read.
  def self.uudecode(text)
    send = text.bytesize
    room = send * 3 / 4
    out = "".b
    total = 0
    s = 0
    uu = ->(byte) { byte && byte >= 0x20 && byte < 0x61 }
    while s < send && (c = text.getbyte(s)) > 0x20 && c < 0x61
      len = (c - 0x20) & 63
      s += 1
      total += len
      if total > room
        len -= total - room
        total = room
      end
      while len > 0
        mlen = len > 3 ? 3 : len
        a, b, c2, d = Array.new(4) do
          byte = s < send ? text.getbyte(s) : nil
          next 0 unless uu.(byte)

          s += 1
          (byte - 0x20) & 63
        end
        hunk = [((a << 2) | (b >> 4)) & 0xff, ((b << 4) | (c2 >> 2)) & 0xff, ((c2 << 6) | d) & 0xff]
        hunk.first(mlen).each { |byte| out << byte }
        len -= mlen
      end
      s += 1 if s < send && text.getbyte(s) != 13 && text.getbyte(s) != 10
      s += 1 if s < send && text.getbyte(s) == 13
      s += 1 if s < send && text.getbyte(s) == 10
    end
    [out, s]
  end
  private_class_method :uuencode, :uuchar, :uudecode

  # Packs the elements after the bytes of `out`, which it returns: a new
  # String, or the program's buffer, which its conversions can read and
  # change. The result is US-ASCII while every directive writes ASCII (`m`,
  # `M`, `u` and none at all), UTF-8 once a `U` widens that, and binary, or
  # what a buffer was, as soon as one directive writes arbitrary bytes.
  def self.pack(items, template, out)
    at = 0
    # `x!` aligns from where a buffer's own bytes end.
    base = out.bytesize
    associates = nil
    encoding = Encoding::US_ASCII
    # pack_pack: a conversion that changes the template stops the pack, at
    # the next byte of the template that it reads: a directive, or a space
    # after the last one.
    template_size = template.bytesize
    last = template.getbyte(-1)
    trailing = !last.nil? && (last == 32 || (last >= 9 && last <= 13))
    each_directive(template) do |c, count, big, text|
      raise RuntimeError, +"format string modified" if template.bytesize != template_size

      if c == +"U"
        encoding = Encoding::UTF_8 if encoding == Encoding::US_ASCII
      elsif !"mMu".include?(c)
        encoding = nil
      end

      taken = Primitive.zr_pack_directive(out, items, at, text)
      if taken
        at += taken
        next
      end

      case c
      when "x!", "@!"
        append(out, "\0" * align_pad(out.bytesize, c == +"@!" ? 0 : base, count))
      when "x", "@"
        # A count that no String has room for.
        raise NoMemoryError, +"failed to allocate memory"
      when "X"
        raise ArgumentError, +"X outside of string"
      when "a", "A", "Z", "H", "h", "B", "b", "m", "u"
        item = item_at(items, at)
        at += 1
        # StringValue: nil is an empty String for all of these but `m` and
        # `u`, and anything else goes through to_str.
        item = +"" if item.nil? && c != +"m" && c != +"u"
        item = not_buffer(Primitive.zr_str_operand(item), out)
        if c == +"u"
          append(out, uuencode(item.b, count))
        elsif !Primitive.zr_pack_directive(out, [item], 0, text)
          raise NoMemoryError, +"failed to allocate memory"
        end
      when "M"
        item = not_buffer(item_at(items, at), out)
        at += 1
        # rb_obj_as_string: a to_s that gives no String gives the default one.
        string = item.to_s
        string = Kernel.instance_method(:to_s).bind_call(item) unless string.is_a?(String)
        append(out, quoted_printable(string.b, count))
      when "p", "P"
        # `P`'s count is the least width of the one String it points at.
        if c == +"P"
          width = count.is_a?(Integer) ? count : 1
          string = pointed_at(item_at(items, at), out)
          raise ArgumentError, "too short buffer for P(#{string.bytesize} for #{width})" if string && string.bytesize < width
        end
        n = c == +"P" ? 1 : elements(items, at, count)
        n.times do
          string = pointed_at(item_at(items, at), out)
          at += 1
          (associates ||= []) << string
          Primitive.zr_pack_directive(out, [string.nil? ? 0 : Primitive.zr_str_bytes_address(string)], 0, +"Q")
        end
      else
        float = FLOATS.include?(c)
        raise ArgumentError, unknown_directive("pack", c.getbyte(0), template) unless float || INTEGERS.include?(c) || c == +"R" || c == +"r"

        one = big.nil? ? c : c + (big ? ">" : "<")
        # pack_pack converts each element as it comes to it, so a bad one
        # raises before the elements run out.
        elements(items, at, count).times do
          item = item_at(items, at)
          at += 1
          item = float ? float_item(item) : integer_item(item)
          pack_long(out, c, item) unless Primitive.zr_pack_directive(out, [item], 0, one)
        end
      end
    end
    raise RuntimeError, +"format string modified" if trailing && template.bytesize != template_size

    associate(out, associates) if associates
    encoding ? out.force_encoding(encoding) : out
  end

  # NEXTFROM: the element at `at`. A conversion can have shortened the Array.
  def self.item_at(items, at)
    raise ArgumentError, +"too few arguments" if at >= Primitive.zr_ary_len_m(items)

    Primitive.zr_ary_at_m(items, at)
  end

  # How many elements from `at` on a directive with this count takes.
  def self.elements(items, at, count)
    count == :all ? Primitive.zr_ary_len_m(items) - at : (count || 1)
  end

  # Appends bytes, whatever the encodings.
  def self.append(out, bytes)
    Primitive.zr_pack_directive(out, [bytes], 0, +"a*")
  end

  # The String that `p` or `P` packs a pointer to, or nil.
  def self.pointed_at(item, out)
    item.nil? ? nil : not_buffer(Primitive.zr_str_operand(item), out)
  end

  # The Integers that kernel/pack.rb has no bytes for: those of `R` and `r`,
  # a `w` past 62 bits, and what is out of the range of `U` and `w`.
  def self.pack_long(out, c, n)
    case c
    when "R", "r"
      append(out, leb128(n, c == +"r"))
    when "w"
      Primitive.zr_pack_directive(out, ber(n), 0, +"C*")
    when "U"
      # NUM2LONG first: a value outside a long raises its RangeError.
      Primitive.zr_index_operand_m(n)
      raise RangeError, +"pack(U): value out of range"
    end
  end

  # A pointer `p` or `P` packs keeps the Strings it points at alive, on
  # the packed String, where `unpack` finds them again.
  def self.associate(text, strings) = Primitive.zr_hidden_set(text, :__associated__, strings)

  def self.associated(text) = Primitive.zr_hidden_get(text, :__associated__)

  # associated_pointer: the String whose bytes sit at `address`.
  def self.pointed(associates, address)
    associates&.find { |text| text.is_a?(String) && Primitive.zr_str_bytes_address(text) == address } or
      raise ArgumentError, +"no associated pointer"
  end

  # An item for an integer directive: a Numeric truncated to an Integer,
  # or the value of `to_int` for any other object that has one.
  def self.integer_item(item)
    return item if item.is_a?(Integer)
    return Integer(item) if item.is_a?(Numeric)
    raise TypeError, no_implicit_conversion(item, "Integer") if item.nil? || !item.respond_to?(:to_int)

    int = item.to_int
    return int if int.is_a?(Integer)

    raise TypeError, cant_convert_gives(item, "Integer", :to_int, int)
  end

  # rb_to_float: a Numeric as a Float, and nothing else.
  def self.float_item(item)
    return item if item.is_a?(Float)
    # A Numeric that has no to_f of its own falls to the TypeError.
    return item.to_f if item.is_a?(Numeric) && item.respond_to?(:to_f)

    raise TypeError, cant_convert(item, "Float")
  end

  # The bytes of a `w`: seven bits in each, and a high bit on all but the last.
  def self.ber(n)
    raise ArgumentError, +"can't compress negative numbers" if n < 0

    bytes = [n & 127]
    n >>= 7
    while n > 0
      bytes.unshift((n & 127) | 128)
      n >>= 7
    end
    bytes
  end

  # pack.c's unpack_mode: all values, those that a block gets, or the first.
  UNPACK_ARRAY = 0
  UNPACK_BLOCK = 1
  UNPACK_ONE = 2
  private_constant :UNPACK_ARRAY, :UNPACK_BLOCK, :UNPACK_ONE

  # The values that the directives read from byte `base` on, or with `single`
  # those of the first directive that gives one. `@` and `X` count from the
  # String's start, as CRuby's do whatever the offset. A directive moves the
  # position over the bytes that it read, never past the end, which `^` and
  # `X` see. A block gets the values of each directive before the next one is
  # read, which can raise.
  def self.unpack(bytes, template, base, owner, single: false)
    mode = if single then UNPACK_ONE
           elsif block_given? then UNPACK_BLOCK
           else UNPACK_ARRAY
           end
    out = []
    at = base
    # pack_unpack_internal reads the template as it goes: an unknown
    # directive raises where it is, and unpack1 stops before a later one.
    each_directive(template) do |c, count, _, text|
      size = out.size
      at = Primitive.zr_unpack_directive(out, bytes, at, text, mode)
      failed = nil
      if at < 0
        # The directive read up to this byte, and gave its values so far.
        at = -1 - at
        case c
        when "x!", "@!"
          n = align_pad(at, c == +"@!" ? 0 : base, count)
          raise ArgumentError, c == +"@!" ? +"@ outside of string" : +"x outside of string" if n > bytes.bytesize - at

          at += n
        when "x", "X", "@"
          raise ArgumentError, "#{c} outside of string"
        when "m"
          raise ArgumentError, +"invalid base64"
        when "M"
          out << decode_quoted_printable(chunk(bytes, at, bytes.bytesize - at))
          at = bytes.bytesize
        when "u"
          decoded, read = uudecode(chunk(bytes, at, bytes.bytesize - at))
          out << decoded
          at += read
        when "p"
          n = count == :all ? nil : (count || 1)
          while (n.nil? || n > 0) && bytes.bytesize - at >= 8
            out << pointer_at(bytes, at, owner)
            at += 8
            n -= 1 if n
          end
        when "P"
          # `P`'s count is the maximum number of bytes to return from the String.
          if bytes.bytesize - at >= 8
            width = count == :all ? bytes.bytesize - at : (count || 1)
            string = pointer_at(bytes, at, owner)
            at += 8
            if string && width < string.bytesize
              string = string.byteslice(0, width).b
              associate(string, associated(owner))
            end
            out << string
          end
        when "U"
          failed = utf8_error(bytes, at)
        when "w", "R", "r"
          n = count == :all ? nil : (count || 1) - (out.size - size)
          at = unpack_long(out, bytes, at, c, n)
        else
          # A count of numbers for which no Array has room.
          raise NoMemoryError, +"failed to allocate memory" if INTEGERS.include?(c) || FLOATS.include?(c)
          raise ArgumentError, unknown_directive("unpack", c.getbyte(0), template)
        end
      end
      if block_given?
        out.each { |value| yield value }
        out.clear
      end
      raise ArgumentError, failed if failed
      break if single && !out.empty?
    end
    out
  end

  # The Integers of `w`, `R` and `r` from byte `at` on, up to `n`, or to the
  # end if `n` is nil: seven bits in each byte, and a high bit on each but the
  # last. Returns the byte after them. A value whose last byte still has the
  # high bit set is none, but for `R` and `r` with a count it is nil, and so
  # is each one that the count asks for past the end.
  def self.unpack_long(out, bytes, at, c, n)
    start = at
    while (n.nil? || n > 0) && at < bytes.bytesize
      b = bytes.getbyte(at)
      at += 1
      next if b >= 128

      out << (c == +"w" ? ber_value(bytes, start, at) : leb128_value(bytes, start, at, c == +"r"))
      start = at
      n -= 1 if n
    end
    return at if n.nil? || c == +"w"

    raise NoMemoryError, +"failed to allocate memory" if n > 1 << 28 && !Primitive.zr_memory_for_p(8 * n)
    n.times { out << nil }
    at
  end

  # The value of the bytes of a `w` from `from` up to `to`.
  def self.ber_value(bytes, from, to)
    value = 0
    while from < to
      value = (value << 7) | (bytes.getbyte(from) & 127)
      from += 1
    end
    value
  end

  # The String that `owner` packed a pointer to, at byte `at`, or nil for a
  # null pointer.
  def self.pointer_at(bytes, at, owner)
    address = Primitive.zr_unpack_plain(bytes, +"Q", at, true)
    address.zero? ? nil : pointed(associated(owner), address)
  end

  # What utf8_to_uv raises for the bytes at `at`, which are no character in
  # the forms of up to six bytes that the C reads.
  def self.utf8_error(bytes, at)
    lead = bytes.getbyte(at)
    n = lead & 0x40 == 0 ? nil : [0x20, 0x10, 0x08, 0x04, 0x02].index { |bit| lead & bit == 0 }
    return +"malformed UTF-8 character" if n.nil?

    n += 2
    left = bytes.bytesize - at
    return "malformed UTF-8 character (expected #{n} bytes, given #{left} bytes)" if n > left

    good = (1...n).all? { |k| bytes.getbyte(at + k) & 0xc0 == 0x80 }
    good ? +"redundant UTF-8 sequence" : +"malformed UTF-8 character"
  end
end

# A helper that CRuby has no module for: no program refers to it.
class Object
  private_constant :Packing
end

# CRuby writes these three in Ruby (its pack.rb), so they return their
# own parameters, under CRuby's names.
class Array
  def pack(fmt, buffer: nil)
    Primitive.attr! :ruby
    # The directives read the elements as the C does, never through a
    # subclass's size or [], and see a conversion that changes the Array.
    # With a buffer, packing starts at its bytes, so `@` counts from its
    # start, as CRuby packs into it.
    fmt = Primitive.zr_str_operand(fmt)
    unless buffer.nil?
      Packing.must_be_ascii(fmt)
      raise TypeError, "buffer must be String, not #{buffer.class}" unless buffer.is_a?(String)
      Primitive.zr_frozen_error(buffer) if Primitive.zr_modify_frozen_m(buffer)
    end
    Primitive.zr_pack_plain(self, fmt, buffer) || Packing.pack(self, fmt, buffer || "".b)
  end
end

class String
  # With a block, each value goes to it in sequence and the return value
  # is nil, as CRuby's unpack does.
  def unpack(fmt, offset: 0)
    Primitive.attr! :ruby
    fmt = Primitive.zr_str_operand(fmt)
    # The offset is a C long (NUM2LONG): a Float is cut, and any other value
    # converts with to_int.
    offset = Primitive.zr_index_operand_m(offset)
    unless block_given?
      values = Primitive.zr_unpack_plain(self, fmt, offset, false)
      return values if values

      Packing.must_be_ascii(fmt)
      bytes = plain
      return Packing.unpack(bytes, fmt, Packing.from(bytes, offset), self)
    end

    # A block that changes the String or the format stops the unpack
    # (UNPACK_PUSH, [Bug #22315]).
    Packing.must_be_ascii(fmt)
    bytes = plain
    size = Primitive.zr_str_bytesize(self)
    format_size = Primitive.zr_str_bytesize(fmt)
    Packing.unpack(bytes, fmt, Packing.from(bytes, offset), self) do |value|
      yield value
      raise RuntimeError, +"string modified" if Primitive.zr_str_bytesize(self) != size
      raise RuntimeError, +"format string modified" if Primitive.zr_str_bytesize(fmt) != format_size
    end
    nil
  end

  def unpack1(fmt, offset: 0)
    Primitive.attr! :ruby
    fmt = Primitive.zr_str_operand(fmt)
    offset = Primitive.zr_index_operand_m(offset)
    value = Primitive.zr_unpack_plain(self, fmt, offset, true)
    return value unless false.equal?(value)

    Packing.must_be_ascii(fmt)
    bytes = plain
    Packing.unpack(bytes, fmt, Packing.from(bytes, offset), self, single: true).first
  end
end
