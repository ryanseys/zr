module Zr::Kern
  # The digits of Integers past the fixnum range, in any base from 2 to 36:
  # Integer#to_s, String#to_i and the literals of a program.
  #
  # A base that is a power of two reads and writes bits. For any other
  # base, a word holds a "chunk" of digits: `per` of them, the most that
  # fit. A short number divides by 2**64 or by the chunk again and again,
  # and a long one splits in halves of digits, so that its cost is that of a
  # few long products and not the square of its length.

  # What a base that is no power of two needs.
  class BigBase < Layout
    attr_accessor :base #: word
    attr_accessor :per #: word
    # The largest power of the base in a word, `base ** per`, shifted left
    # by `shift` so that its top bit is set, and the inverse of that
    # (zr_big_inverse).
    attr_accessor :chunk #: ptr
    attr_accessor :shift #: word
    attr_accessor :inverse #: ptr
  end

  # A power of the chunk that splits a number: `size` words at `words`,
  # shifted left by `shift` so that the top bit is set, and the inverse of
  # the two top ones (zr_big_inverse_two). Its rest has `digits` digits.
  class BigPower < Layout
    attr_accessor :words #: ptr
    attr_accessor :size #: word
    attr_accessor :shift #: word
    attr_accessor :inverse #: ptr
    attr_accessor :digits #: word
  end

  # The chunks from which `to_s` splits a number, and the rows of BigPower
  # that are enough for each number that fits in memory.
  BIG_DIGITS_SPLIT = 40
  BIG_POWERS = 48
  # The chunks from which a text splits, and the first length of its parts.
  BIG_TEXT_SPLIT = 128
  BIG_TEXT_PART = 32
  # The bytes of the block that `to_s` has in its frame.
  BIG_TEXT_ROOM = 640

  # Fills in the BigBase at `b` for `base`.
  #: (ptr, word) -> void
  def zr_big_base(b, base)
    power = Machine.ptr(base)
    per = 1
    if base == 10
      power = Machine.ptr(Machine.word(10000000000000000000))
      per = 19
    end
    low, high = Machine.umul_add(power, base, 0, 0)
    while high == 0
      power = low
      per += 1
      low, high = Machine.umul_add(power, base, 0, 0)
    end
    s = Machine.clz(Machine.word(power))
    BigBase[b].base = base
    BigBase[b].per = per
    BigBase[b].shift = s
    BigBase[b].chunk = Machine.ushl_wrap(power, s)
    BigBase[b].inverse = zr_big_inverse(BigBase[b].chunk)
  end

  # --- digits of a word ------------------------------------------------------

  # Writes `count` digits of `w` in base 10, zeros in front, so that they
  # end before `stop`. Two at a time: the quotient by 100 is a product.
  #: (ptr, ptr, word) -> void
  def zr_decimal_write(stop, w, count)
    pairs = Machine.bytes("00010203040506070809101112131415161718192021222324252627282930313233343536373839404142434445464748495051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899")
    while count > 1
      _, q = Machine.umul_add(w >> 2, 0x28F5C28F5C28F5C3, 0, 0)
      q >>= 2
      pair = pairs + ((w - (q * 100)) * 2)
      stop -= 2
      Machine.store8(stop, 0, Machine.load8(pair, 0))
      Machine.store8(stop, 1, Machine.load8(pair, 1))
      w = q
      count -= 2
    end
    if count == 1
      Machine.store8(stop - 1, 0, Machine.i8(48 + Machine.word(w % 10)))
    end
  end

  # The same for any base.
  #: (ptr, ptr, word, word) -> void
  def zr_digits_write(stop, w, count, base)
    if base == 10
      zr_decimal_write(stop, w, count)
      return
    end
    digits = Machine.bytes("0123456789abcdefghijklmnopqrstuvwxyz")
    while count > 0
      q = w / base
      stop -= 1
      Machine.store8(stop, 0, Machine.load8(digits + (w - (q * base)), 0))
      w = q
      count -= 1
    end
  end

  # --- to_s --------------------------------------------------------------------

  # `Integer#to_s(base)` of a bignum, a US-ASCII String.
  #: (value, word) -> value
  def zr_big_to_s(v, base)
    p = zr_big_words(v)
    n = zr_big_size(v)
    bits = zr_big_words_bits(p, n)
    if (base & (base - 1)) == 0
      return zr_big_to_s_bits(p, n, bits, base, zr_big_neg_p(v))
    end
    b = Machine.slot(BigBase.size)
    zr_big_base(b, base)
    per = BigBase[b].per
    # A chunk takes at least (its bits - 1) bits off the number.
    chunks = (bits / (63 - BigBase[b].shift)) + 1
    width = chunks * per
    # The digits twice, the number three times, and its powers.
    return zr_no_memory() unless zr_memory_made_p((2 * width) + (n * 64))
    block = Machine.slot(BIG_TEXT_ROOM)
    text = width < BIG_TEXT_ROOM ? block : zr_xmalloc(width + 1)
    start = text + 1
    if chunks < BIG_DIGITS_SPLIT
      ublock = Machine.slot(BIG_DIVIDE_ROOM * 8)
      u = n < BIG_DIVIDE_ROOM ? ublock : zr_xmalloc((n + 1) * 8)
      zr_big_words_copy(u, p, n)
      zr_big_digits_small(b, u, n, start, start + width)
      zr_big_block_free(u, ublock, n + 1)
    else
      zr_big_digits_long(b, p, n, chunks, start)
    end
    stop = start + width
    while Machine.load8(start, 0) == Machine.i8(48)
      start += 1
    end
    if zr_big_neg_p(v)
      start -= 1
      Machine.store8(start, 0, Machine.i8(45))
    end
    s = zr_usascii_str_new(start, stop - start)
    if text != block
      zr_sized_xfree(text, width + 1)
    end
    s
  end

  # Writes the digits of the `n` words at `u`, with zeros in front, to the
  # bytes from `start` to `stop`: a whole number of chunks. It uses the
  # words up.
  #: (ptr, ptr, word, ptr, ptr) -> void
  def zr_big_digits_small(b, u, n, start, stop)
    per = BigBase[b].per
    base = BigBase[b].base
    s = BigBase[b].shift
    d = BigBase[b].chunk
    v = BigBase[b].inverse
    while stop > start
      n = zr_big_words_length(u, n)
      if n == 0
        Libc.memset(start, Machine.i32(48), stop - start)
        return
      end
      left = s == 0 ? Machine.ptr(0) : zr_big_words_shl(u, u, n, s)
      left = zr_big_words_divide_word(u, u, n, d, v, left)
      zr_digits_write(stop, left >> s, per, base)
      stop -= per
    end
  end

  # The same for a long number of `chunks` chunks: it makes the powers of
  # the chunk that halve the number again and again, then splits it by them.
  #: (ptr, ptr, word, word, ptr) -> void
  def zr_big_digits_long(b, p, n, chunks, start)
    rows = Machine.slot(BIG_POWERS * BigPower.size)
    count = 0
    while (chunks >> (count + 1)) >= BIG_DIGITS_SPLIT / 2
      count += 1
    end
    # Row i has the power chunks >> (i + 1). The last row is the first to be
    # made, and each other one is its square, times the chunk for an odd
    # count.
    chunk = BigBase[b].chunk >> BigBase[b].shift
    i = count
    while i > 0
      i -= 1
      zr_big_power(rows, i, count, chunks >> (i + 1), chunk)
    end
    i = 0
    while i < count
      zr_big_power_ready(rows + (i * BigPower.size), (chunks >> (i + 1)) * BigBase[b].per)
      i += 1
    end
    room = (n + 2) + (2 * n) + 1024
    u = zr_xmalloc(room * 8)
    zr_big_words_copy(u, p, n)
    zr_big_digits_split(b, rows, count, u, n, start, start + (chunks * BigBase[b].per), u + ((n + 2) * 8))
    zr_sized_xfree(u, room * 8)
    i = 0
    while i < count
      row = rows + (i * BigPower.size)
      zr_xfree(BigPower[row].words)
      i += 1
    end
  end

  # Makes `chunk ** exponent` in row `i`, from the row after it when there is
  # one, whose exponent is half of this one's.
  #: (ptr, word, word, word, ptr) -> void
  def zr_big_power(rows, i, count, exponent, chunk)
    row = rows + (i * BigPower.size)
    out = zr_xmalloc((exponent + 1) * 8)
    size = 1
    if i == count - 1
      zr_big_word_set(out, chunk)
      while size < exponent
        zr_big_word_set(out + (size * 8), zr_big_words_times(out, out, size, chunk, Machine.ptr(0)))
        size += 1
      end
    else
      below = BigPower[row + BigPower.size].words
      m = BigPower[row + BigPower.size].size
      size = 2 * m
      zr_big_words_product(out, below, m, below, m)
      if (exponent & 1) != 0
        zr_big_word_set(out + (size * 8), zr_big_words_times(out, out, size, chunk, Machine.ptr(0)))
        size += 1
      end
    end
    BigPower[row].words = out
    BigPower[row].size = zr_big_words_length(out, size)
  end

  # Turns the power in `row` into a divisor.
  #: (ptr, word) -> void
  def zr_big_power_ready(row, digits)
    p = BigPower[row].words
    n = BigPower[row].size
    s = Machine.clz(Machine.load64(p + ((n - 1) * 8), 0))
    if s != 0
      zr_big_words_shl(p, p, n, s)
    end
    BigPower[row].shift = s
    BigPower[row].inverse = zr_big_inverse_two(zr_big_word(p + ((n - 1) * 8)), zr_big_word(p + ((n - 2) * 8)))
    BigPower[row].digits = digits
  end

  # Writes the digits of the `n` words at `u` from `start` to `stop`, as
  # zr_big_digits_small does, by the `count` powers at `rows`: the quotient
  # by the first gives the digits in front, and the rest those behind.
  # `work` has room for `2 * n + 512` words.
  #: (ptr, ptr, word, ptr, word, ptr, ptr, ptr) -> void
  def zr_big_digits_split(b, rows, count, u, n, start, stop, work)
    n = zr_big_words_length(u, n)
    if count == 0
      zr_big_digits_small(b, u, n, start, stop)
      return
    end
    m = BigPower[rows].size
    middle = stop - BigPower[rows].digits
    after = rows + BigPower.size
    if n < m
      Libc.memset(start, Machine.i32(48), middle - start)
      zr_big_digits_split(b, after, count - 1, u, n, middle, stop, work)
      return
    end
    s = BigPower[rows].shift
    zr_big_word_set(u + (n * 8), zr_big_words_up(u, u, n, s))
    size = n + 1 - m
    rest = work + ((size + 1) * 8)
    zr_big_words_divide(work, u, n + 1, BigPower[rows].words, m, BigPower[rows].inverse, rest)
    if s != 0
      zr_big_words_shr(u, u, m, s, Machine.ptr(0))
    end
    zr_big_digits_split(b, after, count - 1, work, size, start, middle, rest)
    zr_big_digits_split(b, after, count - 1, u, m, middle, stop, work)
  end

  # `to_s` in a base that is a power of two: each digit is some bits.
  #: (ptr, word, word, word, bool) -> value
  def zr_big_to_s_bits(p, n, bits, base, neg)
    per = Machine.ctz(base)
    count = (bits + per - 1) / per
    return zr_no_memory() unless zr_memory_made_p(2 * count)
    text = zr_xmalloc(count + 1)
    digits = Machine.bytes("0123456789abcdefghijklmnopqrstuvwxyz")
    stop = text + 1 + count
    at = 0
    while at < bits
      # 60 bits have a whole number of digits, whatever `per` is.
      w = zr_big_bits_at(p, n, at)
      k = 0
      while k < 60 && at + k < bits
        stop -= 1
        Machine.store8(stop, 0, Machine.load8(digits + (w & (base - 1)), 0))
        w >>= per
        k += per
      end
      at += 60
    end
    if neg
      stop -= 1
      Machine.store8(stop, 0, Machine.i8(45))
    end
    s = zr_usascii_str_new(stop, text + 1 + count - stop)
    zr_sized_xfree(text, count + 1)
    s
  end

  # --- from text ---------------------------------------------------------------

  # The value of the digit with the byte `b`.
  #: (word) -> word
  def zr_digit_value(b)
    b <= 57 ? b - 48 : (b | 32) - 87
  end

  # The Integer of the digits in `base` from `p` to `stop`, below zero when
  # `neg`. Each byte is a digit of the base or an underscore.
  #: (ptr, ptr, word, bool) -> value
  def zr_int_parse(p, stop, base, neg)
    count = 0
    at = p
    while at < stop
      if Machine.load8(at, 0) != Machine.i8(95)
        count += 1
      end
      at += 1
    end
    if (base & (base - 1)) == 0
      return zr_int_parse_bits(p, stop, base, count, neg)
    end
    b = Machine.slot(BigBase.size)
    zr_big_base(b, base)
    per = BigBase[b].per
    chunks = (count + per - 1) / per
    room = chunks + 1
    # The number, four times its words for the powers, and the work of a
    # product.
    return zr_no_memory() unless zr_memory_made_p(chunks * 56)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    if chunks < BIG_TEXT_SPLIT
      zr_big_words_zero(o, room)
      zr_big_text_small(b, o, p, count)
    else
      zr_big_text_long(b, o, p, count, chunks)
      zr_big_word_set(o + (chunks * 8), Machine.ptr(0))
    end
    zr_int_made(o, block, room, neg)
  end

  # Writes the number of the `count` digits from `p` to `o`, whose words are
  # zero: each chunk of digits after a product by the chunk. The first chunk
  # has the digits that are left over. Returns the end of the digits.
  #: (ptr, ptr, ptr, word) -> ptr
  def zr_big_text_small(b, o, p, count)
    per = BigBase[b].per
    base = BigBase[b].base
    chunk = BigBase[b].chunk >> BigBase[b].shift
    n = 0
    k = count % per
    if k == 0
      k = per
    end
    while count > 0
      count -= k
      w = Machine.ptr(0)
      while k > 0
        c = Machine.u8(Machine.load8(p, 0))
        p += 1
        if c != 95
          w = (w * base) + zr_digit_value(c)
          k -= 1
        end
      end
      w = zr_big_words_times(o, o, n, chunk, w)
      if w != 0
        zr_big_word_set(o + (n * 8), w)
        n += 1
      end
      k = per
    end
    p
  end

  # The same for `chunks` chunks, which are BIG_TEXT_SPLIT or more. The parts
  # of BIG_TEXT_PART chunks go to `o` one by one, the last digits lowest.
  # Then each two neighbours join, by a product with the power of the chunk
  # that the lower one is below, until one is left.
  #: (ptr, ptr, ptr, word, word) -> void
  def zr_big_text_long(b, o, p, count, chunks)
    per = BigBase[b].per
    size = BIG_TEXT_PART
    zr_big_words_zero(o, chunks)
    at = ((chunks - 1) / size) * size
    # The first part has the digits that are left over.
    k = count - (at * per)
    while at >= 0
      p = zr_big_text_small(b, o + (at * 8), p, k)
      k = size * per
      at -= size
    end
    # Half of the block has the power, and half its square or a product.
    room = (2 * chunks) + 64
    power = zr_xmalloc(room * 2 * 8)
    other = power + (room * 8)
    chunk = BigBase[b].chunk >> BigBase[b].shift
    zr_big_word_set(power, chunk)
    n = 1
    while n < size
      zr_big_word_set(power + (n * 8), zr_big_words_times(power, power, n, chunk, Machine.ptr(0)))
      n += 1
    end
    while size < chunks
      at = 0
      while at + size < chunks
        low = o + (at * 8)
        high = low + (size * 8)
        left = chunks - at - size
        # The words of the higher part, without the zeros on top. Its
        # product and the lower part take no more.
        m = zr_big_words_length(high, left < size ? left : size)
        if m > 0
          zr_big_words_product(other, power, size, high, m)
          up = zr_big_words_add(low, other, size, low, size)
          zr_big_words_carry(high, other + (size * 8), m, up)
        end
        at += 2 * size
      end
      if 2 * size < chunks
        zr_big_words_product(other, power, size, power, size)
        t = power
        power = other
        other = t
      end
      size *= 2
    end
    zr_sized_xfree(power < other ? power : other, room * 2 * 8)
  end

  # The Integer of `count` digits in a base that is a power of two, from the
  # last digit's bits up.
  #: (ptr, ptr, word, word, bool) -> value
  def zr_int_parse_bits(p, stop, base, count, neg)
    per = Machine.ctz(base)
    room = ((count * per) >> 6) + 1
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    n = 0
    w = Machine.ptr(0)
    held = 0
    while stop > p
      stop -= 1
      c = Machine.u8(Machine.load8(stop, 0))
      if c != 95
        d = Machine.ptr(zr_digit_value(c))
        w |= Machine.ushl_wrap(d, held)
        held += per
        if held >= 64
          zr_big_word_set(o + (n * 8), w)
          n += 1
          held -= 64
          w = d >> (per - held)
        end
      end
    end
    zr_big_word_set(o + (n * 8), w)
    zr_big_words_zero(o + ((n + 1) * 8), room - n - 1)
    zr_int_made(o, block, room, neg)
  end

  # The Integer at the start of `s`, as rb_int_parse_cstr reads one that text
  # may follow: blanks, a sign, the prefix of the base, then digits with
  # single underscores between them. A `radix` below zero is the base of a
  # number that has no prefix, where any prefix gives the base; after -10, a
  # zero in front is one, of base 8.
  #: (value, value) -> value
  def zr_str_to_int(s, radix)
    p = RString[s].ptr
    stop = p + RString[s].len
    while p < stop && zr_blank_byte_p(Machine.u8(Machine.load8(p, 0)))
      p += 1
    end
    neg = false
    if p < stop
      sign = Machine.u8(Machine.load8(p, 0))
      if sign == 45 || sign == 43
        neg = sign == 45
        p += 1
      end
    end
    base = zr_fix2long(radix)
    if stop - p > 1 && Machine.u8(Machine.load8(p, 0)) == 48
      named = zr_prefix_base(Machine.u8(Machine.load8(p, 1)))
      if named != 0 && (base < 0 || named == base)
        base = named
        p += 2
      elsif base == -10
        base = 8
      end
    end
    if base < 0
      base = 0 - base
    end
    # The digits make a word until one is too many for it.
    from = p
    w = Machine.ptr(0)
    over = Machine.ptr(0)
    while p < stop
      c = Machine.u8(Machine.load8(p, 0))
      d = zr_digit_of(c)
      if d < base
        if over == 0
          w, over = Machine.umul_add(w, base, d, 0)
        end
        p += 1
      elsif c == 95 && p > from && p + 1 < stop && zr_digit_of(Machine.u8(Machine.load8(p, 1))) < base
        p += 1
      else
        break
      end
    end
    over == 0 ? zr_int_of_word(w, neg) : zr_int_parse(from, p, base, neg)
  end

  # The Integer that the whole of `s` is, as rb_int_parse_cstr reads it for
  # Integer(), with `radix` as for `zr_str_to_int`. Nil for a text that is no
  # number, and false for a base that no number has. ruby stops at a NUL in a
  # number that has an underscore or that a word does not hold, and does not
  # look at the text after it.
  #: (value, value) -> value
  def zr_str_whole_int(s, radix)
    p = RString[s].ptr
    from = p
    stop = p + RString[s].len
    while p < stop && zr_blank_byte_p(Machine.u8(Machine.load8(p, 0)))
      p += 1
    end
    neg = false
    if p < stop
      sign = Machine.u8(Machine.load8(p, 0))
      if sign == 45 || sign == 43
        neg = sign == 45
        p += 1
      end
    end
    if p == stop && p > from
      return Machine.value(QNIL)
    end
    base = zr_fix2long(radix)
    if stop - p > 1 && Machine.u8(Machine.load8(p, 0)) == 48
      named = zr_prefix_base(Machine.u8(Machine.load8(p, 1)))
      if named != 0 && (base < 0 || named == base)
        base = named
        p += 2
      elsif base < 0
        base = 8
      end
    end
    if base < 0
      base = 0 - base
    end
    if base < 2 || base > 36
      return Machine.value(QFALSE)
    end
    p = zr_zeros_skipped(p, stop)
    if p == stop || zr_digit_of(Machine.u8(Machine.load8(p, 0))) >= base
      return Machine.value(QNIL)
    end
    # The digits make a word until one is too many for it.
    from = p
    w = Machine.ptr(0)
    over = Machine.ptr(0)
    long = false
    while p < stop
      c = Machine.u8(Machine.load8(p, 0))
      d = zr_digit_of(c)
      if d < base
        if over == 0
          w, over = Machine.umul_add(w, base, d, 0)
        end
      elsif c == 95
        long = true
        if p + 1 == stop || zr_digit_of(Machine.u8(Machine.load8(p, 1))) >= base
          return Machine.value(QNIL)
        end
      else
        break
      end
      p += 1
    end
    rest = p
    while rest < stop && zr_blank_byte_p(Machine.u8(Machine.load8(rest, 0)))
      rest += 1
    end
    if rest < stop && (Machine.u8(Machine.load8(rest, 0)) != 0 || !(long || over != 0))
      return Machine.value(QNIL)
    end
    over == 0 ? zr_int_of_word(w, neg) : zr_int_parse(from, p, base, neg)
  end

  # Where the number that starts at `p` starts after the zeros in front of it,
  # and after a single underscore between two of them. The last zero stays
  # when nothing follows it.
  #: (ptr, ptr) -> ptr
  def zr_zeros_skipped(p, stop)
    while p + 1 < stop && Machine.u8(Machine.load8(p, 0)) == 48
      c = Machine.u8(Machine.load8(p, 1))
      if c == 0 || zr_blank_byte_p(c)
        return p
      end
      p += 1
      if c == 95
        after = p + 1 < stop ? Machine.u8(Machine.load8(p, 1)) : 0
        if after == 0 || after == 95 || zr_blank_byte_p(after)
          return p
        end
        p += 1
      end
    end
    p
  end

  # The value of the byte `b` as a digit of base 36, or 99.
  #: (word) -> word
  def zr_digit_of(b)
    if b <= 57
      return b < 48 ? 99 : b - 48
    end
    letter = (b | 32) - 97
    b >= 65 && letter >= 0 && letter < 26 ? letter + 10 : 99
  end

  # The base that the letter `b` after a zero names, or 0.
  #: (word) -> word
  def zr_prefix_base(b)
    letter = b | 32
    if letter == 120
      return 16
    end
    if letter == 98
      return 2
    end
    letter == 111 ? 8 : (letter == 100 ? 10 : 0)
  end

  # An integer literal outside the fixnum range. The first time its site
  # runs, its decimal digits are read. A table keeps the Integer at the
  # site's index, and later runs return the same Integer.
  G_BIG_LITERALS = 54

  #: (word, ptr, word) -> value
  def zr_big_literal(index, bytes, n)
    big = zr_site_literal(G_BIG_LITERALS, index)
    if big != QNIL
      return big
    end
    neg = Machine.load8(bytes, 0) == Machine.i8(45)
    big = zr_int_parse(neg ? bytes + 1 : bytes, bytes + n, 10, neg)
    zr_site_literal_set(G_BIG_LITERALS, index, big)
    big
  end
end
