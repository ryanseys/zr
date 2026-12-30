module Zr::Kern
  # The C API's random numbers. The rb_random_ functions take a Random, the
  # class Random for the default generator, or an object that draws with its
  # own `bytes` and `rand`; the rb_genrand_ functions take the default one.

  # A draw of 32 bits.
  #: (value) -> i32
  def rb_random_int32(obj) = Machine.load32(RString[zr_capi_random_bytes(obj, 4)].ptr, 0)

  #: () -> i32
  def rb_genrand_int32 = Machine.load32(RString[zr_capi_random_bytes(zr_capi_random_class(), 4)].ptr, 0)

  # A draw from 0.0 up to 1.0, which it leaves out.
  #: (value) -> f64
  def rb_random_real(obj) = zr_capi_random_real(obj)

  #: () -> f64
  def rb_genrand_real = zr_capi_random_real(zr_capi_random_class())

  # A draw from 0 to `limit`.
  #: (value, word) -> word
  def rb_random_ulong_limited(obj, limit) = zr_capi_random_limited(obj, limit)

  #: (word) -> word
  def rb_genrand_ulong_limited(limit) = zr_capi_random_limited(zr_capi_random_class(), limit)

  # `n` random bytes, as a String.
  #: (value, word) -> value
  def rb_random_bytes(obj, n) = zr_capi_random_bytes(obj, n)

  # rb_reset_random_seed: the default generator takes a new seed.
  #: () -> void
  def rb_reset_random_seed
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call0(zr_capi_random_class(), Machine.id(:reseed))
  end

  #: () -> value
  def zr_capi_random_class
    zr_core_class(Machine.id(:Random))
  end

  # The state of the generator that `obj` is, or nil for another object.
  #: (value) -> value
  def zr_capi_random_stream(obj)
    zr_capi_call1(zr_capi_random_class(), Machine.id(:stream_of), obj)
  end

  #: (value, word) -> value
  def zr_capi_random_bytes(obj, n)
    size = zr_int_from_word(n)
    if zr_capi_random_stream(obj) == QNIL
      return zr_capi_call2(zr_capi_random_class(), Machine.id(:bytes_of), obj, size)
    end
    zr_capi_call1(obj, Machine.id(:bytes), size)
  end

  #: (value) -> f64
  def zr_capi_random_real(obj)
    if zr_capi_random_stream(obj) != QNIL
      return zr_float_value(zr_capi_call0(obj, Machine.id(:rand)))
    end
    d = rb_num2dbl(zr_c_result(zr_send(obj, Machine.id(:rand), 0, Machine.ptr(0))))
    if d < Machine.to_f64(0)
      zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), Machine.bytes("random number too small %g\0"), Machine.bits(d), 0)
    end
    if d >= Machine.to_f64(1)
      zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), Machine.bytes("random number too big %g\0"), Machine.bits(d), 0)
    end
    d
  end

  #: (value, word) -> word
  def zr_capi_random_limited(obj, limit)
    stream = zr_capi_random_stream(obj)
    most = zr_capi_unsigned(limit)
    args = Machine.roots(3)
    if stream != QNIL
      Machine.store64(args, 0, Machine.word(obj))
      Machine.store64(args, 8, Machine.word(stream))
      Machine.store64(args, 16, Machine.word(most))
      return rb_num2ulong(zr_c_result(zr_core_send(zr_capi_random_class(), Machine.id(:ulong_limited), 3, args)))
    end
    Machine.store64(args, 0, Machine.word(zr_capi_call1(most, Machine.id(:+), zr_fix(1))))
    v = zr_capi_to_int(zr_c_result(zr_dispatch(0, obj, Machine.id(:rand), 1, args, 2, Machine.value(QNIL))))
    n = rb_num2ulong(v)
    if zr_capi_negative_p(v)
      zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), Machine.bytes("random number too small %ld\0"), n, 0)
    end
    if Machine.ptr(n) > Machine.ptr(limit)
      zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), Machine.bytes("random number too big %ld\0"), n, 0)
    end
    n
  end
end
