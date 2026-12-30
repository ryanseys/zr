module Zr::Kern
  # Values use CRuby's tagging, bit for bit, so a C extension reads
  # them as ruby does. A fixnum is `n << 1 | 1`. false is 0, nil is 4,
  # true is 0x14 and undef is 0x24. A static symbol is
  # `id << 8 | 0x0c`. All other values are pointers to a cell whose header
  # is an RBasic. `undef` never gets to Ruby: it means a pending unwind.

  # malloc that returns a block. When no memory is available, it takes the
  # block from the memory that the heap keeps back (zr_memory_give), and
  # without that it ends the program, as CRuby does when it cannot raise:
  # the kernel cannot unwind from inside an allocation. The
  # requested bytes count toward the malloc total that starts a collection
  # (lib/zr/runtime/kernel/heap.rb). zr_xfree subtracts the block's real size,
  # which can be larger than the request. Thus the total can be less than
  # the real total, but never more, and it stops at zero.
  #: (word) -> ptr
  def zr_xmalloc(n)
    p = Libc.malloc(n)
    if p == 0 && n != 0
      p = zr_xrealloc_given(p, n)
    end
    h = zr_heap()
    Heap[h].malloced = Heap[h].malloced + n
    if Heap[h].malloced > Heap[h].malloc_limit
      zr_heap_slow()
    end
    p
  end

  #: (ptr) -> void
  def zr_xfree(p)
    if p != 0
      zr_sized_xfree(p, zr_os_malloc_size(p))
    end
  end

  # A free for a caller that knows the block's size.
  #
  # `zr_xfree` gets the size from the allocator (`zr_os_malloc_size`:
  # `malloc_size` on darwin, `malloc_usable_size` on linux). A sweep does
  # not need that call, because each buffer of a cell records its size: a
  # String's capacity plus a NUL, an Array's capacity in words plus the
  # front gap from a shift, the entry count of an ivar table or a Hash.
  #
  # The malloc total is also more accurate. `zr_xmalloc` adds the
  # requested bytes, but `zr_xfree` subtracts the allocated bytes, which
  # can be more. Thus `Heap.malloced` gets smaller each time a buffer is
  # used again, and the malloc trigger starts a collection too late. The
  # `size > malloced` clamp hides this at zero. A caller that gives the
  # requested size subtracts exactly what was added.
  #: (ptr, word) -> void
  def zr_sized_xfree(p, n)
    if p != 0
      h = zr_heap()
      Heap[h].malloced = n > Heap[h].malloced ? 0 : Heap[h].malloced - n
      Libc.free(p)
    end
  end

  # Gives the block `p` of `old` bytes room for `n`, and returns where it
  # is now. The bytes keep their values. libc makes a long block longer in
  # place, or maps its pages at another address, so a buffer that grows is
  # not copied, and is not in memory two times.
  #: (ptr, word, word) -> ptr
  def zr_sized_xrealloc(p, old, n)
    q = Libc.realloc(p, n)
    if q == 0
      q = zr_xrealloc_given(p, n)
    end
    h = zr_heap()
    Heap[h].malloced = (old > Heap[h].malloced ? 0 : Heap[h].malloced - old) + n
    if Heap[h].malloced > Heap[h].malloc_limit
      zr_heap_slow()
    end
    q
  end

  # realloc(p, n), or malloc(n) when `p` is 0, after the allocator had no
  # memory for it: with the memory that the heap kept back.
  #: (ptr, word) -> ptr
  def zr_xrealloc_given(p, n)
    q = zr_memory_give() ? Libc.realloc(p, n) : Machine.ptr(0)
    if q == 0
      zr_memory_exhausted()
    end
    q
  end
  slow :zr_xrealloc_given

  # The size from which a request for a buffer first asks for the memory
  # (zr_memory_p). For a smaller one, the memory that the heap keeps back
  # is enough (MEMORY_KEPT).
  MEMORY_ASKED = 1 << 22

  # Whether the allocator has a buffer of `n` bytes. CRuby finds this out
  # when it allocates, and raises NoMemoryError. zr_xmalloc cannot, so
  # code that makes a buffer of a size that the program chose, or that
  # doubles one, asks this first and returns zr_no_memory(). Only a large
  # size is tried: to fill such a buffer costs far more than the question.
  #: (word) -> bool
  def zr_memory_p(n)
    n < MEMORY_ASKED || zr_memory_tried_p(n)
  end
  inline :zr_memory_p

  #: (word) -> bool
  def zr_memory_tried_p(n)
    # The system answers first. A large block that glibc frees makes its
    # heap keep all blocks up to that size from then on.
    room = zr_os_shared_map(n)
    if room != 0
      Libc.munmap(room, n)
      return true
    end
    room = Libc.malloc(n)
    if room == 0
      return false
    end
    Libc.free(room)
    true
  end
  slow :zr_memory_tried_p

  # zr_memory_p, but garbage gives its memory back before the answer is
  # no, as CRuby collects before it raises. A caller here can collect.
  #: (word) -> bool
  def zr_memory_made_p(n)
    return true if n < MEMORY_ASKED
    zr_memory_freed_p(n)
  end
  inline :zr_memory_made_p

  #: (word) -> bool
  def zr_memory_freed_p(n)
    if zr_memory_tried_p(n)
      return true
    end
    if Heap[zr_heap()].disabled == 0
      zr_gc_for_memory()
    end
    zr_memory_tried_p(n)
  end
  slow :zr_memory_freed_p

  # The core library's question, for `n` bytes of at least 0. A bignum is
  # more than any machine has.
  #: (value) -> value
  def zr_memory_for_p(n)
    zr_bool(zr_fixnum_p(n) && zr_fix2long(n) >= 0 && zr_memory_made_p(zr_fix2long(n)))
  end

  # Writes CRuby's message and exits with CRuby's status when no memory is
  # available.
  #: () -> void
  def zr_memory_exhausted
    Libc.write(Machine.i32(2), Machine.bytes("[FATAL] failed to allocate memory\n"), 34)
    Libc.exit(Machine.i32(1))
  end

  QFALSE = 0
  QNIL = 4
  QTRUE = 20
  QUNDEF = 36
  SYMBOL_TAG = 12

  # Type tags, with CRuby's numbers, in the low five bits of the flags.
  T_NONE = 0
  # A plain object, or an exception (zr_exception_p).
  T_OBJECT = 1
  T_CLASS = 2
  T_MODULE = 3
  T_STRING = 5
  T_ARRAY = 7
  # An instance of a Struct or Data class (struct.rb), or a Range.
  T_STRUCT = 9
  # An Integer that is no fixnum (bignum.rb).
  T_BIGNUM = 10
  T_NIL = 17
  T_TRUE = 18
  T_FALSE = 19
  T_SYMBOL = 20
  T_FIXNUM = 21
  T_MASK = 31
  # Flag bits above the type.
  #
  # Each cell in use has FL_ALLOCATED. It is in the upper half of the word,
  # so the upper half of a live cell's flags is never 0, and the zeroed
  # cache of a site that reads an instance variable (IvarCache) matches no
  # object.
  FL_ALLOCATED = 1 << 62
  # An old cell: a minor collection does not trace it, so a store into it
  # needs the write barrier. The sweep that makes a cell old sets the bit
  # (zr_cells_old). Bit 5 is CRuby's RUBY_FL_PROMOTED.
  FL_OLD = 1 << 5
  # An object that every ractor reaches, but that is not frozen: a Ractor,
  # ENV, or a Proc that a ractor isolated. It takes no instance variable
  # (rb_check_ivar_modifiable). Bit 8 is CRuby's RUBY_FL_SHAREABLE.
  FL_SHAREABLE = 1 << 8
  FL_FREEZE = 1 << 11
  # An object of a kind with no ivar table field keeps its ivar table in a
  # side table next to the arena, indexed by its cell.
  FL_EXIVAR = 1 << 10
  # A singleton class: it belongs to one object (`attached`), and it is
  # before that object's class in the ancestor list. Bit 13 is CRuby's
  # RUBY_FL_SINGLETON (FL_USER1).
  FL_SINGLETON = 1 << 13
  # A module with a temporary name (`set_temporary_name`). A constant
  # assignment can still give it a permanent name.
  FL_TEMP_NAME = 1 << 14
  # A String's encoding, as ruby's index into `Encoding.list`: 0 is
  # ASCII-8BIT, 1 is UTF-8, 2 is US-ASCII, then one number for each of the
  # other hundred. It is in bits 22 to 28 of the flags, where CRuby
  # keeps it (ENCODING_SHIFT), so a C extension's inline ENCODING_GET
  # reads it. A new String gets UTF-8 from its allocator (FL_STR_NEW).
  FL_ENC_SHIFT = 22
  FL_ENC_MASK = 127
  FL_ENC_KEEP = 0 - ((FL_ENC_MASK << FL_ENC_SHIFT) + 1)
  ENC_BINARY = 0
  ENC_UTF8 = 1
  FL_ENC_UTF8 = ENC_UTF8 << FL_ENC_SHIFT
  ENC_USASCII = 2
  ENC_CESU8 = 15
  # No encoding: the result for two Strings that are not compatible.
  ENC_NONE = 255
  # UTF-16 and UTF-32 in each byte order, then their two dummy names.
  # These are the encodings in which ASCII bytes are not ASCII characters.
  ENC_UTF16BE = 3
  ENC_UTF16LE = 4
  ENC_UTF32BE = 5
  ENC_UTF32LE = 6
  ENC_UTF16 = 7
  ENC_UTF32 = 8
  # A symbol entry keeps the same tag in its length word, at this shift.
  SYM_TAG_SHIFT = 56
  # A Hash that compares keys by identity (`compare_by_identity`).
  FL_IDENTITY = 1 << 17
  # A Hash that a `ruby2_keywords` method made from keywords for its rest
  # parameter.
  FL_RUBY2 = 1 << 18
  # A class under Object with a rank table (zr_class_rank), which is not
  # boxed and is not a box's shadow. At the site, the type checks
  # (`is_a?`, `===`, `nil?`) use only its table and its flags, and do not
  # walk the ancestor list.
  FL_RANKED = 1 << 34
  FL_RANKED_CLEAR = 0 - FL_RANKED - 1
  # An object that is the runtime's own (zr_conceal), or a class or module
  # that eval support made while the program ran. ruby's compiler is C and
  # makes none, so ObjectSpace and `subclasses` show neither it nor its
  # instances.
  FL_CONCEALED = 1 << 36

  class RBasic < Layout
    attr_accessor :flags #: word
    attr_accessor :klass #: value
  end

  # Keeps `v` out of ObjectSpace, as rb_obj_hide does: the kernel reads an
  # Array or a Hash of its own without a check, so no program may change it.
  #: (value) -> value
  def zr_conceal(v)
    RBasic[v].flags = RBasic[v].flags | FL_CONCEALED
    v
  end

  inline :zr_conceal

  #: (value) -> bool
  def zr_fixnum_p(v)
    (Machine.word(v) & 1) == 1
  end

  # Whether `v` is not a pointer to a cell. Only false has the low bits of
  # a pointer.
  #: (value) -> bool
  def zr_special_p(v)
    w = Machine.word(v)
    (w & 7) != 0 || w == QFALSE
  end

  # CRuby's INT2FIX: a word outside the Fixnum range loses its top bit.
  #: (word) -> value
  def zr_fix(n)
    Machine.value(Machine.shl_wrap(n, 1) | 1)
  end

  #: (value) -> word
  def zr_fix2long(v)
    Machine.word(v) >> 1
  end

  #: (word) -> value
  def zr_sym(id)
    Machine.value((id << 8) | SYMBOL_TAG)
  end

  #: (value) -> word
  def zr_sym2id(v)
    Machine.word(v) >> 8
  end

  #: (value) -> bool
  def zr_symbol_p(v)
    (Machine.word(v) & 255) == SYMBOL_TAG
  end

  # Whether `v` is a class or a module: a cell of either type.
  #: (value) -> bool
  def zr_module_p(v)
    if zr_special_p(v)
      return false
    end
    t = RBasic[v].flags & T_MASK
    t == T_CLASS || t == T_MODULE
  end

  # Whether `v` is a cell of the type `t`, which no special value has.
  #: (value, word) -> bool
  def zr_cell_p(v, t)
    !zr_special_p(v) && (RBasic[v].flags & T_MASK) == t
  end

  # The type of any value. A cell has it in its header, which each call site
  # reads itself (`Passes::Inline`).
  #: (value) -> word
  def zr_type(v)
    if (Machine.word(v) & 7) == 0 && Machine.word(v) > QUNDEF
      return RBasic[v].flags & T_MASK
    end
    zr_special_type(v)
  end

  # The type of a value that is no pointer to a cell.
  #: (value) -> word
  def zr_special_type(v)
    if zr_fixnum_p(v)
      T_FIXNUM
    elsif v == QNIL
      T_NIL
    elsif v == QTRUE
      T_TRUE
    elsif v == QFALSE
      T_FALSE
    elsif zr_symbol_p(v)
      T_SYMBOL
    else
      T_FLOAT
    end
  end

  #: (ptr, word) -> void
  def zr_write_out(bytes, len)
    Libc.write(1, bytes, len)
  end

  #: (ptr, word) -> void
  def zr_write_err(bytes, len)
    Libc.write(2, bytes, len)
  end

  # Writes ruby's bug report with the message, then aborts
  # (zr_crash_bug). It is for a bug in the runtime, never for a Ruby
  # error.
  #: (ptr, word) -> void
  def zr_bug(bytes, len)
    zr_crash_bug(bytes, len)
  end

  # libc's memmove, which is safe for ranges that overlap. Thus a caller
  # that shifts bytes within one buffer needs no other routine.
  #: (ptr, ptr, word) -> void
  def zr_memcpy(to, from, n)
    Libc.memmove(to, from, n)
  end

  # Copies `n` bytes, which the two places do not share. A short run, as
  # most Strings are, needs no call: its first and its last bytes go in as
  # words, which can overlap.
  #: (ptr, ptr, word) -> void
  def zr_copy_bytes(to, from, n)
    if n > 32
      zr_memcpy(to, from, n)
    elsif n > 16
      Machine.store64(to, 0, Machine.load64(from, 0))
      Machine.store64(to, 8, Machine.load64(from, 8))
      Machine.store64(to + (n - 16), 0, Machine.load64(from + (n - 16), 0))
      Machine.store64(to + (n - 16), 8, Machine.load64(from + (n - 16), 8))
    elsif n >= 8
      Machine.store64(to, 0, Machine.load64(from, 0))
      Machine.store64(to + (n - 8), 0, Machine.load64(from + (n - 8), 0))
    elsif n >= 4
      Machine.store32(to, 0, Machine.load32(from, 0))
      Machine.store32(to + (n - 4), 0, Machine.load32(from + (n - 4), 0))
    elsif n > 0
      Machine.store8(to, 0, Machine.load8(from, 0))
      Machine.store8(to + (n >> 1), 0, Machine.load8(from + (n >> 1), 0))
      Machine.store8(to + (n - 1), 0, Machine.load8(from + (n - 1), 0))
    end
  end

  # Writes the ASCII character `c` to `n` bytes.
  #: (ptr, word, word) -> void
  def zr_fill_bytes(to, c, n)
    row = c * 0x0101010101010101
    while n >= 8
      Machine.store64(to, 0, row)
      to += 8
      n -= 8
    end
    while n > 0
      Machine.store8(to, 0, Machine.i8(c))
      to += 1
      n -= 1
    end
  end

  # The first ASCII character `c` between `p` and `stop`, or `stop`. In the
  # eight bytes that `^` makes zero where they are `c`, a borrow marks the
  # first zero byte.
  #: (ptr, ptr, word) -> ptr
  def zr_find_byte(p, stop, c)
    row = c * 0x0101010101010101
    while p + 8 <= stop
      w = Machine.load64(p, 0) ^ row
      hit = Machine.sub_wrap(w, 0x0101010101010101) & (w ^ (0 - 1)) & Machine.word(0x8080808080808080)
      if hit != 0
        return p + (Machine.ctz(hit) >> 3)
      end
      p += 8
    end
    while p < stop && Machine.u8(Machine.load8(p, 0)) != c
      p += 1
    end
    p
  end

  # Copies `n` words, which the two places do not share. The few that most
  # Arrays have need no call.
  #: (ptr, ptr, word) -> void
  def zr_copy_words(to, from, n)
    if n > 4
      zr_memcpy(to, from, n * 8)
    elsif n > 0
      last = (n * 8) - 8
      Machine.store64(to, 0, Machine.load64(from, 0))
      Machine.store64(to + last, 0, Machine.load64(from + last, 0))
      if n > 2
        Machine.store64(to, 8, Machine.load64(from, 8))
        Machine.store64(to, 16, Machine.load64(from, 16))
      end
    end
  end

  # Stops a core method that gets a case it does not support. It raises a
  # NotImplementedError that gives the case, and never returns a wrong
  # result. A program can rescue it, as it can rescue ruby's error on a
  # platform that does not have the feature.
  #: (value) -> value
  def zr_unimplemented(what)
    zr_raise_stop(zr_core_class(Machine.id(:NotImplementedError)), what)
  end

  # For a call that this OS does not have. Raises the NotImplementedError
  # that rb_notimplement raises: `<name>() function is unimplemented on
  # this machine`.
  #: (ptr, word) -> value
  def zr_notimplement(name, len)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, name, len)
    zr_buf_push(b, Machine.bytes("() function is unimplemented on this machine"), 44)
    zr_raise_buf(zr_core_class(Machine.id(:NotImplementedError)), b)
  end

  # For a ruby feature that this runtime has no file for. Raises a
  # LoadError that gives the feature, so that a library's
  # `rescue LoadError` around an optional require still runs.
  #: (value) -> value
  def zr_unloadable(what)
    zr_raise_stop(zr_core_class(Machine.id(:LoadError)), what)
  end

  #: (value, value) -> value
  def zr_raise_stop(klass, what)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_str(b, what)
    zr_buf_push(b, Machine.bytes(" is not implemented yet"), 23)
    zr_raise_buf(klass, b)
  end
end
