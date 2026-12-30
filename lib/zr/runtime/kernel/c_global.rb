module Zr::Kern
  # A global variable that a C extension keeps (rb_define_variable and its
  # kin, capi/variable.rb). Its entry in zr_gvars has undef for a value, and
  # zr_c_globals has the address of its CGlobal.
  class CGlobal < Layout
    # The word that has the value, or NULL.
    attr_accessor :data #: ptr
    # `VALUE getter(ID id, VALUE *data)` and `void setter(VALUE v, ID id,
    # VALUE *data)`, or NULL to read and to write the word at `data`.
    attr_accessor :getter #: ptr
    attr_accessor :setter #: ptr
  end

  #: () -> ptr
  def zr_c_globals
    Machine.static(:c_globals, IvTab.size)
  end

  #: (word) -> ptr
  def zr_c_global(id)
    Machine.ptr(zr_fix2long(zr_ivtab_get(zr_c_globals(), id)))
  end

  # The value of the global `id`, or undef when its getter raised.
  #: (word) -> value
  def zr_c_global_get(id)
    g = zr_c_global(id)
    data = CGlobal[g].data
    if CGlobal[g].getter == 0
      return data == 0 ? Machine.value(QNIL) : Machine.value(Machine.load64(data, 0))
    end
    argv = Machine.slot(64)
    Machine.store64(argv, 0, zr_capi_id(id))
    Machine.store64(argv, 8, Machine.word(data))
    Machine.value(zr_call_c(CGlobal[g].getter, argv, 2))
  end

  # Gives the global `id` the value `v`. Returns undef when its setter
  # raised, as that of a read-only one does.
  #: (word, value) -> value
  def zr_c_global_set(id, v)
    g = zr_c_global(id)
    data = CGlobal[g].data
    if CGlobal[g].setter == 0
      if data != 0
        Machine.store64(data, 0, Machine.word(v))
      end
      return v
    end
    argv = Machine.slot(64)
    Machine.store64(argv, 0, Machine.word(v))
    Machine.store64(argv, 8, zr_capi_id(id))
    Machine.store64(argv, 16, Machine.word(data))
    zr_call_c_returned(CGlobal[g].setter, argv, 3) ? v : Machine.value(QUNDEF)
  end
end
