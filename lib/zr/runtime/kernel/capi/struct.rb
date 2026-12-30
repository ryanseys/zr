module Zr::Kern
  # The C API's Structs, through Struct's own methods: a Struct here does
  # not have the layout of CRuby's RStruct, so C reaches its members only
  # through calls.

  # rb_struct_define: a new Struct class with the members whose C names
  # follow, up to a NULL; named Struct::<name>, or anonymous for NULL.
  #: (ptr) -> value
  def rb_struct_define(name)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    args = zr_ary_new(4)
    if name != 0
      zr_ary_push(args, zr_str_new(name, zr_cstr_len(name)))
    end
    zr_capi_struct_members(args, list)
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:Struct)), Machine.id(:new), RArray[args].len, RArray[args].ptr))
  end

  # rb_struct_define_under: the same, as the constant `name` of `outer`.
  #: (value, ptr) -> value
  def rb_struct_define_under(outer, name)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    args = zr_ary_new(4)
    zr_capi_struct_members(args, list)
    klass = zr_c_result(zr_core_send(zr_core_class(Machine.id(:Struct)), Machine.id(:new), RArray[args].len, RArray[args].ptr))
    zr_c_result(zr_const_set(outer, zr_intern(name, zr_cstr_len(name)), klass))
  end

  # Appends the Symbol of each C string in `list`, up to a NULL.
  #: (value, ptr) -> void
  def zr_capi_struct_members(args, list)
    member = Machine.ptr(zr_va_next_word(list))
    while member != 0
      zr_ary_push(args, zr_sym(zr_intern(member, zr_cstr_len(member))))
      member = Machine.ptr(zr_va_next_word(list))
    end
  end

  # rb_struct_new: a new object of the Struct class `klass`, with one Value
  # for each member. It calls `initialize`, and not a `new` of the class.
  #: (value) -> value
  def rb_struct_new(klass)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    n = RArray[zr_capi_members_of(klass)].len
    room = Machine.slot(CAPI_ARGS * 8)
    values = zr_capi_va_values(list, n, room)
    zr_capi_new_instance(klass, n, zr_capi_args_at(values, room), Machine.i32(0))
  end

  # The names that `Struct.new` or `Data.define` gave the members of
  # `klass`. Any other class is a TypeError.
  #: (value) -> value
  def zr_capi_members_of(klass)
    members = zr_struct_members(klass)
    if members == QNIL
      zr_c_result(zr_raise_msg(zr_global(G_TYPE_ERROR), Machine.bytes("uninitialized struct"), 20))
    end
    members
  end

  # rb_struct_aref and rb_struct_aset: `s[i]` and `s[i] = v`.
  #: (value, value) -> value
  def rb_struct_aref(s, i)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(s, Machine.id(:[]), i)
  end

  #: (value, value, value) -> value
  def rb_struct_aset(s, i, v)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(i))
    Machine.store64(args, 8, Machine.word(v))
    zr_c_result(zr_core_send(s, Machine.id(:[]=), 2, args))
  end

  # rb_struct_size: the member count of a Struct or a Data, as an Integer.
  # A Range is a struct too: ruby counts its begin and its end.
  #: (value) -> value
  def rb_struct_size(s)
    Machine.gates_enter
    zr_c_entered()
    zr_fix(zr_is_a(s, zr_global(G_RANGE)) ? 2 : zr_struct_size(s))
  end

  # rb_struct_s_members: the member names of the Struct class `klass`, as
  # Symbols.
  #: (value) -> value
  def rb_struct_s_members(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_members_of(klass)
  end

  # rb_struct_alloc_noinit: a Struct of `klass` with no member set.
  #: (value) -> value
  def rb_struct_alloc_noinit(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(klass, Machine.id(:allocate), 0, Machine.ptr(0)))
  end

  # rb_struct_alloc: a new object of the Struct class `klass` with the
  # elements of the Array `values`, as rb_struct_new makes it.
  #: (value, value) -> value
  def rb_struct_alloc(klass, values) = zr_capi_new_instance(klass, RArray[values].len, RArray[values].ptr, Machine.i32(0))

  # rb_struct_members: the names of the members of the Struct `s`.
  #: (value) -> value
  def rb_struct_members(s) = zr_capi_members_of(zr_real_class(s))

  # rb_struct_getmember: the member of the Struct `s` with the name `id`.
  #: (value, word) -> value
  def rb_struct_getmember(s, id)
    Machine.gates_enter
    zr_c_entered()
    name = zr_sym(zr_capi_mid(id))
    i = zr_ary_index_of(zr_capi_members_of(zr_real_class(s)), name)
    if i < 0
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_byte(b, 39)
      zr_buf_sym(b, zr_capi_mid(id))
      zr_buf_push(b, Machine.bytes("' is not a struct member"), 24)
      zr_c_result(zr_raise_name(b, s, name))
    end
    zr_struct_get(s, i)
  end

  # rb_data_define: a new class of Data, or of its class `super_`, with the
  # members whose C names follow, up to a NULL.
  #: (value) -> value
  def rb_data_define(super_)
    Machine.gates_enter
    zr_c_entered()
    args = zr_ary_new(4)
    zr_capi_struct_members(args, Machine.va_list(VA_LIST_KIND))
    parent = Machine.word(super_) == 0 ? zr_core_class(Machine.id(:Data)) : super_
    rb_check_type(parent, Machine.i32(T_CLASS))
    zr_c_result(zr_core_send(parent, Machine.id(:define), RArray[args].len, RArray[args].ptr))
  end
end
