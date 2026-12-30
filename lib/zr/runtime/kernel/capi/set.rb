module Zr::Kern
  # The C API's Sets, through Set's own methods.
  #: () -> value
  def rb_set_new = zr_capi_call0(zr_core_class(Machine.id(:Set)), Machine.id(:new))

  # rb_set_new_capa: the same. A Set of zr grows as its members come.
  #: (word) -> value
  def rb_set_new_capa(n) = zr_capi_call0(zr_core_class(Machine.id(:Set)), Machine.id(:new))

  # rb_set_add and rb_set_delete: whether `set` changed.
  #: (value, value) -> i32
  def rb_set_add(set, v) = zr_capi_call1(set, Machine.id(:add?), v) == QNIL ? Machine.i32(0) : Machine.i32(1)

  #: (value, value) -> i32
  def rb_set_delete(set, v) = zr_capi_call1(set, Machine.id(:delete?), v) == QNIL ? Machine.i32(0) : Machine.i32(1)

  #: (value) -> value
  def rb_set_clear(set) = zr_capi_call0(set, Machine.id(:clear))

  #: (value, value) -> i32
  def rb_set_lookup(set, v) = zr_capi_call1(set, Machine.id(:include?), v) == QTRUE ? Machine.i32(1) : Machine.i32(0)

  #: (value) -> word
  def rb_set_size(set) = zr_fix2long(zr_capi_call0(set, Machine.id(:size)))

  # rb_set_foreach: calls `fn(member, arg)` for each member, in order. The
  # function's answer goes on, stops, or deletes the member.
  #: (value, ptr, word) -> void
  def rb_set_foreach(set, fn, arg)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_table_foreach(zr_capi_call0(set, Machine.id(:table)), fn, arg, 1)
  end
end
