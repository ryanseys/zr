module Zr::Kern
  # Powers, powers under a modulus, greatest common divisors and digits of
  # Integers, over the words of big_words.rb. Each def keeps its numbers in
  # one block for the whole loop, where the same loop in Ruby makes an
  # Integer for each step.

  # The bits of a power that need no closer look: rb_big_pow refuses more
  # (Integer#pow_too_large?).
  BIG_POW_BITS = 1 << 34
  # The largest window of zr_int_powmod in bits, and the odd powers that it
  # keeps.
  BIG_WINDOW = 6
  # The bits of two numbers from which one round of Lehmer's method makes its
  # matrix. The matrix then has numbers of half as many.
  BIG_LEHMER_BITS = 60

  # --- powers ----------------------------------------------------------------

  # `x ** y` for an Integer, or nil when the core has more to do: `y` is no
  # fixnum or below zero, or the power is so long that ruby may refuse it.
  #: (value, value) -> value
  def zr_int_pow(x, y)
    if !zr_fixnum_p(y) || Machine.word(y) < 0
      return Machine.value(QNIL)
    end
    e = zr_fix2long(y)
    if e == 0
      return zr_fix(1)
    end
    neg = zr_int_neg_p(x) && (e & 1) != 0
    if zr_fixnum_p(x)
      b = zr_word_size(zr_fix2long(x))
      r = Machine.ptr(1)
      over = Machine.ptr(0)
      k = e
      while k != 0 && over == 0
        if (k & 1) != 0
          r, over = Machine.umul_add(r, b, 0, 0)
        end
        k >>= 1
        if k != 0 && over == 0
          b, over = Machine.umul_add(b, b, 0, 0)
        end
      end
      if over == 0
        return zr_int_of_word(r, neg)
      end
    end
    if zr_big_words_bits(zr_int_words(x, Machine.slot(8)), zr_int_size(x)) > BIG_POW_BITS / e
      return Machine.value(QNIL)
    end
    zr_int_power(x, y)
  end

  # `x ** y` for an Integer of magnitude 2 or more and a fixnum above zero.
  # The zero bits at the end of `x` are a shift at the end, and the bits of
  # `y` go from the top, so that each product but the squares is one with the
  # words of `x`.
  #: (value, value) -> value
  def zr_int_power(x, y)
    e = zr_fix2long(y)
    p = zr_int_words(x, Machine.slot(8))
    n = zr_int_size(x)
    neg = zr_int_neg_p(x) && (e & 1) != 0
    bits = zr_big_words_bits(p, n)
    zeros = 0
    while Machine.load64(p + ((zeros >> 6) * 8), 0) == 0
      zeros += 64
    end
    zeros += Machine.ctz(Machine.load64(p + ((zeros >> 6) * 8), 0))
    bits -= zeros
    if bits == 1
      return zr_big_shl(zr_fix(neg ? 0 - 1 : 1), zeros * e)
    end
    # The odd part of `x`, in `m` words.
    m = (bits + 63) >> 6
    up = zeros * e
    # Each of the two numbers has room for the power, and for the zero words
    # on top of a product.
    room = ((bits * e) >> 6) + 3
    return zr_no_memory() unless zr_memory_made_p(((5 * room) + (up >> 6)) * 8)
    block = Machine.slot(BIG_ROOM * 8)
    base = zr_big_block(block, m)
    i = 0
    while i < m
      zr_big_word_set(base + (i * 8), zr_big_bits_at(p, n, zeros + (i * 64)))
      i += 1
    end
    work = zr_xmalloc(2 * room * 8)
    r = work
    other = work + (room * 8)
    zr_big_words_copy(r, base, m)
    size = m
    bit = 62 - Machine.clz(e)
    while bit >= 0
      zr_big_words_product(other, r, size, r, size)
      t = r
      r = other
      other = t
      size = zr_big_words_length(r, 2 * size)
      if ((e >> bit) & 1) != 0
        if m == 1
          top = zr_big_words_times(r, r, size, zr_big_word(base), Machine.ptr(0))
          if top != 0
            zr_big_word_set(r + (size * 8), top)
            size += 1
          end
        else
          zr_big_words_product(other, r, size, base, m)
          t = r
          r = other
          other = t
          size = zr_big_words_length(r, size + m)
        end
      end
      bit -= 1
    end
    words = up >> 6
    length = size + words + 1
    oblock = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(oblock, length)
    zr_big_words_zero(o, words)
    zr_big_word_set(o + ((length - 1) * 8), zr_big_words_up(o + (words * 8), r, size, up & 63))
    zr_sized_xfree(work, 2 * room * 8)
    zr_big_block_free(base, block, m)
    zr_int_made(o, oblock, length, neg)
  end

  # --- powers under a modulus --------------------------------------------------

  # `x.pow(e, m)` for three Integers, `e` not below zero and `m` not zero:
  # the power modulo `m`, with the sign of `m`.
  #: (value, value, value) -> value
  def zr_int_powmod(x, e, m)
    n = zr_int_size(m)
    d = zr_int_words(m, Machine.slot(8))
    b = zr_big_divide(x, m, BIG_MODULO)
    return b if b == QUNDEF
    # The rest has the sign of `m`. The one modulo the magnitude of `m` is
    # not below zero.
    if zr_int_neg_p(b)
      b = zr_big_sub(b, m)
      return b if b == QUNDEF
    end
    p = zr_int_words(e, Machine.slot(8))
    k = zr_int_size(e)
    r = zr_fix(0)
    if n == 1
      r = zr_int_of_word(zr_word_powmod(zr_big_word(zr_int_words(b, Machine.slot(8))), p, k, zr_big_word(d)), false)
    else
      r = zr_big_powmod(b, p, k, d, n)
      return r if r == QUNDEF
    end
    zr_int_neg_p(m) && r != zr_fix(0) ? zr_big_add(r, m) : r
  end

  # The same for words: `b`, which is below `d`, to the power of the `k` words
  # at `e`.
  #: (ptr, ptr, word, ptr) -> ptr
  def zr_word_powmod(b, e, k, d)
    k = zr_big_words_length(e, k)
    s = Machine.clz(Machine.word(d))
    up = Machine.ushl_wrap(d, s)
    v = zr_big_inverse(up)
    r = d == 1 ? Machine.ptr(0) : Machine.ptr(1)
    at = k == 0 ? 0 : zr_big_words_bits(e, k)
    while at > 0
      at -= 1
      r = zr_word_mulmod(r, r, s, up, v)
      if ((Machine.load64(e + ((at >> 6) * 8), 0) >> (at & 63)) & 1) != 0
        r = zr_word_mulmod(r, b, s, up, v)
      end
    end
    r
  end

  # `a * b` modulo `d >> s`, for `a` and `b` below that. The top bit of `d` is
  # set, and `v` is its inverse (zr_big_inverse).
  #: (ptr, ptr, word, ptr, ptr) -> ptr
  def zr_word_mulmod(a, b, s, d, v)
    # `a << s` is below `d`, so the product is below `d << 64`, and its rest
    # is that of `a * b`, shifted.
    w, left = Machine.umul_add(Machine.ushl_wrap(a, s), b, 0, 0)
    low, t = Machine.umul_add(left, v, w, 0)
    t = Machine.uadd_wrap(t, Machine.uadd_wrap(left, 1))
    r = Machine.usub_wrap(w, Machine.umul_wrap(t, d))
    if r > low
      r = Machine.uadd_wrap(r, d)
    end
    if r >= d
      r -= d
    end
    r >> s
  end

  # The power of `b`, which is not below zero and is below the `n` words at
  # `d`, by the `k` words at `e`: the magnitude of `b ** e` modulo `d`. All
  # products go modulo `d` shifted so that its top bit is set, a multiple of
  # `d`, and only the last rest goes modulo `d` itself. `size` bits of the
  # exponent that begin and end with a 1 are one product, with an odd power
  # of `b` from the table.
  #: (value, ptr, word, ptr, word) -> value
  def zr_big_powmod(b, e, k, d, n)
    k = zr_big_words_length(e, k)
    if k == 0
      return zr_fix(1)
    end
    bits = zr_big_words_bits(e, k)
    size = bits < 8 ? 1 : (bits < 36 ? 3 : (bits < 240 ? 4 : (bits < 670 ? 5 : BIG_WINDOW)))
    odd = 1 << (size - 1)
    # The block has the table, the shifted divisor, two products, a quotient
    # and the work of a division.
    room = (odd * n) + n + (4 * n) + n + 1 + zr_big_words_divide_room(n)
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    table = zr_xmalloc(room * 8)
    m = table + (odd * n * 8)
    r = m + (n * 8)
    other = r + (2 * n * 8)
    q = other + (2 * n * 8)
    work = q + ((n + 1) * 8)
    s = Machine.clz(Machine.load64(d + ((n - 1) * 8), 0))
    zr_big_words_up(m, d, n, s)
    v = zr_big_inverse_two(zr_big_word(m + ((n - 1) * 8)), zr_big_word(m + ((n - 2) * 8)))
    c = zr_int_size(b)
    zr_big_words_copy(table, zr_int_words(b, Machine.slot(8)), c)
    zr_big_words_zero(table + (c * 8), n - c)
    if odd > 1
      zr_big_words_product(other, table, n, table, n)
      zr_big_words_divide(q, other, 2 * n, m, n, v, work)
      i = 1
      while i < odd
        zr_big_words_product(r, table + ((i - 1) * n * 8), n, other, n)
        zr_big_words_divide(q, r, 2 * n, m, n, v, work)
        zr_big_words_copy(table + (i * n * 8), r, n)
        i += 1
      end
    end
    first = true
    at = bits - 1
    while at >= 0
      # The bits of the next product, `low` to `at`; none for a zero.
      low = at
      if ((Machine.load64(e + ((at >> 6) * 8), 0) >> (at & 63)) & 1) != 0
        low = at < size ? 0 : at - size + 1
        while ((Machine.load64(e + ((low >> 6) * 8), 0) >> (low & 63)) & 1) == 0
          low += 1
        end
      end
      count = at - low + 1
      digit = Machine.word(zr_big_bits_at(e, k, low)) & ((1 << count) - 1)
      if first
        zr_big_words_copy(r, table + ((digit >> 1) * n * 8), n)
        first = false
      else
        i = 0
        while i < count || (digit != 0 && i == count)
          if i < count
            zr_big_words_product(other, r, n, r, n)
          else
            zr_big_words_product(other, r, n, table + ((digit >> 1) * n * 8), n)
          end
          zr_big_words_divide(q, other, 2 * n, m, n, v, work)
          t = r
          r = other
          other = t
          i += 1
        end
      end
      at = low - 1
    end
    # The rest is below the shifted divisor.
    c = zr_big_words_length(r, n)
    if c == n && zr_big_words_cmp(r, d, n) >= 0
      zr_big_word_set(r + (n * 8), zr_big_words_up(r, r, n, s))
      zr_big_words_divide(q, r, n + 1, m, n, v, work)
      if s != 0
        zr_big_words_shr(r, r, n, s, Machine.ptr(0))
      end
    end
    result = zr_int_copy(r, n, false)
    zr_sized_xfree(table, room * 8)
    result
  end

  # --- greatest common divisor -----------------------------------------------------

  # `x.gcd(y)` for two Integers.
  #: (value, value) -> value
  def zr_int_gcd(x, y)
    n = zr_int_size(x)
    m = zr_int_size(y)
    if n == 1 && m == 1
      return zr_int_of_word(zr_word_gcd(zr_big_word(zr_int_words(x, Machine.slot(8))), zr_big_word(zr_int_words(y, Machine.slot(8)))), false)
    end
    if zr_big_cmp_size(x, y) < 0
      t = x
      x = y
      y = t
      n = zr_int_size(x)
      m = zr_int_size(y)
    end
    # Three numbers, which change places, a quotient, and the work of a
    # division.
    room = (3 * n) + (n + 1) + (n + 1 + n) + zr_big_words_divide_room(m)
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    a = zr_xmalloc(room * 8)
    size = zr_big_gcd(a, a + (n * 8), a + (2 * n * 8), a + (3 * n * 8), a + (((4 * n) + 1) * 8), x, y)
    # The common divisor is where the count says: its block is the first, the
    # second or the third.
    r = zr_int_copy(a + ((size >> 60) * n * 8), size & 0xFFF_FFFF_FFFF_FFFF, false)
    zr_sized_xfree(a, room * 8)
    r
  end

  # The common divisor of `x` and `y`, `|x| >= |y|` and `x` of two words or
  # more, in one of the blocks `a`, `b` and `c`, each with room for the words
  # of `x`. Returns its length, and the number of its block from bit 60. `q`
  # and `u` are the work of zr_big_words_divmod.
  #
  # Most quotients of Euclid's method fit in a few bits, and the top bits of
  # the two numbers give them. Lehmer's method takes as many steps as those
  # allow in a few words, and does all of them to the numbers in one pass
  # with the matrix that they make (Knuth, algorithm L, with Collins's test
  # of the quotients).
  #: (ptr, ptr, ptr, ptr, ptr, value, value) -> word
  def zr_big_gcd(a, b, c, q, u, x, y)
    first = a
    second = b
    n = zr_int_size(x)
    m = zr_int_size(y)
    zr_big_words_copy(a, zr_big_words(x), n)
    zr_big_words_copy(b, zr_int_words(y, Machine.slot(8)), m)
    m = zr_big_words_length(b, m)
    while m > 1
      k = 0
      # The matrix: the next numbers are `ka * a - kb * b` and
      # `kd * b - kc * a`, or the same with the factors changed over after an
      # odd count of steps.
      ka = 1
      kb = 0
      kc = 0
      kd = 1
      if n - m < 2
        at = zr_big_words_bits(a, n) - BIG_LEHMER_BITS
        h = Machine.word(zr_big_bits_at(a, n, at))
        l = Machine.word(zr_big_bits_at(b, m, at))
        while l != kc
          f = (h + ka - 1) / (l - kc)
          s = kb + (f * kd)
          t = h - (f * l)
          break if s > t
          h = l
          l = t
          t = ka + (f * kc)
          ka = kd
          kb = kc
          kc = s
          kd = t
          k += 1
        end
      end
      if k == 0
        # One step of Euclid's method.
        zr_big_words_divmod(q, u, a, n, b, m)
        zr_big_words_copy(a, u, m)
        n = m
        m = zr_big_words_length(a, m)
        o = a
        a = b
        b = o
      else
        zr_big_words_zero(b + (m * 8), n - m)
        if (k & 1) == 0
          zr_big_words_mix(c, a, ka, b, kb, n)
          zr_big_words_mix(b, b, kd, a, kc, n)
        else
          zr_big_words_mix(c, b, ka, a, kb, n)
          zr_big_words_mix(b, a, kd, b, kc, n)
        end
        o = a
        a = c
        c = o
        n = zr_big_words_length(a, n)
        m = zr_big_words_length(b, n)
      end
    end
    if m == 1
      zr_big_words_divmod(q, u, a, n, b, 1)
      zr_big_word_set(a, zr_word_gcd(zr_big_word(b), zr_big_word(u)))
      n = 1
    end
    n | ((a == first ? 0 : (a == second ? 1 : 2)) << 60)
  end

  # `o = x * p - y * q` for `x` and `y` of `n` words, a number that is not
  # below zero and takes no more. `o` can be `x` or `y`.
  #: (ptr, ptr, word, ptr, word, word) -> void
  def zr_big_words_mix(o, x, p, y, q, n)
    up = Machine.ptr(0)
    down = Machine.ptr(0)
    carry = Machine.ptr(1)
    i = 0
    while i < n
      a, up = Machine.umul_add(zr_big_word(x + (i * 8)), p, up, 0)
      b, down = Machine.umul_add(zr_big_word(y + (i * 8)), q, down, 0)
      left, carry = Machine.umul_add(a, 1, zr_big_not(b), carry)
      zr_big_word_set(o + (i * 8), left)
      i += 1
    end
  end

  # The greatest common divisor of two words, by Stein's method.
  #: (ptr, ptr) -> ptr
  def zr_word_gcd(a, b)
    if a == 0
      return b
    end
    if b == 0
      return a
    end
    s = Machine.ctz(Machine.word(a | b))
    a >>= Machine.ctz(Machine.word(a))
    while b != 0
      b >>= Machine.ctz(Machine.word(b))
      if a > b
        t = a
        a = b
        b = t
      end
      b -= a
    end
    a << s
  end

  # --- digits ------------------------------------------------------------------------

  # `v.digits(base)` for an Integer above zero and a fixnum of 2 or more: its
  # digits, the lowest first. A short number divides by the largest power of
  # the base in a word, and a long one in a base that `to_s` has splits there.
  #: (value, value) -> value
  def zr_int_digits(v, radix)
    base = zr_fix2long(radix)
    out = zr_ary_new(0)
    if zr_fixnum_p(v)
      w = zr_fix2long(v)
      while w > 0
        zr_ary_push(out, zr_fix(w % base))
        w = w / base
      end
      return out
    end
    n = zr_big_size(v)
    if n >= BIG_DIGITS_SPLIT && base <= 36
      text = zr_big_to_s(v, base)
      return text if text == QUNDEF
      i = RString[text].len
      out = zr_ary_made(i)
      return out if out == QUNDEF
      while i > 0
        i -= 1
        zr_ary_push(out, zr_fix(zr_digit_value(Machine.u8(Machine.load8(RString[text].ptr + i, 0)))))
      end
      return out
    end
    b = Machine.slot(BigBase.size)
    zr_big_base(b, base)
    return zr_no_memory() unless zr_memory_made_p(n * 8)
    u = zr_xmalloc(n * 8)
    zr_big_words_copy(u, zr_big_words(v), n)
    s = BigBase[b].shift
    size = n
    while size > 0
      left = s == 0 ? Machine.ptr(0) : zr_big_words_shl(u, u, size, s)
      chunk = zr_big_words_divide_word(u, u, size, BigBase[b].chunk, BigBase[b].inverse, left) >> s
      size = zr_big_words_length(u, size)
      # The digits of the top chunk end with its last one above zero.
      k = BigBase[b].per
      while size > 0 ? k > 0 : chunk != 0
        q = chunk / base
        if zr_ary_pushed(out, zr_fix(Machine.word(chunk - (q * base)))) == QUNDEF
          zr_sized_xfree(u, n * 8)
          return Machine.value(QUNDEF)
        end
        chunk = q
        k -= 1
      end
    end
    zr_sized_xfree(u, n * 8)
    out
  end
end
