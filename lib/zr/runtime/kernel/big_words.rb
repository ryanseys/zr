module Zr::Kern
  # The loops of bignum arithmetic (bignum.rb), over raw words. A number is
  # `n` words of 64 bits at a pointer, the lowest first; a word is a `ptr`
  # here, the unsigned type of the kernel subset. A function writes its
  # result where the caller says, and takes the room it needs for its work
  # from the caller too: nothing here allocates.
  #
  # `Machine.umul_add(x, y, a, b)` is `x * y + a + b` in two words. With a
  # factor of 1 it is a sum of three words with its carry.

  # The length in words of the shorter factor from which a product splits
  # by Karatsuba's method. Below it, the schoolbook is faster.
  BIG_KARATSUBA = 34
  # The same for a square, whose schoolbook takes half the products.
  BIG_SQUARE_KARATSUBA = 64
  # The length of a quotient from which a division splits in two
  # (zr_big_words_divide_part).
  BIG_DIVIDE = 48
  # A word with each bit set, as a `word`.
  BIG_ONES = -1

  # The word at `p`.
  #: (ptr) -> ptr
  def zr_big_word(p)
    Machine.ptr(Machine.load64(p, 0))
  end

  #: (ptr, ptr) -> void
  def zr_big_word_set(p, w)
    Machine.store64(p, 0, Machine.word(w))
  end

  # `w` with each bit flipped: `2**64 - 1 - w`.
  #: (ptr) -> ptr
  def zr_big_not(w)
    w ^ Machine.ptr(BIG_ONES)
  end

  inline :zr_big_word
  inline :zr_big_word_set
  inline :zr_big_not

  # --- copies, order and length -------------------------------------------

  # Copies the `n` words at `x` to `o`, from the lowest, so `o` can be
  # below `x` in one block.
  #: (ptr, ptr, word) -> void
  def zr_big_words_copy(o, x, n)
    i = 0
    while i < n
      Machine.store64(o + (i * 8), 0, Machine.load64(x + (i * 8), 0))
      i += 1
    end
  end

  # Sets the `n` words at `o` to zero.
  #: (ptr, word) -> void
  def zr_big_words_zero(o, n)
    i = 0
    while i < n
      Machine.store64(o + (i * 8), 0, 0)
      i += 1
    end
  end

  # The length of the `n` words at `x` without the zero words on top.
  #: (ptr, word) -> word
  def zr_big_words_length(x, n)
    while n > 0 && Machine.load64(x + ((n - 1) * 8), 0) == 0
      n -= 1
    end
    n
  end

  # -1, 0 or 1 as the `n` words at `x` are below, equal to or above the `n`
  # words at `y`.
  #: (ptr, ptr, word) -> word
  def zr_big_words_cmp(x, y, n)
    while n > 0
      n -= 1
      a = zr_big_word(x + (n * 8))
      b = zr_big_word(y + (n * 8))
      if a != b
        return a < b ? -1 : 1
      end
    end
    0
  end

  # --- sums and differences ------------------------------------------------

  # `o = x + y` for `x` of `n` words and `y` of `m`, `n` at least `m`.
  # Returns the carry, 0 or 1. `o` can be `x` or `y`.
  #: (ptr, ptr, word, ptr, word) -> ptr
  def zr_big_words_add(o, x, n, y, m)
    carry = Machine.ptr(0)
    i = 0
    while i < m
      sum, carry = Machine.umul_add(zr_big_word(x + (i * 8)), 1, zr_big_word(y + (i * 8)), carry)
      zr_big_word_set(o + (i * 8), sum)
      i += 1
    end
    zr_big_words_carry(o + (m * 8), x + (m * 8), n - m, carry)
  end

  # `o = x + carry` for `x` of `n` words. Returns the carry out.
  #: (ptr, ptr, word, ptr) -> ptr
  def zr_big_words_carry(o, x, n, carry)
    i = 0
    while i < n
      sum, carry = Machine.umul_add(zr_big_word(x + (i * 8)), 1, carry, 0)
      zr_big_word_set(o + (i * 8), sum)
      i += 1
    end
    carry
  end

  # `o = x - y` for `x` of `n` words and `y` of `m`, `n` at least `m`, as
  # `x + ~y + 1`. Returns the borrow, 0 or 1. `o` can be `x` or `y`.
  #: (ptr, ptr, word, ptr, word) -> ptr
  def zr_big_words_sub(o, x, n, y, m)
    carry = Machine.ptr(1)
    i = 0
    while i < m
      left, carry = Machine.umul_add(zr_big_word(x + (i * 8)), 1, zr_big_not(zr_big_word(y + (i * 8))), carry)
      zr_big_word_set(o + (i * 8), left)
      i += 1
    end
    while i < n
      left, carry = Machine.umul_add(zr_big_word(x + (i * 8)), 1, Machine.ptr(BIG_ONES), carry)
      zr_big_word_set(o + (i * 8), left)
      i += 1
    end
    carry ^ 1
  end

  # `o = |x - y|`, in `n` words, for `x` of `n` words and `y` of `m`, `n` at
  # least `m`. Returns whether `y` is above `x`.
  #: (ptr, ptr, word, ptr, word) -> bool
  def zr_big_words_distance(o, x, n, y, m)
    top = zr_big_words_length(x, n)
    if top > m || zr_big_words_cmp(x, y, m) >= 0
      zr_big_words_sub(o, x, n, y, m)
      return false
    end
    zr_big_words_sub(o, y, m, x, m)
    zr_big_words_zero(o + (m * 8), n - m)
    true
  end

  # --- shifts --------------------------------------------------------------

  # `o = x << s` for `n` words, at least one, and `s` from 1 to 63. Returns
  # the bits that come out on top. It runs from the top word, so `o` can be
  # `x` or above it in one block.
  #: (ptr, ptr, word, word) -> ptr
  def zr_big_words_shl(o, x, n, s)
    high = zr_big_word(x + ((n - 1) * 8))
    out = high >> (64 - s)
    i = n - 1
    while i > 0
      low = zr_big_word(x + ((i - 1) * 8))
      zr_big_word_set(o + (i * 8), Machine.ushl_wrap(high, s) | (low >> (64 - s)))
      high = low
      i -= 1
    end
    zr_big_word_set(o, Machine.ushl_wrap(high, s))
    out
  end

  # `o = x >> s` for `n` words, at least one, and `s` from 1 to 63, with
  # `top` as the word above them. It runs from the lowest word, so `o` can
  # be `x` or below it in one block.
  #: (ptr, ptr, word, word, ptr) -> void
  def zr_big_words_shr(o, x, n, s, top)
    low = zr_big_word(x)
    i = 1
    while i < n
      high = zr_big_word(x + (i * 8))
      zr_big_word_set(o + ((i - 1) * 8), (low >> s) | Machine.ushl_wrap(high, 64 - s))
      low = high
      i += 1
    end
    zr_big_word_set(o + ((n - 1) * 8), (low >> s) | Machine.ushl_wrap(top, 64 - s))
  end

  # --- products by one word ------------------------------------------------

  # `o = x * f + carry` for `x` of `n` words. Returns the word above. `o` can
  # be `x` or below it in one block.
  #: (ptr, ptr, word, ptr, ptr) -> ptr
  def zr_big_words_times(o, x, n, f, carry)
    while n >= 4
      low, carry = Machine.umul_add(zr_big_word(x), f, carry, 0)
      zr_big_word_set(o, low)
      low, carry = Machine.umul_add(zr_big_word(x + 8), f, carry, 0)
      zr_big_word_set(o + 8, low)
      low, carry = Machine.umul_add(zr_big_word(x + 16), f, carry, 0)
      zr_big_word_set(o + 16, low)
      low, carry = Machine.umul_add(zr_big_word(x + 24), f, carry, 0)
      zr_big_word_set(o + 24, low)
      x += 32
      o += 32
      n -= 4
    end
    while n > 0
      low, carry = Machine.umul_add(zr_big_word(x), f, carry, 0)
      zr_big_word_set(o, low)
      x += 8
      o += 8
      n -= 1
    end
    carry
  end

  # `o += x * f` for `n` words. Returns the word above.
  #: (ptr, ptr, word, ptr) -> ptr
  def zr_big_words_add_times(o, x, n, f)
    carry = Machine.ptr(0)
    while n >= 4
      low, carry = Machine.umul_add(zr_big_word(x), f, zr_big_word(o), carry)
      zr_big_word_set(o, low)
      low, carry = Machine.umul_add(zr_big_word(x + 8), f, zr_big_word(o + 8), carry)
      zr_big_word_set(o + 8, low)
      low, carry = Machine.umul_add(zr_big_word(x + 16), f, zr_big_word(o + 16), carry)
      zr_big_word_set(o + 16, low)
      low, carry = Machine.umul_add(zr_big_word(x + 24), f, zr_big_word(o + 24), carry)
      zr_big_word_set(o + 24, low)
      x += 32
      o += 32
      n -= 4
    end
    while n > 0
      low, carry = Machine.umul_add(zr_big_word(x), f, zr_big_word(o), carry)
      zr_big_word_set(o, low)
      x += 8
      o += 8
      n -= 1
    end
    carry
  end

  # `o -= x * f` for `n` words. Returns the word to take from the one above.
  # The complement of `~o + x * f` is `o - x * f`, so the carries go up as
  # they do in a sum.
  #: (ptr, ptr, word, ptr) -> ptr
  def zr_big_words_sub_times(o, x, n, f)
    carry = Machine.ptr(0)
    while n >= 4
      low, carry = Machine.umul_add(zr_big_word(x), f, zr_big_not(zr_big_word(o)), carry)
      zr_big_word_set(o, zr_big_not(low))
      low, carry = Machine.umul_add(zr_big_word(x + 8), f, zr_big_not(zr_big_word(o + 8)), carry)
      zr_big_word_set(o + 8, zr_big_not(low))
      low, carry = Machine.umul_add(zr_big_word(x + 16), f, zr_big_not(zr_big_word(o + 16)), carry)
      zr_big_word_set(o + 16, zr_big_not(low))
      low, carry = Machine.umul_add(zr_big_word(x + 24), f, zr_big_not(zr_big_word(o + 24)), carry)
      zr_big_word_set(o + 24, zr_big_not(low))
      x += 32
      o += 32
      n -= 4
    end
    while n > 0
      low, carry = Machine.umul_add(zr_big_word(x), f, zr_big_not(zr_big_word(o)), carry)
      zr_big_word_set(o, zr_big_not(low))
      x += 8
      o += 8
      n -= 1
    end
    carry
  end

  # --- products ------------------------------------------------------------

  # The words of the work block that a product needs whose longer factor has
  # `n` words, and a square of `n` words: each split takes about `n`, and
  # the products in it half as many.
  #: (word) -> word
  def zr_big_words_room(n)
    (2 * n) + 256
  end

  # `o = x * y` for `x` of `n` words and `y` of `m`, `n >= m >= 1`. `o` has
  # room for `n + m` words, none of them a factor's. `work` has room for
  # zr_big_words_room(n).
  #
  # With `h` words in each low half, the product is x0*y0, x1*y1 and between
  # them x0*y1 + x1*y0, which is x0*y0 + x1*y1 - (x0 - x1)(y0 - y1): three
  # products of half the length in place of four.
  #: (ptr, ptr, word, ptr, word, ptr) -> void
  def zr_big_words_mul(o, x, n, y, m, work)
    if m < BIG_KARATSUBA
      zr_big_words_mul_school(o, x, n, y, m)
      return
    end
    h = (n + 1) >> 1
    if m <= h
      zr_big_words_mul_pieces(o, x, n, y, m, work)
      return
    end
    half = h * 8
    # The two distances go where the product comes later.
    flip = zr_big_words_distance(o, x, h, x + half, n - h) != zr_big_words_distance(o + half, y, h, y + half, m - h)
    after = work + (2 * half)
    zr_big_words_mul(work, o, h, o + half, h, after)
    zr_big_words_mul(o, x, h, y, h, after)
    zr_big_words_mul(o + (2 * half), x + half, n - h, y + half, m - h, after)
    # The middle: the two products, less the third or, when the distances
    # have different signs, with it.
    up = zr_big_words_add(after, o, 2 * h, o + (2 * half), n + m - (2 * h))
    if flip
      up += zr_big_words_add(after, after, 2 * h, work, 2 * h)
    else
      up -= zr_big_words_sub(after, after, 2 * h, work, 2 * h)
    end
    zr_big_words_middle(o + half, n + m - h, after, 2 * h, up)
  end

  # `o += y + (up << m words)` for `o` of `n` words and `y` of `m`. The sum
  # fits `o`.
  #: (ptr, word, ptr, word, ptr) -> void
  def zr_big_words_middle(o, n, y, m, up)
    up += zr_big_words_add(o, o, m, y, m)
    zr_big_words_carry(o + (m * 8), o + (m * 8), n - m, up)
  end

  # `o = x * y` for an `x` at least about twice as long as `y`: the products
  # of `y` with the pieces of `x` that have its length, each added at its
  # place.
  #: (ptr, ptr, word, ptr, word, ptr) -> void
  def zr_big_words_mul_pieces(o, x, n, y, m, work)
    zr_big_words_mul(o, x, m, y, m, work)
    after = work + (2 * m * 8)
    at = m
    while at < n
      left = n - at
      if left >= m
        zr_big_words_mul(work, x + (at * 8), m, y, m, after)
        left = m
      else
        zr_big_words_mul(work, y, m, x + (at * 8), left, after)
      end
      # The low `m` words meet the top of what is there; the rest is new.
      up = zr_big_words_add(o + (at * 8), o + (at * 8), m, work, m)
      zr_big_words_carry(o + ((at + m) * 8), work + (m * 8), left, up)
      at += left
    end
  end

  # `o = x * y` with a product for each pair of words.
  #: (ptr, ptr, word, ptr, word) -> void
  def zr_big_words_mul_school(o, x, n, y, m)
    zr_big_word_set(o + (n * 8), zr_big_words_times(o, x, n, zr_big_word(y), Machine.ptr(0)))
    i = 1
    while i < m
      o += 8
      zr_big_word_set(o + (n * 8), zr_big_words_add_times(o, x, n, zr_big_word(y + (i * 8))))
      i += 1
    end
  end

  # `o = x * x` for `x` of `n` words, at least one. `o` has room for `2 * n`
  # words, none of them `x`'s; `work` has zr_big_words_room(n). A long
  # square is three squares of half the length, as in zr_big_words_mul: the
  # middle is x0*x0 + x1*x1 - (x0 - x1)**2.
  #: (ptr, ptr, word, ptr) -> void
  def zr_big_words_square(o, x, n, work)
    if n < BIG_SQUARE_KARATSUBA
      zr_big_words_square_school(o, x, n)
      return
    end
    h = (n + 1) >> 1
    half = h * 8
    zr_big_words_distance(o, x, h, x + half, n - h)
    after = work + (2 * half)
    zr_big_words_square(work, o, h, after)
    zr_big_words_square(o, x, h, after)
    zr_big_words_square(o + (2 * half), x + half, n - h, after)
    up = zr_big_words_add(after, o, 2 * h, o + (2 * half), 2 * (n - h))
    up -= zr_big_words_sub(after, after, 2 * h, work, 2 * h)
    zr_big_words_middle(o + half, (2 * n) - h, after, 2 * h, up)
  end

  # `o = x * x`: the products of two different words once, then twice their
  # sum plus the square of each word.
  #: (ptr, ptr, word) -> void
  def zr_big_words_square_school(o, x, n)
    zr_big_word_set(o, Machine.ptr(0))
    zr_big_word_set(o + (n * 8), zr_big_words_times(o + 8, x + 8, n - 1, zr_big_word(x), Machine.ptr(0)))
    i = 1
    while i < n
      p = o + (((2 * i) + 1) * 8)
      left = n - i - 1
      zr_big_word_set(p + (left * 8), zr_big_words_add_times(p, x + ((i + 1) * 8), left, zr_big_word(x + (i * 8))))
      i += 1
    end
    carry = Machine.ptr(0)
    bit = Machine.ptr(0)
    i = 0
    while i < n
      f = zr_big_word(x + (i * 8))
      even = zr_big_word(o)
      odd = zr_big_word(o + 8)
      low, carry = Machine.umul_add(f, f, Machine.ushl_wrap(even, 1) | bit, carry)
      high, carry = Machine.umul_add(carry, 1, Machine.ushl_wrap(odd, 1) | (even >> 63), 0)
      bit = odd >> 63
      zr_big_word_set(o, low)
      zr_big_word_set(o + 8, high)
      o += 16
      i += 1
    end
  end

  # --- quotients -----------------------------------------------------------

  # `(high << 64 | low) / d` for `high` below `d`, whose top bit is set: long
  # division with digits of 32 bits. A digit that the top half of `d` gives
  # is at most two above the true one.
  #: (ptr, ptr, ptr) -> ptr
  def zr_big_word_divide(high, low, d)
    dh = d >> 32
    dl = d & 0xFFFF_FFFF
    q = Machine.ptr(0)
    i = 0
    while i < 2
      digit = i == 0 ? low >> 32 : low & 0xFFFF_FFFF
      t = high / dh
      left = Machine.usub_wrap(high, t * dh)
      while left <= 0xFFFF_FFFF && (t > 0xFFFF_FFFF || t * dl > ((left << 32) | digit))
        t -= 1
        left += dh
      end
      high = Machine.usub_wrap(Machine.ushl_wrap(high, 32) | digit, Machine.umul_wrap(t, d))
      q = Machine.ushl_wrap(q, 32) | t
      i += 1
    end
    q
  end

  # The inverse of `d`, whose top bit is set: `(2**128 - 1) / d - 2**64`. A
  # division by `d` is then two products (Moeller and Granlund, "Improved
  # division by invariant integers").
  #: (ptr) -> ptr
  def zr_big_inverse(d)
    zr_big_word_divide(zr_big_not(d), Machine.ptr(BIG_ONES), d)
  end

  # The same for a divisor of two words, `d1` above `d0`:
  # `(2**192 - 1) / d - 2**64`. It starts from the inverse of `d1`, and takes
  # one off for each `d` that the estimate is over.
  #: (ptr, ptr) -> ptr
  def zr_big_inverse_two(d1, d0)
    v = zr_big_inverse(d1)
    p = Machine.uadd_wrap(Machine.umul_wrap(d1, v), d0)
    if p < d0
      v -= 1
      if p >= d1
        v -= 1
        p -= d1
      end
      p = Machine.usub_wrap(p, d1)
    end
    low, high = Machine.umul_add(v, d0, 0, 0)
    p = Machine.uadd_wrap(p, high)
    if p < high
      v -= 1
      if p > d1 || (p == d1 && low >= d0)
        v -= 1
      end
    end
    v
  end

  # `q = x / d` for `x` of `n` words under the word `left`, which is below
  # `d`. The top bit of `d` is set, and `v` is its inverse. Returns the
  # remainder. `q` can be `x`.
  #
  # The estimate of a quotient word is at most one off either way. The first
  # correction runs about half the time, so it is no branch: `up` is 1 when
  # `r` is above `low`.
  #: (ptr, ptr, word, ptr, ptr, ptr) -> ptr
  def zr_big_words_divide_word(q, x, n, d, v, left)
    while n > 0
      n -= 1
      w = zr_big_word(x + (n * 8))
      low, t = Machine.umul_add(left, v, w, 0)
      t = Machine.uadd_wrap(t, left + 1)
      r = Machine.usub_wrap(w, Machine.umul_wrap(t, d))
      _, up = Machine.umul_add(r, 1, zr_big_not(low), 0)
      t = Machine.usub_wrap(t, up)
      left = Machine.uadd_wrap(r, d & Machine.usub_wrap(Machine.ptr(0), up))
      if left >= d
        t += 1
        left -= d
      end
      zr_big_word_set(q + (n * 8), t)
    end
    left
  end

  # The words of the work block that a division by `m` words needs.
  #: (word) -> word
  def zr_big_words_divide_room(m)
    m + zr_big_words_room(m)
  end

  # Divides the `n` words at `u` by the `m` words at `d`, `m` at least 2. The
  # top bit of `d` is set, `v` is the inverse of its two top words
  # (zr_big_inverse_two), and the `m` top words of `u` are below `d`. `q` gets
  # the `n - m` words of the quotient, and the low `m` words of `u` the
  # remainder. `work` has zr_big_words_divide_room(m).
  #: (ptr, ptr, word, ptr, word, ptr, ptr) -> void
  def zr_big_words_divide(q, u, n, d, m, v, work)
    at = n - m
    # First the words that are more than a multiple of `m`.
    k = at % m
    while at > 0
      if k > 0
        at -= k
        zr_big_words_divide_part(q + (at * 8), u + (at * 8), d, m, k, v, work)
      end
      k = m
    end
  end

  # One part of zr_big_words_divide: a quotient of `k` words, from 1 to `m`,
  # of the `m + k` words at `u`. A long one of `m` words is two of half the
  # length. Any other long one divides the top `2 * k` words by the top `k` of
  # `d`, and then takes the product of the quotient and the rest of `d` from
  # the remainder (Burnikel and Ziegler, "Fast recursive division").
  #: (ptr, ptr, ptr, word, word, ptr, ptr) -> void
  def zr_big_words_divide_part(q, u, d, m, k, v, work)
    if k < BIG_DIVIDE
      zr_big_words_divide_school(q, u, m + k, d, m, v)
      return
    end
    if k == m
      low = m >> 1
      zr_big_words_divide_part(q + (low * 8), u + (low * 8), d, m, m - low, v, work)
      zr_big_words_divide_part(q, u, d, m, low, v, work)
      return
    end
    rest = m - k
    top = u + (rest * 8)
    dtop = d + (rest * 8)
    over = Machine.ptr(0)
    if zr_big_words_cmp(top + (k * 8), dtop, k) < 0
      zr_big_words_divide_part(q, top, dtop, k, k, v, work)
    else
      # The top words are the same: the largest quotient of `k` words, which
      # leaves the words below plus one divisor.
      Libc.memset(q, Machine.i32(255), k * 8)
      over = zr_big_words_add(top, top, k, dtop, k)
    end
    if k > rest
      zr_big_words_mul(work, q, k, d, rest, work + (m * 8))
    else
      zr_big_words_mul(work, d, rest, q, k, work + (m * 8))
    end
    under = zr_big_words_sub(u, u, m, work, m)
    # The quotient of the top words is at most two above the true one.
    while under > over
      zr_big_words_sub_one(q)
      over += zr_big_words_add(u, u, m, d, m)
    end
  end

  # Takes 1 from the number at `o`, which is above zero.
  #: (ptr) -> void
  def zr_big_words_sub_one(o)
    while Machine.load64(o, 0) == 0
      zr_big_word_set(o, Machine.ptr(BIG_ONES))
      o += 8
    end
    zr_big_word_set(o, zr_big_word(o) - 1)
  end

  # zr_big_words_divide with a product of `d` for each word of the quotient
  # (Knuth's algorithm D). Three words by two give a quotient word, which is
  # right or, about once in 2**63 times, one too large.
  #: (ptr, ptr, word, ptr, word, ptr) -> void
  def zr_big_words_divide_school(q, u, n, d, m, v)
    d1 = zr_big_word(d + ((m - 1) * 8))
    d0 = zr_big_word(d + ((m - 2) * 8))
    j = n - m
    while j > 0
      j -= 1
      w = u + (j * 8)
      top = w + ((m - 2) * 8)
      u2 = zr_big_word(top + 16)
      u1 = zr_big_word(top + 8)
      u0 = zr_big_word(top)
      if u2 == d1 && u1 == d0
        t = Machine.ptr(BIG_ONES)
        zr_big_words_sub_times(w, d, m, t)
      else
        low, t = Machine.umul_add(u2, v, u1, 0)
        t = Machine.uadd_wrap(t, u2)
        # The remainder of the three words, less one divisor.
        p0, p1 = Machine.umul_add(t, d0, 0, 0)
        r1 = Machine.usub_wrap(Machine.usub_wrap(u1, Machine.umul_wrap(t, d1)), p1)
        r0, carry = Machine.umul_add(u0, 1, zr_big_not(p0), 1)
        r1 = Machine.usub_wrap(r1, (carry ^ 1) + d1)
        r0, carry = Machine.umul_add(r0, 1, zr_big_not(d0), 1)
        r1 = Machine.usub_wrap(r1, carry ^ 1)
        # With `t` as it is, a remainder at or above `low` is one divisor
        # short. If not, `t` is one short.
        _, up = Machine.umul_add(zr_big_not(low), 1, r1, 1)
        t = Machine.uadd_wrap(t, up ^ 1)
        less = Machine.usub_wrap(Machine.ptr(0), up)
        r0, carry = Machine.umul_add(r0, 1, d0 & less, 0)
        r1 = Machine.uadd_wrap(Machine.uadd_wrap(r1, d1 & less), carry)
        if r1 > d1 || (r1 == d1 && r0 >= d0)
          t += 1
          r0, carry = Machine.umul_add(r0, 1, zr_big_not(d0), 1)
          r1 = Machine.usub_wrap(r1, d1 + (carry ^ 1))
        end
        # The rest of the divisor, from the words below and the remainder.
        borrow = zr_big_words_sub_times(w, d, m - 2, t)
        r0, carry = Machine.umul_add(r0, 1, zr_big_not(borrow), 1)
        r1, carry = Machine.umul_add(r1, 1, Machine.ptr(BIG_ONES), carry)
        zr_big_word_set(top, r0)
        zr_big_word_set(top + 8, r1)
        if carry == 0
          t -= 1
          zr_big_words_add(w, w, m, d, m)
        end
      end
      zr_big_word_set(q + (j * 8), t)
    end
  end
end
