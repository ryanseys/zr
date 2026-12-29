module Zr::Kern
  # Integers past the fixnum range. A bignum is a cell of class Integer
  # with the words of its magnitude, the lowest first, and its sign in the
  # header. Each value that fits a fixnum is one, so the top word of a
  # bignum is never zero, and its magnitude is 2**62 or more.
  #
  # The words are in the cell when it has room for them (FL_EMBED), and
  # their count is in the header. A longer bignum has a block of exactly
  # `len` words. No word changes after a def here gives the bignum out, so
  # the program sees a frozen value.
  #
  # The defs of this file take any two Integers. They compute into a block
  # of their own frame, or a malloc block for a long result, and make the
  # cell at the end, when they know the length. Each first asks for the
  # memory of all its blocks, and gives undef when there is none. The loops
  # are in big_words.rb.
  class RBignum < Layout
    attr_reader :basic #: RBasic
    attr_accessor :len #: word
    attr_accessor :ptr #: ptr
  end

  # The sign of a bignum: set below zero.
  FL_NEGATIVE = 1 << 45
  # The lowest bit of an embedded bignum's count of words in the header.
  BIG_COUNT_BIT = 40
  # The words that the largest cell has room for.
  BIG_EMBED = 30
  # The words of the block that a def has in its frame for a result.
  BIG_ROOM = 32
  # The same for the operands of a division.
  BIG_DIVIDE_ROOM = 72
  # The lowest magnitude that is no fixnum.
  BIG_LOWEST = 1 << 62

  # What zr_big_divide returns.
  BIG_QUOTIENT = 0
  BIG_MODULO = 1
  BIG_PAIR = 2

  # The operator of zr_big_bitwise.
  BIG_AND = 0
  BIG_OR = 1
  BIG_XOR = 2

  # --- reading an Integer -------------------------------------------------

  #: (value) -> bool
  def zr_big_p(v)
    zr_cell_p(v, T_BIGNUM)
  end

  #: (value) -> bool
  def zr_integer_p(v)
    zr_fixnum_p(v) || zr_big_p(v)
  end

  # The words of a bignum's magnitude.
  #: (value) -> ptr
  def zr_big_words(v)
    (RBasic[v].flags & FL_EMBED) != 0 ? Machine.ptr(v) + 16 : RBignum[v].ptr
  end

  # The count of its words.
  #: (value) -> word
  def zr_big_size(v)
    flags = RBasic[v].flags
    (flags & FL_EMBED) != 0 ? (flags >> BIG_COUNT_BIT) & 31 : RBignum[v].len
  end

  #: (value) -> bool
  def zr_big_neg_p(v)
    (RBasic[v].flags & FL_NEGATIVE) != 0
  end

  # The words of any Integer's magnitude. A fixnum's one word goes to
  # `slot`, which is 0 for the fixnum 0.
  #: (value, ptr) -> ptr
  def zr_int_words(v, slot)
    if zr_fixnum_p(v)
      zr_big_word_set(slot, zr_word_size(zr_fix2long(v)))
      return slot
    end
    zr_big_words(v)
  end

  #: (value) -> word
  def zr_int_size(v)
    zr_fixnum_p(v) ? 1 : zr_big_size(v)
  end

  #: (value) -> bool
  def zr_int_neg_p(v)
    zr_fixnum_p(v) ? Machine.word(v) < 0 : zr_big_neg_p(v)
  end

  # The magnitude of a signed word.
  #: (word) -> ptr
  def zr_word_size(n)
    n < 0 ? Machine.usub_wrap(Machine.ptr(0), n) : Machine.ptr(n)
  end

  # --- making an Integer --------------------------------------------------

  # A bignum with room for `n` words, at least one, which the caller
  # writes. It is the caller's to give a value that is no fixnum.
  #: (word, bool) -> value
  def zr_big_alloc(n, neg)
    flags = T_BIGNUM | FL_ALLOCATED | FL_FREEZE | (neg ? FL_NEGATIVE : 0)
    if n > BIG_EMBED
      return zr_big_with(zr_xmalloc(n * 8), n, neg)
    end
    c = n <= 2 ? 0 : (n <= 6 ? 1 : (n <= 14 ? 2 : 3))
    zr_alloc_in(flags | FL_EMBED | (n << BIG_COUNT_BIT), zr_global(G_INTEGER), c)
  end

  # A bignum with the `n` words of the malloc block at `p`, which is its
  # own from now on.
  #: (ptr, word, bool) -> value
  def zr_big_with(p, n, neg)
    big = zr_alloc_in(T_BIGNUM | FL_ALLOCATED | FL_FREEZE | (neg ? FL_NEGATIVE : 0), zr_global(G_INTEGER), 0)
    RBignum[big].len = n
    RBignum[big].ptr = p
    zr_own(big)
    big
  end

  # The Integer with the magnitude `w`, below zero when `neg`.
  #: (ptr, bool) -> value
  def zr_int_of_word(w, neg)
    if w < BIG_LOWEST
      return zr_fix(neg ? 0 - Machine.word(w) : Machine.word(w))
    end
    if neg && w == BIG_LOWEST
      return zr_fix(0 - BIG_LOWEST)
    end
    big = zr_big_alloc(1, neg)
    zr_big_word_set(Machine.ptr(big) + 16, w)
    big
  end

  # The same for a magnitude of two words.
  #: (ptr, ptr, bool) -> value
  def zr_int_of_words(low, high, neg)
    if high == 0
      return zr_int_of_word(low, neg)
    end
    big = zr_big_alloc(2, neg)
    zr_big_word_set(Machine.ptr(big) + 16, low)
    zr_big_word_set(Machine.ptr(big) + 24, high)
    big
  end

  # The same for the `n` words at `p`, which are copied.
  #: (ptr, word, bool) -> value
  def zr_int_copy(p, n, neg)
    n = zr_big_words_length(p, n)
    if n < 2
      return zr_int_of_word(n == 0 ? Machine.ptr(0) : zr_big_word(p), neg)
    end
    big = zr_big_alloc(n, neg)
    zr_big_words_copy(zr_big_words(big), p, n)
    big
  end

  # A block for `n` words: `block`, which has room for BIG_ROOM, or one from
  # malloc.
  #: (ptr, word) -> ptr
  def zr_big_block(block, n)
    n <= BIG_ROOM ? block : zr_xmalloc(n * 8)
  end

  # The Integer of the `room` words at `o`, a block of zr_big_block(block,
  # room). A bignum keeps a malloc block that it almost fills. The malloc
  # total then counts the words in use, because a sweep takes off only
  # those.
  #: (ptr, ptr, word, bool) -> value
  def zr_int_made(o, block, room, neg)
    if o == block
      return zr_int_copy(o, room, neg)
    end
    n = zr_big_words_length(o, room)
    if n > BIG_EMBED && (room - n) * 8 <= room
      h = zr_heap()
      Heap[h].malloced = Heap[h].malloced - ((room - n) * 8)
      return zr_big_with(o, n, neg)
    end
    r = zr_int_copy(o, n, neg)
    zr_sized_xfree(o, room * 8)
    r
  end

  # Whether a small Integer can hold the signed word `n`.
  #: (word) -> bool
  def zr_word_fits_p(n)
    Machine.shl_wrap(n, 1) >> 1 == n
  end

  # An Integer from a signed word.
  #: (word) -> value
  def zr_int_from_word(n)
    if zr_word_fits_p(n)
      return zr_fix(n)
    end
    zr_int_of_word(zr_word_size(n), n < 0)
  end

  # An Integer from a word that holds an unsigned number, as rb_ulong2num
  # reads one.
  #: (word) -> value
  def zr_int_from_uword(n)
    zr_int_of_word(Machine.ptr(n), false)
  end

  # Writes the value of a bignum to `out` when a signed word holds it, as
  # NUM2LONG does.
  #: (value, ptr) -> bool
  def zr_big_to_long(v, out)
    if zr_big_size(v) > 1
      return false
    end
    w = zr_big_word(zr_big_words(v))
    neg = zr_big_neg_p(v)
    if w >> 63 != 0 && !(neg && w == Machine.ushl_wrap(Machine.ptr(1), 63))
      return false
    end
    Machine.store64(out, 0, neg ? Machine.word(Machine.usub_wrap(Machine.ptr(0), w)) : Machine.word(w))
    true
  end

  # --- order and equality -------------------------------------------------

  # -1, 0 or 1 as `|x|` is below, equal to or above `|y|`.
  #: (value, value) -> word
  def zr_big_cmp_size(x, y)
    n = zr_int_size(x)
    m = zr_int_size(y)
    if n != m
      return n < m ? -1 : 1
    end
    zr_big_words_cmp(zr_int_words(x, Machine.slot(8)), zr_int_words(y, Machine.slot(8)), n)
  end

  # -1, 0 or 1 as `x` is below, equal to or above `y`.
  #: (value, value) -> word
  def zr_int_cmp(x, y)
    if zr_fixnum_p(x) && zr_fixnum_p(y)
      if x == y
        return 0
      end
      return Machine.word(x) < Machine.word(y) ? -1 : 1
    end
    neg = zr_int_neg_p(x)
    if neg != zr_int_neg_p(y)
      return neg ? -1 : 1
    end
    neg ? zr_big_cmp_size(y, x) : zr_big_cmp_size(x, y)
  end

  # Compares an Integer with a double exactly: -1, 0, 1, or 2 for NaN.
  #: (value, f64) -> word
  def zr_int_cmp_double(v, d)
    if zr_fixnum_p(v)
      return zr_int_float_cmp(zr_fix2long(v), d)
    end
    if zr_nan_p(d)
      return 2
    end
    neg = zr_big_neg_p(v)
    # A bignum is outside of the fixnums, so its sign settles it for each
    # double in them, and for each of the other sign.
    size = neg ? -d : d
    if size < Machine.f64(F64_TWO_62)
      return neg ? -1 : 1
    end
    if zr_inf_p(d)
      return neg ? 1 : -1
    end
    p = Machine.slot(F64_WORDS * 8)
    m = zr_double_words(size, p)
    n = zr_big_size(v)
    c = n != m ? (n < m ? -1 : 1) : zr_big_words_cmp(zr_big_words(v), p, n)
    neg ? 0 - c : c
  end

  # A bignum's hash, from its sign and its words, so equal ones have the
  # same hash. The run's seed comes first, as in rb_big_hash.
  #: (value) -> value
  def zr_big_hash(v)
    h = zr_hash_seed_word() ^ (zr_big_neg_p(v) ? 1 : 2)
    p = zr_big_words(v)
    stop = p + (zr_big_size(v) * 8)
    while p < stop
      h = zr_hash_mix(h ^ Machine.load64(p, 0))
      p += 8
    end
    zr_fix(h & 4611686018427387903)
  end

  # --- doubles ------------------------------------------------------------

  # The bits of 2.0**62 and of the infinities, and the words of the largest
  # double.
  F64_TWO_62 = 0x43D0_0000_0000_0000
  F64_INFINITY = 0x7FF0_0000_0000_0000
  F64_MINUS_INFINITY = -0x10_0000_0000_0000
  F64_WORDS = 17

  # Writes the words of the double `d`, an integer of 2**62 or more, to
  # `out`. Returns their count.
  #: (f64, ptr) -> word
  def zr_double_words(d, out)
    bits = Machine.bits(d)
    shift = (bits >> 52) - 1075
    fraction = Machine.ptr((bits & 0xF_FFFF_FFFF_FFFF) | 0x10_0000_0000_0000)
    at = shift >> 6
    zr_big_words_zero(out, at)
    s = shift & 63
    low = Machine.ushl_wrap(fraction, s)
    high = s == 0 ? Machine.ptr(0) : fraction >> (64 - s)
    zr_big_word_set(out + (at * 8), low)
    zr_big_word_set(out + ((at + 1) * 8), high)
    # A shift of 10 or 11 has all of the fraction in the low word.
    high == 0 ? at + 1 : at + 2
  end

  # The Integer of a double that is an integer of 2**62 or more, or the
  # negative of one.
  #: (f64) -> value
  def zr_big_from_double(d)
    p = Machine.slot((F64_WORDS + 1) * 8)
    n = zr_double_words(Machine.fabs(d), p)
    zr_int_copy(p, n, d < Machine.to_f64(0))
  end

  # The double nearest to an Integer. A bignum gives its top 62 bits, and
  # the lowest of them is set when there is a bit below: then the one
  # rounding is right.
  #: (value) -> f64
  def zr_int_double(v)
    if zr_fixnum_p(v)
      return Machine.to_f64(zr_fix2long(v))
    end
    p = zr_big_words(v)
    n = zr_big_size(v)
    lost = zr_big_words_bits(p, n) - 62
    top = Machine.word(zr_big_bits_at(p, n, lost))
    if zr_big_low_bits_p(p, lost)
      top |= 1
    end
    if lost > 1023
      zr_out_of_float_range()
      return Machine.f64(zr_big_neg_p(v) ? F64_MINUS_INFINITY : F64_INFINITY)
    end
    d = Machine.to_f64(top) * Machine.f64((lost + 1023) << 52)
    if zr_inf_p(d)
      zr_out_of_float_range()
    end
    zr_big_neg_p(v) ? -d : d
  end

  # rb_big2dbl's warning, with -w.
  #: () -> void
  def zr_out_of_float_range
    if zr_gvar_get(Machine.id(:$VERBOSE)) == QTRUE
      zr_warn_here(Machine.bytes("Integer out of Float range"), 26)
    end
  end

  # --- bits ----------------------------------------------------------------

  # The bits of the `n` words at `p`, whose top word is not zero.
  #: (ptr, word) -> word
  def zr_big_words_bits(p, n)
    (n * 64) - Machine.clz(Machine.load64(p + ((n - 1) * 8), 0))
  end

  # The 64 bits from bit `at` of the `n` words at `p`, with zeros above.
  #: (ptr, word, word) -> ptr
  def zr_big_bits_at(p, n, at)
    i = at >> 6
    s = at & 63
    if i >= n
      return Machine.ptr(0)
    end
    w = zr_big_word(p + (i * 8)) >> s
    if s != 0 && i + 1 < n
      w |= Machine.ushl_wrap(zr_big_word(p + ((i + 1) * 8)), 64 - s)
    end
    w
  end

  # Whether one of the low `count` bits at `p` is set. They are all in the
  # number.
  #: (ptr, word) -> bool
  def zr_big_low_bits_p(p, count)
    words = count >> 6
    i = 0
    while i < words
      if Machine.load64(p + (i * 8), 0) != 0
        return true
      end
      i += 1
    end
    rest = count & 63
    rest != 0 && Machine.ushl_wrap(zr_big_word(p + (words * 8)), 64 - rest) != 0
  end

  # The position of the lowest set bit of a bignum.
  #: (value) -> word
  def zr_big_zeros(v)
    p = zr_big_words(v)
    i = 0
    while Machine.load64(p + (i * 8), 0) == 0
      i += 1
    end
    (i * 64) + Machine.ctz(Machine.load64(p + (i * 8), 0))
  end

  # Integer#bit_length: the bits up to the highest one that is not the
  # sign. Below zero these are the bits of `-n - 1`, one less than the
  # magnitude's when that is a power of two.
  #: (value) -> value
  def zr_int_bit_length(v)
    if zr_fixnum_p(v)
      return zr_fix_bit_length(v)
    end
    bits = zr_big_words_bits(zr_big_words(v), zr_big_size(v))
    if zr_big_neg_p(v) && zr_big_zeros(v) == bits - 1
      bits -= 1
    end
    zr_fix(bits)
  end

  # Integer#bit_count: the 1 bits of a number, or nil below zero.
  #: (value) -> value
  def zr_int_bit_count(v)
    if zr_int_neg_p(v)
      return Machine.value(QNIL)
    end
    p = zr_int_words(v, Machine.slot(8))
    stop = p + (zr_int_size(v) * 8)
    count = 0
    while p < stop
      count += Machine.popcnt(Machine.load64(p, 0))
      p += 8
    end
    zr_fix(count)
  end

  # `v[bit]` for a bignum and a bit at or above 0. Below zero, the bits
  # above the lowest set one are the magnitude's, flipped.
  #: (value, value) -> value
  def zr_big_bit(v, bit)
    neg = zr_big_neg_p(v)
    # Each bit at a bignum's position is the sign.
    at = zr_fixnum_p(bit) ? zr_fix2long(bit) : BIG_LOWEST
    set = (zr_big_bits_at(zr_big_words(v), zr_big_size(v), at) & 1) != 0
    if neg && at > zr_big_zeros(v)
      set = !set
    end
    zr_fix(set ? 1 : 0)
  end

  # --- sums ------------------------------------------------------------------

  # `x + y`, or `x - y` when `less`.
  #: (value, value, bool) -> value
  def zr_big_sum(x, y, less)
    a = zr_int_words(x, Machine.slot(8))
    b = zr_int_words(y, Machine.slot(8))
    n = zr_int_size(x)
    m = zr_int_size(y)
    neg = zr_int_neg_p(x)
    apart = neg != (zr_int_neg_p(y) != less)
    if n < m
      p = a
      a = b
      b = p
      k = n
      n = m
      m = k
      neg = neg != apart
    end
    room = n + 1
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    if apart
      neg = neg != zr_big_words_distance(o, a, n, b, m)
      zr_big_word_set(o + (n * 8), Machine.ptr(0))
    else
      zr_big_word_set(o + (n * 8), zr_big_words_add(o, a, n, b, m))
    end
    zr_int_made(o, block, room, neg)
  end

  #: (value, value) -> value
  def zr_big_add(x, y)
    zr_big_sum(x, y, false)
  end

  #: (value, value) -> value
  def zr_big_sub(x, y)
    zr_big_sum(x, y, true)
  end

  # --- products --------------------------------------------------------------

  #: (value, value) -> value
  def zr_big_mul(x, y)
    a = zr_int_words(x, Machine.slot(8))
    b = zr_int_words(y, Machine.slot(8))
    n = zr_int_size(x)
    m = zr_int_size(y)
    neg = zr_int_neg_p(x) != zr_int_neg_p(y)
    if n < m
      p = a
      a = b
      b = p
      k = n
      n = m
      m = k
    end
    if n == 1
      low, high = Machine.umul_add(zr_big_word(a), zr_big_word(b), 0, 0)
      return zr_int_of_words(low, high, neg)
    end
    room = n + m
    return zr_no_memory() unless zr_memory_made_p((room + zr_big_words_room(n)) * 8)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    zr_big_words_product(o, a, n, b, m)
    zr_int_made(o, block, room, neg)
  end

  # `o = a * b` for `a` of `n` words and `b` of `m`, `n >= m >= 1`. It
  # allocates the block that a long product works in.
  #: (ptr, ptr, word, ptr, word) -> void
  def zr_big_words_product(o, a, n, b, m)
    if a == b
      if n < BIG_SQUARE_KARATSUBA
        zr_big_words_square_school(o, a, n)
        return
      end
    elsif m < BIG_KARATSUBA
      zr_big_words_mul_school(o, a, n, b, m)
      return
    end
    bytes = zr_big_words_room(n) * 8
    work = zr_xmalloc(bytes)
    if a == b
      zr_big_words_square(o, a, n, work)
    else
      zr_big_words_mul(o, a, n, b, m, work)
    end
    zr_sized_xfree(work, bytes)
  end

  # --- quotients --------------------------------------------------------------

  # The floored quotient of `x` by `y`, the modulo, which has the sign of
  # `y`, or an Array of both, as `want` says.
  #: (value, value, word) -> value
  def zr_big_divide(x, y, want)
    if y == zr_fix(0)
      return zr_divided_by_zero()
    end
    # The quotient is below zero or zero.
    apart = zr_int_neg_p(x) != zr_int_neg_p(y)
    if zr_big_cmp_size(x, y) < 0
      if apart && x != zr_fix(0)
        rest = want == BIG_QUOTIENT ? y : zr_big_add(x, y)
        return rest == QUNDEF ? rest : zr_big_divided(zr_fix(0 - 1), rest, want)
      end
      return zr_big_divided(zr_fix(0), x, want)
    end
    a = zr_int_words(x, Machine.slot(8))
    b = zr_int_words(y, Machine.slot(8))
    n = zr_int_size(x)
    m = zr_int_size(y)
    # The quotient has at most n - m + 1 words, and one more takes the carry
    # of the floor.
    room = n - m + 2
    temp = n + 1 + m
    if m >= BIG_DIVIDE && room > BIG_DIVIDE
      temp += zr_big_words_divide_room(m)
    end
    return zr_no_memory() unless zr_memory_made_p((room + temp + m) * 8)
    qblock = Machine.slot(BIG_ROOM * 8)
    q = zr_big_block(qblock, room)
    ublock = Machine.slot(BIG_DIVIDE_ROOM * 8)
    u = temp <= BIG_DIVIDE_ROOM ? ublock : zr_xmalloc(temp * 8)
    zr_big_words_divmod(q, u, a, n, b, m)
    zr_big_word_set(q + ((room - 1) * 8), Machine.ptr(0))
    if apart && zr_big_words_length(u, m) != 0
      zr_big_words_carry(q, q, room, Machine.ptr(1))
      zr_big_words_sub(u, b, m, u, m)
    end
    quotient = y
    if want == BIG_MODULO
      zr_big_block_free(q, qblock, room)
    else
      quotient = zr_int_made(q, qblock, room, apart)
    end
    rest = y
    if want != BIG_QUOTIENT
      rest = zr_int_copy(u, m, zr_int_neg_p(y))
    end
    zr_big_block_free(u, ublock, temp)
    zr_big_divided(quotient, rest, want)
  end

  # `x.divmod(y)` for two Integers, `y` not zero.
  #: (value, value) -> value
  def zr_int_divmod(x, y)
    if zr_fixnum_p(x) && zr_fixnum_p(y)
      a = zr_fix2long(x)
      b = zr_fix2long(y)
      q = zr_floor_div(a, b)
      return zr_big_divided(zr_int_from_word(q), zr_fix(a - (q * b)), BIG_PAIR)
    end
    zr_big_divide(x, y, BIG_PAIR)
  end

  # What `want` says of a quotient and a modulo.
  #: (value, value, word) -> value
  def zr_big_divided(q, r, want)
    if want == BIG_QUOTIENT
      return q
    end
    if want == BIG_MODULO
      return r
    end
    pair = zr_ary_new(2)
    zr_ary_push(pair, q)
    zr_ary_push(pair, r)
    pair
  end

  #: (ptr, ptr, word) -> void
  def zr_big_block_free(p, block, n)
    if p != block
      zr_sized_xfree(p, n * 8)
    end
  end

  # `q = a / b` and the rest, for `a` of `n` words and `b` of `m`, `a` at or
  # above `b`. `q` gets `n - m + 1` words. `u` has room for `n + 1 + m` words,
  # and for zr_big_words_divide_room(m) more when the divisor and the
  # quotient have BIG_DIVIDE words. The rest is in its low `m` words.
  #: (ptr, ptr, ptr, word, ptr, word) -> void
  def zr_big_words_divmod(q, u, a, n, b, m)
    # Both go up by the zero bits on top of the divisor.
    s = Machine.clz(Machine.load64(b + ((m - 1) * 8), 0))
    if m == 1
      d = Machine.ushl_wrap(zr_big_word(b), s)
      left = zr_big_words_up(q, a, n, s)
      zr_big_word_set(u, zr_big_words_divide_word(q, q, n, d, zr_big_inverse(d), left) >> s)
      return
    end
    v = u + ((n + 1) * 8)
    zr_big_word_set(u + (n * 8), zr_big_words_up(u, a, n, s))
    zr_big_words_up(v, b, m, s)
    inverse = zr_big_inverse_two(zr_big_word(v + ((m - 1) * 8)), zr_big_word(v + ((m - 2) * 8)))
    zr_big_words_divide(q, u, n + 1, v, m, inverse, v + (m * 8))
    if s != 0
      zr_big_words_shr(u, u, m, s, Machine.ptr(0))
    end
  end

  # `o = x << s` as zr_big_words_shl, for `s` from 0.
  #: (ptr, ptr, word, word) -> ptr
  def zr_big_words_up(o, x, n, s)
    if s == 0
      zr_big_words_copy(o, x, n)
      return Machine.ptr(0)
    end
    zr_big_words_shl(o, x, n, s)
  end

  # --- shifts -----------------------------------------------------------------

  # `x << count`, for a count that is not negative.
  #: (value, word) -> value
  def zr_big_shl(x, count)
    a = zr_int_words(x, Machine.slot(8))
    n = zr_int_size(x)
    words = count >> 6
    room = n + words + 1
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    zr_big_words_zero(o, words)
    zr_big_word_set(o + ((room - 1) * 8), zr_big_words_up(o + (words * 8), a, n, count & 63))
    zr_int_made(o, block, room, zr_int_neg_p(x))
  end

  # `x >> count`, for a count that is not negative. The floor of a number
  # below zero that loses a set bit is one further from zero.
  #: (value, word) -> value
  def zr_big_shr(x, count)
    a = zr_int_words(x, Machine.slot(8))
    neg = zr_int_neg_p(x)
    words = count >> 6
    n = zr_int_size(x) - words
    if n <= 0
      return zr_fix(neg ? 0 - 1 : 0)
    end
    room = n + 1
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    s = count & 63
    if s == 0
      zr_big_words_copy(o, a + (words * 8), n)
    else
      zr_big_words_shr(o, a + (words * 8), n, s, Machine.ptr(0))
    end
    zr_big_word_set(o + (n * 8), Machine.ptr(0))
    if neg && zr_big_low_bits_p(a, count)
      zr_big_words_carry(o, o, room, Machine.ptr(1))
    end
    zr_int_made(o, block, room, neg)
  end

  # `x << count`, or `x >> count` when not `left`, for any count. To the
  # right, a count past the fixnums moves each bit out. To the left, CRuby's
  # big_shift2 and big_shift3 refuse a count of 2**67 or more and a result of
  # LONG_MAX / 4 digits of 32 bits, and then allocate the digits.
  #: (value, value, bool) -> value
  def zr_big_shift(x, count, left)
    if x == zr_fix(0)
      return x
    end
    if zr_int_neg_p(count)
      left = !left
    end
    size = zr_int_size(count)
    by = zr_big_word(zr_int_words(count, Machine.slot(8)))
    if !left
      if size > 1 || by >= BIG_LOWEST
        return zr_fix(zr_int_neg_p(x) ? 0 - 1 : 0)
      end
      return zr_big_shr(x, Machine.word(by))
    end
    if size > 1 || by >= 0x8000_0000
      high = size > 1 ? zr_big_word(zr_big_words(count) + 8) : Machine.ptr(0)
      bits = zr_big_words_bits(zr_int_words(x, Machine.slot(8)), zr_int_size(x))
      digits = Machine.uadd_wrap(Machine.ushl_wrap(high, 59) | (by >> 5), (bits + 31) >> 5)
      if size > 2 || high >= 8 || digits >= 0x1FFF_FFFF_FFFF_FFFF
        return zr_raise_msg(zr_core_class(Machine.id(:RangeError)), Machine.bytes("shift width too big"), 19)
      end
      return zr_no_memory() if digits >= 0x1000_0000_0000
    end
    zr_big_shl(x, Machine.word(by))
  end

  # --- bit operators ------------------------------------------------------------

  # `x & y`, `x | y` or `x ^ y`, as `op` says, over the words of two's
  # complement: a number below zero is its magnitude's complement plus one,
  # with ones above it. A result below zero turns back in the same way.
  #: (value, value, word) -> value
  def zr_big_bitwise(x, y, op)
    a = zr_int_words(x, Machine.slot(8))
    b = zr_int_words(y, Machine.slot(8))
    n = zr_int_size(x)
    m = zr_int_size(y)
    aneg = zr_int_neg_p(x)
    bneg = zr_int_neg_p(y)
    if n < m
      p = a
      a = b
      b = p
      k = n
      n = m
      m = k
      flag = aneg
      aneg = bneg
      bneg = flag
    end
    neg = op == BIG_AND ? aneg && bneg : (op == BIG_OR ? aneg || bneg : aneg != bneg)
    # An & with a number that is not below zero has no bit above that
    # number's. The result of two such numbers has no carry word.
    room = n + 1
    if op == BIG_AND && !bneg
      room = m
    elsif !aneg && !bneg
      room = n
    end
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    acarry = Machine.ptr(aneg ? 1 : 0)
    bcarry = Machine.ptr(bneg ? 1 : 0)
    carry = Machine.ptr(neg ? 1 : 0)
    aflip = Machine.ptr(aneg ? BIG_ONES : 0)
    bflip = Machine.ptr(bneg ? BIG_ONES : 0)
    flip = Machine.ptr(neg ? BIG_ONES : 0)
    i = 0
    while i < room
      p = i < n ? zr_big_word(a + (i * 8)) : Machine.ptr(0)
      q = i < m ? zr_big_word(b + (i * 8)) : Machine.ptr(0)
      p, acarry = Machine.umul_add(p ^ aflip, 1, acarry, 0)
      q, bcarry = Machine.umul_add(q ^ bflip, 1, bcarry, 0)
      r = op == BIG_AND ? p & q : (op == BIG_OR ? p | q : p ^ q)
      r, carry = Machine.umul_add(r ^ flip, 1, carry, 0)
      zr_big_word_set(o + (i * 8), r)
      i += 1
    end
    zr_int_made(o, block, room, neg)
  end

  # `~v` for a bignum: `-v - 1`.
  #: (value) -> value
  def zr_big_complement(v)
    n = zr_big_size(v)
    room = n + 1
    return zr_no_memory() unless zr_memory_made_p(room * 8)
    block = Machine.slot(BIG_ROOM * 8)
    o = zr_big_block(block, room)
    neg = zr_big_neg_p(v)
    if neg
      one = Machine.slot(8)
      zr_big_word_set(one, Machine.ptr(1))
      zr_big_words_sub(o, zr_big_words(v), n, one, 1)
      zr_big_word_set(o + (n * 8), Machine.ptr(0))
    else
      zr_big_word_set(o + (n * 8), zr_big_words_carry(o, zr_big_words(v), n, Machine.ptr(1)))
    end
    zr_int_made(o, block, room, !neg)
  end

  # `-v` for any Integer.
  #: (value) -> value
  def zr_int_negate(v)
    if zr_fixnum_p(v)
      return zr_int_from_word(0 - zr_fix2long(v))
    end
    n = zr_big_size(v)
    return zr_no_memory() unless zr_memory_made_p(n * 8)
    zr_int_copy(zr_big_words(v), n, !zr_big_neg_p(v))
  end
end
