# frozen_string_literal: true

module Zr::Kern
  # The walks over an Array for which ruby's C has a short loop for small
  # Integers, one for Floats and one for Strings: `max`, `min`, `sum`,
  # `inject(:+)`, and the search for an equal element. No code of a program
  # runs in such a loop, so the Array stays as it is. Any other two values
  # are compared by a send, and the walk then goes on in the Array as that
  # send left it.

  # Whether `v` is a String of no other class.
  #: (value) -> bool
  def zr_plain_str_p(v)
    zr_cell_p(v, T_STRING) && RBasic[v].klass == zr_global(G_STRING)
  end

  # `a <=> b` with no send, for two Integers or Floats and for two Strings,
  # while the `<=>` of the class of `a` is ruby's own: -1, 0 or 1. Else 2,
  # also for a NaN, and a send must answer.
  #: (value, value) -> word
  def zr_order_plain(a, b)
    if zr_integer_p(a)
      if (Machine.gates & GATE_CMP) == 0
        if zr_integer_p(b)
          return zr_int_cmp(a, b)
        end
        if zr_float_p(b)
          return zr_int_cmp_double(a, zr_float_value(b))
        end
      end
    elsif zr_float_p(a)
      if (Machine.gates & GATE_FLO_CMP) == 0 && (zr_float_p(b) || zr_integer_p(b))
        return zr_float_cmp_value(a, b)
      end
    elsif zr_plain_str_p(a) && zr_plain_str_p(b) && (Machine.gates & GATE_STR_CMP) == 0
      return zr_str_order(a, b)
    end
    2
  end

  # Whether nothing hears that `a <=> b` is compared with no send: ruby's
  # OPTIMIZED_CMP sends it neither for two small Integers nor for two Floats
  # or two Strings, and a TracePoint hears the send for any other pair.
  #: (value, value) -> bool
  def zr_order_quiet_p(a, b)
    if zr_fixnum_p(a) && zr_fixnum_p(b)
      return true
    end
    if !zr_trace_sends_p()
      return true
    end
    (zr_float_p(a) && zr_float_p(b)) || (zr_plain_str_p(a) && zr_plain_str_p(b))
  end

  # OPTIMIZED_CMP: the sign of `a <=> b` as a small Integer.
  #: (value, value) -> value
  def zr_order_m(a, b)
    if zr_fixnum_p(a) && zr_fixnum_p(b) && (Machine.gates & GATE_CMP) == 0
      x = Machine.word(a)
      y = Machine.word(b)
      return zr_fix(x < y ? 0 - 1 : (x > y ? 1 : 0))
    end
    zr_order(a, b, zr_order_quiet_p(a, b))
  end

  # `a <=> b` as rb_cmpint reads it: -1, 0 or 1 as a small Integer, or undef
  # after an error. If it is not `quiet`, a TracePoint hears the send.
  #: (value, value, bool) -> value
  def zr_order(a, b, quiet)
    if quiet
      c = zr_order_plain(a, b)
      if c != 2
        return zr_fix(c)
      end
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(b))
    r = zr_send(a, Machine.id(:<=>), 1, slot)
    return r if r == QUNDEF
    zr_cmpint(r, a, b)
  end

  # The greatest element of `ary` for a `flip` of 0, and the least for -1,
  # as rb_ary_max and rb_ary_min find it with no block: the first one, if
  # several are equal. Nil for an empty Array.
  #: (value, word) -> value
  def zr_ary_extreme(ary, flip)
    if RArray[ary].len == 0
      return Machine.value(QNIL)
    end
    best = zr_ary_at(ary, 0)
    # Whether all elements until now were of one kind. After that, ruby
    # sends `<=>` for each, which only a TracePoint can tell.
    same = true
    i = 1
    while i < RArray[ary].len
      p = RArray[ary].ptr
      n = RArray[ary].len
      quiet = same || !zr_trace_sends_p()
      if quiet && zr_fixnum_p(best) && (Machine.gates & GATE_CMP) == 0
        # `~x > ~y` is `x < y`, so one loop finds both.
        most = Machine.word(best) ^ flip
        while i < n
          w = Machine.load64(p + (i * 8), 0)
          break if (w & 1) == 0
          w ^= flip
          most = w > most ? w : most
          i += 1
        end
        best = Machine.value(most ^ flip)
      elsif quiet && zr_float_p(best) && (Machine.gates & GATE_FLO_CMP) == 0
        # `-x > -y` is `x < y`. A NaN ends the loop, and then its `<=>`
        # fails.
        sign = Machine.to_f64(flip == 0 ? 1 : 0 - 1)
        top = zr_float_value(best) * sign
        at = 0
        while i < n && top == top
          v = Machine.value(Machine.load64(p + (i * 8), 0))
          break if !zr_float_p(v)
          d = zr_float_value(v) * sign
          break if d != d
          if d > top
            top = d
            at = i
          end
          i += 1
        end
        best = at == 0 ? best : zr_ary_at(ary, at)
      end
      if i < n
        v = zr_ary_at(ary, i)
        same = same && zr_plain_str_p(best) && zr_plain_str_p(v)
        c = zr_order(best, v, same || !zr_trace_sends_p())
        return c if c == QUNDEF
        if flip == 0 ? zr_fix2long(c) < 0 : zr_fix2long(c) > 0
          best = v
        end
        i += 1
      end
    end
    best
  end

  #: (value) -> value
  def zr_ary_max_m(ary)
    zr_ary_extreme(ary, 0)
  end

  #: (value) -> value
  def zr_ary_min_m(ary)
    zr_ary_extreme(ary, 0 - 1)
  end

  # The sum of `init` and the elements of `ary`, as rb_ary_sum adds them
  # with no block, if all are small Integers and Floats, and the Integers
  # among them give no big one. Else nil.
  #: (value, value) -> value
  def zr_ary_sum_plain(ary, init)
    if !zr_fixnum_p(init) && !zr_float_p(init)
      return Machine.value(QNIL)
    end
    p = RArray[ary].ptr
    len = RArray[ary].len
    n = zr_fixnum_p(init) ? zr_fix2long(init) : 0
    i = 0
    while i < len
      w = Machine.load64(p + (i * 8), 0)
      break if (w & 1) == 0
      n += w >> 1
      if !zr_word_fits_p(n)
        return Machine.value(QNIL)
      end
      i += 1
    end
    f = Machine.to_f64(n)
    if i == len
      return zr_fixnum_p(init) ? zr_fix(n) : zr_float_new(zr_float_value(init) + f)
    end
    if !zr_float_p(Machine.value(Machine.load64(p + (i * 8), 0)))
      return Machine.value(QNIL)
    end
    zr_ary_sum_floats(ary, i, zr_fixnum_p(init) ? f : f + zr_float_value(init))
  end

  # `f` and the elements of `ary` from `i` on, with the compensation of
  # Kahan and Babuska, as rb_ary_sum adds them from the first Float on. Nil
  # if one is no small Integer and no Float.
  #: (value, word, f64) -> value
  def zr_ary_sum_floats(ary, i, f)
    p = RArray[ary].ptr
    len = RArray[ary].len
    c = Machine.to_f64(0)
    while i < len
      v = Machine.value(Machine.load64(p + (i * 8), 0))
      if zr_fixnum_p(v)
        x = Machine.to_f64(zr_fix2long(v))
      elsif zr_float_p(v)
        x = zr_float_value(v)
      else
        return Machine.value(QNIL)
      end
      if zr_finite_p(f) && zr_finite_p(x)
        t = f + x
        c += Machine.fabs(f) >= Machine.fabs(x) ? (f - t) + x : (x - t) + f
        f = t
      else
        f = zr_sum_not_finite(f, x)
      end
      i += 1
    end
    zr_float_new(f + c)
  end

  # Whether `d` is no infinity and no NaN.
  #: (f64) -> bool
  def zr_finite_p(d)
    d - d == Machine.to_f64(0)
  end

  # The sum of two doubles, one of them not finite, as rb_ary_sum has it: the
  # first NaN stays, and so does an infinity until one of the other sign.
  #: (f64, f64) -> f64
  def zr_sum_not_finite(f, x)
    if zr_nan_p(f)
      return f
    end
    if zr_nan_p(x)
      return x
    end
    if zr_inf_p(x)
      return zr_inf_p(f) && f != x ? Machine.f64(F64_NAN) : x
    end
    f
  end

  # `acc` and the elements of `ary` from `i` on, added one after the other as
  # ary_inject_op does it for `+`, if all are small Integers and Floats, and
  # the Integers among them give no big one. Else nil.
  #: (value, value, value) -> value
  def zr_ary_add_plain(ary, acc, i)
    if (Machine.gates & (GATE_PLUS | GATE_FLO_PLUS)) != 0
      return Machine.value(QNIL)
    end
    p = RArray[ary].ptr
    len = RArray[ary].len
    k = zr_fix2long(i)
    f = Machine.to_f64(0)
    if zr_fixnum_p(acc)
      n = zr_fix2long(acc)
      while k < len
        w = Machine.load64(p + (k * 8), 0)
        break if (w & 1) == 0
        n += w >> 1
        if !zr_word_fits_p(n)
          return Machine.value(QNIL)
        end
        k += 1
      end
      if k == len
        return zr_fix(n)
      end
      f = Machine.to_f64(n)
    elsif zr_float_p(acc)
      f = zr_float_value(acc)
    else
      return Machine.value(QNIL)
    end
    # ruby sends each `+` with a Float, which only a TracePoint can tell.
    if zr_trace_sends_p()
      return Machine.value(QNIL)
    end
    while k < len
      v = Machine.value(Machine.load64(p + (k * 8), 0))
      if zr_float_p(v)
        f += zr_float_value(v)
      elsif zr_fixnum_p(v)
        f += Machine.to_f64(zr_fix2long(v))
      else
        return Machine.value(QNIL)
      end
      k += 1
    end
    zr_float_new(f)
  end

  # `[a, b].max` for a `flip` of 0 and `[a, b].min` for -1, on the `n`
  # values at `argv` (vm_opt_newarray_max): each one is compared with the
  # best so far, which is the other order than Array#max compares in.
  #: (word, ptr, word) -> value
  def zr_literal_extreme(n, argv, flip)
    best = Machine.value(Machine.load64(argv, 0))
    i = 1
    while i < n
      v = Machine.value(Machine.load64(argv + (i * 8), 0))
      if zr_flonum_p(v) && zr_flonum_p(best) && (Machine.gates & GATE_FLO_CMP) == 0
        if flip == 0 ? zr_float_value(v) > zr_float_value(best) : zr_float_value(v) < zr_float_value(best)
          best = v
        end
      else
        c = zr_order_m(v, best)
        return c if c == QUNDEF
        if flip == 0 ? zr_fix2long(c) > 0 : zr_fix2long(c) < 0
          best = v
        end
      end
      i += 1
    end
    best
  end

  # `[a, b].include?(x)` on the `n` values at `argv` and `x` after them
  # (vm_opt_newarray_include_p).
  #: (word, ptr) -> value
  def zr_literal_include(n, argv)
    x = Machine.value(Machine.load64(argv + (n * 8), 0))
    i = 0
    while i < n
      r = zr_item_equal(Machine.value(Machine.load64(argv + (i * 8), 0)), x)
      return r if r != QFALSE
      i += 1
    end
    Machine.value(QFALSE)
  end

  # The same for a literal of nothing but literals, whose Array `ary` the
  # site keeps. Nil when it has Strings (`texts`) and `x` could get one of
  # them, through a `to_str`: each run gives it new ones.
  #: (value, value, word) -> value
  def zr_literal_among(ary, x, texts)
    if texts != 0 && !zr_special_p(x) && zr_type(x) != T_STRING
      return Machine.value(QNIL)
    end
    i = 0
    while i < RArray[ary].len
      r = zr_item_equal(zr_ary_at(ary, i), x)
      return r if r != QFALSE
      i += 1
    end
    Machine.value(QFALSE)
  end

  # `ary.max`, or another of the four methods by its name `mid`, for a site
  # with an Array literal that has not found the answer: a program has
  # redefined one of the four, or a value needs its own `hash`. While
  # `ary` has ruby's own method, that answers with no send.
  #: (word, value, word, ptr) -> value
  def zr_literal_sent(mid, ary, argc, argv)
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(zr_sym(mid)))
    own = zr_core_send(zr_global(G_ARRAY), Machine.id(:newarray_optimized?), 1, args)
    return own if own == QUNDEF
    if own == QFALSE
      return zr_send(ary, mid, argc, argv)
    end
    helper = Machine.id(:newarray_include?)
    if mid == Machine.id(:max)
      helper = Machine.id(:newarray_max)
    elsif mid == Machine.id(:min)
      helper = Machine.id(:newarray_min)
    elsif mid == Machine.id(:hash)
      helper = Machine.id(:newarray_hash)
    end
    Machine.store64(args, 0, Machine.word(ary))
    if argc > 0
      Machine.store64(args, 8, Machine.load64(argv, 0))
    end
    zr_core_send(zr_global(G_ARRAY), helper, 1 + argc, args)
  end

  # Whether the element `e` of an Array equals `v`, as rb_equal tells, or
  # undef after an error.
  #: (value, value) -> value
  def zr_item_equal(e, v)
    if e == v
      return Machine.value(QTRUE)
    end
    if zr_symbol_p(e)
      return Machine.value(QFALSE) if (Machine.gates & GATE_SYM_EQ) == 0
    elsif zr_fixnum_p(e)
      return Machine.value(QFALSE) if zr_fixnum_p(v) && (Machine.gates & GATE_EQ) == 0
    elsif zr_plain_str_p(e) && zr_cell_p(v, T_STRING) && (Machine.gates & GATE_STR_EQ) == 0
      return RString[e].len == RString[v].len ? zr_str_same(e, v) : Machine.value(QFALSE)
    end
    zr_rb_equal_to(e, v)
  end

  # The index of the first element of `ary` from `i` on that equals `v`
  # (rb_equal). Nil if there is none.
  #: (value, value, value) -> value
  def zr_ary_find_equal(ary, v, i)
    k = zr_fix2long(i)
    text = zr_cell_p(v, T_STRING)
    while k < RArray[ary].len
      if zr_fixnum_p(v) && (Machine.gates & GATE_EQ) == 0
        p = RArray[ary].ptr
        n = RArray[ary].len
        w = Machine.load64(p + (k * 8), 0)
        while (w & 1) != 0 && w != Machine.word(v)
          k += 1
          if k == n
            return Machine.value(QNIL)
          end
          w = Machine.load64(p + (k * 8), 0)
        end
      end
      e = zr_ary_at(ary, k)
      if e == v
        return zr_fix(k)
      end
      if zr_symbol_p(e) && (Machine.gates & GATE_SYM_EQ) == 0
        k += 1
      elsif text && zr_plain_str_p(e) && (Machine.gates & GATE_STR_EQ) == 0
        if RString[e].len == RString[v].len && zr_str_same(e, v) != QFALSE
          return zr_fix(k)
        end
        k += 1
      else
        r = zr_rb_equal_to(e, v)
        return r if r == QUNDEF
        if r != QFALSE
          return zr_fix(k)
        end
        k += 1
      end
    end
    Machine.value(QNIL)
  end

  # rb_ary_delete from the first element that equals `v`, at `first`: all
  # that equal it go, and the last of them is the result. The elements
  # between two of them move down in one step.
  #: (value, value, value) -> value
  def zr_ary_delete_from(ary, v, first)
    at = zr_fix2long(first)
    kept = at
    found = Machine.value(QNIL)
    while at < RArray[ary].len
      found = zr_ary_at(ary, at)
      from = at + 1
      found_next = zr_ary_find_equal(ary, v, zr_fix(from))
      return found_next if found_next == QUNDEF
      # A `==` of the program can freeze the Array, share it or change its length.
      if zr_modify_frozen_p(ary)
        return zr_frozen_error(ary)
      end
      at = found_next == QNIL ? RArray[ary].len : zr_fix2long(found_next)
      upto = at < RArray[ary].len ? at : RArray[ary].len
      if upto > from
        zr_memmove(RArray[ary].ptr + (kept * 8), RArray[ary].ptr + (from * 8), (upto - from) * 8)
        kept += upto - from
      end
    end
    if kept < RArray[ary].len
      RArray[ary].len = kept
    end
    zr_write_barrier_all(ary)
    found
  end

  # How many elements of `ary` equal `v` (rb_equal).
  #: (value, value) -> value
  def zr_ary_count_equal(ary, v)
    n = 0
    at = zr_ary_find_equal(ary, v, zr_fix(0))
    while at != QNIL
      return at if at == QUNDEF
      n += 1
      at = zr_ary_find_equal(ary, v, zr_fix(zr_fix2long(at) + 1))
    end
    zr_fix(n)
  end
end
