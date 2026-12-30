module Zr::Kern
  # Methods whose bodies are C functions, and the C API's calls of Ruby.

  # The builtin of every method that C defines (`zr_capi_define`): it
  # calls the C function that the method's FrameMeta keeps, with the
  # arguments in the form that its arity gives, as CRuby's call of a C
  # method does:
  # - 0 to 15: `fn(self, a1, ..., an)`; the dispatch checked the count;
  # - -1: `fn(argc, argv, self)`;
  # - -2: `fn(self, args)`, with the arguments in an Array.
  # Keywords go to C as a last Hash. The caller's dispatch made this
  # call's frame, so `Task.top` is it: rb_yield and rb_block_given_p read
  # its block.
  #: (value, word, ptr, value, value) -> value
  def zr_cfunc_call(recv, argc, argv, cref, blk)
    t = zr_task()
    rec = Task[t].top
    meta = Frame[rec].meta
    if zr_capi_ractor_check(meta) == QUNDEF
      return Machine.value(QUNDEF)
    end
    keywords = Task[t].c_keywords
    Task[t].c_keywords = 0
    if Task[t].kw != 0
      argc = zr_capi_take_keywords(argc, argv)
    end
    arity = FrameMeta[meta].arity
    # Self and up to fifteen arguments, at least the eight words that
    # zr_call_c reads.
    args = Machine.slot(128)
    n = 0
    if arity == 0 - 1
      Machine.store64(args, 0, argc)
      Machine.store64(args, 8, Machine.word(argv))
      Machine.store64(args, 16, Machine.word(recv))
      n = 3
    elsif arity == 0 - 2
      list = zr_ary_new(argc)
      i = 0
      while i < argc
        zr_ary_push(list, Machine.value(Machine.load64(argv + (i * 8), 0)))
        i += 1
      end
      Machine.store64(args, 0, Machine.word(recv))
      Machine.store64(args, 8, Machine.word(list))
      n = 2
    else
      Machine.store64(args, 0, Machine.word(recv))
      i = 0
      while i < arity
        Machine.store64(args + ((i + 1) * 8), 0, Machine.load64(argv + (i * 8), 0))
        i += 1
      end
      n = arity + 1
    end
    r = Machine.value(zr_call_c(FrameMeta[meta].fn, args, n))
    Task[zr_task()].c_keywords = keywords
    zr_capi_trace_returned(rec, recv, r)
  end

  # Gives a C function the keywords of its call or yield: the last argument
  # is a Hash of them, and rb_keyword_given_p says so. Returns the argument
  # count. The caller sets `Task.c_keywords` back when C returns.
  #: (word, ptr) -> word
  def zr_capi_take_keywords(argc, argv)
    t = zr_task()
    kw = zr_kw_own(Task[t].kw)
    Task[t].kw = 0
    argc = zr_kw_undeclared(kw, argc, argv, 0)
    # The table of an empty `**{}` that a block gets holds no keywords.
    Task[t].c_keywords = kw == 1 ? 1 : zr_kw_hashed(Machine.ptr(kw))
    argc
  end

  # The arguments of a call from C whose last one is its keywords, as
  # `kw_splat` (RB_PASS_KEYWORDS) says: an Array of them with a Hash of the
  # call's own last. C's last argument is a Hash, nil for no keywords, or an
  # object with a `to_hash`. Returns nil when the call has no keywords: the
  # `argc` arguments at `argv` are its own then.
  #: (word, ptr, i32) -> value
  def zr_capi_kw_list(argc, argv, kw_splat)
    if Machine.sword(kw_splat) == 0 || argc == 0
      return Machine.value(QNIL)
    end
    last = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
    if last != QNIL && !zr_cell_p(last, T_HASH)
      last = rb_convert_type(last, Machine.i32(T_HASH), Machine.bytes("Hash\0"), Machine.bytes("to_hash\0"))
    end
    list = zr_ary_of(argc - 1, argv)
    zr_ary_push(list, last == QNIL ? zr_hash_new() : zr_kw_copy(last))
    list
  end

  # The count and the address of the arguments that zr_capi_kw_list gave,
  # or of C's own. The send comes right after zr_capi_kw_argc.
  #: (value, word) -> word
  def zr_capi_kw_argc(list, argc)
    list == QNIL ? argc : zr_kw_argc(RArray[list].len, RArray[list].ptr)
  end

  #: (value, ptr) -> ptr
  def zr_capi_kw_argv(list, argv)
    list == QNIL ? argv : RArray[list].ptr
  end

  # rb_need_block's LocalJumpError, which CRuby's yield from C raises with
  # no block: `no block given`, without the `(yield)` of a Ruby yield.
  #: () -> void
  def zr_capi_need_block
    if zr_capi_block() == QNIL
      zr_c_result(zr_local_jump_error(Machine.bytes("no block given"), 14, Machine.id(:noreason), Machine.value(QNIL)))
    end
  end

  # The block of the C method that runs: its frame's.
  #: () -> value
  def zr_capi_block
    Frame[Task[zr_task()].top].blk
  end

  # rb_funcallv: calls the method `mid` of `recv`, private ones too, with
  # the `argc` arguments at `argv`.
  #: (value, word, i32, ptr) -> value
  def rb_funcallv(recv, mid, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_send(recv, zr_capi_mid(mid), Machine.sword(argc), argv))
  end

  # rb_check_funcall: `recv.mid(*argv)` when `recv` responds to `mid`
  # (as a conversion asks, respond_to? and respond_to_missing? included),
  # else Qundef, with no call. In the _kw form of this and of the calls
  # below, the last argument is the keywords when `kw_splat` is not 0.
  #: (value, word, i32, ptr) -> value
  def rb_check_funcall(recv, mid, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_check_send(recv, zr_capi_mid(mid), argc, argv, Machine.i32(0))
  end

  #: (value, word, i32, ptr, i32) -> value
  def rb_check_funcall_kw(recv, mid, argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_check_send(recv, zr_capi_mid(mid), argc, argv, kw_splat)
  end

  #: (value, word, i32, ptr, i32) -> value
  def zr_capi_check_send(recv, mid, argc, argv, kw_splat)
    if zr_c_result(zr_check_funcall(recv, mid)) != QTRUE
      return Machine.value(QUNDEF)
    end
    zr_c_result(zr_capi_send_maybe_kw(recv, mid, Machine.sword(argc), argv, kw_splat))
  end

  # rb_funcallv_public, rb_funcall_with_block and rb_funcall_passing_block:
  # a public method only, as a call with an explicit receiver. The second
  # one's block is the Proc `procval` (nil: none), and the third one's is
  # the C method's own.
  #: (value, word, i32, ptr) -> value
  def rb_funcallv_public(recv, mid, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_public_call(recv, mid, argc, argv, Machine.i32(0), Machine.value(QNIL))
  end

  #: (value, word, i32, ptr, i32) -> value
  def rb_funcallv_public_kw(recv, mid, argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_public_call(recv, mid, argc, argv, kw_splat, Machine.value(QNIL))
  end

  #: (value, word, i32, ptr, value) -> value
  def rb_funcall_with_block(recv, mid, argc, argv, procval)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_public_call(recv, mid, argc, argv, Machine.i32(0), procval)
  end

  #: (value, word, i32, ptr, value, i32) -> value
  def rb_funcall_with_block_kw(recv, mid, argc, argv, procval, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_public_call(recv, mid, argc, argv, kw_splat, procval)
  end

  #: (value, word, i32, ptr) -> value
  def rb_funcall_passing_block(recv, mid, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_public_call(recv, mid, argc, argv, Machine.i32(0), zr_capi_block())
  end

  #: (value, word, i32, ptr, i32) -> value
  def rb_funcall_passing_block_kw(recv, mid, argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_public_call(recv, mid, argc, argv, kw_splat, zr_capi_block())
  end

  #: (value, word, i32, ptr, i32, value) -> value
  def zr_capi_public_call(recv, id, argc, argv, kw_splat, blk)
    list = zr_capi_kw_list(Machine.sword(argc), argv, kw_splat)
    n = zr_capi_kw_argc(list, Machine.sword(argc))
    zr_c_result(zr_dispatch(0, recv, zr_capi_mid(id), n, zr_capi_kw_argv(list, argv), 2, blk))
  end

  # rb_block_given_p: whether the C method got a block.
  #: () -> i32
  def rb_block_given_p
    Machine.gates_enter
    zr_c_entered()
    zr_capi_block() == QNIL ? Machine.i32(0) : Machine.i32(1)
  end

  # rb_yield: calls the C method's block with one argument, or with none
  # when `v` is undef (CRuby's rb_yield(Qundef)).
  #: (value) -> value
  def rb_yield(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_need_block()
    if v == QUNDEF
      return zr_c_result(zr_yield(zr_capi_block(), 0, Machine.slot(8)))
    end
    zr_c_result(zr_yield1(zr_capi_block(), v))
  end

  # rb_yield_values2 and rb_yield_values_kw: call the block with the `argc`
  # values at `argv`.
  #: (i32, ptr) -> value
  def rb_yield_values2(argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_yield(Machine.sword(argc), argv, Machine.i32(0))
  end

  #: (i32, ptr, i32) -> value
  def rb_yield_values_kw(argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_yield(Machine.sword(argc), argv, kw_splat)
  end

  #: (word, ptr, i32) -> value
  def zr_capi_yield(argc, argv, kw_splat)
    zr_capi_need_block()
    list = zr_capi_kw_list(argc, argv, kw_splat)
    zr_c_result(zr_yield(zr_capi_block(), zr_capi_kw_argc_yield(list, argc), zr_capi_kw_argv(list, argv)))
  end

  # zr_capi_kw_argc for a block, which can tell an empty Hash of keywords
  # from none.
  #: (value, word) -> word
  def zr_capi_kw_argc_yield(list, argc)
    list == QNIL ? argc : zr_kw_argc_yield(RArray[list].len, RArray[list].ptr)
  end

  # rb_yield_splat and rb_yield_splat_kw: the same with the elements of the
  # Array `values`.
  #: (value) -> value
  def rb_yield_splat(values)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_yield_splat(values, Machine.i32(0))
  end

  #: (value, i32) -> value
  def rb_yield_splat_kw(values, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_yield_splat(values, kw_splat)
  end

  #: (value, i32) -> value
  def zr_capi_yield_splat(values, kw_splat)
    ary = zr_capi_check_convert(values, T_ARRAY, Machine.bytes("Array"), 5, Machine.id(:to_ary))
    if ary == QNIL
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("not an array"), 12)
    end
    zr_capi_yield(RArray[ary].len, RArray[ary].ptr, kw_splat)
  end

  # rb_yield_block: a C block function (rb_block_call) that hands its yield
  # on to the block of the C method that made it.
  #: (value, value, i32, ptr, value) -> value
  def rb_yield_block(yielded, data, argc, argv, blockarg)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_need_block()
    blk = zr_capi_block()
    list = zr_capi_kw_list(Machine.sword(argc), argv, Machine.i32(Task[zr_task()].c_keywords))
    n = zr_capi_kw_argc_yield(list, Machine.sword(argc))
    zr_c_result(Block.call(RProc[blk].fn, blk, n, zr_capi_kw_argv(list, argv), blockarg))
  end

  # rb_funcall: calls `mid` of `recv` with the `n` Values that follow.
  #: (value, word, i32) -> value
  def rb_funcall(recv, mid, n)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    count = Machine.sword(n)
    room = Machine.slot(CAPI_ARGS * 8)
    args = zr_capi_va_values(list, count, room)
    zr_c_result(zr_send(recv, zr_capi_mid(mid), count, zr_capi_args_at(args, room)))
  end

  # rb_yield_values: calls the block with the `n` Values that follow.
  #: (i32) -> value
  def rb_yield_values(n)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    count = Machine.sword(n)
    room = Machine.slot(CAPI_ARGS * 8)
    args = zr_capi_va_values(list, count, room)
    zr_capi_yield(count, zr_capi_args_at(args, room), Machine.i32(0))
  end

  # The variadic Values of a call fit in a slot of this many words; more
  # go to an Array.
  CAPI_ARGS = 16

  # Reads `n` Values from `list` into `room` when they fit, and returns
  # nil; else into a new Array, which it returns.
  #: (ptr, word, ptr) -> value
  def zr_capi_va_values(list, n, room)
    if n <= CAPI_ARGS
      i = 0
      while i < n
        Machine.store64(room + (i * 8), 0, zr_va_next_word(list))
        i += 1
      end
      return Machine.value(QNIL)
    end
    ary = zr_ary_new(n)
    i = 0
    while i < n
      zr_ary_push(ary, Machine.value(zr_va_next_word(list)))
      i += 1
    end
    ary
  end

  # Where zr_capi_va_values put the Values.
  #: (value, ptr) -> ptr
  def zr_capi_args_at(ary, room)
    ary == QNIL ? room : RArray[ary].ptr
  end

  # rb_keyword_given_p: whether the C method that runs got keywords.
  #: () -> i32
  def rb_keyword_given_p
    Machine.gates_enter
    zr_c_entered()
    Machine.i32(Task[zr_task()].c_keywords)
  end

  # rb_block_proc and rb_block_lambda: the C method's block as a Proc, and
  # as a lambda unless it was a Proc before.
  #: () -> value
  def rb_block_proc
    Machine.gates_enter
    zr_c_entered()
    zr_block_proc(zr_capi_passed_block())
  end

  #: () -> value
  def rb_block_lambda
    Machine.gates_enter
    zr_c_entered()
    blk = zr_capi_passed_block()
    (RBasic[blk].flags & FL_STACK) == 0 ? blk : zr_proc_lambda(blk)
  end

  # The block of a C function that makes a Proc of it.
  #: () -> value
  def zr_capi_passed_block
    blk = zr_capi_block()
    if blk == QNIL
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("tried to create Proc object without a block"), 43)
    end
    blk
  end

  # rb_need_block: raises LocalJumpError unless the C method got a block.
  #: () -> void
  def rb_need_block
    Machine.gates_enter
    zr_c_entered()
    zr_capi_need_block()
  end

  # rb_error_arity: `wrong number of arguments (given argc, expected
  # min..max)`, with max -1 for no limit.
  #: (i32, i32, i32) -> void
  def rb_error_arity(argc, min, max)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_wrong_arity_kw(Machine.sword(argc), Machine.sword(min), Machine.sword(max), Machine.ptr(0), 0))
  end

  # rb_scan_args's keyword flags (RB_SCAN_ARGS_*).
  SCAN_ARGS_PASS_CALLED_KEYWORDS = 0
  SCAN_ARGS_KEYWORDS = 1
  SCAN_ARGS_LAST_HASH_KEYWORDS = 3

  # rb_scan_args: sorts `argc` arguments at `argv` into the VALUE
  # variables whose addresses follow `fmt`, as the format asks: leading,
  # optional, rest, trailing, keywords, block. Returns `argc`.
  #: (i32, ptr, ptr) -> i32
  def rb_scan_args(argc, argv, fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    Machine.i32(zr_capi_scan_args(SCAN_ARGS_PASS_CALLED_KEYWORDS, Machine.sword(argc), argv, fmt, list))
  end

  # rb_scan_args_kw: the same, with the keywords as `kw_flag` says.
  #: (i32, i32, ptr, ptr) -> i32
  def rb_scan_args_kw(kw_flag, argc, argv, fmt)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.va_list(VA_LIST_KIND)
    Machine.i32(zr_capi_scan_args(Machine.sword(kw_flag), Machine.sword(argc), argv, fmt, list))
  end

  # rb_scan_args_parse and rb_scan_args_assign. The format is up to two
  # digits (leading and optional), `*`, a digit (trailing), `:` and `&`.
  #: (word, word, ptr, ptr, ptr) -> word
  def zr_capi_scan_args(kw_flag, argc, argv, fmt, list)
    at = 0
    lead = 0
    opt = 0
    trail = 0
    if zr_capi_digit_p(fmt, at)
      lead = zr_capi_fmt_byte(fmt, at) - 48
      at += 1
      if zr_capi_digit_p(fmt, at)
        opt = zr_capi_fmt_byte(fmt, at) - 48
        at += 1
      end
    end
    rest = zr_capi_fmt_byte(fmt, at) == 42
    if rest
      at += 1
    end
    if zr_capi_digit_p(fmt, at)
      trail = zr_capi_fmt_byte(fmt, at) - 48
      at += 1
    end
    keywords = zr_capi_fmt_byte(fmt, at) == 58
    if keywords
      at += 1
    end
    block = zr_capi_fmt_byte(fmt, at) == 38
    if block
      at += 1
    end
    if zr_capi_fmt_byte(fmt, at) != 0
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("bad scan arg format: "), 21)
      zr_buf_push(b, fmt, zr_cstr_len(fmt))
      zr_c_result(zr_raise_buf(zr_global(G_FATAL), b))
    end
    # The option hash comes off the end first.
    hash = Machine.value(QNIL)
    if keywords && argc > 0
      last = Machine.value(Machine.load64(argv + ((argc - 1) * 8), 0))
      if zr_capi_keywords_p(kw_flag, last)
        hash = zr_c_result(zr_hash_dup_m(last))
        argc -= 1
      end
    end
    mandatory = lead + trail
    if argc < mandatory
      zr_capi_scan_arity(argc, mandatory, opt, rest)
    end
    argi = 0
    i = 0
    while i < lead
      zr_capi_scan_set(list, Machine.value(Machine.load64(argv + (argi * 8), 0)))
      argi += 1
      i += 1
    end
    i = 0
    while i < opt
      if argi < argc - trail
        zr_capi_scan_set(list, Machine.value(Machine.load64(argv + (argi * 8), 0)))
        argi += 1
      else
        zr_capi_scan_set(list, Machine.value(QNIL))
      end
      i += 1
    end
    if rest
      n = argc - argi - trail
      ary = zr_ary_new(n > 0 ? n : 0)
      while argi < argc - trail
        zr_ary_push(ary, Machine.value(Machine.load64(argv + (argi * 8), 0)))
        argi += 1
      end
      zr_capi_scan_set(list, ary)
    end
    i = 0
    while i < trail
      zr_capi_scan_set(list, Machine.value(Machine.load64(argv + (argi * 8), 0)))
      argi += 1
      i += 1
    end
    if keywords
      zr_capi_scan_set(list, hash)
    end
    if block
      zr_capi_scan_set(list, zr_block_proc(zr_capi_block()))
    end
    if argi != argc
      zr_capi_scan_arity(argc, mandatory, opt, rest)
    end
    argc
  end

  # Whether the last argument is the keywords, as `kw_flag` decides.
  #: (word, value) -> bool
  def zr_capi_keywords_p(kw_flag, last)
    if kw_flag == SCAN_ARGS_PASS_CALLED_KEYWORDS
      return Task[zr_task()].c_keywords != 0
    end
    if kw_flag == SCAN_ARGS_KEYWORDS
      return true
    end
    kw_flag == SCAN_ARGS_LAST_HASH_KEYWORDS && zr_type(last) == T_HASH
  end

  # Stores `v` in the VALUE variable whose address is next, unless it is
  # NULL.
  #: (ptr, value) -> void
  def zr_capi_scan_set(list, v)
    at = Machine.ptr(zr_va_next_word(list))
    if at != 0
      Machine.store64(at, 0, Machine.word(v))
    end
  end

  # rb_scan_args_result's ArgumentError.
  #: (word, word, word, bool) -> void
  def zr_capi_scan_arity(argc, mandatory, opt, rest)
    zr_c_result(zr_wrong_arity_kw(argc, mandatory, rest ? 0 - 1 : mandatory + opt, Machine.ptr(0), 0))
  end

  #: (ptr, word) -> word
  def zr_capi_fmt_byte(fmt, at)
    Machine.word(Machine.u8(Machine.load8(fmt + at, 0)))
  end

  #: (ptr, word) -> bool
  def zr_capi_digit_p(fmt, at)
    c = zr_capi_fmt_byte(fmt, at)
    c >= 48 && c <= 57
  end

  # A call of the core's own method (zr_core_send) whose last argument is
  # the keywords Hash, as `recv.mid(*a, **h)`.
  #: (value, word, word, ptr) -> value
  def zr_capi_send_kw(recv, mid, argc, argv)
    zr_core_send(recv, mid, zr_kw_argc(argc, argv), argv)
  end

  # rb_call_super: calls the next method of the C method that runs, with
  # `argc` arguments at `argv`, and its keywords when it got them.
  #: (i32, ptr) -> value
  def rb_call_super(argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_super(argc, argv, Machine.i32(Task[zr_task()].c_keywords))
  end

  #: (i32, ptr, i32) -> value
  def rb_call_super_kw(argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_super(argc, argv, kw_splat)
  end

  #: (i32, ptr, i32) -> value
  def zr_capi_super(argc, argv, kw_splat)
    list = zr_capi_kw_list(Machine.sword(argc), argv, kw_splat)
    n = zr_capi_kw_argc(list, Machine.sword(argc))
    zr_c_result(zr_super(Machine.ptr(0), Task[zr_task()].top, n, zr_capi_kw_argv(list, argv), Machine.value(QNIL)))
  end

  # rb_extract_keywords: takes the pairs whose key is a Symbol out of the
  # Hash at `at` into a new Hash. Another new one at `at` has the rest. A
  # Hash that would be empty is 0, but for an empty one at `at`, which this
  # returns.
  #: (ptr) -> value
  def rb_extract_keywords(at)
    Machine.gates_enter
    zr_c_entered()
    hash = Machine.value(Machine.load64(at, 0))
    keywords = Machine.value(0)
    rest = Machine.value(0)
    if RHash[hash].live == 0
      keywords = hash
    end
    i = 0
    while i < RHash[hash].len
      e = zr_hash_at(hash, i)
      if zr_hash_live_p(e)
        key = HEntry[e].key
        value = HEntry[e].value
        if zr_symbol_p(key)
          keywords = zr_capi_pair_added(keywords, key, value)
        else
          rest = zr_capi_pair_added(rest, key, value)
        end
      end
      i += 1
    end
    if rest != 0
      RBasic[rest].klass = zr_real_class(hash)
    end
    Machine.store64(at, 0, Machine.word(rest))
    keywords
  end

  # `hash`, or a new Hash for 0, with the pair.
  #: (value, value, value) -> value
  def zr_capi_pair_added(hash, key, value)
    if hash == 0
      hash = zr_hash_new()
    end
    zr_c_result(zr_hash_store(hash, key, value))
    hash
  end

  # rb_opts_exception_p: the `exception:` keyword of `opts` (nil for
  # none), true or false, else `default_value`; any other value, or any
  # other keyword, raises ArgumentError as rb_bool_expected and
  # rb_get_kwargs do.
  #: (value, i32) -> i32
  def rb_opts_exception_p(opts, default_value)
    Machine.gates_enter
    zr_c_entered()
    if opts == QNIL
      return default_value
    end
    table = Machine.slot(8)
    Machine.store64(table, 0, zr_capi_id(Machine.id(:exception)))
    value = Machine.slot(8)
    if Machine.sword(rb_get_kwargs(opts, table, Machine.i32(0), Machine.i32(1), value)) == 0
      return default_value
    end
    v = Machine.value(Machine.load64(value, 0))
    if v == QTRUE || v == QFALSE
      return Machine.i32(v == QTRUE ? 1 : 0)
    end
    args = Machine.roots(1)
    Machine.store64(args, 0, Machine.word(v))
    zr_capi_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("expected true or false as exception: %+li\v\0"), args)
    default_value
  end

  # rb_get_kwargs: takes the `required` and `optional` keywords that the
  # IDs at `table` name out of `hash` into `values` (undef for a missing
  # optional one). It takes them out of a frozen Hash too, as ruby does.
  # A negative `optional` (-1 - n) allows other keys. Raises CRuby's
  # `missing keyword` and `unknown keyword` errors. Returns the count of
  # keywords found.
  #: (value, ptr, i32, i32, ptr) -> i32
  def rb_get_kwargs(hash, table, required, optional, values)
    Machine.gates_enter
    zr_c_entered()
    req = Machine.sword(required)
    opt = Machine.sword(optional)
    rest = opt < 0
    if rest
      opt = 0 - 1 - opt
    end
    n = req + opt
    ids = Machine.slot((CAPI_ARGS + 1) * 8)
    if n > CAPI_ARGS
      zr_c_raise(zr_global(G_ARGUMENT_ERROR), Machine.bytes("too many keywords for rb_get_kwargs"), 35)
    end
    i = 0
    while i < n
      Machine.store64(ids + (i * 8), 0, zr_capi_mid(Machine.load64(table + (i * 8), 0)))
      i += 1
    end
    if hash == QNIL && req > 0
      zr_c_result(zr_kw_missing(Machine.value(QNIL), ids, req))
    end
    if hash != QNIL
      zr_c_result(zr_kw_missing(hash, ids, req))
    end
    found = req
    i = 0
    while i < n
      key = zr_sym(Machine.load64(ids + (i * 8), 0))
      v = hash == QNIL ? Machine.value(QUNDEF) : zr_capi_hash_lookup(hash, key, Machine.value(QUNDEF))
      if v != QUNDEF && i >= req
        found += 1
      end
      if values != 0
        if v != QUNDEF
          zr_c_result(zr_hash_take_m(hash, key))
        end
        Machine.store64(values + (i * 8), 0, Machine.word(v))
      end
      i += 1
    end
    if !rest && hash != QNIL && RHash[hash].live > (values != 0 ? 0 : found)
      zr_c_result(zr_kw_unknown(hash, ids, n))
    end
    Machine.i32(found)
  end

  # rb_funcallv_kw: rb_funcallv with keywords.
  #: (value, word, i32, ptr, i32) -> value
  def rb_funcallv_kw(recv, mid, argc, argv, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_capi_send_maybe_kw(recv, zr_capi_mid(mid), Machine.sword(argc), argv, kw_splat))
  end

  # A send with the keywords Hash last when `kw_splat` (RB_PASS_KEYWORDS)
  # says so.
  #: (value, word, word, ptr, i32) -> value
  def zr_capi_send_maybe_kw(recv, mid, argc, argv, kw_splat)
    zr_capi_send_blk(recv, mid, argc, argv, kw_splat, Machine.value(QNIL))
  end

  # The same, with the block `blk`.
  #: (value, word, word, ptr, i32, value) -> value
  def zr_capi_send_blk(recv, mid, argc, argv, kw_splat, blk)
    list = zr_capi_kw_list(argc, argv, kw_splat)
    zr_send_blk(recv, mid, zr_capi_kw_argc(list, argc), zr_capi_kw_argv(list, argv), blk)
  end

  # rb_undef_method: `klass` has no method `name`. Unlike `undef_method`,
  # a name that no ancestor has is no error, and no hook runs: ruby adds
  # the undef entry as it is (rb_add_method).
  #: (value, ptr) -> void
  def rb_undef_method(klass, name)
    Machine.gates_enter
    zr_c_entered()
    if zr_modify_frozen_p(klass)
      zr_c_result(zr_frozen_error(klass))
    end
    # rb_add_method, not rb_undef: C's undef of initialize does not warn.
    quiet = Machine.static(:c_undef, 8)
    Machine.store64(quiet, 0, 1)
    r = zr_method_add(klass, zr_intern(name, zr_cstr_len(name)), 0, 0, KIND_UNDEF, 0, Machine.value(QNIL))
    Machine.store64(quiet, 0, 0)
    zr_c_result(r)
  end

  # rb_f_notimplement: the body of a method that this platform cannot
  # give: it raises CRuby's NotImplementedError, with the method's name.
  #: (i32, ptr, value, value) -> value
  def rb_f_notimplement(argc, argv, recv, marker)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_notimplement()
    Machine.value(QNIL)
  end

  #: () -> void
  def zr_capi_notimplement
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_str(b, zr_capi_id_name(zr_capi_id(FrameMeta[Frame[Task[zr_task()].top].meta].name)))
    zr_buf_push(b, Machine.bytes("() function is unimplemented on this machine"), 44)
    zr_c_result(zr_raise_buf(zr_core_class(Machine.id(:NotImplementedError)), b))
  end

  # rb_notimplement: NotImplementedError for the C method that runs, as
  # rb_f_notimplement raises it.
  #: () -> void
  def rb_notimplement
    Machine.gates_enter
    zr_c_entered()
    zr_capi_notimplement()
  end

  # rb_enumeratorize, rb_enumeratorize_with_size and its _kw form: the
  # Enumerator of `obj.meth(*argv)`, which RETURN_ENUMERATOR gives when
  # the C method got no block. The last argument is keywords when
  # `kw_splat` says so, and in the forms without it when the C method got
  # keywords, as in ruby. The Enumerator's size is what the size function
  # gives, nil with none.
  #: (value, value, i32, ptr) -> value
  def rb_enumeratorize(obj, meth, argc, argv)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_enumeratorize(obj, meth, Machine.sword(argc), argv, Task[zr_task()].c_keywords, Machine.ptr(0))
  end

  #: (value, value, i32, ptr, ptr) -> value
  def rb_enumeratorize_with_size(obj, meth, argc, argv, size_fn)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_enumeratorize(obj, meth, Machine.sword(argc), argv, Task[zr_task()].c_keywords, size_fn)
  end

  #: (value, value, i32, ptr, ptr, i32) -> value
  def rb_enumeratorize_with_size_kw(obj, meth, argc, argv, size_fn, kw_splat)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_enumeratorize(obj, meth, Machine.sword(argc), argv, Machine.sword(kw_splat), size_fn)
  end

  #: (value, value, word, ptr, word, ptr) -> value
  def zr_capi_enumeratorize(obj, meth, argc, argv, keywords, size_fn)
    args = zr_capi_kw_list(argc, argv, Machine.i32(keywords))
    kwargs = args == QNIL ? zr_hash_new() : rb_ary_pop(args)
    if args == QNIL
      args = zr_ary_of(argc, argv)
    end
    name = Machine.slot(8)
    zr_c_result(zr_name_id(meth, name))
    size = Machine.value(QNIL)
    if size_fn != 0
      size = zr_capi_native_proc(Machine.addr(:zr_capi_size_block), size_fn, Machine.word(obj))
    end
    parts = Machine.slot(40)
    Machine.store64(parts, 0, Machine.word(obj))
    Machine.store64(parts, 8, Machine.word(zr_sym(Machine.load64(name, 0))))
    Machine.store64(parts, 16, Machine.word(args))
    Machine.store64(parts, 24, Machine.word(kwargs))
    Machine.store64(parts, 32, Machine.word(size))
    enum = zr_c_result(zr_core_send(zr_core_class(Machine.id(:Enumerator)), Machine.id(:for), 5, parts))
    if size_fn != 0
      zr_ary_push(RProc[size].self, enum)
    end
    enum
  end

  # The size of an Enumerator that C made: `fn(obj, args, enum)`, where
  # `args` is 0 for no arguments.
  #: (value, word, ptr, value) -> value
  def zr_capi_size_block(p, argc, argv, blk)
    if Task[zr_task()].kw != 0
      argc = zr_capi_take_keywords(argc, argv)
    end
    given = argc == 0 ? Machine.value(0) : zr_ary_of(argc, argv)
    args = Machine.slot(64)
    Machine.store64(args, 0, zr_capi_proc_data(p))
    Machine.store64(args, 8, Machine.word(given))
    Machine.store64(args, 16, Machine.word(zr_ary_at(RProc[p].self, CBLOCK_ENUM)))
    Machine.value(zr_call_c(zr_capi_proc_fn(p), args, 3))
  end
end
