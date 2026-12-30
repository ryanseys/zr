module Zr::Kern
  # The C API's definitions: modules, classes and methods, as an
  # extension's Init makes them.

  # rb_define_module: the toplevel module `name`, new or the one there.
  #: (ptr) -> value
  def rb_define_module(name)
    Machine.gates_enter
    zr_c_entered()
    mid = zr_capi_name(name)
    zr_capi_define_check(zr_global(G_OBJECT), mid, T_MODULE)
    zr_c_result(zr_module_define(zr_global(G_OBJECT), mid, 0))
  end

  # rb_define_module_id_under's and rb_define_class_id_under's TypeError
  # for a constant `mid` of `outer` that holds another kind of value:
  # "Etc is not a module (Cell)", with `outer` named when it is not
  # Object.
  #: (value, word, word) -> void
  def zr_capi_define_check(outer, mid, type)
    e = zr_const_row_kept(zr_const_holder(outer, true), mid)
    if e == 0
      return
    end
    v = CEntry[e].value
    if v == QUNDEF || (!zr_special_p(v) && zr_type(v) == type)
      return
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    if outer != zr_global(G_OBJECT)
      zr_buf_class(b, outer)
      zr_buf_push(b, Machine.bytes("::"), 2)
    end
    zr_buf_sym(b, mid)
    if type == T_MODULE
      zr_buf_push(b, Machine.bytes(" is not a module ("), 18)
    else
      zr_buf_push(b, Machine.bytes(" is not a class ("), 17)
    end
    zr_buf_class(b, zr_real_class(v))
    zr_buf_byte(b, 41)
    zr_c_result(zr_raise_buf(zr_global(G_TYPE_ERROR), b))
  end

  # rb_define_module_under: the module `name` in `outer`, new or the one
  # there, which may be a private constant: C reads it as
  # rb_const_get_at does, with no check of its visibility.
  #: (value, ptr) -> value
  def rb_define_module_under(outer, name)
    Machine.gates_enter
    zr_c_entered()
    mid = zr_capi_name(name)
    zr_capi_define_check(outer, mid, T_MODULE)
    zr_c_result(zr_module_define(outer, mid, 0))
  end

  # rb_define_class: the toplevel class `name` with the superclass
  # `super_`, new or the one there.
  #: (ptr, value) -> value
  def rb_define_class(name, super_)
    Machine.gates_enter
    zr_c_entered()
    mid = zr_capi_name(name)
    zr_capi_define_check(zr_global(G_OBJECT), mid, T_CLASS)
    zr_c_result(zr_class_define(zr_global(G_OBJECT), mid, super_, 0))
  end

  # rb_define_class_under: the class `name` in `outer`, as
  # rb_define_module_under finds it.
  #: (value, ptr, value) -> value
  def rb_define_class_under(outer, name, super_)
    Machine.gates_enter
    zr_c_entered()
    mid = zr_capi_name(name)
    zr_capi_define_check(outer, mid, T_CLASS)
    zr_c_result(zr_class_define(outer, mid, super_, 0))
  end

  # rb_define_module_id_under and rb_define_class_id_under: the forms
  # that take an ID. The headers make rb_define_module, rb_define_class
  # and their `_under` forms into calls of these two.
  #: (value, word) -> value
  def rb_define_module_id_under(outer, id)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define_check(outer, zr_capi_mid(id), T_MODULE)
    zr_c_result(zr_module_define(outer, zr_capi_mid(id), 0))
  end

  #: (value, word, value) -> value
  def rb_define_class_id_under(outer, id, super_)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define_check(outer, zr_capi_mid(id), T_CLASS)
    zr_c_result(zr_class_define(outer, zr_capi_mid(id), super_, 0))
  end

  # rb_define_method: a public method of `klass` whose body is the C
  # function `fn`, which takes `arity` arguments (rb_define_method's -2
  # to 15).
  #: (value, ptr, ptr, i32) -> void
  def rb_define_method(klass, name, fn, arity)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define(klass, name, fn, Machine.sword(arity), VIS_PUBLIC)
  end

  #: (value, ptr, ptr, i32) -> void
  def rb_define_private_method(klass, name, fn, arity)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define(klass, name, fn, Machine.sword(arity), VIS_PRIVATE)
  end

  #: (value, ptr, ptr, i32) -> void
  def rb_define_protected_method(klass, name, fn, arity)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define(klass, name, fn, Machine.sword(arity), VIS_PROTECTED)
  end

  # rb_define_singleton_method: a method of `obj`'s singleton class.
  #: (value, ptr, ptr, i32) -> void
  def rb_define_singleton_method(obj, name, fn, arity)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define(zr_c_result(zr_singleton_class(obj)), name, fn, Machine.sword(arity), VIS_PUBLIC)
  end

  # rb_define_module_function: a private method of `mod`, and a public
  # one of its singleton class, as `module_function` makes them.
  #: (value, ptr, ptr, i32) -> void
  def rb_define_module_function(mod, name, fn, arity)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_define(mod, name, fn, Machine.sword(arity), VIS_PRIVATE)
    zr_capi_define(zr_c_result(zr_singleton_class(mod)), name, fn, Machine.sword(arity), VIS_PUBLIC)
  end

  # rb_define_global_function: a module function of Kernel.
  #: (ptr, ptr, i32) -> void
  def rb_define_global_function(name, fn, arity)
    Machine.gates_enter
    zr_c_entered()
    mod = zr_global(G_KERNEL)
    zr_capi_define(mod, name, fn, Machine.sword(arity), VIS_PRIVATE)
    zr_capi_define(zr_c_result(zr_singleton_class(mod)), name, fn, Machine.sword(arity), VIS_PUBLIC)
  end

  # rb_define_alias: `new_name` for the method `old_name` of `klass`.
  #: (value, ptr, ptr) -> void
  def rb_define_alias(klass, new_name, old_name)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_alias(klass, zr_capi_name(new_name), zr_capi_name(old_name)))
  end

  # rb_alias: the same, with IDs.
  #: (value, word, word) -> void
  def rb_alias(klass, alias_id, orig_id)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_alias(klass, zr_capi_mid(alias_id), zr_capi_mid(orig_id)))
  end

  # rb_deprecate_constant: `mod.deprecate_constant(name)`.
  #: (value, ptr) -> void
  def rb_deprecate_constant(mod, name)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(mod, Machine.id(:deprecate_constant), zr_sym(zr_capi_name(name)))
  end

  # rb_include_module: includes `mod` in `klass`.
  #: (value, value) -> void
  def rb_include_module(klass, mod)
    Machine.gates_enter
    zr_c_entered()
    zr_include_module(klass, mod)
  end

  # The symbol id of the C string `name`.
  #: (ptr) -> word
  def zr_capi_name(name)
    zr_intern(name, zr_cstr_len(name))
  end

  # A method whose body is the C function `fn`. It is a builtin whose
  # function is zr_cfunc_call; the method's FrameMeta keeps `fn` and the
  # arity, which says how C takes the arguments (method.rb). Its entry's
  # `body` is `fn` too, so two methods of one C function are the same
  # method, as two definitions of one def are.
  #: (value, ptr, ptr, word, word) -> void
  def zr_capi_define(klass, name, fn, arity, vis)
    if arity < 0 - 2 || arity > 15
      zr_capi_arity_error(arity)
    end
    mid = zr_capi_name(name)
    # rb_f_notimplement's entry: a call raises NotImplementedError, and
    # respond_to? and method_defined? answer false.
    if Machine.word(fn) == Machine.word(Machine.addr(:rb_f_notimplement))
      zr_builtin(klass, mid, Machine.addr(:zr_f_notimplement), 0 - 1)
      return
    end
    # rb_method_entry_make: these names are private in a class that is
    # not a singleton class, whatever visibility C asked for.
    if (RBasic[klass].flags & FL_SINGLETON) == 0 && zr_capi_private_name_p(mid)
      vis = VIS_PRIVATE
    end
    meta = zr_meta_new()
    FrameMeta[meta].arity = arity
    FrameMeta[meta].fn = fn
    # The entry's arity is what Method#arity shows: -1 for -2, as ruby
    # gives any count.
    shown = arity == 0 - 2 ? 0 - 1 : arity
    zr_c_result(zr_define_method_as(klass, mid, Machine.addr(:zr_cfunc_call), shown, KIND_BUILTIN, meta, Machine.value(QNIL), vis))
    e = zr_find_method_at(zr_origin(klass), mid)
    if e != 0
      MEntry[e].body = fn
      # An extension's method is the program's, not one of the core's
      # (rb_method_basic_definition_p).
      if zr_program_started_p()
        MEntry[e].core = 0
      end
    end
    zr_capi_define_unsafe(meta)
  end

  #: (word) -> bool
  def zr_capi_private_name_p(mid)
    mid == Machine.id(:initialize) || mid == Machine.id(:initialize_copy) || mid == Machine.id(:initialize_clone) ||
      mid == Machine.id(:initialize_dup) || mid == Machine.id(:respond_to_missing?)
  end

  # rb_define_method's `arity out of range: N for -2..15` (ArgumentError).
  #: (word) -> void
  def zr_capi_arity_error(arity)
    zr_capi_raise_of(zr_global(G_ARGUMENT_ERROR), Machine.bytes("arity out of range: %ld for -2..15\0"), arity, 0)
  end

  # rb_obj_class: the class of `obj`, past singleton classes and module
  # proxies.
  #: (value) -> value
  def rb_obj_class(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_real_class(obj)
  end

  # rb_class2name: the name of `klass` as a C string. A named class keeps
  # its name, so the bytes live as long as the class.
  #: (value) -> ptr
  def rb_class2name(klass)
    Machine.gates_enter
    zr_c_entered()
    RString[zr_class_path(zr_real_class_of_class(klass))].ptr
  end

  # rb_obj_classname: the name of the class of `obj`.
  #: (value) -> ptr
  def rb_obj_classname(obj)
    Machine.gates_enter
    zr_c_entered()
    RString[zr_class_path(zr_real_class(obj))].ptr
  end

  # `klass` past singleton classes and module proxies (rb_class_real).
  #: (value) -> value
  def zr_real_class_of_class(klass)
    while klass != QNIL && (zr_singleton_p(klass) || zr_type(klass) == T_ICLASS)
      klass = RClass[klass].superclass
    end
    klass
  end

  # rb_mod_descendants: `mod.descendants`.
  #: (value) -> value
  def rb_mod_descendants(mod)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(mod, Machine.id(:descendants), 0, Machine.ptr(0)))
  end

  # rb_define_class_id: a new anonymous class under `super_` (Object for
  # 0), which no constant names yet.
  #: (word, value) -> value
  def rb_define_class_id(mid, super_)
    Machine.gates_enter
    zr_c_entered()
    parent = Machine.word(super_) == 0 ? zr_global(G_OBJECT) : super_
    zr_capi_call1(zr_global(G_CLASS), Machine.id(:new), parent)
  end

  # rb_define_module_id: a new anonymous module.
  #: (word) -> value
  def rb_define_module_id(mid)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_global(G_MODULE), Machine.id(:new), 0, Machine.ptr(0)))
  end

  # rb_path2class: the class or module that the path `A::B` names from
  # Object. A part that is missing raises ArgumentError with the path up
  # to it (`undefined class/module A::`), and one that is not a class or a
  # module raises TypeError, as in ruby.
  #: (ptr) -> value
  def rb_path2class(path)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_MODULE), Machine.id(:at_path), zr_capi_str(path, zr_cstr_len(path), ENC_BINARY))
  end

  # rb_path_to_class: the same, of a String.
  #: (value) -> value
  def rb_path_to_class(path)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_global(G_MODULE), Machine.id(:at_path), zr_capi_string_at(zr_capi_one(path)))
  end

  # rb_class_name and rb_class_path: the path of `klass` as a new String,
  # `#<Class:0x...>` for an anonymous one. The first gives a singleton
  # class the path of its real class.
  #: (value) -> value
  def rb_class_name(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_str_copy_m(zr_c_result(zr_class_path(zr_real_class_of_class(klass))))
  end

  #: (value) -> value
  def rb_class_path(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_str_copy_m(zr_c_result(zr_class_path(klass)))
  end

  # rb_prepend_module: prepends `mod` to `klass`, as Module#prepend_features
  # does, without the `prepended` hook.
  #: (value, value) -> void
  def rb_prepend_module(klass, mod)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(mod, Machine.id(:prepend_features), klass)
  end

  # rb_define_attr and rb_attr: a public reader and a public writer of
  # `@name`, as `read` and `write` ask. With `scoped`, the second one gives
  # them the visibility that the Ruby code around the call defines with.
  #: (value, ptr, i32, i32) -> void
  def rb_define_attr(klass, name, read, write)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_attr(klass, zr_capi_id(zr_capi_name(name)), read, write, Machine.value(QNIL))
  end

  #: (value, word, i32, i32, i32) -> void
  def rb_attr(klass, id, read, write, scoped)
    Machine.gates_enter
    zr_c_entered()
    rec = zr_capi_ruby_frame()
    cref = Machine.sword(scoped) != 0 && rec != 0 ? zr_cref_in_context(rec, klass) : Machine.value(QNIL)
    zr_c_result(zr_attr_scope_warning(cref))
    zr_capi_attr(klass, id, read, write, cref)
  end

  # The reader stands before the name of the writer is looked at.
  #: (value, word, i32, i32, value) -> void
  def zr_capi_attr(klass, id, read, write, cref)
    rec = zr_capi_ruby_frame()
    if rec == 0
      rec = Task[zr_task()].top
    end
    defined = zr_ary_new(2)
    zr_c_result(zr_attr_define(klass, zr_capi_mid(id), Machine.sword(read) != 0, 0, rec, cref, false, defined))
    if Machine.sword(write) != 0
      zr_c_result(zr_attr_define(klass, zr_capi_mid(id), false, zr_capi_mid(rb_id_attrset(id)), rec, cref, false, defined))
    end
  end

  # rb_const_defined and rb_const_defined_at: whether `klass` has the
  # constant `mid`, through its ancestors or in itself alone. Like ruby,
  # they give Qtrue (20) as the int for yes, and 0 for no.
  #: (value, word) -> i32
  def rb_const_defined(klass, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_const_defined(klass, mid, true, false)
  end

  #: (value, word) -> i32
  def rb_const_defined_at(klass, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_const_defined(klass, mid, false, false)
  end

  # rb_const_defined_from: the same through the ancestors, but for a
  # constant that a class has from Object alone.
  #: (value, word) -> i32
  def rb_const_defined_from(klass, mid)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_const_defined(klass, mid, true, true)
  end

  #: (value, word, bool, bool) -> i32
  def zr_capi_const_defined(klass, mid, inherit, later)
    zr_c_result(zr_namespace_check(klass))
    Machine.i32(zr_const_defined_in(klass, zr_capi_mid(mid), zr_bool(inherit), zr_bool(later)) ? QTRUE : 0)
  end

  # rb_class_superclass, rb_mod_name and rb_mod_ancestors: `superclass`,
  # `name` and `ancestors`.
  #: (value) -> value
  def rb_class_superclass(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(klass, Machine.id(:superclass), 0, Machine.ptr(0)))
  end

  #: (value) -> value
  def rb_mod_name(mod)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(mod, Machine.id(:name), 0, Machine.ptr(0)))
  end

  #: (value) -> value
  def rb_mod_ancestors(mod)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(mod, Machine.id(:ancestors), 0, Machine.ptr(0)))
  end

  # rb_define_method_id: rb_define_method of the method named by `id`.
  #: (value, word, ptr, i32) -> void
  def rb_define_method_id(klass, id, fn, arity)
    Machine.gates_enter
    zr_c_entered()
    name = zr_capi_id_name(id)
    zr_capi_define(klass, RString[name].ptr, fn, Machine.sword(arity), VIS_PUBLIC)
  end

  # The name of the C ID `id`, as a String that ends with a NUL.
  #: (word) -> value
  def zr_capi_id_name(id)
    zr_c_result(zr_core_send(zr_sym(zr_capi_mid(id)), Machine.id(:name), 0, Machine.ptr(0)))
  end

  # rb_cvar_set: the class variable `id` of `klass`.
  #: (value, word, value) -> void
  def rb_cvar_set(klass, id, v)
    Machine.gates_enter
    zr_c_entered()
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(zr_sym(zr_capi_mid(id))))
    Machine.store64(args, 8, Machine.word(v))
    zr_c_result(zr_core_send(klass, Machine.id(:class_variable_set), 2, args))
  end

  # rb_mod_include_p: Module#include?.
  #: (value, value) -> value
  def rb_mod_include_p(mod, other)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(mod, Machine.id(:include?), other)
  end

  # rb_mod_method_arity: the arity of the instance method `id` of `mod`.
  #: (value, word) -> i32
  def rb_mod_method_arity(mod, id)
    Machine.gates_enter
    zr_c_entered()
    method = zr_capi_call1(mod, Machine.id(:instance_method), zr_sym(zr_capi_mid(id)))
    Machine.i32(zr_fix2long(zr_c_result(zr_core_send(method, Machine.id(:arity), 0, Machine.ptr(0)))))
  end

  # rb_module_new and rb_class_new: an anonymous Module, and an anonymous
  # Class of the superclass `super_`; rb_class_new runs no `inherited`.
  #: () -> value
  def rb_module_new
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_global(G_MODULE), Machine.id(:new), 0, Machine.ptr(0)))
  end

  #: (value) -> value
  def rb_class_new(super_)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_check_inheritable(super_))
    zr_class_new(super_)
  end

  # rb_undef: the `undef` of the method `id` in `klass`, which raises
  # NameError for a name that it does not have.
  #: (value, word) -> void
  def rb_undef(klass, id)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_undef(klass, zr_capi_mid(id)))
  end

  # rb_remove_method and rb_remove_method_id: Module#remove_method.
  #: (value, ptr) -> void
  def rb_remove_method(klass, name)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(klass, Machine.id(:remove_method), zr_sym(zr_capi_name(name)))
  end

  #: (value, word) -> void
  def rb_remove_method_id(klass, id)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call_id(klass, Machine.id(:remove_method), id)
  end

  # rb_mod_remove_const: Module#remove_const.
  #: (value, value) -> value
  def rb_mod_remove_const(mod, name)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(mod, Machine.id(:remove_const), name)
  end

  # rb_mod_module_eval: Module#module_eval of the `argc` arguments at
  # `argv`, with the C method's block.
  #: (i32, ptr, value) -> value
  def rb_mod_module_eval(argc, argv, mod)
    Machine.gates_enter
    zr_c_entered()
    # Eval support's module_eval, which takes a String, replaces the core's.
    zr_c_result(zr_send_blk(mod, Machine.id(:module_eval), Machine.sword(argc), argv, zr_capi_block()))
  end

  # rb_class_instance_methods: Module#instance_methods.
  #: (i32, ptr, value) -> value
  def rb_class_instance_methods(argc, argv, mod)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(mod, Machine.id(:instance_methods), Machine.sword(argc), argv))
  end

  # rb_cv_get, rb_cv_set and rb_define_class_variable: the class variable of
  # the C name `name` (`"@@count"`).
  #: (value, ptr) -> value
  def rb_cv_get(klass, name) = zr_capi_call1(klass, Machine.id(:class_variable_get), zr_capi_cvar_name(klass, name))

  #: (value, ptr, value) -> void
  def rb_cv_set(klass, name, v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call2(klass, Machine.id(:class_variable_set), zr_capi_cvar_name(klass, name), v)
  end

  #: (value, ptr, value) -> void
  def rb_define_class_variable(klass, name, v)
    rb_cv_set(klass, name, v)
  end

  # The Symbol of the C string `name`, or a NameError when it is no name of
  # a class variable.
  #: (value, ptr) -> value
  def zr_capi_cvar_name(klass, name)
    mid = zr_capi_name(name)
    if zr_capi_id_kind(mid) != ID_CLASS
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("wrong class variable name "), 26)
      zr_buf_sym(b, mid)
      zr_c_result(zr_raise_name(b, klass, zr_str_new_at(name, zr_cstr_len(name), ENC_BINARY)))
    end
    zr_sym(mid)
  end

  # rb_set_class_path and rb_set_class_path_string: from now on `klass` has
  # the name `under::name`, or `name` when `under` is Object. No constant
  # gets it.
  #: (value, value, ptr) -> void
  def rb_set_class_path(klass, under, name) = zr_capi_name_class(klass, under, zr_intern(name, zr_cstr_len(name)))

  #: (value, value, value) -> void
  def rb_set_class_path_string(klass, under, name) = zr_capi_name_class(klass, under, zr_sym2id(zr_c_result(zr_str_to_sym(name))))

  #: (value, value, word) -> void
  def zr_capi_name_class(klass, under, id)
    RClass[klass].name = zr_class_name_under(under, id)
    if zr_class_named_for_good(under)
      RBasic[klass].flags = RBasic[klass].flags & (0 - (FL_TEMP_NAME + 1))
    else
      RBasic[klass].flags = RBasic[klass].flags | FL_TEMP_NAME
    end
  end

  # rb_method_basic_definition_p: whether the method `id` of `klass` is
  # the core library's own, not one that the program defined, as 1 or 0.
  #: (value, word) -> i32
  def rb_method_basic_definition_p(klass, id)
    Machine.gates_enter
    zr_c_entered()
    e = zr_find_method(klass, zr_capi_mid(id))
    e != 0 && MEntry[e].core != 0 ? Machine.i32(1) : Machine.i32(0)
  end

  # C functions that are a method of Module, of Class or of any object.
  #: (value) -> value
  def rb_class_subclasses(klass) = zr_capi_call0(klass, Machine.id(:subclasses))

  #: (value) -> value
  def rb_mod_included_modules(mod) = zr_capi_call0(mod, Machine.id(:included_modules))

  #: (value) -> value
  def rb_class_path_cached(mod) = zr_capi_call0(mod, Machine.id(:name))

  #: (value, value) -> value
  def rb_mod_const_missing(mod, name) = zr_capi_call1(mod, Machine.id(:const_missing), name)

  #: (value, value) -> value
  def rb_mod_remove_cvar(mod, name) = zr_capi_call1(mod, Machine.id(:remove_class_variable), name)

  #: (value, value) -> value
  def rb_obj_remove_instance_variable(obj, name)
    Machine.gates_enter
    zr_c_entered()
    none = Machine.value(QNIL)
    zr_c_result(zr_obj_remove_instance_variable(obj, 1, zr_capi_one(name), none, none))
  end

  #: (value, word) -> value
  def rb_const_remove(mod, id) = zr_c_result(zr_const_take(mod, zr_capi_mid(id)))

  #: (value, word) -> value
  def rb_autoload_p(mod, id) = zr_autoload_inherited(mod, zr_capi_mid(id))

  #: (value, word) -> value
  def rb_cvar_defined(klass, id) = zr_bool(zr_cvar_owner(klass, zr_capi_mid(id)) != QNIL)

  #: (i32, ptr, value) -> value
  def rb_mod_constants(argc, argv, mod) = zr_capi_calln(mod, Machine.id(:constants), argc, argv)

  #: (i32, ptr, value) -> value
  def rb_mod_class_variables(argc, argv, mod) = zr_capi_calln(mod, Machine.id(:class_variables), argc, argv)

  #: (i32, ptr, value) -> value
  def rb_class_public_instance_methods(argc, argv, mod) = zr_capi_calln(mod, Machine.id(:public_instance_methods), argc, argv)

  #: (i32, ptr, value) -> value
  def rb_class_protected_instance_methods(argc, argv, mod) = zr_capi_calln(mod, Machine.id(:protected_instance_methods), argc, argv)

  #: (i32, ptr, value) -> value
  def rb_class_private_instance_methods(argc, argv, mod) = zr_capi_calln(mod, Machine.id(:private_instance_methods), argc, argv)

  #: (i32, ptr, value) -> value
  def rb_obj_singleton_methods(argc, argv, obj) = zr_capi_calln(obj, Machine.id(:singleton_methods), argc, argv)

  #: (i32, ptr, value) -> value
  def rb_mod_module_exec(argc, argv, mod) = zr_capi_call_blk(mod, Machine.id(:module_exec), argc, argv)

  # rb_class_real: `klass` past singleton classes; 0 gives 0.
  #: (value) -> value
  def rb_class_real(klass) = Machine.word(klass) == 0 ? klass : zr_real_class_of_class(klass)

  # rb_class_get_superclass, which RCLASS_SUPER calls: the superclass, or 0
  # for BasicObject and for a module. CRuby can give the hidden class of an
  # included module here, which C has no use for.
  #: (value) -> value
  def rb_class_get_superclass(klass)
    Machine.gates_enter
    zr_c_entered()
    above = zr_type(klass) == T_CLASS ? zr_capi_call0(klass, Machine.id(:superclass)) : Machine.value(QNIL)
    above == QNIL ? Machine.value(0) : above
  end

  # rb_check_inheritable: a TypeError unless `klass` can have subclasses.
  #: (value) -> void
  def rb_check_inheritable(klass)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_check_inheritable(klass))
  end

  # rb_autoload_load: runs the file of the constant `id` of `mod` when an
  # autoload waits for it, and tells whether that defined it.
  #: (value, word) -> value
  def rb_autoload_load(mod, id)
    Machine.gates_enter
    zr_c_entered()
    name = zr_capi_mid(id)
    if zr_autoload_pending(mod, name) < 0
      return Machine.value(QFALSE)
    end
    gone = Machine.slot(16)
    Machine.store64(gone, 0, 0)
    zr_c_result(zr_const_loaded(zr_const_row(mod, name), gone))
    zr_bool(Machine.load64(gone, 0) == 0)
  end

  # rb_clear_constant_cache_for_id: each constant is looked up again.
  #: (word) -> void
  def rb_clear_constant_cache_for_id(id) = zr_consts_changed()
end
