# Range's questions: whether a value lies in it, and how many numbers do.

module Zr::Kern
  # The sign of `a <=> b` as r_less reads it: -1, 0 or 1, or 2 when the two
  # do not compare, as a small Integer, or undef after an error. Two Floats
  # are compared with no send, which refuses a NaN.
  #: (value, value) -> value
  def zr_range_order(a, b)
    if zr_order_quiet_p(a, b)
      c = zr_order_plain(a, b)
      if c != 2
        return zr_fix(c)
      end
      if zr_float_p(a) && zr_float_p(b) && (Machine.gates & GATE_FLO_CMP) == 0
        return zr_cmperr(a, b)
      end
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(b))
    r = zr_send(a, Machine.id(:<=>), 1, slot)
    return r if r == QUNDEF
    if r == QNIL
      return zr_fix(2)
    end
    zr_cmpint(r, a, b)
  end

  # Whether `v` lies from `low` to `high`, of which nil is an open end
  # (r_cover_p). Small Integers compare as their Values do.
  #: (value, value, value, value) -> value
  def zr_range_cover(low, high, excl, v)
    if zr_fixnum_p(v) && zr_fixnum_p(low) && zr_fixnum_p(high) && (Machine.gates & GATE_CMP) == 0
      n = Machine.word(v)
      stop = Machine.word(high)
      return zr_bool(n >= Machine.word(low) && (n < stop || (n == stop && excl != QTRUE)))
    end
    zr_range_cover_any(low, high, excl, v)
  end

  #: (value, value, value, value) -> value
  def zr_range_cover_any(low, high, excl, v)
    if low != QNIL
      c = zr_range_order(low, v)
      return c if c == QUNDEF
      if zr_fix2long(c) > 0
        return Machine.value(QFALSE)
      end
    end
    if high != QNIL
      c = zr_range_order(v, high)
      return c if c == QUNDEF
      return zr_bool(zr_fix2long(c) < (excl == QTRUE ? 0 : 1))
    end
    Machine.value(QTRUE)
  end

  # Whether `v` is a number or a Time (linear_object_p).
  #: (value) -> value
  def zr_linear_p(v)
    if zr_fixnum_p(v) || zr_flonum_p(v)
      return Machine.value(QTRUE)
    end
    zr_linear_cell_p(v)
  end

  #: (value) -> value
  def zr_linear_cell_p(v)
    zr_bool(zr_is_a(v, zr_global(G_NUMERIC)) || zr_is_a(v, zr_core_class(Machine.id(:Time))))
  end

  # How many numbers there are from one small Integer to another
  # (ruby_num_interval_step_size). nil is any other pair of ends.
  #: (value, value, value) -> value
  def zr_range_count(low, high, excl)
    if !zr_fixnum_p(low) || !zr_fixnum_p(high)
      return Machine.value(QNIL)
    end
    n = zr_fix2long(high) - zr_fix2long(low)
    if excl == QTRUE
      n -= 1
    end
    if n < 0
      return zr_fix(0)
    end
    zr_int_of_word(Machine.ptr(n) + 1, false)
  end
end
