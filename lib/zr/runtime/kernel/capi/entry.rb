module Zr::Kern
  # CRuby's C API, for C extensions: each `rb_*` def here is the function
  # of that name, which an extension's machine code calls. zr's objects
  # have CRuby's layout (value.rb, string.rb), so an extension reads
  # them inline as it reads ruby's, and calls these functions for the
  # rest.
  #
  # A def that C calls starts with `Machine.gates_enter`, then
  # zr_c_entered: the first loads the gate word and saves all of C's
  # callee-saved registers in its frame; the second tells the collector
  # where C's frames end (c_frame.rb). A C caller never sees undef: when
  # zr code that a def calls raises, the def gives the result to
  # zr_c_result, which unwinds out of C, as rb_raise longjmps.

  # The result of zr code that a C-API def called: `v`, or no return at
  # all when `v` is undef, because zr_c_unwind leaves the C frames.
  #: (value) -> value
  def zr_c_result(v)
    if v == QUNDEF
      zr_c_unwind()
    end
    v
  end

  # Calls `fn(data)`, which C gave to a C-API def: its result, or no return
  # at all when it unwound. The result is a word of C's, which can be
  # undef's, so only zr_call_c_returned tells the two apart.
  #: (ptr, ptr) -> ptr
  def zr_c_call_result(fn, data)
    argv = Machine.slot(64)
    Machine.store64(argv, 0, Machine.word(data))
    if !zr_call_c_returned(fn, argv, 1)
      zr_c_unwind()
    end
    Machine.ptr(Machine.load64(argv, 0))
  end

  # The word `w` that a C function returned, as a Value to keep in this
  # frame while other code runs: itself when it is a live cell, else nil. A
  # word that C cast to a VALUE (a count, the address of a struct) is no
  # root, because the collector reads the object of each one.
  #: (word) -> value
  def zr_c_word_held(w)
    if zr_live_cell_p(w)
      return Machine.value(w)
    end
    Machine.value(QNIL)
  end

  # Raises `klass` with the message `bytes` from a C-API def: it does not
  # return.
  #: (value, ptr, word) -> void
  def zr_c_raise(klass, bytes, len)
    zr_c_result(zr_raise_msg(klass, bytes, len))
  end

  # Runs a C extension's Init function (`Init_hello`) where ruby's require
  # of its bundle runs it: the toplevel of the extension's unit
  # (`Hir::ExtInit`) calls this. Returns undef when Init raised.
  #: (ptr) -> value
  def zr_ext_init(init)
    zr_capi_init()
    zr_capi_ractor_unsafe_init
    argv = Machine.slot(64)
    # Init is void: the word it leaves is that of the last function it
    # called (bindex's ends in rb_tracepoint_enable's undef), so only an
    # unwind says that it raised.
    if !zr_call_c_returned(init, argv, 0)
      return Machine.value(QUNDEF)
    end
    Machine.value(QTRUE)
  end

  # Runs a C extension that the binary loads with dlopen: the bundle at
  # `path`, and its Init function `init`. The binary exports the C API,
  # which the bundle's imports bind to. Raises LoadError with dlopen's
  # reason when the bundle does not load. Returns undef when Init raised.
  #: (value, value) -> value
  def zr_ext_load(path, init)
    handle = Libc.dlopen(RString[path].ptr, Machine.i32(RTLD_LAZY))
    if handle == 0
      why = Libc.dlerror()
      return zr_raise_msg(zr_core_class(Machine.id(:LoadError)), why, zr_cstr_len(why))
    end
    fn = Libc.dlsym(handle, RString[init].ptr)
    if fn == 0
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("no "), 3)
      zr_buf_str(b, init)
      zr_buf_push(b, Machine.bytes(" in "), 4)
      zr_buf_str(b, path)
      return zr_raise_buf(zr_core_class(Machine.id(:LoadError)), b)
    end
    zr_ext_init(fn)
  end

  # Runs a C extension that the link relinked into the binary
  # (`Obj::MachO::Relink`): its initializers, which dyld does not run
  # here (the function pointers from `inits` to `inits_end`, then the
  # 32-bit offsets from `base` between `offsets` and `offsets_end`), then
  # its Init function `init`, as dlopen would.
  #: (ptr, ptr, ptr, ptr, ptr, ptr) -> value
  def zr_ext_embedded(init, inits, inits_end, offsets, offsets_end, base)
    zr_capi_init()
    argv = Machine.slot(64)
    Libc.memset(argv, Machine.i32(0), 64)
    at = inits
    while at < inits_end
      zr_call_c(Machine.ptr(Machine.load64(at, 0)), argv, 0)
      at += 8
    end
    at = offsets
    while at < offsets_end
      zr_call_c(base + Machine.u32(Machine.load32(at, 0)), argv, 0)
      at += 4
    end
    zr_ext_init(init)
  end

  # Sets the words that an extension reads as `rb_cObject` and the like,
  # once, before the first Init runs. They hold core classes, which their
  # constants keep alive.
  #: () -> void
  def zr_capi_init
    done = Machine.static(:capi_ready, 8)
    if Machine.load64(done, 0) != 0
      return
    end
    Machine.store64(done, 0, 1)
    zr_capi_set(Machine.global(:rb_cBasicObject), zr_global(G_BASIC_OBJECT))
    zr_capi_set(Machine.global(:rb_cObject), zr_global(G_OBJECT))
    zr_capi_set(Machine.global(:rb_cModule), zr_global(G_MODULE))
    zr_capi_set(Machine.global(:rb_cClass), zr_global(G_CLASS))
    zr_capi_set(Machine.global(:rb_mKernel), zr_global(G_KERNEL))
    zr_capi_set(Machine.global(:rb_cInteger), zr_global(G_INTEGER))
    zr_capi_set(Machine.global(:rb_cString), zr_global(G_STRING))
    zr_capi_set(Machine.global(:rb_cSymbol), zr_global(G_SYMBOL))
    zr_capi_set(Machine.global(:rb_cNilClass), zr_global(G_NIL))
    zr_capi_set(Machine.global(:rb_cTrueClass), zr_global(G_TRUE))
    zr_capi_set(Machine.global(:rb_cFalseClass), zr_global(G_FALSE))
    zr_capi_set(Machine.global(:rb_cRange), zr_global(G_RANGE))
    zr_capi_set(Machine.global(:rb_cNumeric), zr_global(G_NUMERIC))
    zr_capi_set(Machine.global(:rb_cArray), zr_global(G_ARRAY))
    zr_capi_set(Machine.global(:rb_cHash), zr_global(G_HASH))
    zr_capi_set(Machine.global(:rb_cProc), zr_global(G_PROC))
    zr_capi_set(Machine.global(:rb_cFloat), zr_global(G_FLOAT))
    zr_capi_set(Machine.global(:rb_cRegexp), zr_global(G_REGEXP))
    zr_capi_set(Machine.global(:rb_eException), zr_global(G_EXCEPTION))
    zr_capi_set(Machine.global(:rb_eStandardError), zr_global(G_STANDARD_ERROR))
    zr_capi_set(Machine.global(:rb_eArgError), zr_global(G_ARGUMENT_ERROR))
    zr_capi_set(Machine.global(:rb_eNameError), zr_global(G_NAME_ERROR))
    zr_capi_set(Machine.global(:rb_eNoMethodError), zr_global(G_NO_METHOD_ERROR))
    zr_capi_set(Machine.global(:rb_eTypeError), zr_global(G_TYPE_ERROR))
    zr_capi_set(Machine.global(:rb_eZeroDivError), zr_global(G_ZERO_DIVISION_ERROR))
    zr_capi_set(Machine.global(:rb_eRuntimeError), zr_global(G_RUNTIME_ERROR))
    zr_capi_set(Machine.global(:rb_eIndexError), zr_global(G_INDEX_ERROR))
    zr_capi_set(Machine.global(:rb_eFrozenError), zr_global(G_FROZEN_ERROR))
    zr_capi_set(Machine.global(:rb_eKeyError), zr_global(G_KEY_ERROR))
    zr_capi_set(Machine.global(:rb_eFatal), zr_global(G_FATAL))
    zr_capi_set(Machine.global(:rb_mComparable), zr_core_class(Machine.id(:Comparable)))
    zr_capi_set(Machine.global(:rb_mEnumerable), zr_core_class(Machine.id(:Enumerable)))
    zr_capi_set(Machine.global(:rb_cEncoding), zr_core_class(Machine.id(:Encoding)))
    zr_capi_set(Machine.global(:rb_cIO), zr_core_class(Machine.id(:IO)))
    zr_capi_set(Machine.global(:rb_cFile), zr_core_class(Machine.id(:File)))
    zr_capi_set(Machine.global(:rb_cTime), zr_core_class(Machine.id(:Time)))
    zr_capi_set(Machine.global(:rb_cRandom), zr_core_class(Machine.id(:Random)))
    zr_capi_set(Machine.global(:rb_cRational), zr_core_class(Machine.id(:Rational)))
    zr_capi_set(Machine.global(:rb_cComplex), zr_core_class(Machine.id(:Complex)))
    zr_capi_set(Machine.global(:rb_cStruct), zr_core_class(Machine.id(:Struct)))
    zr_capi_set(Machine.global(:rb_eRangeError), zr_core_class(Machine.id(:RangeError)))
    zr_capi_set(Machine.global(:rb_eFloatDomainError), zr_core_class(Machine.id(:FloatDomainError)))
    zr_capi_set(Machine.global(:rb_eIOError), zr_core_class(Machine.id(:IOError)))
    zr_capi_set(Machine.global(:rb_eEOFError), zr_core_class(Machine.id(:EOFError)))
    zr_capi_set(Machine.global(:rb_eNoMemError), zr_core_class(Machine.id(:NoMemoryError)))
    zr_capi_set(Machine.global(:rb_eLoadError), zr_core_class(Machine.id(:LoadError)))
    zr_capi_set(Machine.global(:rb_eNotImpError), zr_core_class(Machine.id(:NotImplementedError)))
    zr_capi_set(Machine.global(:rb_eSystemCallError), zr_core_class(Machine.id(:SystemCallError)))
    zr_capi_set(Machine.global(:rb_eStopIteration), zr_core_class(Machine.id(:StopIteration)))
    zr_capi_set(Machine.global(:rb_eEncodingError), zr_core_class(Machine.id(:EncodingError)))
    zr_capi_set(Machine.global(:rb_eSecurityError), zr_core_class(Machine.id(:SecurityError)))
    zr_capi_set(Machine.global(:rb_eInterrupt), zr_core_class(Machine.id(:Interrupt)))
    zr_capi_set(Machine.global(:rb_eScriptError), zr_core_class(Machine.id(:ScriptError)))
    zr_capi_set(Machine.global(:rb_eSyntaxError), zr_core_class(Machine.id(:SyntaxError)))
    zr_capi_set(Machine.global(:rb_eThreadError), zr_core_class(Machine.id(:ThreadError)))
    zr_capi_set(Machine.global(:rb_eSysStackError), zr_global(G_SYSTEM_STACK_ERROR))
    zr_capi_set(Machine.global(:rb_eSignal), zr_core_class(Machine.id(:SignalException)))
    zr_capi_set(Machine.global(:rb_cThread), zr_core_class(Machine.id(:Thread)))
    zr_capi_set(Machine.global(:rb_mErrno), zr_core_class(Machine.id(:Errno)))
    zr_capi_set(Machine.global(:rb_mProcess), zr_core_class(Machine.id(:Process)))
    zr_capi_set(Machine.global(:rb_cMethod), zr_global(G_METHOD))
    zr_capi_set(Machine.global(:rb_cUnboundMethod), zr_core_class(Machine.id(:UnboundMethod)))
    zr_capi_set(Machine.global(:rb_cBinding), zr_core_class(Machine.id(:Binding)))
    zr_capi_set(Machine.global(:rb_cDir), zr_core_class(Machine.id(:Dir)))
    zr_capi_set(Machine.global(:rb_cEnumerator), zr_core_class(Machine.id(:Enumerator)))
    zr_capi_set(Machine.global(:rb_cMatch), zr_core_class(Machine.id(:MatchData)))
    zr_capi_set(Machine.global(:rb_cRactor), zr_core_class(Machine.id(:Ractor)))
    zr_capi_set(Machine.global(:rb_cRefinement), zr_core_class(Machine.id(:Refinement)))
    zr_capi_set(Machine.global(:rb_cSet), zr_core_class(Machine.id(:Set)))
    zr_capi_set(Machine.global(:rb_cStat), zr_capi_nested(Machine.id(:File), Machine.id(:Stat)))
    zr_capi_set(Machine.global(:rb_mFileTest), zr_core_class(Machine.id(:FileTest)))
    zr_capi_set(Machine.global(:rb_mGC), zr_core_class(Machine.id(:GC)))
    zr_capi_set(Machine.global(:rb_mMath), zr_core_class(Machine.id(:Math)))
    zr_capi_set(Machine.global(:rb_mWaitReadable), zr_capi_nested(Machine.id(:IO), Machine.id(:WaitReadable)))
    zr_capi_set(Machine.global(:rb_mWaitWritable), zr_capi_nested(Machine.id(:IO), Machine.id(:WaitWritable)))
    zr_capi_set(Machine.global(:rb_eEncCompatError), zr_capi_nested(Machine.id(:Encoding), Machine.id(:CompatibilityError)))
    zr_capi_set(Machine.global(:rb_eIOTimeoutError), zr_capi_nested(Machine.id(:IO), Machine.id(:TimeoutError)))
    zr_capi_set(Machine.global(:rb_eLocalJumpError), zr_global(G_LOCAL_JUMP_ERROR))
    zr_capi_set(Machine.global(:rb_eMathDomainError), zr_capi_nested(Machine.id(:Math), Machine.id(:DomainError)))
    zr_capi_set(Machine.global(:rb_eNoMatchingPatternError), zr_core_class(Machine.id(:NoMatchingPatternError)))
    zr_capi_set(Machine.global(:rb_eNoMatchingPatternKeyError), zr_core_class(Machine.id(:NoMatchingPatternKeyError)))
    zr_capi_set(Machine.global(:rb_eRegexpError), zr_core_class(Machine.id(:RegexpError)))
    zr_capi_set(Machine.global(:rb_eSystemExit), zr_core_class(Machine.id(:SystemExit)))
    zr_capi_stdio_init()
    zr_capi_util_init()
    zr_capi_onig_init()
    zr_capi_buffer_init()
  end

  # The Onigmo data that C names: the structs of the exported encodings
  # (zr_capi_encoding_struct), and OnigDefaultSyntax, which points at
  # OnigSyntaxRuby. zr compiles every pattern with Ruby's syntax, so the
  # syntax's fields stay zero.
  #: () -> void
  def zr_capi_onig_init
    zr_capi_encoding(ENC_BINARY)
    zr_capi_encoding(ENC_UTF8)
    zr_capi_encoding(ENC_USASCII)
    Machine.store64(Machine.global(:OnigDefaultSyntax), 0, Machine.word(Machine.global(:OnigSyntaxRuby, ONIG_SYNTAX_BYTES)))
  end

  # The size of OnigSyntaxType: op, op2, behavior and options, then the
  # six code points of its meta-character table.
  ONIG_SYNTAX_BYTES = 40

  # The words of the globals that C reads (rb_stdin, rb_stdout,
  # rb_stderr, rb_rs, rb_output_rs, rb_fs and rb_output_fs, and the words
  # behind rb_ruby_debug_ptr and rb_ruby_verbose_ptr): each holds its
  # global's value, and an assignment to the global updates it
  # (zr_gvar_mirror). C may store into a word, so each is a C root too.
  #: () -> void
  def zr_capi_stdio_init
    zr_capi_mirror(0, Machine.id(:$stdin), Machine.global(:rb_stdin))
    zr_capi_mirror(1, Machine.id(:$stdout), Machine.global(:rb_stdout))
    zr_capi_mirror(2, Machine.id(:$stderr), Machine.global(:rb_stderr))
    zr_capi_mirror(3, Machine.id(:$/), Machine.global(:rb_rs))
    zr_capi_mirror(4, Machine.id(:$\), Machine.global(:rb_output_rs))
    zr_capi_mirror(5, Machine.id(:$;), Machine.global(:rb_fs))
    zr_capi_mirror(6, Machine.id(:$,), Machine.global(:rb_output_fs))
    zr_capi_mirror(7, Machine.id(:$DEBUG), Machine.global(:zr_capi_debug))
    zr_capi_mirror(8, Machine.id(:$VERBOSE), Machine.global(:zr_capi_verbose))
    # rb_default_rs is "\n" whatever $/ says, kept as C's own roots are.
    rs = zr_c_result(zr_core_send(zr_str_new(Machine.bytes("\n"), 1), Machine.id(:-@), 0, Machine.ptr(0)))
    zr_weak_list_push(zr_c_root_objects(), rs)
    zr_capi_set(Machine.global(:rb_default_rs), rs)
  end

  # rb_ruby_debug_ptr and rb_ruby_verbose_ptr: the words that hold $DEBUG
  # and $VERBOSE, which C's ruby_debug and ruby_verbose read and write.
  #: () -> ptr
  def rb_ruby_debug_ptr
    Machine.gates_enter
    zr_c_entered()
    Machine.global(:zr_capi_debug)
  end

  #: () -> ptr
  def rb_ruby_verbose_ptr
    Machine.gates_enter
    zr_c_entered()
    Machine.global(:zr_capi_verbose)
  end

  # Row `i` of the mirrors: the global `id` and its word.
  #: (word, word, ptr) -> void
  def zr_capi_mirror(i, id, word)
    rows = Machine.static(:gvar_mirrors, GVAR_MIRRORS * 16)
    Machine.store64(rows + (i * 16), 0, id)
    zr_capi_set(word, zr_gvar_get(id))
    zr_weak_list_push(zr_c_root_addresses(), Machine.value(Machine.word(word)))
    Machine.store64(rows + (i * 16), 8, Machine.word(word))
  end

  #: (ptr, value) -> void
  def zr_capi_set(word, v)
    Machine.store64(word, 0, Machine.word(v))
  end

  # The constant `inner` of the core class `outer`: File::Stat.
  #: (word, word) -> value
  def zr_capi_nested(outer, inner)
    zr_capi_call1(zr_core_class(outer), Machine.id(:const_get), zr_sym(inner))
  end

  # rb_set_end_proc: `fn(data)` runs at the program's end with the
  # at_exit handlers, in their order: the list holds it as the pair
  # `[fn, data]`, which zr_program_end runs (zr_c_end_proc).
  #: (ptr, value) -> void
  def rb_set_end_proc(fn, data)
    Machine.gates_enter
    zr_c_entered()
    pair = zr_ary_new(2)
    zr_ary_push(pair, zr_fix(Machine.word(fn)))
    zr_ary_push(pair, data)
    hooks = zr_global(G_AT_EXIT)
    if zr_special_p(hooks)
      hooks = zr_ary_new(4)
      zr_set_global(G_AT_EXIT, hooks)
    end
    zr_ary_push(hooks, pair)
  end

  # ruby_vm_at_exit: `fn(vm)` runs once the program has ended, after the
  # at_exit handlers and the free functions of T_DATA. `vm` is NULL: zr
  # has no ruby_vm_t.
  #: (ptr) -> void
  def ruby_vm_at_exit(fn)
    Machine.gates_enter
    zr_c_entered()
    list = Machine.static(:capi_vm_at_exit, CAPI_VM_AT_EXIT * 8 + 8)
    n = Machine.load64(list, 0)
    if n == CAPI_VM_AT_EXIT
      zr_c_raise(zr_global(G_RUNTIME_ERROR), Machine.bytes("too many ruby_vm_at_exit functions"), 34)
    end
    Machine.store64(list + ((n + 1) * 8), 0, Machine.word(fn))
    Machine.store64(list, 0, n + 1)
  end
end
