module Zr::Kern
  # The C API's view of the collector: marks from a T_DATA's mark
  # function, the write barrier, registered roots, and ruby's malloc.

  # rb_gc_mark: marks `v`; a mark function calls it for each Value its
  # struct holds. rb_gc_mark_movable is the same, as nothing moves.
  #: (value) -> void
  def rb_gc_mark(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_mark(Machine.word(v))
  end

  #: (value) -> void
  def rb_gc_mark_movable(v)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_mark(Machine.word(v))
  end

  # Marks the object `v` for C. A profiler also marks the frames of
  # rb_profile_frames that it keeps, which are addresses outside the heap
  # (capi/profile.rb), as ruby's mark of a frame's iseq does nothing to it.
  #: (word) -> void
  def zr_capi_mark(v)
    if !zr_special_p(Machine.value(v)) && zr_heap_address_p(v)
      zr_mark(Machine.value(v))
    end
  end

  # rb_gc_mark_maybe: marks `v` if it is a live object, whatever word it is.
  #: (word) -> void
  def rb_gc_mark_maybe(v)
    Machine.gates_enter
    zr_c_entered()
    zr_mark_maybe(v)
  end

  # rb_gc_mark_locations: rb_gc_mark_maybe for each word in [from, to).
  #: (ptr, ptr) -> void
  def rb_gc_mark_locations(from, to)
    Machine.gates_enter
    zr_c_entered()
    zr_mark_range(from, to)
  end

  # rb_mark_hash marks the keys and the values of an st table, rb_mark_set
  # the keys, rb_mark_tbl and rb_mark_tbl_no_pin the values. NULL has none.
  #: (ptr) -> void
  def rb_mark_hash(tab) = zr_capi_mark_table(tab, true, true)

  #: (ptr) -> void
  def rb_mark_set(tab) = zr_capi_mark_table(tab, true, false)

  #: (ptr) -> void
  def rb_mark_tbl(tab) = zr_capi_mark_table(tab, false, true)

  #: (ptr) -> void
  def rb_mark_tbl_no_pin(tab) = zr_capi_mark_table(tab, false, true)

  #: (ptr, bool, bool) -> void
  def zr_capi_mark_table(tab, keys, values)
    if tab == 0
      return
    end
    pair = Machine.slot(16)
    i = 0
    while i < zr_st_used(tab)
      if zr_st_read(tab, i, pair)
        if keys
          zr_capi_mark(Machine.load64(pair, 0))
        end
        if values
          zr_capi_mark(Machine.load64(pair, 8))
        end
      end
      i += 1
    end
  end

  # rb_gc_location: where `v` moved to. Nothing moves, so `v`.
  #: (value) -> value
  def rb_gc_location(v)
    Machine.gates_enter
    zr_c_entered()
    v
  end

  # rb_gc_update_moved: the collector moves no object, so the reference
  # at `ptr` stays as it is.
  #: (ptr) -> void
  def rb_gc_update_moved(ptr)
    Machine.gates_enter
    zr_c_entered()
  end

  # rb_gc_update_tbl_refs: the same for the values of an st table.
  #: (ptr) -> void
  def rb_gc_update_tbl_refs(tab)
    Machine.gates_enter
    zr_c_entered()
  end

  # rb_gc_writebarrier: C stored `young` into `owner` (RB_OBJ_WRITE).
  #: (value, value) -> void
  def rb_gc_writebarrier(owner, young)
    Machine.gates_enter
    zr_c_entered()
    if !zr_special_p(young)
      zr_write_barrier(owner, young)
    end
  end

  # rb_gc_writebarrier_remember: C changed `owner`'s Values in bulk.
  #: (value) -> void
  def rb_gc_writebarrier_remember(owner)
    Machine.gates_enter
    zr_c_entered()
    zr_write_barrier_all(owner)
  end

  # rb_gc_writebarrier_unprotect: C will store into `v` without the
  # barrier from now on (RARRAY_PTR, for one).
  #: (value) -> void
  def rb_gc_writebarrier_unprotect(v)
    Machine.gates_enter
    zr_c_entered()
    if !zr_special_p(v)
      zr_write_barrier_all(v)
      zr_unprotected_add(v)
    end
  end

  # rb_gc_register_address: the VALUE at `at`, a C global, is a root, as
  # rb_global_variable makes it.
  #: (ptr) -> void
  def rb_gc_register_address(at)
    Machine.gates_enter
    zr_c_entered()
    zr_weak_list_push(zr_c_root_addresses(), Machine.value(Machine.word(at)))
  end

  #: (ptr) -> void
  def rb_global_variable(at)
    Machine.gates_enter
    zr_c_entered()
    zr_weak_list_push(zr_c_root_addresses(), Machine.value(Machine.word(at)))
  end

  #: (ptr) -> void
  def rb_gc_unregister_address(at)
    Machine.gates_enter
    zr_c_entered()
    zr_c_root_address_drop(at)
  end

  # rb_gc_register_mark_object: `v` lives as long as the program.
  #: (value) -> void
  def rb_gc_register_mark_object(v)
    Machine.gates_enter
    zr_c_entered()
    zr_weak_list_push(zr_c_root_objects(), v)
  end

  # rb_gc_start, rb_gc: a full collection, as GC.start runs it.
  #: () -> void
  def rb_gc_start
    Machine.gates_enter
    zr_c_entered()
    zr_collect_kind(SIZE_CLASSES, true)
  end

  #: () -> void
  def rb_gc
    Machine.gates_enter
    zr_c_entered()
    zr_collect_kind(SIZE_CLASSES, true)
  end

  # rb_gc_count: GC.count.
  #: () -> word
  def rb_gc_count = Heap[zr_heap()].collections

  # rb_define_finalizer and rb_undefine_finalizer: ObjectSpace's methods of
  # those names. rb_gc_copy_finalizer gives `copy` the finalizers of
  # `orig`.
  #: (value, value) -> value
  def rb_define_finalizer(obj, block)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call2(zr_core_class(Machine.id(:ObjectSpace)), Machine.id(:define_finalizer), obj, block)
  end

  #: (value) -> value
  def rb_undefine_finalizer(obj) = zr_capi_call1(zr_core_class(Machine.id(:ObjectSpace)), Machine.id(:undefine_finalizer), obj)

  #: (value, value) -> void
  def rb_gc_copy_finalizer(copy, orig) = zr_copy_finalizers(copy, orig)

  # rb_obj_memsize_of: the bytes that `obj` uses, as
  # ObjectSpace.memsize_of gives them.
  #: (value) -> word
  def rb_obj_memsize_of(obj)
    Machine.gates_enter
    zr_c_entered()
    zr_fix2long(zr_objspace_memsize(obj))
  end

  # ruby_xmalloc and its kin: the malloc that counts toward the
  # collector's payload limit, and stops with NoMemoryError's fatal
  # message when the system has no memory.
  #
  # C calls them without the GVL too: zlib's inflate allocates its state
  # on a worker of the offload pool, or in a region, and the ffi gem frees
  # a thread's errno once that thread gave the GVL away and ends, in the
  # destructor of a thread-local key. There each one calls
  # libc alone, as CRuby's malloc starts no collection without the GVL.
  # It touches neither the task that holds the GVL (zr_c_entered would
  # set the C frames of that task's C call to this stack), nor the heap's
  # counts, nor the chain of root frames: each entry is any_thread, and
  # only the body that runs with the GVL has a root frame. A size that
  # overflows there stops as a failed malloc does, since no error can be
  # raised.
  any_thread :ruby_xmalloc

  #: (word) -> ptr
  def ruby_xmalloc(size)
    Machine.gates_enter
    if zr_capi_off_gvl()
      return zr_capi_malloc_off_gvl(1, size)
    end
    zr_capi_xmalloc(1, size == 0 ? 1 : size, Machine.bytes("malloc"), 6)
  end

  any_thread :ruby_xmalloc2

  #: (word, word) -> ptr
  def ruby_xmalloc2(n, size)
    Machine.gates_enter
    if zr_capi_off_gvl()
      return zr_capi_malloc_off_gvl(n, size)
    end
    zr_capi_xmalloc(n, size, Machine.bytes("malloc"), 6)
  end

  any_thread :ruby_xcalloc

  #: (word, word) -> ptr
  def ruby_xcalloc(n, size)
    Machine.gates_enter
    if zr_capi_off_gvl()
      p = zr_capi_malloc_off_gvl(n, size)
      Libc.memset(p, Machine.i32(0), n * size)
      return p
    end
    zr_capi_xcalloc(n, size)
  end

  any_thread :ruby_xrealloc

  #: (ptr, word) -> ptr
  def ruby_xrealloc(p, size)
    Machine.gates_enter
    if zr_capi_off_gvl()
      return zr_capi_realloc_off_gvl(p, 1, size)
    end
    zr_capi_xrealloc(p, 1, size == 0 ? 1 : size, Machine.bytes("realloc"), 7)
  end

  any_thread :ruby_xrealloc2

  #: (ptr, word, word) -> ptr
  def ruby_xrealloc2(p, n, size)
    Machine.gates_enter
    if zr_capi_off_gvl()
      return zr_capi_realloc_off_gvl(p, n, size)
    end
    zr_capi_xrealloc(p, n, size, Machine.bytes("realloc"), 7)
  end

  any_thread :ruby_xfree

  #: (ptr) -> void
  def ruby_xfree(p)
    Machine.gates_enter
    if zr_capi_off_gvl()
      Libc.free(p)
      return
    end
    zr_capi_xfree(p)
  end

  # The bodies with the GVL.
  #: (word, word, ptr, word) -> ptr
  def zr_capi_xmalloc(n, size, what, len)
    zr_c_entered()
    bytes = zr_capi_size(n, size, what, len)
    zr_capi_memory(bytes)
    zr_xmalloc(bytes)
  end

  #: (word, word) -> ptr
  def zr_capi_xcalloc(n, size)
    zr_c_entered()
    bytes = zr_capi_size(n, size, Machine.bytes("calloc"), 6)
    zr_capi_memory(bytes)
    zr_capi_zalloc(bytes)
  end

  # Raises NoMemoryError in the C that asked for `n` bytes that memory
  # does not have (rb_memerror).
  #: (word) -> void
  def zr_capi_memory(n)
    if !zr_memory_made_p(n)
      zr_c_result(zr_no_memory())
    end
  end

  #: (ptr, word, word, ptr, word) -> ptr
  def zr_capi_xrealloc(p, n, size, what, len)
    zr_c_entered()
    bytes = zr_capi_size(n, size, what, len)
    zr_capi_memory(bytes)
    zr_capi_realloc(p, bytes)
  end

  #: (ptr) -> void
  def zr_capi_xfree(p)
    zr_c_entered()
    zr_xfree(p)
  end

  # Whether this OS thread runs C without the GVL: in a region, on a
  # worker of the offload pool, or as no thread of Ruby's: one that C
  # started, or one that ended and runs the destructors of its
  # thread-local keys (ruby_thread_has_gvl_p).
  any_thread :zr_capi_off_gvl

  #: () -> bool
  def zr_capi_off_gvl
    zr_region_self() != 0 || !zr_os_thread_marked()
  end

  # Whether this OS thread is a worker of the offload pool.
  any_thread :zr_capi_worker

  #: () -> bool
  def zr_capi_worker
    pool = Machine.ptr(Machine.load64(Machine.static(:offload_pool, 8), 0))
    pool != 0 && Libc.pthread_getspecific(OffloadPool[pool].key) != 0
  end

  # `n * size` bytes of libc's malloc, for C without the GVL.
  any_thread :zr_capi_malloc_off_gvl

  #: (word, word) -> ptr
  def zr_capi_malloc_off_gvl(n, size)
    if size != 0 && Machine.ptr(n) > Machine.ptr(0 - 1) / Machine.ptr(size)
      zr_memory_exhausted()
    end
    p = Libc.malloc(n * size == 0 ? 1 : n * size)
    if p == 0
      zr_memory_exhausted()
    end
    p
  end

  any_thread :zr_capi_realloc_off_gvl

  #: (ptr, word, word) -> ptr
  def zr_capi_realloc_off_gvl(p, n, size)
    if size != 0 && Machine.ptr(n) > Machine.ptr(0 - 1) / Machine.ptr(size)
      zr_memory_exhausted()
    end
    q = Libc.realloc(p, n * size == 0 ? 1 : n * size)
    if q == 0
      zr_memory_exhausted()
    end
    q
  end

  # The sized forms, which also give the old size: the allocator needs
  # no size to free or to move a block.
  any_thread :ruby_xfree_sized

  #: (ptr, word) -> void
  def ruby_xfree_sized(p, size)
    ruby_xfree(p)
  end

  any_thread :ruby_xrealloc_sized

  #: (ptr, word, word) -> ptr
  def ruby_xrealloc_sized(p, size, old_size)
    ruby_xrealloc(p, size)
  end

  any_thread :ruby_xrealloc2_sized

  #: (ptr, word, word, word) -> ptr
  def ruby_xrealloc2_sized(p, n, size, old_n)
    ruby_xrealloc2(p, n, size)
  end

  # ruby_malloc_size_overflow: the ArgumentError of a count times a size
  # that overflows.
  #: (word, word) -> void
  def ruby_malloc_size_overflow(count, size)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_raise_of(zr_global(G_ARGUMENT_ERROR), Machine.bytes("malloc: possible integer overflow (%lu*%lu)\0"), count, size)
  end

  # `n * size`, or CRuby's ArgumentError when the product overflows, as
  # ruby_xmalloc2 raises it.
  #: (word, word, ptr, word) -> word
  def zr_capi_size(n, size, what, len)
    if size != 0 && Machine.ptr(n) > Machine.ptr(0 - 1) / Machine.ptr(size)
      zr_capi_raise_of(zr_global(G_ARGUMENT_ERROR), Machine.bytes("integer overflow: %lu * %lu > 18446744073709551615\0"), n, size)
    end
    n * size == 0 ? 1 : n * size
  end

  # realloc that keeps the payload count, or stops when out of memory.
  #: (ptr, word) -> ptr
  def zr_capi_realloc(p, size)
    if p == 0
      return zr_xmalloc(size)
    end
    before = zr_os_malloc_size(p)
    q = Libc.realloc(p, size)
    if q == 0
      zr_memory_exhausted()
    end
    h = zr_heap()
    left = before > Heap[h].malloced ? 0 : Heap[h].malloced - before
    Heap[h].malloced = left + size
    if Heap[h].malloced > Heap[h].malloc_limit
      zr_heap_slow()
    end
    q
  end

  # ruby_strdup: a copy of a C string in ruby's malloc.
  #: (ptr) -> ptr
  def ruby_strdup(text)
    Machine.gates_enter
    zr_c_entered()
    n = zr_cstr_len(text) + 1
    copy = zr_xmalloc(n)
    zr_memcpy(copy, text, n)
    copy
  end

  # rb_alloc_tmp_buffer_with_count: `size` bytes that C uses for a while
  # (ALLOCV), kept by a binary String that `*store` holds, so the
  # collector frees them once nothing holds the String.
  #: (ptr, word, word) -> ptr
  def rb_alloc_tmp_buffer_with_count(store, size, count)
    Machine.gates_enter
    zr_c_entered()
    buffer = zr_capi_str(Machine.ptr(0), size, ENC_BINARY)
    Machine.store64(store, 0, Machine.word(buffer))
    RString[buffer].ptr
  end

  # rb_free_tmp_buffer: lets the collector free the buffer.
  #: (ptr) -> void
  def rb_free_tmp_buffer(store)
    Machine.gates_enter
    zr_c_entered()
    Machine.store64(store, 0, 0)
  end

  # rb_gc_enable and rb_gc_disable: GC.enable and GC.disable, each true
  # when collection was off before.
  #: () -> value
  def rb_gc_enable
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:GC)), Machine.id(:enable), 0, Machine.ptr(0)))
  end

  #: () -> value
  def rb_gc_disable
    Machine.gates_enter
    zr_c_entered()
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:GC)), Machine.id(:disable), 0, Machine.ptr(0)))
  end

  # rb_during_gc: whether a collection runs, as 1 or 0: only a mark or a
  # free function that it calls sees 1.
  #: () -> i32
  def rb_during_gc
    Machine.gates_enter
    zr_c_entered()
    Heap[zr_heap()].collecting != 0 ? Machine.i32(1) : Machine.i32(0)
  end

  # rb_alloc_tmp_buffer: rb_alloc_tmp_buffer_with_count of `len` bytes.
  #: (ptr, word) -> ptr
  def rb_alloc_tmp_buffer(store, len)
    Machine.gates_enter
    zr_c_entered()
    buffer = zr_capi_str(Machine.ptr(0), len, ENC_BINARY)
    Machine.store64(store, 0, Machine.word(buffer))
    RString[buffer].ptr
  end

  # rb_gc_stat: GC.stat's value of the Symbol `key`; for a Hash, GC.stat
  # fills it, and the answer is 0.
  #: (value) -> word
  def rb_gc_stat(key)
    Machine.gates_enter
    zr_c_entered()
    stat = zr_capi_call1(zr_core_class(Machine.id(:GC)), Machine.id(:stat), key)
    zr_symbol_p(key) ? zr_capi_ulong_of(stat, false) : 0
  end

  # rb_gc_latest_gc_info: GC.latest_gc_info, or its value of the Symbol
  # `key`.
  #: (value) -> value
  def rb_gc_latest_gc_info(key)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(zr_core_class(Machine.id(:GC)), Machine.id(:latest_gc_info), key)
  end

  # rb_objspace_each_objects: calls `fn(start, end, stride, data)` over
  # the heap until it answers other than 0. CRuby gives each page, free
  # slots and internal objects too; zr gives each object that the
  # program can see as a range of its own cell, so the C loop over
  # `start...end` by `stride` meets only live objects. They are copied
  # into an Array first, as ObjectSpace.each_object does, so what `fn`
  # allocates is not in the walk.
  #: (ptr, word) -> void
  def rb_objspace_each_objects(fn, data)
    Machine.gates_enter
    zr_c_entered()
    objects = zr_objspace_objects(Machine.value(QNIL))
    argv = Machine.slot(32)
    Machine.store64(argv, 24, data)
    i = 0
    while i < RArray[objects].len
      v = zr_ary_at(objects, i)
      bytes = zr_cell_bytes(v)
      Machine.store64(argv, 0, Machine.word(v))
      Machine.store64(argv, 8, Machine.word(v) + bytes)
      Machine.store64(argv, 16, bytes)
      r = zr_call_c(fn, argv, 4)
      if r == QUNDEF
        zr_c_unwind()
      end
      if Machine.i32(r) != Machine.i32(0)
        return
      end
      i += 1
    end
  end

  # rb_gc_adjust_memory_usage: C's own memory grew by `diff` bytes (or
  # shrank, below 0), which counts toward the next collection as the
  # payload of objects does.
  #: (word) -> void
  def rb_gc_adjust_memory_usage(diff)
    Machine.gates_enter
    zr_c_entered()
    h = zr_heap()
    if diff < 0 && Heap[h].malloced < 0 - diff
      Heap[h].malloced = 0
    else
      Heap[h].malloced = Heap[h].malloced + diff
    end
    zr_heap_slow_update()
  end
end
