# frozen_string_literal: true

# Derived from the C of CRuby (sprintf.c, missing/dtoa.c, vsnprintf.c; Ruby
# or BSD-2-Clause); see THIRD_PARTY_NOTICES.md.
module Zr::Kern
  # `format`, `sprintf` and `String#%` for arguments whose text needs no
  # code of the program: numbers, Strings, Symbols, nil, true and false. One
  # pass over the template writes the text into the frame, and the String is
  # made once, with the size that it needs.
  #
  # For any other argument, for each error and for each rare directive,
  # these functions return nil (false, further down), before anything has
  # happened that the program could see. The core's Formatter
  # (core/format.rb) then does the whole work from the start.

  # sprintf.c's `flags`: the five characters, and whether a width and a
  # precision were given.
  FORMAT_SHARP = 1
  FORMAT_MINUS = 2
  FORMAT_PLUS = 4
  FORMAT_ZERO = 8
  FORMAT_SPACE = 16
  FORMAT_WIDTH = 32
  FORMAT_PREC = 64

  # The largest width and precision that these functions take.
  FORMAT_FIELD_MAX = 1 << 16

  # The bytes of text that stay in the frame. A longer text gets memory of
  # its own while it grows.
  FORMAT_ROOM = 256

  # A template with its arguments, and the directive that is read now.
  class Template < Layout
    # The rest of the template.
    attr_accessor :at #: ptr
    attr_accessor :stop #: ptr
    attr_accessor :index #: word
    # The arguments, how many of them were taken in order, and whether one
    # was taken by its name.
    attr_accessor :argv #: ptr
    attr_accessor :argc #: word
    attr_accessor :used #: word
    attr_accessor :named #: word
    # Whether the text has a byte that is not ASCII.
    attr_accessor :wide #: word
    # The directive. The width and the precision are -1 when not given.
    attr_accessor :flags #: word
    attr_accessor :width #: word
    attr_accessor :prec #: word
  end

  # `format(*args)`: the first element is the template.
  #: (value) -> value
  def zr_format_args(args)
    if RArray[args].len == 0
      return Machine.value(QNIL)
    end
    zr_format_text(zr_ary_at(args, 0), RArray[args].ptr + 8, RArray[args].len - 1)
  end

  # `template % list`, for an Array.
  #: (value, value) -> value
  def zr_format_list(template, list)
    zr_format_text(template, RArray[list].ptr, RArray[list].len)
  end

  # `template % v`, for the one argument `v`.
  #: (value, value) -> value
  def zr_format_value(template, v)
    argv = Machine.roots(1)
    Machine.store64(argv, 0, Machine.word(v))
    zr_format_text(template, argv, 1)
  end

  #: (value, ptr, word) -> value
  def zr_format_text(template, argv, argc)
    if !zr_cell_p(template, T_STRING)
      return Machine.value(QNIL)
    end
    index = zr_str_encoding_index(template)
    cr = zr_str_coderange(template)
    if cr == FL_CR_BROKEN || !zr_enc_ascii_compat_p(index)
      return Machine.value(QNIL)
    end
    t = Machine.slot(Template.size)
    Template[t].at = RString[template].ptr
    Template[t].stop = RString[template].ptr + RString[template].len
    Template[t].index = index
    Template[t].argv = argv
    Template[t].argc = argc
    Template[t].used = 0
    Template[t].named = 0
    Template[t].wide = cr == FL_CR_7BIT ? 0 : 1
    b = Machine.slot(Buf.size - BufTail.size + FORMAT_ROOM)
    zr_buf_init(b)
    Buf[b].capa = FORMAT_ROOM
    done = zr_format_run(t, b)
    s = Machine.value(QNIL)
    if done
      s = zr_str_new_at(Buf[b].ptr, Buf[b].len, index)
      if Template[t].wide == 0
        zr_str_set_coderange(s, FL_CR_7BIT)
      else
        zr_str_coderange_scan(s)
      end
    end
    zr_buf_free(b)
    s
  end

  # Writes the text of the whole template to `b`.
  #: (ptr, ptr) -> bool
  def zr_format_run(t, b)
    stop = Template[t].stop
    while true
      from = Template[t].at
      at = zr_find_byte(from, stop, 37)
      if at != from
        n = Machine.word(at - from)
        zr_copy_bytes(zr_buf_room(b, n), from, n)
      end
      if at == stop
        break
      end
      Template[t].at = at + 1
      if !zr_format_directive(t, b)
        return false
      end
    end
    Template[t].named != 0 || Template[t].used >= Template[t].argc || !zr_format_warns_p(t)
  end

  # Whether ruby warns about arguments that are left over: only under
  # `$VERBOSE`, and not for a Hash alone.
  #: (ptr) -> bool
  def zr_format_warns_p(t)
    if Template[t].argc == 1 && zr_cell_p(Machine.value(Machine.load64(Template[t].argv, 0)), T_HASH)
      return false
    end
    level = zr_gvar_get(Machine.id(:$VERBOSE))
    level != QNIL && level != QFALSE
  end

  # Reads one directive, whose `%` is behind, and writes its text.
  #: (ptr, ptr) -> bool
  def zr_format_directive(t, b)
    flags = 0
    width = 0 - 1
    prec = 0 - 1
    v = Machine.value(QUNDEF)
    kind = 0
    while kind == 0
      p = Template[t].at
      if p == Template[t].stop
        return false
      end
      c = Machine.u8(Machine.load8(p, 0))
      Template[t].at = p + 1
      flag = zr_format_flag(c)
      if flag != 0
        if (flags & (FORMAT_WIDTH | FORMAT_PREC)) != 0
          return false
        end
        flags |= flag
      elsif (c >= 49 && c <= 57) || c == 42
        if (flags & (FORMAT_WIDTH | FORMAT_PREC)) != 0
          return false
        end
        flags |= FORMAT_WIDTH
        width = c == 42 ? zr_format_field(t) : zr_format_digits(t, c - 48)
        if width < 0
          width = 0 - width
          flags |= FORMAT_MINUS
        end
        if width > FORMAT_FIELD_MAX
          return false
        end
      elsif c == 46
        if (flags & FORMAT_PREC) != 0
          return false
        end
        flags |= FORMAT_PREC
        prec = zr_format_precision(t)
        if prec < 0 || prec > FORMAT_FIELD_MAX
          return false
        end
      elsif c == 60 || c == 123
        if v != QUNDEF
          return false
        end
        v = zr_format_named(t, c == 60 ? 62 : 125)
        if v == QUNDEF
          return false
        end
        kind = c == 60 ? 0 : 115
      else
        kind = c
      end
    end
    if kind == 37
      if flags != 0 || v != QUNDEF
        return false
      end
      Machine.store8(zr_buf_room(b, 1), 0, Machine.i8(37))
      return true
    end
    if v == QUNDEF
      v = zr_format_next(t)
      if v == QUNDEF
        return false
      end
    end
    Template[t].flags = flags
    Template[t].width = width
    Template[t].prec = prec
    zr_format_convert(t, b, v, kind)
  end

  # The bit of a flag character, or 0.
  #: (word) -> word
  def zr_format_flag(c)
    if c == 32
      return FORMAT_SPACE
    elsif c == 35
      return FORMAT_SHARP
    elsif c == 43
      return FORMAT_PLUS
    elsif c == 45
      return FORMAT_MINUS
    elsif c == 48
      return FORMAT_ZERO
    end
    0
  end

  # The number whose digits go on at the template's place, after the digits
  # of `n`. It stops past FORMAT_FIELD_MAX.
  #: (ptr, word) -> word
  def zr_format_digits(t, n)
    p = Template[t].at
    while p < Template[t].stop && n <= FORMAT_FIELD_MAX
      digit = Machine.u8(Machine.load8(p, 0)) - 48
      if digit < 0 || digit > 9
        break
      end
      n = (n * 10) + digit
      p += 1
    end
    Template[t].at = p
    n
  end

  # The width or the precision that a `*` takes from the arguments: a small
  # Integer. A number that is too large stands for any other argument.
  #: (ptr) -> word
  def zr_format_field(t)
    v = zr_format_next(t)
    if v == QUNDEF || !zr_fixnum_p(v)
      return FORMAT_FIELD_MAX + 1
    end
    n = zr_fix2long(v)
    n < 0 - FORMAT_FIELD_MAX ? FORMAT_FIELD_MAX + 1 : n
  end

  # The precision after a `.`: digits, none for 0, or a `*`.
  #: (ptr) -> word
  def zr_format_precision(t)
    p = Template[t].at
    if p < Template[t].stop && Machine.u8(Machine.load8(p, 0)) == 42
      Template[t].at = p + 1
      return zr_format_field(t)
    end
    zr_format_digits(t, 0)
  end

  # GETNEXTARG: the next argument in order, or undef.
  #: (ptr) -> value
  def zr_format_next(t)
    used = Template[t].used
    if Template[t].named != 0 || used >= Template[t].argc
      return Machine.value(QUNDEF)
    end
    Template[t].used = used + 1
    Machine.value(Machine.load64(Template[t].argv + (used * 8), 0))
  end

  # The value of the name that ends at the byte `close`, from the Hash that
  # is the one argument, or undef.
  #: (ptr, word) -> value
  def zr_format_named(t, close)
    from = Template[t].at
    p = from
    c = 0
    while p < Template[t].stop
      c = Machine.u8(Machine.load8(p, 0))
      if c == close || c > 127
        break
      end
      p += 1
    end
    if c != close || Template[t].used != 0 || Template[t].argc != 1
      return Machine.value(QUNDEF)
    end
    Template[t].at = p + 1
    Template[t].named = 1
    hash = Machine.value(Machine.load64(Template[t].argv, 0))
    if !zr_cell_p(hash, T_HASH)
      return Machine.value(QUNDEF)
    end
    id = zr_symbol_index_find(from, Machine.word(p - from), 0)
    if id < 0
      return Machine.value(QUNDEF)
    end
    zr_hash_lookup(hash, zr_sym(id))
  end

  # Writes `v` by the letter `kind`.
  #: (ptr, ptr, value, word) -> bool
  def zr_format_convert(t, b, v, kind)
    if kind == 115
      return zr_format_object(t, b, v)
    elsif kind == 100 || kind == 105 || kind == 117
      return zr_format_decimal(t, b, v)
    elsif kind == 102
      return zr_format_fixed(t, b, v)
    elsif kind == 120 || kind == 88
      return zr_format_bits(t, b, v, kind, 4)
    elsif kind == 111
      return zr_format_bits(t, b, v, kind, 3)
    elsif kind == 98 || kind == 66
      return zr_format_bits(t, b, v, kind, 1)
    elsif kind == 101 || kind == 69 || kind == 103 || kind == 71
      return zr_format_general(t, b, v, kind)
    elsif kind == 99
      return zr_format_char(t, b, v)
    end
    false
  end

  # Makes room for a text of `n` bytes and `columns` characters in the
  # field of the directive, and fills the rest of the field with spaces.
  # Returns where the text goes.
  #: (ptr, ptr, word, word) -> ptr
  def zr_format_place(t, b, n, columns)
    fill = Template[t].width - columns
    if fill <= 0
      return zr_buf_room(b, n)
    end
    p = zr_buf_room(b, n + fill)
    if (Template[t].flags & FORMAT_MINUS) != 0
      zr_fill_bytes(p + n, 32, fill)
      return p
    end
    zr_fill_bytes(p, 32, fill)
    p + fill
  end

  # --- %s and %c -------------------------------------------------------------

  #: (ptr, ptr, value) -> bool
  def zr_format_object(t, b, v)
    if zr_cell_p(v, T_STRING)
      return zr_format_string(t, b, v)
    end
    if !zr_format_own_p(v)
      return false
    end
    if zr_fixnum_p(v)
      digits = Machine.slot(24)
      zr_format_ascii(t, b, digits, zr_long_digits(zr_fix2long(v), digits))
      return true
    end
    if zr_symbol_p(v)
      id = zr_sym2id(v)
      if zr_ascii_p(zr_symbol_name_ptr(id), zr_symbol_name_len(id))
        zr_format_ascii(t, b, zr_symbol_name_ptr(id), zr_symbol_name_len(id))
        return true
      end
    end
    zr_format_string(t, b, zr_obj_as_string(v))
  end

  # Whether ruby makes the text of `v` with its own `to_s`: a number other
  # than a Rational and a Complex, a Symbol, nil, true or false, while no
  # TracePoint could see the call.
  #: (value) -> bool
  def zr_format_own_p(v)
    (zr_special_p(v) || zr_cell_p(v, T_FLOAT) || zr_cell_p(v, T_BIGNUM)) && !zr_trace_sends_p() && zr_interp_core_p(v)
  end

  # A String, whose precision and width count characters. One that is not
  # ASCII has to be in the encoding of the template.
  #: (ptr, ptr, value) -> bool
  def zr_format_string(t, b, s)
    cr = zr_str_coderange(s)
    n = RString[s].len
    if cr == FL_CR_7BIT
      zr_format_ascii(t, b, RString[s].ptr, n)
      return true
    end
    if cr == FL_CR_BROKEN || zr_str_encoding_index(s) != Template[t].index
      return false
    end
    Template[t].wide = 1
    columns = 0
    if (Template[t].flags & (FORMAT_WIDTH | FORMAT_PREC)) != 0
      columns = zr_str_char_count(s)
      if (Template[t].flags & FORMAT_PREC) != 0 && Template[t].prec < columns
        columns = Template[t].prec
        n = zr_str_char_offset(s, columns)
      end
    end
    zr_copy_bytes(zr_format_place(t, b, n, columns), RString[s].ptr, n)
    true
  end

  # The same for `n` bytes of ASCII text.
  #: (ptr, ptr, ptr, word) -> void
  def zr_format_ascii(t, b, from, n)
    if (Template[t].flags & FORMAT_PREC) != 0 && Template[t].prec < n
      n = Template[t].prec
    end
    zr_copy_bytes(zr_format_place(t, b, n, n), from, n)
  end

  # `%c`: the first character of a String, or an ASCII character by its
  # number, unless the program gave Integer a `to_str`.
  #: (ptr, ptr, value) -> bool
  def zr_format_char(t, b, v)
    if zr_cell_p(v, T_STRING)
      Template[t].flags = Template[t].flags | FORMAT_PREC
      Template[t].prec = 1
      return zr_format_string(t, b, v)
    end
    if !zr_fixnum_p(v) || zr_fix2long(v) < 0 || zr_fix2long(v) > 127 || !zr_join_own_p(v)
      return false
    end
    Machine.store8(zr_format_place(t, b, 1, 1), 0, Machine.i8(zr_fix2long(v)))
    true
  end

  # --- integers ----------------------------------------------------------------

  # The character in front of a number, or 0 for none.
  #: (ptr, bool) -> word
  def zr_format_sign(t, negative)
    if negative
      return 45
    end
    if (Template[t].flags & FORMAT_PLUS) != 0
      return 43
    end
    (Template[t].flags & FORMAT_SPACE) != 0 ? 32 : 0
  end

  # Makes room for a number and writes what stands before its last `count`
  # bytes: the sign, a prefix of one or two bytes, `..` for the two's
  # complement of a negative number, and `more` times the byte `fill`, which
  # is a zero except after the dots. Returns where the last bytes go.
  #: (ptr, ptr, word, word, word, word, word) -> ptr
  def zr_format_number(t, b, sign, prefix, fill, more, count)
    if more < 0
      more = 0
    end
    n = zr_format_front_size(sign, prefix, fill) + more + count
    p = zr_format_place(t, b, n, n)
    if sign != 0
      Machine.store8(p, 0, Machine.i8(sign))
      p += 1
    end
    if prefix != 0
      Machine.store8(p, 0, Machine.i8(48))
      p += 1
      if prefix != 48
        Machine.store8(p, 0, Machine.i8(prefix))
        p += 1
      end
    end
    if fill != 48
      Machine.store8(p, 0, Machine.i8(46))
      Machine.store8(p, 1, Machine.i8(46))
      p += 2
    end
    zr_fill_bytes(p, fill, more)
    p + more
  end

  #: (word, word, word) -> word
  def zr_format_front_size(sign, prefix, fill)
    (sign != 0 ? 1 : 0) + (prefix == 0 ? 0 : (prefix == 48 ? 1 : 2)) + (fill != 48 ? 2 : 0)
  end

  # How many zeros (or bytes `fill`) stand before `count` digits: up to the
  # precision, or up to the width under the flag `0`.
  #: (ptr, word, word, word, word) -> word
  def zr_format_zeros(t, sign, prefix, fill, count)
    if (Template[t].flags & (FORMAT_ZERO | FORMAT_MINUS | FORMAT_PREC)) == FORMAT_ZERO
      return Template[t].width - zr_format_front_size(sign, prefix, fill) - count
    end
    Template[t].prec - (fill != 48 ? 2 : 0) - count
  end

  # The value of `v` as `%d` and its like read it, at `out`: a small
  # Integer, or the whole part of a Float that fits a word.
  #: (value, ptr) -> bool
  def zr_format_word(v, out)
    if zr_fixnum_p(v)
      Machine.store64(out, 0, zr_fix2long(v))
      return true
    end
    if !zr_float_p(v)
      return false
    end
    d = zr_float_value(v)
    if Machine.fabs(d) < Machine.f64(F64_TWO_62)
      Machine.store64(out, 0, Machine.to_int(d))
      return true
    end
    false
  end

  #: (ptr, ptr, value) -> bool
  def zr_format_decimal(t, b, v)
    out = Machine.slot(8)
    if !zr_format_word(v, out)
      return zr_big_p(v) && zr_format_big(t, b, v)
    end
    n = Machine.load64(out, 0)
    w = zr_word_size(n)
    count = zr_decimal_count(w)
    if n == 0 && Template[t].prec == 0
      count = 0
    end
    sign = zr_format_sign(t, n < 0)
    p = zr_format_number(t, b, sign, 0, 48, zr_format_zeros(t, sign, 0, 48, count), count)
    zr_decimal_write(p + count, w, count)
    true
  end

  # Only the core can raise, so a number whose digits take much memory is
  # for it when there is none.
  #: (ptr, ptr, value) -> bool
  def zr_format_big(t, b, v)
    return false unless zr_memory_p(zr_big_size(v) * 128)
    negative = zr_big_neg_p(v)
    text = zr_big_to_s(v, 10)
    from = RString[text].ptr + (negative ? 1 : 0)
    count = RString[text].len - (negative ? 1 : 0)
    sign = zr_format_sign(t, negative)
    p = zr_format_number(t, b, sign, 0, 48, zr_format_zeros(t, sign, 0, 48, count), count)
    zr_copy_bytes(p, from, count)
    true
  end

  # %x, %o and %b, with `bits` bits for each digit. A negative number
  # without a sign flag is written in two's complement: two dots stand for
  # the endless row of its highest digit, and one such digit follows them.
  #: (ptr, ptr, value, word, word) -> bool
  def zr_format_bits(t, b, v, kind, bits)
    out = Machine.slot(8)
    if !zr_format_word(v, out)
      return false
    end
    n = Machine.load64(out, 0)
    flags = Template[t].flags
    digits = kind == 88 ? Machine.bytes("0123456789ABCDEF") : Machine.bytes("0123456789abcdef")
    w = Machine.word(zr_word_size(n))
    used = 64 - Machine.clz(w)
    count = Machine.word(Machine.ptr(used + bits - 1) / bits)
    prefix = (flags & FORMAT_SHARP) == 0 || n == 0 ? 0 : (kind == 111 ? 48 : kind)
    fill = 48
    sign = 0
    if n < 0 && (flags & (FORMAT_PLUS | FORMAT_SPACE)) == 0
      # One digit more, unless the highest bit of `w` is the only one and
      # stands lowest in its digit.
      if used != ((count - 1) * bits) + 1 || (w & (w - 1)) != 0
        count += 1
      end
      fill = Machine.u8(Machine.load8(digits + ((1 << bits) - 1), 0))
      w = n
      if kind == 111
        prefix = 0
      end
    else
      sign = zr_format_sign(t, n < 0)
      if n == 0
        count = Template[t].prec == 0 ? 0 : 1
        # `%#o` writes a zero for its prefix, and then no digit.
        if kind == 111 && (flags & FORMAT_SHARP) != 0
          prefix = 48
          count = 0
          Template[t].prec = Template[t].prec - 1
        end
      elsif kind == 111 && Template[t].prec > count
        prefix = 0
      end
    end
    p = zr_format_number(t, b, sign, prefix, fill, zr_format_zeros(t, sign, prefix, fill, count), count)
    i = count
    while i > 0
      i -= 1
      Machine.store8(p + i, 0, Machine.load8(digits + (w & ((1 << bits) - 1)), 0))
      w >>= bits
    end
    true
  end

  # --- floats ------------------------------------------------------------------

  # 10**n, for n from 0 to 19.
  #: (word) -> ptr
  def zr_ten_power(n)
    powers = Machine.bytes(
      "\x01\x00\x00\x00\x00\x00\x00\x00\x0A\x00\x00\x00\x00\x00\x00\x00\x64\x00\x00\x00\x00\x00\x00\x00\xE8\x03\x00\x00\x00\x00\x00\x00\
\x10\x27\x00\x00\x00\x00\x00\x00\xA0\x86\x01\x00\x00\x00\x00\x00\x40\x42\x0F\x00\x00\x00\x00\x00\x80\x96\x98\x00\x00\x00\x00\x00\
\x00\xE1\xF5\x05\x00\x00\x00\x00\x00\xCA\x9A\x3B\x00\x00\x00\x00\x00\xE4\x0B\x54\x02\x00\x00\x00\x00\xE8\x76\x48\x17\x00\x00\x00\
\x00\x10\xA5\xD4\xE8\x00\x00\x00\x00\xA0\x72\x4E\x18\x09\x00\x00\x00\x40\x7A\x10\xF3\x5A\x00\x00\x00\x80\xC6\xA4\x7E\x8D\x03\x00\
\x00\x00\xC1\x6F\xF2\x86\x23\x00\x00\x00\x8A\x5D\x78\x45\x63\x01\x00\x00\x64\xA7\xB3\xB6\xE0\x0D\x00\x00\xE8\x89\x04\x23\xC7\x8A"
    )
    Machine.ptr(Machine.load64(powers + (n * 8), 0))
  end

  # The double 10**n, for n from 0 to 22, which is exact (dtoa's `tens`).
  #: (word) -> f64
  def zr_ten_double(n)
    if n > 18
      return Machine.to_f64(Machine.word(zr_ten_power(18))) * Machine.to_f64(Machine.word(zr_ten_power(n - 18)))
    end
    Machine.to_f64(Machine.word(zr_ten_power(n)))
  end

  # The double nearest to 10**(16 << n), for n from 0 to 4 (`bigtens`).
  #: (word) -> f64
  def zr_big_ten_double(n)
    powers = Machine.bytes(
      "\x00\x80\xE0\x37\x79\xC3\x41\x43\x17\x6E\x05\xB5\xB5\xB8\x93\x46\xF5\xF9\x3F\xE9\x03\x4F\x38\x4D\x32\x1D\x30\xF9\x48\x77\x82\x5A\
\x3C\xBF\x73\x7F\xDD\x4F\x15\x75"
    )
    Machine.f64(Machine.load64(powers + (n * 8), 0))
  end

  # Inf and NaN, which take no zeros. The sign of a NaN does not show.
  #: (ptr, ptr, f64) -> void
  def zr_format_not_finite(t, b, d)
    nan = zr_nan_p(d)
    sign = zr_format_sign(t, !nan && d < Machine.to_f64(0))
    p = zr_format_number(t, b, sign, 0, 48, 0, 3)
    zr_copy_bytes(p, nan ? Machine.bytes("NaN") : Machine.bytes("Inf"), 3)
  end

  # The zeros of the flag `0` before a number of `count` bytes that has its
  # precision already.
  #: (ptr, word, word) -> word
  def zr_format_float_zeros(t, sign, count)
    if (Template[t].flags & (FORMAT_ZERO | FORMAT_MINUS)) == FORMAT_ZERO
      return Template[t].width - (sign != 0 ? 1 : 0) - count
    end
    0
  end

  # Writes `whole`, a point and `part` with `places` digits.
  #: (ptr, ptr, bool, ptr, ptr, word) -> void
  def zr_format_places(t, b, negative, whole, part, places)
    count = zr_decimal_count(whole)
    # `#` asks for the point of a Float also when no digit follows it.
    point = places > 0 || (Template[t].flags & FORMAT_SHARP) != 0 ? 1 : 0
    sign = zr_format_sign(t, negative)
    n = count + point + places
    p = zr_format_number(t, b, sign, 0, 48, zr_format_float_zeros(t, sign, n), n)
    zr_decimal_write(p + count, whole, count)
    if point != 0
      Machine.store8(p + count, 0, Machine.i8(46))
      zr_decimal_write(p + n, part, places)
    end
  end

  # `%f`. An Integer keeps all its digits, and ignores `#`. A Float that is
  # below 2**63 and has at most 19 places after the point is a sum of two
  # words, and its next digits are the high and the low half of a product.
  #: (ptr, ptr, value) -> bool
  def zr_format_fixed(t, b, v)
    places = Template[t].prec
    if places < 0
      places = 6
    end
    if places > 19
      return false
    end
    if zr_fixnum_p(v)
      Template[t].flags = Template[t].flags & (0 - 1 - FORMAT_SHARP)
      zr_format_places(t, b, zr_fix2long(v) < 0, zr_word_size(zr_fix2long(v)), 0, places)
      return true
    end
    if !zr_float_p(v)
      return false
    end
    d = zr_float_value(v)
    bits = Machine.bits(d)
    exponent = (bits >> 52) & 2047
    if exponent == 2047
      zr_format_not_finite(t, b, d)
      return true
    end
    if exponent > 1085
      return false
    end
    mantissa = bits & 0xF_FFFF_FFFF_FFFF
    # d is mantissa / 2**shift.
    shift = 1074
    if exponent > 0
      mantissa |= 1 << 52
      shift = 1075 - exponent
    end
    scale = zr_ten_power(places)
    whole = Machine.ptr(0)
    part = Machine.ptr(0)
    # What is left of the last digit, in units of 2**-64.
    rest = Machine.ptr(0)
    if shift <= 0
      whole = Machine.ptr(mantissa) << (0 - shift)
    elsif shift <= 64
      if shift < 64
        whole = Machine.ptr(mantissa >> shift)
      end
      rest, part = Machine.umul_add(Machine.ushl_wrap(Machine.ptr(mantissa), 64 - shift), scale, 0, 0)
    elsif shift < 128
      low, high = Machine.umul_add(Machine.ptr(mantissa), scale, 0, 0)
      part = high >> (shift - 64)
      rest = Machine.ushl_wrap(high, 128 - shift) | (low >> (shift - 64))
      # The bits below count only when the rest is one half without them.
      if Machine.ushl_wrap(low, 128 - shift) != 0
        rest |= 1
      end
    end
    if zr_format_round_p(Machine.fabs(d), whole, part, rest, places)
      part += 1
      if part == scale
        part = Machine.ptr(0)
        whole += 1
      end
    end
    zr_format_places(t, b, bits < 0, whole, part, places)
    true
  end

  # Whether the last digit of `d`, which is `whole` with `places` digits
  # `part` after the point, goes up for the `rest`. One half goes to the
  # even digit. ruby's dtoa takes a rest for one half when it is as near to
  # it as the error of its double arithmetic, so this asks that arithmetic
  # for a rest that could be so near: the error of a count of n digits is
  # below 10**(n - 1) * 2**18.
  #: (f64, ptr, ptr, ptr, word) -> bool
  def zr_format_round_p(d, whole, part, rest, places)
    half = Machine.ptr(Machine.word(0x8000_0000_0000_0000))
    if whole != 0 || part != 0
      count = whole == 0 ? zr_decimal_count(part) : zr_decimal_count(whole) + places
      if count <= DECIMAL_QUICK_MAX
        near = zr_ten_power(count - 1) << 19
        if (rest > half ? rest - half : half - rest) < near
          out = Machine.slot(Decimal.size)
          side = zr_decimal_quick(d, places, true, out)
          if side != DECIMAL_LOST
            return side == DECIMAL_UP
          end
        end
      end
    end
    last = places == 0 ? whole : part
    rest > half || (rest == half && (last & 1) != 0)
  end

  # The most digits that dtoa tries in double arithmetic (Quick_max).
  DECIMAL_QUICK_MAX = 14

  # What the double arithmetic of dtoa says about the digit after the last
  # one: it goes down, or up; it is one half after an even digit; or the
  # doubles cannot tell.
  DECIMAL_DOWN = 0
  DECIMAL_UP = 1
  DECIMAL_HALF = 2
  DECIMAL_LOST = 3

  # The digits of a positive number, `count` characters, and how many of
  # them stand before the point.
  class Decimal < Layout
    attr_accessor :low #: word
    attr_accessor :high #: word
    attr_accessor :count #: word
    attr_accessor :point #: word
  end

  # The constants of dtoa's estimate of log10: 0.289529654602168,
  # 0.1760912590558 and 0.301029995663981, and 1.5.
  DECIMAL_LOG_SLOPE = 0x3FD2_87A7_636F_4361
  DECIMAL_LOG_BASE = 0x3FC6_8A28_8B60_C8B3
  DECIMAL_LOG_TWO = 0x3FD3_4413_509F_79FB
  DECIMAL_LOG_MIDDLE = 0x3FF8_0000_0000_0000

  # dtoa's `try_quick`: writes `places` digits of `x`, or with `fixed` the
  # digits up to `places` places after the point, to `out`, and returns
  # what is to do with the last one. It computes in doubles as the C does,
  # with the same order and the same bound on the error, because its answer
  # for a rest near one half shows in the result.
  #: (f64, word, bool, ptr) -> word
  def zr_decimal_quick(x, places, fixed, out)
    bits = Machine.bits(x)
    power = (bits >> 52) - 1023
    if power == 0 - 1023
      return DECIMAL_LOST
    end
    # The power of ten of the first digit, or one more.
    fraction = Machine.f64((bits & 0xF_FFFF_FFFF_FFFF) | (1023 << 52))
    log = ((fraction - Machine.f64(DECIMAL_LOG_MIDDLE)) * Machine.f64(DECIMAL_LOG_SLOPE)) + Machine.f64(DECIMAL_LOG_BASE) + (Machine.to_f64(power) * Machine.f64(DECIMAL_LOG_TWO))
    k = Machine.to_int(log)
    if log < Machine.to_f64(0) && log != Machine.to_f64(k)
      k -= 1
    end
    unsure = true
    if k >= 0 && k <= 22
      if x < zr_ten_double(k)
        k -= 1
      end
      unsure = false
    end
    want = fixed ? places + k + 1 : places
    if want < 1 || want > DECIMAL_QUICK_MAX
      return DECIMAL_LOST
    end
    # Scales x to one digit before the point, and counts the steps.
    steps = 2
    d = x
    n = k < 0 ? 0 - k : k
    j = n >> 4
    i = 0
    if k > 0
      ten = zr_ten_double(n & 15)
      if (j & 16) != 0
        j = j & 15
        d = d / zr_big_ten_double(4)
        steps += 1
      end
      while j != 0
        if (j & 1) != 0
          steps += 1
          ten = ten * zr_big_ten_double(i)
        end
        j >>= 1
        i += 1
      end
      d = d / ten
    elsif k < 0
      d = d * zr_ten_double(n & 15)
      while j != 0
        if (j & 1) != 0
          steps += 1
          d = d * zr_big_ten_double(i)
        end
        j >>= 1
        i += 1
      end
    end
    if unsure && d < Machine.to_f64(1)
      if fixed
        want -= 1
        if want < 1
          return DECIMAL_LOST
        end
      end
      k -= 1
      d = d * Machine.to_f64(10)
      steps += 1
    end
    error = ((Machine.to_f64(steps) * d) + Machine.to_f64(7)) * Machine.f64(F64_EPSILON) * zr_ten_double(want - 1)
    digit = 0
    n = 0
    while true
      digit = Machine.to_int(d)
      d = d - Machine.to_f64(digit)
      Machine.store8(out + n, 0, Machine.i8(48 + digit))
      n += 1
      if n == want || d == Machine.to_f64(0)
        break
      end
      d = d * Machine.to_f64(10)
    end
    Decimal[out].count = n
    Decimal[out].point = k + 1
    half = Machine.f64(F64_HALF)
    if d > half + error
      return DECIMAL_UP
    end
    if d < half - error
      return DECIMAL_DOWN
    end
    (digit & 1) != 0 ? DECIMAL_UP : DECIMAL_HALF
  end

  # The digits of a positive `x` with `places` digits in all, without zeros
  # at the end, or false when the doubles cannot tell them.
  #: (f64, word, ptr) -> bool
  def zr_decimal_digits(x, places, out)
    side = zr_decimal_quick(x, places, false, out)
    if side > DECIMAL_UP
      return false
    end
    # bump_up: nines go, and a 1 stands one place higher when all of them do.
    drop = side == DECIMAL_UP ? 57 : 48
    n = Decimal[out].count
    while n > 0 && Machine.u8(Machine.load8(out + n - 1, 0)) == drop
      n -= 1
    end
    if n == 0
      Machine.store8(out, 0, Machine.i8(49))
      Decimal[out].point = Decimal[out].point + 1
      n = 1
    elsif side == DECIMAL_UP
      Machine.store8(out + n - 1, 0, Machine.i8(Machine.u8(Machine.load8(out + n - 1, 0)) + 1))
    end
    Decimal[out].count = n
    true
  end

  # %e and %g, of at most 14 digits and without `#`.
  #: (ptr, ptr, value, word) -> bool
  def zr_format_general(t, b, v, kind)
    if (Template[t].flags & FORMAT_SHARP) != 0
      return false
    end
    d = Machine.to_f64(0)
    if zr_fixnum_p(v)
      d = Machine.to_f64(zr_fix2long(v))
    elsif zr_float_p(v)
      d = zr_float_value(v)
    else
      return false
    end
    if ((Machine.bits(d) >> 52) & 2047) == 2047
      zr_format_not_finite(t, b, d)
      return true
    end
    scientific = kind == 101 || kind == 69
    places = Template[t].prec < 0 ? 6 : Template[t].prec
    # %e counts the digits after the first one.
    asked = scientific ? places + 1 : (places == 0 ? 1 : places)
    if asked > DECIMAL_QUICK_MAX
      return false
    end
    out = Machine.slot(Decimal.size)
    if d == Machine.to_f64(0)
      Machine.store8(out, 0, Machine.i8(48))
      Decimal[out].count = 1
      Decimal[out].point = 1
    elsif !zr_decimal_digits(Machine.fabs(d), asked, out)
      return false
    end
    count = Decimal[out].count
    point = Decimal[out].point
    sign = zr_format_sign(t, Machine.bits(d) < 0)
    if scientific || point <= 0 - 4 || (point > places && point > 1)
      zr_format_exponent(t, b, sign, out, scientific ? asked : count, kind == 101 || kind == 103 ? 101 : 69)
      return true
    end
    if point <= 0
      n = 2 - point + count
      p = zr_format_number(t, b, sign, 0, 48, zr_format_float_zeros(t, sign, n), n)
      Machine.store8(p, 0, Machine.i8(48))
      Machine.store8(p, 1, Machine.i8(46))
      zr_fill_bytes(p + 2, 48, 0 - point)
      zr_copy_bytes(p + 2 - point, out, count)
    elsif point >= count
      p = zr_format_number(t, b, sign, 0, 48, zr_format_float_zeros(t, sign, point), point)
      zr_copy_bytes(p, out, count)
      zr_fill_bytes(p + count, 48, point - count)
    else
      n = count + 1
      p = zr_format_number(t, b, sign, 0, 48, zr_format_float_zeros(t, sign, n), n)
      zr_copy_bytes(p, out, point)
      Machine.store8(p + point, 0, Machine.i8(46))
      zr_copy_bytes(p + point + 1, out + point, count - point)
    end
    true
  end

  # The form with an exponent: `count` digits, with zeros after those that
  # `out` has, and the exponent after the byte `letter` in two digits or
  # more.
  #: (ptr, ptr, word, ptr, word, word) -> void
  def zr_format_exponent(t, b, sign, out, count, letter)
    have = Decimal[out].count
    power = Decimal[out].point - 1
    size = power < 0 ? 0 - power : power
    wide = size > 99 ? 3 : 2
    body = count > 1 ? count + 1 : 1
    n = body + 2 + wide
    p = zr_format_number(t, b, sign, 0, 48, zr_format_float_zeros(t, sign, n), n)
    Machine.store8(p, 0, Machine.load8(out, 0))
    if count > 1
      Machine.store8(p, 1, Machine.i8(46))
      zr_copy_bytes(p + 2, out + 1, have - 1)
      zr_fill_bytes(p + 1 + have, 48, count - have)
    end
    Machine.store8(p + body, 0, Machine.i8(letter))
    Machine.store8(p + body, 1, Machine.i8(power < 0 ? 45 : 43))
    zr_decimal_write(p + n, Machine.ptr(size), wide)
  end
end
