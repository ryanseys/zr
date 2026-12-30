# Random's generator, seeded and drawn from as random.c does, so a seeded
# stream gives the same numbers.
#
# Derived from MT19937 (BSD-3-Clause); see THIRD_PARTY_NOTICES.md.

module Zr::Kern
  # A generator's state is a String of its own: the generator's words of 32
  # bits, then the number of the word that the next draw takes.
  MT_WORDS = 624
  MT_AHEAD = 397
  MT_NEXT = 2496
  MT_BYTES = 2500

  # 2**-53, as the bits of a double.
  F64_REAL_STEP = 0x3CA0_0000_0000_0000

  # What a word of the state becomes from its bits and the next word's
  # (MIXBITS and TWIST).
  #: (word, word) -> word
  def zr_mt_twist(word, following)
    mixed = (word & 0x80000000) | (following & 0x7fffffff)
    (mixed >> 1) ^ ((0 - (following & 1)) & 0x9908b0df)
  end

  # Makes the next 624 words of the state at `p` (next_state).
  #: (ptr) -> void
  def zr_mt_turn(p)
    q = p
    stop = p + (MT_WORDS - MT_AHEAD) * 4
    word = Machine.u32(Machine.load32(p, 0))
    while q < stop
      following = Machine.u32(Machine.load32(q, 4))
      Machine.store32(q, 0, Machine.i32(Machine.u32(Machine.load32(q, MT_AHEAD * 4)) ^ zr_mt_twist(word, following)))
      word = following
      q += 4
    end
    stop = p + (MT_WORDS - 1) * 4
    while q < stop
      following = Machine.u32(Machine.load32(q, 4))
      Machine.store32(q, 0, Machine.i32(Machine.u32(Machine.load32(q, (MT_AHEAD - MT_WORDS) * 4)) ^ zr_mt_twist(word, following)))
      word = following
      q += 4
    end
    following = Machine.u32(Machine.load32(p, 0))
    Machine.store32(q, 0, Machine.i32(Machine.u32(Machine.load32(p, (MT_AHEAD - 1) * 4)) ^ zr_mt_twist(word, following)))
    Machine.store32(p, MT_NEXT, Machine.i32(0))
  end

  # The next 32 random bits (genrand_int32).
  #: (ptr) -> word
  def zr_mt_draw(p)
    if Machine.u32(Machine.load32(p, MT_NEXT)) >= MT_WORDS
      zr_mt_turn(p)
    end
    at = Machine.u32(Machine.load32(p, MT_NEXT))
    Machine.store32(p, MT_NEXT, Machine.i32(at + 1))
    y = Machine.u32(Machine.load32(p + at * 4, 0))
    y = y ^ (y >> 11)
    y = y ^ ((y << 7) & 0x9d2c5680)
    y = y ^ ((y << 15) & 0xefc60000)
    y ^ (y >> 18)
  end

  # Fills the state at `p` from one word (init_genrand).
  #: (ptr, word) -> void
  def zr_mt_plant(p, word)
    word = word & 0xffffffff
    Machine.store32(p, 0, Machine.i32(word))
    i = 1
    while i < MT_WORDS
      word = (1812433253 * (word ^ (word >> 30)) + i) & 0xffffffff
      Machine.store32(p + i * 4, 0, Machine.i32(word))
      i += 1
    end
    Machine.store32(p, MT_NEXT, Machine.i32(MT_WORDS))
  end

  # One step of zr_mt_sow: the word of the state at `at` after `mixed` went
  # into it, with the first word made the last one at the end of a round.
  #: (ptr, word, word) -> void
  def zr_mt_put(p, at, word)
    Machine.store32(p + at * 4, 0, Machine.i32(word))
    if at == MT_WORDS - 1
      Machine.store32(p, 0, Machine.i32(word))
    end
  end

  # Fills the state at `p` from the `n` words of 32 bits at `key`
  # (init_by_array).
  #: (ptr, ptr, word) -> void
  def zr_mt_sow(p, key, n)
    zr_mt_plant(p, 19650218)
    word = Machine.u32(Machine.load32(p, 0))
    i = 1
    j = 0
    left = n > MT_WORDS ? n : MT_WORDS
    while left > 0
      mixed = Machine.u32(Machine.load32(p + i * 4, 0)) ^ ((1664525 * (word ^ (word >> 30))) & 0xffffffff)
      word = (mixed + Machine.u32(Machine.load32(key + j * 4, 0)) + j) & 0xffffffff
      zr_mt_put(p, i, word)
      i = i == MT_WORDS - 1 ? 1 : i + 1
      j = j == n - 1 ? 0 : j + 1
      left -= 1
    end
    left = MT_WORDS - 1
    while left > 0
      mixed = Machine.u32(Machine.load32(p + i * 4, 0)) ^ ((1566083941 * (word ^ (word >> 30))) & 0xffffffff)
      word = (mixed - i) & 0xffffffff
      zr_mt_put(p, i, word)
      i = i == MT_WORDS - 1 ? 1 : i + 1
      left -= 1
    end
    Machine.store32(p, 0, Machine.i32(0x80000000))
  end

  # The words of 32 bits of a magnitude: its count of them, without the
  # zeros above.
  #: (ptr, word) -> word
  def zr_half_words(p, n)
    n = zr_big_words_length(p, n) * 2
    if n > 0 && Machine.load32(p + (n - 1) * 4, 0) == 0
      n -= 1
    end
    n
  end

  # A new state from an Integer seed (rand_init). A seed of two words or
  # more whose top word is 1 leaves that word out, a guard that its packer
  # put there.
  #: (value) -> value
  def zr_mt_new(seed)
    state = zr_str_set_index(zr_str_room(MT_BYTES), ENC_BINARY)
    p = RString[state].ptr
    key = Machine.slot(8)
    n = 1
    if zr_fixnum_p(seed)
      word = zr_fix2long(seed)
      Machine.store64(key, 0, word < 0 ? 0 - word : word)
    else
      key = zr_big_words(seed)
      n = zr_big_size(seed)
    end
    n = zr_half_words(key, n)
    if n < 2
      zr_mt_plant(p, Machine.u32(Machine.load32(key, 0)))
    elsif Machine.u32(Machine.load32(key + (n - 1) * 4, 0)) == 1
      zr_mt_sow(p, key, n - 1)
    else
      zr_mt_sow(p, key, n)
    end
    state
  end

  # A state of its own with the same words and place (rand_mt_copy).
  #: (value) -> value
  def zr_mt_copy(state)
    zr_str_set_index(zr_str_new(RString[state].ptr, MT_BYTES), ENC_BINARY)
  end

  # The words as one Integer, the first word lowest (mt_state).
  #: (value) -> value
  def zr_mt_state(state)
    zr_int_copy(RString[state].ptr, MT_WORDS / 2, false)
  end

  # The count of draws before the words are made again, with the one that
  # makes them, as random.c counts `left`.
  #: (value) -> value
  def zr_mt_left(state)
    zr_fix(MT_WORDS + 1 - Machine.u32(Machine.load32(RString[state].ptr, MT_NEXT)))
  end

  # The state that zr_mt_state and zr_mt_left told of. Words past the end
  # of `words` are zero (rand_mt_load).
  #: (value, value) -> value
  def zr_mt_load(words, left)
    state = zr_str_set_index(zr_str_room(MT_BYTES), ENC_BINARY)
    p = RString[state].ptr
    Libc.memset(p, Machine.i32(0), MT_NEXT)
    if zr_fixnum_p(words)
      word = zr_fix2long(words)
      Machine.store64(p, 0, word < 0 ? 0 - word : word)
    else
      n = zr_big_size(words)
      zr_big_words_copy(p, zr_big_words(words), n > MT_WORDS / 2 ? MT_WORDS / 2 : n)
    end
    Machine.store32(p, MT_NEXT, Machine.i32(MT_WORDS + 1 - zr_fix2long(left)))
    state
  end

  # A number from 0 to `limit`: as many bits as the limit has, drawn again
  # while they are above it (limited_rand). A limit past 32 bits takes two
  # draws, the upper half first.
  #: (ptr, ptr) -> ptr
  def zr_mt_below(p, limit)
    # @type var n: ptr
    if limit == 0
      return Machine.ptr(0)
    end
    mask = Machine.ptr(0 - 1) >> Machine.clz(Machine.word(limit))
    n = Machine.ptr(0)
    if limit <= 0xffffffff
      while true
        n = Machine.ptr(zr_mt_draw(p)) & mask
        break if n <= limit
      end
      return n
    end
    while true
      n = Machine.ushl_wrap(Machine.ptr(zr_mt_draw(p)), 32) & mask
      if n <= limit
        n = n | Machine.ptr(zr_mt_draw(p))
        n = n & mask
        break if n <= limit
      end
    end
    n
  end

  #: (value) -> value
  def zr_mt_int32(state)
    zr_fix(zr_mt_draw(RString[state].ptr))
  end

  # A draw from 0 to `limit`, a small Integer.
  #: (value, value) -> value
  def zr_mt_limited(state, limit)
    zr_fix(Machine.word(zr_mt_below(RString[state].ptr, Machine.ptr(zr_fix2long(limit)))))
  end

  # `rand(limit)` for a small positive Integer, and for a Range of two small
  # Integers that has a number in it. nil is any other value.
  #: (value, value) -> value
  def zr_mt_pick(state, limit)
    low = 0
    most = 0 - 1
    if zr_fixnum_p(limit)
      most = zr_fix2long(limit) - 1
    elsif !zr_special_p(limit) && zr_real_class(limit) == zr_global(G_RANGE)
      first = zr_range_begin(limit)
      last = zr_range_end(limit)
      if zr_fixnum_p(first) && zr_fixnum_p(last) && (Machine.gates & GATE_MINUS) == 0
        low = zr_fix2long(first)
        most = zr_fix2long(last) - low
        if zr_range_excl(limit) == QTRUE
          most -= 1
        end
      end
    end
    if most < 0
      return Machine.value(QNIL)
    end
    zr_fix(low + Machine.word(zr_mt_below(RString[state].ptr, Machine.ptr(most))))
  end

  # A Float from 53 random bits: below 1.0, or up to 1.0 itself unless
  # `excl` (rb_int_pair_to_real).
  #: (value, value) -> value
  def zr_mt_real(state, excl)
    p = RString[state].ptr
    a = zr_mt_draw(p)
    b = zr_mt_draw(p)
    zr_pair_to_real(a, b, excl != QFALSE)
  end

  # The same from the two words of 32 bits in the 8 bytes of a String.
  #: (value, value) -> value
  def zr_bytes_to_real(bytes, excl)
    p = RString[bytes].ptr
    zr_pair_to_real(Machine.u32(Machine.load32(p, 0)), Machine.u32(Machine.load32(p, 4)), excl != QFALSE)
  end

  #: (word, word, bool) -> value
  def zr_pair_to_real(a, b, excl)
    # @type var bits: word
    if excl
      bits = ((a >> 5) << 26) | (b >> 6)
    else
      # The 64 bits, x, scaled into 0..1: x * (2**53 + 1) / 2**64.
      bits = (a << 21) | (b >> 11)
      if (a >> 21) >= 2048 - (b & 2047)
        bits += 1
      end
    end
    zr_float_new(Machine.to_f64(bits) * Machine.f64(F64_REAL_STEP))
  end

  # A String of `size` random bytes, four for a draw, the lowest first
  # (rb_rand_bytes_int32).
  #: (value, value) -> value
  def zr_mt_bytes(state, size)
    n = zr_fix2long(size)
    s = zr_str_set_index(zr_str_room(n), ENC_BINARY)
    p = RString[state].ptr
    to = RString[s].ptr
    stop = to + (n - (n & 3))
    while to < stop
      Machine.store32(to, 0, Machine.i32(zr_mt_draw(p)))
      to += 4
    end
    n = n & 3
    if n > 0
      word = zr_mt_draw(p)
      while n > 0
        Machine.store8(to, 0, Machine.i8(word & 255))
        word = word >> 8
        to += 1
        n -= 1
      end
    end
    s
  end

  # Shuffles an Array in place with a generator's draws: from the end, each
  # item but the first changes places with one at or before it
  # (rb_ary_shuffle_bang).
  #: (value, value) -> value
  def zr_ary_shuffle(ary, state)
    p = RString[state].ptr
    items = RArray[ary].ptr
    i = RArray[ary].len - 1
    while i > 0
      a = items + i * 8
      b = items + Machine.word(zr_mt_below(p, Machine.ptr(i))) * 8
      held = Machine.load64(a, 0)
      Machine.store64(a, 0, Machine.load64(b, 0))
      Machine.store64(b, 0, held)
      i -= 1
    end
    ary
  end

  # A new Array of `count` items of `ary`, each from another place: the
  # first ones of a copy, of which each changes places with one at or after
  # it (the last way of ary_sample).
  #: (value, value, value) -> value
  def zr_ary_sample_many(ary, state, count)
    n = zr_fix2long(count)
    len = RArray[ary].len
    out = zr_ary_copy(ary)
    return out if out == QUNDEF
    p = RString[state].ptr
    items = RArray[out].ptr
    i = 0
    while i < n
      a = items + i * 8
      b = items + (i + Machine.word(zr_mt_below(p, Machine.ptr(len - i - 1)))) * 8
      held = Machine.load64(a, 0)
      Machine.store64(a, 0, Machine.load64(b, 0))
      Machine.store64(b, 0, held)
      i += 1
    end
    RArray[out].len = n
    out
  end
end
