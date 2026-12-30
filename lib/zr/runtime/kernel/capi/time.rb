module Zr::Kern
  # The C API's Times, made through Time.at.

  # rb_time_new: the local Time `sec` seconds and `usec` microseconds
  # after the epoch.
  #: (word, word) -> value
  def rb_time_new(sec, usec)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_time_at(sec, usec, Machine.id(:usec), Machine.value(QNIL))
  end

  # rb_time_nano_new: the same, with nanoseconds.
  #: (word, word) -> value
  def rb_time_nano_new(sec, nsec)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_time_at(sec, nsec, Machine.id(:nsec), Machine.value(QNIL))
  end

  # The offsets of rb_time_timespec_new that are not a UTC offset.
  TIME_OFFSET_LOCAL = 0x7fffffff
  TIME_OFFSET_UTC = 0x7ffffffe

  # rb_time_timespec_new: the Time of the timespec at `ts`: local for the
  # offset INT_MAX, UTC for INT_MAX - 1, else at `offset` seconds from UTC.
  #: (ptr, i32) -> value
  def rb_time_timespec_new(ts, offset)
    Machine.gates_enter
    zr_c_entered()
    off = Machine.sword(offset)
    zone = Machine.value(QNIL)
    if off == TIME_OFFSET_UTC
      zone = zr_str_new(Machine.bytes("UTC"), 3)
    elsif off != TIME_OFFSET_LOCAL
      zone = zr_fix(off)
    end
    zr_capi_time_at(Machine.load64(ts, 0), Machine.load64(ts, 8), Machine.id(:nsec), zone)
  end

  # rb_time_num_new: the Time `time` seconds after the epoch: local for a
  # nil `offset`, else as `Time.at(time, in: offset)`.
  #: (value, value) -> value
  def rb_time_num_new(time, offset)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.roots(2)
    Machine.store64(args, 0, Machine.word(time))
    zr_capi_time_made(args, 1, offset)
  end

  # rb_timespec_now: the time now, into the timespec at `ts`.
  #: (ptr) -> void
  def rb_timespec_now(ts)
    Machine.gates_enter
    zr_c_entered()
    Libc.clock_gettime(Machine.i32(0), ts)
  end

  # rb_time_timespec, rb_time_timeval and their intervals: `time` (a
  # Time, or a number of seconds) as C's struct timespec (seconds and
  # nanoseconds) or struct timeval (seconds and microseconds); an
  # interval is a number that is not negative. The struct comes back in
  # two registers, so a raw stub (Backend::Aarch64::Stub.pair_result) is
  # each C function, and a zr_capi_time_* def fills the struct for it.
  #: (value) -> word
  def rb_time_timespec(time) = Machine.raw

  #: (value) -> word
  def rb_time_timespec_interval(num) = Machine.raw

  #: (value) -> word
  def rb_time_timeval(time) = Machine.raw

  #: (value) -> word
  def rb_time_interval(num) = Machine.raw

  #: (value, ptr) -> void
  def zr_capi_time_timespec(time, out)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_time_pair(time, out, false, 1)
  end

  #: (value, ptr) -> void
  def zr_capi_time_timespec_interval(num, out)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_time_pair(num, out, true, 1)
  end

  #: (value, ptr) -> void
  def zr_capi_time_timeval(time, out)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_time_pair(time, out, false, 1000)
  end

  #: (value, ptr) -> void
  def zr_capi_time_interval(num, out)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_time_pair(num, out, true, 1000)
  end

  # Fills the two words at `out` with the seconds of `time` and its
  # fraction in units of `per` nanoseconds. What is no Time is a number of
  # seconds since the epoch (`Time.timespec`), and so is an interval.
  #: (value, ptr, bool, word) -> void
  def zr_capi_time_pair(time, out, interval, per)
    klass = zr_core_class(Machine.id(:Time))
    if !interval && zr_is_a(time, klass)
      sec = zr_c_result(zr_core_send(time, Machine.id(:to_i), 0, Machine.ptr(0)))
      nsec = zr_c_result(zr_core_send(time, Machine.id(:nsec), 0, Machine.ptr(0)))
    else
      args = Machine.slot(16)
      Machine.store64(args, 0, Machine.word(time))
      Machine.store64(args, 8, Machine.word(zr_bool(interval)))
      pair = zr_c_result(zr_core_send(klass, Machine.id(:timespec), 2, args))
      sec = zr_ary_at(pair, 0)
      nsec = zr_ary_at(pair, 1)
    end
    Machine.store64(out, 0, zr_capi_long(sec))
    Machine.store64(out, 8, zr_capi_long(nsec) / per)
  end

  # `Time.at(sec, sub, unit, in: zone)`.
  #: (word, word, word, value) -> value
  def zr_capi_time_at(sec, sub, unit, zone)
    args = Machine.roots(4)
    Machine.store64(args, 0, Machine.word(zr_int_from_word(sec)))
    Machine.store64(args, 8, Machine.word(zr_int_from_word(sub)))
    Machine.store64(args, 16, Machine.word(zr_sym(unit)))
    zr_capi_time_made(args, 3, zone)
  end

  # `Time.at` of the `argc` values at `args`, which has room for one more,
  # and `in: zone` for a zone that is not nil.
  #: (ptr, word, value) -> value
  def zr_capi_time_made(args, argc, zone)
    klass = zr_core_class(Machine.id(:Time))
    if zone == QNIL
      return zr_c_result(zr_core_send(klass, Machine.id(:at), argc, args))
    end
    kw = zr_hash_new()
    zr_hash_store(kw, zr_sym(Machine.id(:in)), zone)
    Machine.store64(args + (argc * 8), 0, Machine.word(kw))
    zr_c_result(zr_capi_send_kw(klass, Machine.id(:at), argc + 1, args))
  end

  # rb_time_utc_offset: Time#utc_offset.
  #: (value) -> value
  def rb_time_utc_offset(time)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(time, Machine.id(:utc_offset), 0, Machine.ptr(0)))
  end
end
