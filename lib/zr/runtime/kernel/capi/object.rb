module Zr::Kern
  # The C API's objects: freezing, kinds, instance variables, constants,
  # conversions and type errors.

  # rb_obj_freeze: freezes `obj` (not through a `freeze` that a class
  # defines), and returns it.
  #: (value) -> value
  def rb_obj_freeze(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_obj_freeze(obj, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL))
  end

  #: (value) -> value
  def rb_obj_frozen_p(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_bool(zr_frozen_p(obj))
  end

  # rb_obj_is_kind_of: whether `obj` is a `klass`, as Qtrue or Qfalse.
  #: (value, value) -> value
  def rb_obj_is_kind_of(obj, klass)
    Machine.gates_enter
    zr_c_entered()
    zr_bool(zr_is_a(obj, klass))
  end

  # rb_obj_is_instance_of: whether `klass` is `obj`'s own class.
  #: (value, value) -> value
  def rb_obj_is_instance_of(obj, klass)
    Machine.gates_enter
    zr_c_entered()
    zr_bool(zr_real_class(obj) == klass)
  end

  # rb_respond_to: whether `obj` responds to the public method `mid`, and
  # rb_obj_respond_to: to a private one too when `priv` is not 0. An object
  # with no respond_to?, such as a BasicObject's, answers by its methods
  # (vm_respond_to).
  #: (value, word) -> i32
  def rb_respond_to(obj, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_responds(obj, mid, 1)
  end

  #: (value, word, i32) -> i32
  def rb_obj_respond_to(obj, mid, priv)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_responds(obj, mid, Machine.sword(priv) == 0 ? 1 : 2)
  end

  # `obj.respond_to?(mid)`, with a second argument of true for `argc` 2.
  #: (value, word, word) -> i32
  def zr_capi_responds(obj, mid, argc)
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(zr_sym(zr_capi_mid(mid))))
    Machine.store64(args, 8, QTRUE)
    asks = zr_find_method(zr_class_of(obj), Machine.id(:respond_to?))
    none = Machine.value(QNIL)
    if asks == 0 || MEntry[asks].core != 0
      r = zr_c_result(zr_obj_respond_to(obj, argc, args, none, none))
    else
      r = zr_c_result(zr_dispatch(0, obj, Machine.id(:respond_to?), argc, args, SEND_FUNCALL, none))
    end
    r == QNIL || r == QFALSE ? Machine.i32(0) : Machine.i32(1)
  end

  # rb_ivar_get and rb_iv_get: the instance variable, or nil.
  #: (value, word) -> value
  def rb_ivar_get(obj, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_ivar_get(obj, zr_capi_mid(mid))
  end

  #: (value, ptr) -> value
  def rb_iv_get(obj, name)
    Machine.gates_enter
    zr_c_entered()
    zr_ivar_get(obj, zr_intern(name, zr_cstr_len(name)))
  end

  # rb_ivar_set and rb_iv_set: sets the instance variable, and returns
  # the value.
  #: (value, word, value) -> value
  def rb_ivar_set(obj, mid, v)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_ivar_set(obj, zr_capi_mid(mid), v))
  end

  #: (value, ptr, value) -> value
  def rb_iv_set(obj, name, v)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_ivar_set(obj, zr_intern(name, zr_cstr_len(name)), v))
  end

  # rb_define_const and rb_define_global_const: the constant `name` of
  # `klass`, and of Object. A name that no constant can have gets a warning.
  #: (value, ptr, value) -> void
  def rb_define_const(klass, name, v)
    Machine.gates_enter
    zr_c_entered()
    mid = zr_capi_name(name)
    if !zr_const_name_p(mid)
      zr_capi_warn_of(Machine.bytes("rb_define_const: invalid name '%s' for constant\0"), Machine.word(name))
    end
    zr_c_result(zr_const_set(klass, mid, v))
  end

  #: (ptr, value) -> void
  def rb_define_global_const(name, v)
    rb_define_const(zr_global(G_OBJECT), name, v)
  end

  # rb_const_set: the constant `mid` of `klass`.
  #: (value, word, value) -> void
  def rb_const_set(klass, mid, v)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_const_set(klass, zr_capi_mid(mid), v))
  end

  # rb_const_get: the constant `mid` of `klass`, its ancestors, or Object
  # for a module; else what const_missing gives. rb_const_get_at asks
  # `klass` alone, and rb_const_get_from no constant of Object.
  #: (value, word) -> value
  def rb_const_get(klass, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_const_get(klass, mid, Machine.value(QTRUE), Machine.value(QFALSE))
  end

  #: (value, word) -> value
  def rb_const_get_at(klass, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_const_get(klass, mid, Machine.value(QFALSE), Machine.value(QFALSE))
  end

  #: (value, word) -> value
  def rb_const_get_from(klass, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_const_get(klass, mid, Machine.value(QTRUE), Machine.value(QTRUE))
  end

  #: (value, word, value, value) -> value
  def zr_capi_const_get(klass, mid, inherit, later)
    zr_c_result(zr_namespace_check(klass))
    zr_c_result(zr_mod_const_read(klass, zr_capi_mid(mid), inherit, later))
  end

  # rb_class_inherited_p: `mod <= arg`: true, false, or nil when the two
  # are not related.
  #: (value, value) -> value
  def rb_class_inherited_p(mod, arg)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(mod, Machine.id(:<=), arg)
  end

  # rb_String, rb_Integer, rb_Float, rb_Array: the conversions of Kernel.
  #: (value) -> value
  def rb_String(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_KERNEL), Machine.id(:String), v)
  end

  #: (value) -> value
  def rb_Integer(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_KERNEL), Machine.id(:Integer), v)
  end

  #: (value) -> value
  def rb_Float(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_KERNEL), Machine.id(:Float), v)
  end

  #: (value) -> value
  def rb_Array(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_KERNEL), Machine.id(:Array), v)
  end

  #: (value) -> value
  def rb_Hash(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_KERNEL), Machine.id(:Hash), v)
  end

  # rb_obj_as_string: `v.to_s`, or rb_any_to_s when that is not a String.
  #: (value) -> value
  def rb_obj_as_string(v)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_obj_as_string(v))
  end

  # rb_inspect: `v.inspect`.
  #: (value) -> value
  def rb_inspect(v)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_inspect(v))
  end

  # rb_class_new_instance: `klass.new(*args)`.
  #: (i32, ptr, value) -> value
  def rb_class_new_instance(argc, argv, klass)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_new_instance(klass, Machine.sword(argc), argv, Machine.i32(0))
  end

  # A new object of `klass`: its allocator, then `initialize` with the
  # arguments and the C method's block, as rb_obj_call_init_kw calls it.
  # Not `klass.new`, which can be the C method that asks (stringio's
  # StringIO.new).
  #: (value, word, ptr, i32) -> value
  def zr_capi_new_instance(klass, argc, argv, kw_splat)
    obj = zr_c_result(zr_class_allocate(klass))
    zr_c_result(zr_capi_send_blk(obj, Machine.id(:initialize), argc, argv, kw_splat, zr_capi_block()))
    obj
  end

  # rb_obj_call_init and rb_obj_call_init_kw: call `obj.initialize(*args)`
  # with the C method's block.
  #: (value, i32, ptr) -> void
  def rb_obj_call_init(obj, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_send_blk(obj, Machine.id(:initialize), Machine.sword(argc), argv, zr_capi_block()))
  end

  #: (value, i32, ptr, i32) -> void
  def rb_obj_call_init_kw(obj, argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_capi_send_blk(obj, Machine.id(:initialize), Machine.sword(argc), argv, kw_splat, zr_capi_block()))
  end

  # rb_obj_instance_exec: `obj.instance_exec(*args)` with the C method's
  # block, and rb_obj_instance_eval, which takes a String too: eval
  # support's method replaces the core's then.
  #: (i32, ptr, value) -> value
  def rb_obj_instance_exec(argc, argv, obj) = zr_capi_call_blk(obj, Machine.id(:instance_exec), argc, argv)

  #: (i32, ptr, value) -> value
  def rb_obj_instance_eval(argc, argv, obj)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_send_blk(obj, Machine.id(:instance_eval), Machine.sword(argc), argv, zr_capi_block()))
  end

  # rb_current_receiver: the self of the C function that runs.
  #: () -> value
  def rb_current_receiver
    Machine.gates_enter
    zr_c_entered()
    Frame[Task[zr_task()].top].self
  end

  # rb_frame_this_func: the ID of the C method that runs, and
  # rb_frame_callee: of the name that its call used, an alias's for one.
  #: () -> word
  def rb_frame_this_func
    Machine.gates_enter
    zr_c_entered()
    zr_capi_id(FrameMeta[Frame[Task[zr_task()].top].meta].name)
  end

  #: () -> word
  def rb_frame_callee
    Machine.gates_enter
    zr_c_entered()
    called = zr_frame_mid(Task[zr_task()].top)
    zr_capi_id(called == 0 ? FrameMeta[Frame[Task[zr_task()].top].meta].name : called)
  end

  # rb_frame_method_id_and_class: the ID and the owner of the method that
  # runs, each to its address unless that is NULL. Returns 0 outside a
  # method.
  #: (ptr, ptr) -> i32
  def rb_frame_method_id_and_class(id, owner)
    Machine.gates_enter
    zr_c_entered()
    meta = zr_method_meta_of(Task[zr_task()].top)
    if meta == 0
      return Machine.i32(0)
    end
    if id != 0
      Machine.store64(id, 0, zr_capi_id(FrameMeta[meta].name))
    end
    if owner != 0
      Machine.store64(owner, 0, Machine.word(FrameMeta[meta].owner))
    end
    Machine.i32(1)
  end

  # rb_unexpected_type: CRuby's TypeError for a Value that is not of the
  # type `t` (Check_Type).
  #: (value, i32) -> void
  def rb_unexpected_type(v, t)
    Machine.gates_enter
    zr_c_entered()
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
    if v == QNIL || v == QTRUE || v == QFALSE
      zr_buf_str(b, zr_c_result(zr_inspect(v)))
    else
      zr_c_result(zr_buf_class_shown(b, v))
    end
    zr_buf_push(b, Machine.bytes(" (expected "), 11)
    zr_capi_type_name(b, Machine.sword(t))
    zr_buf_byte(b, 41)
    zr_c_result(zr_raise_buf(zr_global(G_TYPE_ERROR), b))
  end

  # rb_unexpected_object_type: the same TypeError with the expected type
  # named by C, which TypedData_Get_Struct and Check_Type raise.
  #: (value, ptr) -> void
  def rb_unexpected_object_type(v, expected)
    Machine.gates_enter
    zr_c_entered()
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
    if v == QNIL || v == QTRUE || v == QFALSE
      zr_buf_str(b, zr_c_result(zr_inspect(v)))
    else
      zr_c_result(zr_buf_class_shown(b, v))
    end
    zr_buf_push(b, Machine.bytes(" (expected "), 11)
    zr_buf_push(b, expected, zr_cstr_len(expected))
    zr_buf_byte(b, 41)
    zr_c_result(zr_raise_buf(zr_global(G_TYPE_ERROR), b))
  end

  # CRuby's name of the builtin type `t` (rb_builtin_type_name).
  #: (ptr, word) -> void
  def zr_capi_type_name(b, t)
    if t == T_OBJECT
      zr_buf_push(b, Machine.bytes("Object"), 6)
    elsif t == T_CLASS
      zr_buf_push(b, Machine.bytes("Class"), 5)
    elsif t == T_MODULE
      zr_buf_push(b, Machine.bytes("Module"), 6)
    elsif t == T_FLOAT
      zr_buf_push(b, Machine.bytes("Float"), 5)
    elsif t == T_STRING
      zr_buf_push(b, Machine.bytes("String"), 6)
    elsif t == T_REGEXP
      zr_buf_push(b, Machine.bytes("Regexp"), 6)
    elsif t == T_ARRAY
      zr_buf_push(b, Machine.bytes("Array"), 5)
    elsif t == T_HASH
      zr_buf_push(b, Machine.bytes("Hash"), 4)
    elsif t == T_STRUCT
      zr_buf_push(b, Machine.bytes("Struct"), 6)
    elsif t == T_BIGNUM || t == T_FIXNUM
      zr_buf_push(b, Machine.bytes("Integer"), 7)
    elsif t == T_DATA
      zr_buf_push(b, Machine.bytes("Data"), 4)
    elsif t == T_FILE
      zr_buf_push(b, Machine.bytes("File"), 4)
    elsif t == T_RATIONAL
      zr_buf_push(b, Machine.bytes("Rational"), 8)
    elsif t == T_COMPLEX
      zr_buf_push(b, Machine.bytes("Complex"), 7)
    elsif t == T_MATCH
      zr_buf_push(b, Machine.bytes("MatchData"), 9)
    elsif t == T_SYMBOL
      zr_buf_push(b, Machine.bytes("Symbol"), 6)
    elsif t == T_NIL
      zr_buf_push(b, Machine.bytes("nil"), 3)
    elsif t == T_TRUE
      zr_buf_push(b, Machine.bytes("true"), 4)
    elsif t == T_FALSE
      zr_buf_push(b, Machine.bytes("false"), 5)
    else
      zr_buf_long(b, t)
    end
  end

  # `recv.mid(arg)` where CRuby's C calls its own function, so the core's
  # own method answers (zr_core_send); a raise unwinds out of C.
  #: (value, word, value) -> value
  def zr_capi_call1(recv, mid, arg)
    args = Machine.slot(8)
    Machine.store64(args, 0, Machine.word(arg))
    zr_c_result(zr_core_send(recv, mid, 1, args))
  end

  # The same with no argument, with two, with the `argc` at `argv`, with
  # the C method's block too, and with the name that C has as the ID `id`.
  #: (value, word) -> value
  def zr_capi_call0(recv, mid)
    zr_c_result(zr_core_send(recv, mid, 0, Machine.ptr(0)))
  end

  #: (value, word, value, value) -> value
  def zr_capi_call2(recv, mid, a, b)
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(a))
    Machine.store64(args, 8, Machine.word(b))
    zr_c_result(zr_core_send(recv, mid, 2, args))
  end

  #: (value, word, i32, ptr) -> value
  def zr_capi_calln(recv, mid, argc, argv)
    zr_c_result(zr_core_send(recv, mid, Machine.sword(argc), argv))
  end

  #: (value, word, i32, ptr) -> value
  def zr_capi_call_blk(recv, mid, argc, argv)
    zr_c_result(zr_core_send_blk(recv, mid, Machine.sword(argc), argv, zr_capi_block()))
  end

  #: (value, word, word) -> value
  def zr_capi_call_id(recv, mid, id)
    zr_capi_call1(recv, mid, zr_sym(zr_capi_mid(id)))
  end

  # zr_capi_call1 where CRuby's C sends the name (rb_funcall): any method of
  # the receiver answers, private ones too.
  #: (value, word, value) -> value
  def zr_capi_funcall1(recv, mid, arg)
    args = Machine.slot(8)
    Machine.store64(args, 0, Machine.word(arg))
    zr_c_result(zr_send(recv, mid, 1, args))
  end

  # Whether what zr_capi_funcall1 gives is true (RTEST).
  #: (value, word, value) -> bool
  def zr_capi_funcall1_p(recv, mid, arg)
    r = zr_capi_funcall1(recv, mid, arg)
    r != QFALSE && r != QNIL
  end

  # rb_range_beg_len: the start and length in a sequence of `len` that
  # `range` selects, into `*begp` and `*lenp`: true, false when `range`
  # is no range (rb_range_values), or nil (with `err`, CRuby's RangeError)
  # when it starts outside. `err` 0 or 2 also stops the length at the end.
  #: (value, ptr, ptr, word, i32) -> value
  def rb_range_beg_len(range, begp, lenp, len, err)
    Machine.gates_enter
    zr_c_entered()
    at = Machine.roots(2)
    exclp = Machine.slot(8)
    if !zr_capi_range_values(range, at, at + 8, exclp)
      return Machine.value(QFALSE)
    end
    first = Machine.value(Machine.load64(at, 0))
    last = Machine.value(Machine.load64(at, 8))
    mode = Machine.sword(err)
    beg = first == QNIL ? 0 : zr_capi_long(first)
    stop = last == QNIL ? 0 - 1 : zr_capi_long(last)
    if beg < 0
      beg += len
    end
    if stop < 0
      stop += len
    end
    # The end counts too, but for the last one that a long can hold.
    if (last == QNIL || Machine.sword(Machine.load32(exclp, 0)) == 0) && stop < 9223372036854775807
      stop += 1
    end
    limited = mode == 0 || mode == 2
    if beg < 0 || (limited && beg > len)
      if mode != 0
        zr_capi_raise_of(zr_core_class(Machine.id(:RangeError)), Machine.bytes("%+li\v out of range\0"), Machine.word(range), 0)
      end
      return Machine.value(QNIL)
    end
    if limited && stop > len
      stop = len
    end
    Machine.store64(begp, 0, beg)
    Machine.store64(lenp, 0, stop > beg ? stop - beg : 0)
    Machine.value(QTRUE)
  end

  # rb_attr_get: the instance variable `mid` (`@name`), or nil.
  #: (value, word) -> value
  def rb_attr_get(obj, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_ivar_get(obj, zr_capi_mid(mid))
  end

  # rb_obj_is_proc: whether `obj` is a Proc, as Qtrue or Qfalse.
  #: (value) -> value
  def rb_obj_is_proc(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_bool(!zr_special_p(obj) && zr_is_a(obj, zr_global(G_PROC)))
  end

  # rb_class_new_instance_kw: `klass.new(*args)`, the last argument the
  # keywords when `kw_splat` is not 0.
  #: (i32, ptr, value, i32) -> value
  def rb_class_new_instance_kw(argc, argv, klass, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_new_instance(klass, Machine.sword(argc), argv, kw_splat)
  end

  # rb_class_new_instance_pass_kw: the same, with keywords when the C
  # method got them.
  #: (i32, ptr, value) -> value
  def rb_class_new_instance_pass_kw(argc, argv, klass)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_new_instance(klass, Machine.sword(argc), argv, Machine.i32(Task[zr_task()].c_keywords))
  end

  # rb_ext_resolve_symbol: the address of the C function `symbol` of the
  # extension `fname`, or NULL. An extension embedded in the binary names
  # its exports `zr_ext_sym_Init_<name>_<symbol>` (Obj::MachO::Relink),
  # after the base name of its feature; a bundle that dlopen loaded has
  # them under their own names.
  #: (ptr, ptr) -> ptr
  def rb_ext_resolve_symbol(fname, symbol)
    Machine.gates_enter
    zr_c_entered()
    len = zr_cstr_len(fname)
    start = len
    while start > 0 && Machine.u8(Machine.load8(fname + start - 1, 0)) != 47
      start -= 1
    end
    stop = start
    while stop < len && Machine.u8(Machine.load8(fname + stop, 0)) != 46
      stop += 1
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("zr_ext_sym_Init_"), 16)
    zr_buf_push(b, fname + start, stop - start)
    zr_buf_byte(b, 95)
    zr_buf_push(b, symbol, zr_cstr_len(symbol))
    at = zr_os_symbol(zr_str_new(Buf[b].ptr, Buf[b].len))
    zr_buf_free(b)
    if at == QNIL
      at = zr_os_symbol(zr_str_new(symbol, zr_cstr_len(symbol)))
    end
    at == QNIL ? Machine.ptr(0) : Machine.ptr(zr_fix2long(at))
  end

  # rb_require: `require feature`, Qtrue or Qfalse.
  #: (ptr) -> value
  def rb_require(feature)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_KERNEL), Machine.id(:require), zr_str_new(feature, zr_cstr_len(feature)))
  end

  # The builtin type of `v` that C's TYPE() reads (T_STRING, T_NIL...).
  #: (value) -> word
  def zr_capi_builtin_type(v)
    if v == QNIL
      return T_NIL
    end
    if v == QTRUE
      return T_TRUE
    end
    if v == QFALSE
      return T_FALSE
    end
    if zr_fixnum_p(v)
      return T_FIXNUM
    end
    if zr_flonum_p(v)
      return T_FLOAT
    end
    if zr_symbol_p(v)
      return T_SYMBOL
    end
    RBasic[v].flags & T_MASK
  end

  # The type that ruby gives `v` where zr's own tag differs: a Proc, a
  # Method or a Fiber is T_DATA in ruby. A conversion checks this (json's
  # rb_convert_type(x, T_DATA, "Proc", "to_proc")); C still cannot read such
  # an object as a T_DATA.
  #: (value) -> word
  def zr_capi_ruby_type(v)
    t = zr_capi_builtin_type(v)
    t == T_PROC || t == T_METHOD || t == T_FIBER ? T_DATA : t
  end

  # rb_convert_type: `val` when it is of the builtin type `type`, else
  # what its conversion `method` (`to_str`) gives, which must be of that
  # type. Raises TypeError, with ruby's message, when `val` has no such
  # method or the method gives another type.
  #: (value, i32, ptr, ptr) -> value
  def rb_convert_type(val, type, tname, method)
    Machine.gates_enter
    zr_c_entered()
    t = Machine.sword(type)
    if zr_capi_ruby_type(val) == t
      return val
    end
    mid = zr_intern(method, zr_cstr_len(method))
    v = zr_capi_convert(val, tname, zr_cstr_len(tname), mid, true)
    zr_capi_converted(val, v, t, tname, zr_cstr_len(tname), mid)
  end

  # rb_check_convert_type: the same, but nil when `val` has no such
  # method or the method gives nil.
  #: (value, i32, ptr, ptr) -> value
  def rb_check_convert_type(val, type, tname, method)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_check_convert(val, Machine.sword(type), tname, zr_cstr_len(tname), zr_intern(method, zr_cstr_len(method)))
  end

  # rb_check_array_type: `val` as an Array through `to_ary`, or nil.
  #: (value) -> value
  def rb_check_array_type(val)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_check_convert(val, T_ARRAY, Machine.bytes("Array"), 5, Machine.id(:to_ary))
  end

  # rb_check_hash_type: `val` as a Hash through `to_hash`, or nil.
  #: (value) -> value
  def rb_check_hash_type(val)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_check_convert(val, T_HASH, Machine.bytes("Hash"), 4, Machine.id(:to_hash))
  end

  #: (value, word, ptr, word, word) -> value
  def zr_capi_check_convert(val, t, tname, tlen, mid)
    if zr_capi_ruby_type(val) == t && t != T_DATA
      return val
    end
    v = zr_capi_convert(val, tname, tlen, mid, false)
    if v == QNIL
      return v
    end
    zr_capi_converted(val, v, t, tname, tlen, mid)
  end

  # `val.mid`: when `val` does not respond to it, a TypeError when
  # `raise` says so, else nil. `tname` is the type's name, `tlen` bytes.
  #: (value, ptr, word, word, bool) -> value
  def zr_capi_convert(val, tname, tlen, mid, raise)
    if zr_c_result(zr_check_funcall(val, mid)) == QTRUE
      return zr_c_result(zr_send(val, mid, 0, Machine.ptr(0)))
    end
    if raise
      zr_c_result(zr_capi_implicit_p(mid) ? zr_raise_no_conversion(val, tname, tlen) : zr_raise_cant_convert(val, tname, tlen))
    end
    Machine.value(QNIL)
  end

  # Whether `mid` is one of ruby's implicit conversions, whose TypeError
  # says `no implicit conversion`.
  #: (word) -> bool
  def zr_capi_implicit_p(mid)
    mid == Machine.id(:to_int) || mid == Machine.id(:to_ary) || mid == Machine.id(:to_str) || mid == Machine.id(:to_sym) ||
      mid == Machine.id(:to_hash) || mid == Machine.id(:to_proc) || mid == Machine.id(:to_io)
  end

  # `v`, which `val.mid` gave, when it is of the builtin type `t`; else
  # ruby's TypeError, `can't convert X into Array (X#to_ary gives Y)`.
  #: (value, value, word, ptr, word, word) -> value
  def zr_capi_converted(val, v, t, tname, tlen, mid)
    if zr_capi_ruby_type(v) == t
      return v
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("can't convert "), 14)
    zr_buf_cname(b, val)
    zr_buf_push(b, Machine.bytes(" into "), 6)
    zr_buf_push(b, tname, tlen)
    zr_buf_push(b, Machine.bytes(" ("), 2)
    zr_buf_cname(b, val)
    zr_buf_byte(b, 35)
    zr_buf_str(b, zr_c_result(zr_core_send(zr_sym(mid), Machine.id(:to_s), 0, Machine.ptr(0))))
    zr_buf_push(b, Machine.bytes(" gives "), 7)
    zr_buf_cname(b, v)
    zr_buf_byte(b, 41)
    zr_c_result(zr_raise_new(zr_global(G_TYPE_ERROR), zr_buf_take_at(b, ENC_UTF8)))
  end

  # rb_equal: whether `a == b`, true for the same object, as Qtrue or
  # Qfalse.
  #: (value, value) -> value
  def rb_equal(a, b)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_rb_equal(a, b))
  end

  # rb_error_frozen_object: raises FrozenError for changing `obj`.
  #: (value) -> void
  def rb_error_frozen_object(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_frozen_error(obj))
  end

  # rb_obj_dup: `obj.dup`.
  #: (value) -> value
  def rb_obj_dup(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(obj, Machine.id(:dup), 0, Machine.ptr(0)))
  end

  # rb_obj_alloc: a new `klass` from its allocator, not initialized.
  #: (value) -> value
  def rb_obj_alloc(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_class_allocate(klass))
  end

  # rb_obj_hide: ruby hides `obj` from ObjectSpace by clearing its class;
  # zr keeps it as it is, and returns it.
  #: (value) -> value
  def rb_obj_hide(obj)
    Machine.gates_enter
    zr_c_entered()
    obj
  end

  # rb_obj_reveal: undoes rb_obj_hide, which zr leaves as a no-op, so
  # `obj` already has its class.
  #: (value, value) -> value
  def rb_obj_reveal(obj, klass)
    Machine.gates_enter
    zr_c_entered()
    obj
  end

  # rb_obj_freeze_inline: freezes `obj` (the OBJ_FREEZE macro).
  #: (value) -> void
  def rb_obj_freeze_inline(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_obj_freeze(obj, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL))
  end

  # rb_obj_encoding: the Encoding of `obj`; TypeError for an object with
  # none.
  #: (value) -> value
  def rb_obj_encoding(obj)
    Machine.gates_enter
    zr_c_entered()
    index = zr_capi_obj_enc_index(obj)
    if index < 0
      zr_c_raise(zr_global(G_TYPE_ERROR), Machine.bytes("unknown encoding"), 16)
    end
    zr_capi_encoding_object(index)
  end

  # rb_ivar_defined: whether `obj` has the instance variable `mid`.
  #: (value, word) -> value
  def rb_ivar_defined(obj, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_ivar_defined(obj, zr_capi_mid(mid))
  end

  # rb_ivar_count: the number of `obj`'s instance variables.
  #: (value) -> word
  def rb_ivar_count(obj)
    Machine.gates_enter
    zr_c_entered()
    RArray[zr_capi_ivar_names(obj)].len
  end

  # rb_ivar_foreach: `fn(id, value, arg)` for each instance variable of
  # `obj`, until one returns ST_STOP.
  #: (value, ptr, word) -> void
  def rb_ivar_foreach(obj, fn, arg)
    Machine.gates_enter
    zr_c_entered()
    names = zr_capi_ivar_names(obj)
    argv = Machine.slot(64)
    i = 0
    while i < RArray[names].len
      id = zr_sym2id(zr_ary_at(names, i))
      v = zr_ivar_get(obj, id)
      Machine.store64(argv, 0, zr_capi_id(id))
      Machine.store64(argv, 8, Machine.word(v))
      Machine.store64(argv, 16, arg)
      r = zr_call_c(fn, argv, 3)
      if r == QUNDEF
        zr_c_result(Machine.value(QUNDEF))
      end
      if (r & 0xffffffff) == ST_STOP
        return
      end
      i += 1
    end
  end

  # The names of `obj`'s instance variables, as Symbols.
  #: (value) -> value
  def zr_capi_ivar_names(obj)
    zr_c_result(zr_obj_instance_variables(obj, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL)))
  end

  # rb_cvar_get: the class variable `mid` of `klass`.
  #: (value, word) -> value
  def rb_cvar_get(klass, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(klass, Machine.id(:class_variable_get), zr_sym(zr_capi_mid(mid)))
  end

  # rb_extend_object: adds `mod` to `obj`'s singleton class, as
  # Module#extend_object does.
  #: (value, value) -> void
  def rb_extend_object(obj, mod)
    Machine.gates_enter
    zr_c_entered()
    rb_check_type(mod, Machine.i32(T_MODULE))
    zr_capi_call1(mod, Machine.id(:extend_object), obj)
  end

  # rb_singleton_class: `obj`'s singleton class, made when it has none.
  #: (value) -> value
  def rb_singleton_class(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_singleton_class(obj))
  end

  # rb_method_boundp: 1 when instances of `klass` have the method `mid`:
  # a public or protected one when `ex` is not 0, any one when it is.
  #: (value, word, i32) -> i32
  def rb_method_boundp(klass, mid, ex)
    Machine.gates_enter
    zr_c_entered()
    sym = zr_sym(zr_capi_mid(mid))
    if zr_capi_call1(klass, Machine.id(:method_defined?), sym) == QTRUE
      return Machine.i32(1)
    end
    if Machine.sword(ex) == 0 && zr_capi_call1(klass, Machine.id(:private_method_defined?), sym) == QTRUE
      return Machine.i32(1)
    end
    Machine.i32(0)
  end

  # rb_obj_method_arity: the arity of `obj`'s method `mid`.
  #: (value, word) -> i32
  def rb_obj_method_arity(obj, mid)
    Machine.gates_enter
    zr_c_entered()
    m = zr_capi_call1(obj, Machine.id(:method), zr_sym(zr_capi_mid(mid)))
    Machine.i32(zr_fix2long(zr_c_result(zr_core_send(m, Machine.id(:arity), 0, Machine.ptr(0)))))
  end

  # rb_apply: `recv.mid(*args)`, private methods too.
  #: (value, word, value) -> value
  def rb_apply(recv, mid, args)
    Machine.gates_enter
    zr_c_entered()
    # A copy: the call may change `args`.
    copy = zr_c_result(zr_core_send(args, Machine.id(:dup), 0, Machine.ptr(0)))
    zr_c_result(zr_send(recv, zr_capi_mid(mid), RArray[copy].len, RArray[copy].ptr))
  end

  # rb_check_type: raises TypeError unless `v` is of the builtin type `t`
  # (Check_Type).
  #: (value, i32) -> void
  def rb_check_type(v, t)
    Machine.gates_enter
    zr_c_entered()
    if zr_capi_builtin_type(v) != Machine.sword(t)
      rb_unexpected_type(v, t)
    end
  end

  # rb_marshal_dump: `Marshal.dump(obj)`, or into `port` when it is not
  # nil.
  #: (value, value) -> value
  def rb_marshal_dump(obj, port)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(obj))
    Machine.store64(args, 8, Machine.word(port))
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:Marshal)), Machine.id(:dump), port == QNIL ? 1 : 2, args))
  end

  # rb_marshal_load: `Marshal.load(port)`.
  #: (value) -> value
  def rb_marshal_load(port)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_core_class(Machine.id(:Marshal)), Machine.id(:load), port)
  end

  # rb_cmpint: -1, 0 or 1 for what `a <=> b` gave as `val`; ArgumentError
  # for nil, as Comparable does.
  #: (value, value, value) -> i32
  def rb_cmpint(val, a, b)
    Machine.gates_enter
    zr_c_entered()
    if val == QNIL
      zr_c_result(zr_cmperr(a, b))
    end
    if zr_fixnum_p(val)
      n = zr_fix2long(val)
      return Machine.i32(n > 0 ? 1 : n < 0 ? 0 - 1 : 0)
    end
    if zr_capi_funcall1_p(val, Machine.id(:>), zr_fix(0))
      return Machine.i32(1)
    end
    Machine.i32(zr_capi_funcall1_p(val, Machine.id(:<), zr_fix(0)) ? 0 - 1 : 0)
  end

  # rb_any_to_s: `#<Name:0x...>`, as Kernel#to_s writes any object.
  #: (value) -> value
  def rb_any_to_s(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_any_to_s(obj)
  end

  # rb_obj_id: `obj.__id__`.
  #: (value) -> value
  def rb_obj_id(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(obj, Machine.id(:__id__), 0, Machine.ptr(0)))
  end

  # rb_class_attached_object: the object of the singleton class `klass`
  # (Class#attached_object, which raises for any other class).
  #: (value) -> value
  def rb_class_attached_object(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(klass, Machine.id(:attached_object), 0, Machine.ptr(0)))
  end

  # rb_obj_clone: `obj.clone`.
  #: (value) -> value
  def rb_obj_clone(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(obj, Machine.id(:clone), 0, Machine.ptr(0)))
  end

  # rb_obj_init_copy: Object#initialize_copy, which a C `initialize_copy`
  # calls first: nothing for the object itself, else the checks that it
  # can take the copy.
  #: (value, value) -> value
  def rb_obj_init_copy(obj, orig)
    Machine.gates_enter
    zr_c_entered()
    if obj == orig
      return obj
    end
    if zr_modify_frozen_p(obj)
      zr_c_result(zr_frozen_error(obj))
    end
    if zr_real_class(obj) != zr_real_class(orig)
      zr_c_raise(zr_global(G_TYPE_ERROR), Machine.bytes("initialize_copy should take same class object"), 45)
    end
    obj
  end

  # rb_error_frozen: FrozenError for changing the frozen `what`.
  #: (ptr) -> void
  def rb_error_frozen(what)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_raise_of(zr_core_class(Machine.id(:FrozenError)), Machine.bytes("can't modify frozen %s\0"), Machine.word(what), 0)
  end

  # rb_eql: whether `a` and `b` are the same object or `a.eql?(b)`, as 1
  # or 0.
  #: (value, value) -> i32
  def rb_eql(a, b)
    Machine.gates_enter
    zr_c_entered()
    if a == b || zr_capi_funcall1_p(a, Machine.id(:eql?), b)
      return Machine.i32(1)
    end
    Machine.i32(0)
  end

  # rb_obj_method: `obj.method(name)`.
  #: (value, value) -> value
  def rb_obj_method(obj, name)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(obj, Machine.id(:method), name)
  end

  # rb_memerror: NoMemoryError, as when an allocation fails.
  #: () -> void
  def rb_memerror
    Machine.gates_enter
    zr_c_entered()
    zr_c_raise(zr_core_class(Machine.id(:NoMemoryError)), Machine.bytes("failed to allocate memory"), 25)
  end

  # rb_hash: `obj.hash`.
  #: (value) -> value
  def rb_hash(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_send(obj, Machine.id(:hash), 0, Machine.ptr(0)))
  end

  # rb_to_int and rb_check_to_integer: `val` as an Integer through its
  # conversion; rb_check_to_integer gives nil where rb_to_int raises.
  #: (value) -> value
  def rb_to_int(val)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_to_int(val)
  end

  #: (value) -> value
  def zr_capi_to_int(val)
    if zr_integer_p(val)
      return val
    end
    v = zr_capi_convert(val, Machine.bytes("Integer"), 7, Machine.id(:to_int), true)
    if zr_integer_p(v)
      return v
    end
    zr_capi_converted(val, v, T_FIXNUM, Machine.bytes("Integer"), 7, Machine.id(:to_int))
  end

  #: (value, ptr) -> value
  def rb_check_to_integer(val, method)
    Machine.gates_enter
    zr_c_entered()
    if zr_integer_p(val)
      return val
    end
    mid = zr_intern(method, zr_cstr_len(method))
    v = zr_capi_convert(val, Machine.bytes("Integer"), 7, mid, false)
    zr_integer_p(v) ? v : Machine.value(QNIL)
  end

  # rb_obj_instance_variables: Object#instance_variables.
  #: (value) -> value
  def rb_obj_instance_variables(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_obj_instance_variables(obj, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL))
  end

  # rb_objspace_internal_object_p: no object that C sees is internal to
  # zr: each is a program's.
  #: (value) -> i32
  def rb_objspace_internal_object_p(obj)
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(0)
  end

  # rb_get_argv: ARGV.
  #: () -> value
  def rb_get_argv
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_global(G_OBJECT), Machine.id(:const_get), 1, zr_capi_one(zr_sym(Machine.id(:ARGV)))))
  end

  # A one-word argv holding `v`.
  #: (value) -> ptr
  def zr_capi_one(v)
    arg = Machine.slot(8)
    Machine.store64(arg, 0, Machine.word(v))
    arg
  end

  # rb_assert_failure: RUBY_ASSERT's report, after which the process ends.
  #: (ptr, i32, ptr, ptr) -> void
  def rb_assert_failure(file, line, name, expr)
    Machine.gates_enter
    zr_c_entered()
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("Assertion Failed: "), 18)
    zr_buf_push(b, file, zr_cstr_len(file))
    zr_buf_byte(b, 58)
    zr_buf_long(b, Machine.sword(line))
    zr_buf_byte(b, 58)
    if name != 0
      zr_buf_push(b, name, zr_cstr_len(name))
    end
    zr_buf_byte(b, 58)
    zr_buf_push(b, expr, zr_cstr_len(expr))
    zr_buf_byte(b, 10)
    zr_bug(Buf[b].ptr, Buf[b].len)
  end

  # rb_copy_generic_ivar: `dest` takes the instance variables of `obj`,
  # the hidden ones too, when `obj` keeps them outside its cell: a String,
  # an Array or a T_DATA, not a plain object or a class, whose variables
  # are its own (`clone` copies them). A frozen `dest` raises.
  #: (value, value) -> void
  def rb_copy_generic_ivar(dest, obj)
    Machine.gates_enter
    zr_c_entered()
    if zr_modify_frozen_p(dest)
      zr_c_result(zr_frozen_error(dest))
    end
    if zr_special_p(obj)
      return
    end
    type = zr_type(obj)
    if type == T_OBJECT || type == T_CLASS || type == T_MODULE || type == T_ICLASS
      return
    end
    if RBasic[obj].flags < 0
      # A Struct has its members first, which are its own, and any other
      # class of the core the names that no program sees.
      struct = zr_struct_size(obj) > 0
      names = zr_ary_new(4)
      zr_ivar_names(obj, names, struct)
      i = struct ? zr_struct_size(obj) : 0
      while i < RArray[names].len
        id = zr_sym2id(zr_ary_at(names, i))
        zr_c_result(zr_ivar_set(dest, id, zr_ivar_get(obj, id)))
        i += 1
      end
      return
    end
    t = zr_ivtab(obj)
    if t == 0
      return
    end
    i = 0
    while i < IvTab[t].len
      row = IvTab[t].rows + (i * IvEntry.size)
      zr_c_result(zr_ivar_set(dest, IvEntry[row].id, IvEntry[row].value))
      i += 1
    end
  end

  # rb_check_to_int: `val` as an Integer through `to_int`, or nil.
  #: (value) -> value
  def rb_check_to_int(val) = rb_check_to_integer(val, Machine.bytes("to_int\0"))

  # rb_check_to_float: a Numeric as a Float through `to_f`, or nil.
  #: (value) -> value
  def rb_check_to_float(val)
    Machine.gates_enter
    zr_c_entered()
    if zr_float_p(val) || !zr_is_a(val, zr_core_class(Machine.id(:Numeric)))
      return zr_float_p(val) ? val : Machine.value(QNIL)
    end
    zr_capi_check_convert(val, T_FLOAT, Machine.bytes("Float"), 5, Machine.id(:to_f))
  end

  # rb_check_copyable: FrozenError when `obj`, which a copy is to fill, is
  # frozen.
  #: (value, value) -> void
  def rb_check_copyable(obj, orig)
    Machine.gates_enter
    zr_c_entered()
    if !zr_special_p(obj) && zr_frozen_p(obj)
      zr_c_result(zr_frozen_error(obj))
    end
  end

  # rb_memory_id: an Integer that no other object of now has.
  #: (value) -> value
  def rb_memory_id(obj) = zr_int_from_word(Machine.word(obj))
end
