module Zr::Kern
  # The table of a Hash: where its pairs are, and how a key is found. The
  # methods of Hash are in lib/zr/runtime/kernel/hash.rb.
  #
  # The pairs are entries in insertion order. An entry has the key, the
  # value and the hash code of the key. A deleted entry has undef as its
  # key, and it keeps its place until the entries move.
  #
  # The entries of a small Hash are in its cell: HASH_CELL_PAIRS in the cell
  # that a Hash takes first, and HASH_SMALL in the larger cell of a literal
  # or a copy with that many. A Hash that outgrows its cell has them in a
  # block of its own. While there is room for HASH_SMALL entries or fewer, a
  # search goes over them in order.
  #
  # A larger table has an index after its entries: a word of four bytes for
  # each half of an entry's room, a power of two in all. A word is 0, or it
  # has the number of an entry, counted from 1, in its low bits (as many as
  # the index has places) and the bits of that entry's code above those. A
  # search starts at the place that the low bits of the code name. It goes
  # on to the next place until it finds the key or a 0. Because of the
  # code's bits in the word, it seldom reads an entry of another key. The
  # word of a deleted entry stays, so a search goes on past it.
  class RHash < Layout
    attr_reader :basic #: RBasic
    attr_accessor :entries #: ptr
    # The default value, or the default proc under FL_HASH_PROC.
    attr_accessor :ifnone #: value
    # The entries in use, the deleted ones too, and how many are live.
    attr_accessor :len #: u32
    attr_accessor :live #: u32
    # The entries that there is room for.
    attr_accessor :cap #: u32
    # No entry before this one is live (zr_hash_first).
    attr_accessor :first #: u32
    # How many iterations of the Hash run now.
    attr_accessor :iter #: u32
    # Counts the changes that give an entry another place. A key's own
    # `hash` and `eql?` can change the table, and by this a search that ran
    # them sees that it must start again (CRuby's st "rebuilt" check).
    attr_accessor :gen #: u32
  end

  class HEntry < Layout
    attr_accessor :key #: value
    attr_accessor :value #: value
    attr_accessor :hash #: word
  end

  T_HASH = 8
  G_HASH = 30
  FL_HASH_PROC = 1 << 32

  HASH_CELL_PAIRS = 3
  HASH_SMALL = 8
  HASH_SIZE = RHash.size + (HASH_CELL_PAIRS * HEntry.size)
  HASH_WIDE_SIZE = RHash.size + (HASH_SMALL * HEntry.size)
  # The numbers of more entries do not fit into the words of an index.
  HASH_MOST = 1 << 31
  # 3 * HASH_THIRD is 1, modulo 2**64.
  HASH_THIRD = -6148914691236517205

  # The result of a search when a key's own `hash` or `eql?` raised. The
  # exception is pending in the task, and the search returns this in place
  # of an entry.
  HASH_RAISED = 1

  # The result of a quick search (zr_hash_quick) that cannot answer for the
  # key, since Ruby code can have to run. zr_hash_entry_any answers then.
  HASH_OTHER = 2

  # The return values of zr_key_eql.
  KEY_DIFFERENT = 0
  KEY_SAME = 1
  KEY_RAISED = 2

  # --- the memory of a table ------------------------------------------------

  #: () -> value
  def zr_hash_new
    zr_hash_start(zr_alloc(T_HASH, zr_global(G_HASH), HASH_SIZE), HASH_CELL_PAIRS)
  end

  # A new Hash with room for `n` pairs, if memory has it. Without it the
  # Hash is small, and the pair that finds no room raises NoMemoryError.
  #: (word) -> value
  def zr_hash_new_for(n)
    flags = T_HASH | zr_hash_ar_flags(n)
    if n > HASH_CELL_PAIRS && n <= HASH_SMALL
      return zr_hash_start(zr_alloc(flags, zr_global(G_HASH), HASH_WIDE_SIZE), HASH_SMALL)
    end
    h = zr_hash_start(zr_alloc(flags, zr_global(G_HASH), HASH_SIZE), HASH_CELL_PAIRS)
    zr_hash_reserve(h, n)
    h
  end

  # The same for the core library: a Hash of the class `klass`.
  #: (value, value) -> value
  def zr_hash_new_for_m(klass, n)
    h = zr_hash_new_for(zr_fix2long(n))
    RBasic[h].klass = klass
    h
  end

  # The same for a caller that writes the `n` entries itself, so the room
  # must be there. It is for a count that the program's text gives.
  #: (word) -> value
  def zr_hash_new_filled(n)
    h = zr_hash_new_for(n)
    if n > RHash[h].cap
      zr_hash_resize(h, zr_hash_cap_for(n))
    end
    h
  end

  # Writes the fields of the new cell `h`, which has room for `room` pairs.
  #: (value, word) -> value
  def zr_hash_start(h, room)
    RHash[h].ifnone = Machine.value(QNIL)
    RHash[h].iter = 0
    RHash[h].gen = 0
    zr_hash_reset(h, room)
    h
  end

  # Starts an empty table in the cell of `h`.
  #: (value, word) -> void
  def zr_hash_reset(h, room)
    RHash[h].entries = zr_hash_inside(h)
    RHash[h].len = 0
    RHash[h].live = 0
    RHash[h].cap = room
    RHash[h].first = 0
  end

  # The entries in the cell of `h`.
  #: (value) -> ptr
  def zr_hash_inside(h)
    Machine.ptr(h) + RHash.size
  end
  inline :zr_hash_inside

  # The pairs that the cell of `h` has room for.
  #: (value) -> word
  def zr_hash_room(h)
    zr_cell_bytes(h) < HASH_WIDE_SIZE ? HASH_CELL_PAIRS : HASH_SMALL
  end

  # Whether the entries of `h` are in a block of their own.
  #: (value) -> bool
  def zr_hash_block_p(h)
    RHash[h].entries != zr_hash_inside(h)
  end
  inline :zr_hash_block_p

  # The bytes of a block with room for `cap` entries, with its index.
  #: (word) -> word
  def zr_hash_block_bytes(cap)
    (cap * HEntry.size) + (cap > HASH_SMALL ? cap * 8 : 0)
  end

  # The bytes that `h` has outside its cell.
  #: (value) -> word
  def zr_hash_outside(h)
    zr_hash_block_p(h) ? zr_hash_block_bytes(RHash[h].cap) : 0
  end

  # The entry with the number `i`, counted from 0.
  #: (value, word) -> ptr
  def zr_hash_at(h, i)
    RHash[h].entries + (i * HEntry.size)
  end
  inline :zr_hash_at

  # The number of the entry `e` of `h`. The distance is a whole number of
  # entries, so a division by three is a multiplication by its inverse.
  #: (value, ptr) -> word
  def zr_hash_number(h, e)
    Machine.mul_wrap(Machine.word((e - RHash[h].entries) >> 3), HASH_THIRD)
  end

  # Whether the entry `e` is not deleted.
  #: (ptr) -> bool
  def zr_hash_live_p(e)
    HEntry[e].key != QUNDEF
  end
  inline :zr_hash_live_p

  # A deleted entry has only immediates, which zr_mark passes over.
  #: (value) -> void
  def zr_mark_hash(h)
    zr_mark(RHash[h].ifnone)
    flags = RBasic[h].flags
    if (flags & FL_WEAK) != 0
      return
    end
    keys = (flags & FL_WEAKKEY) == 0
    e = RHash[h].entries
    stop = e + (RHash[h].len * HEntry.size)
    while e < stop
      if keys
        zr_mark(HEntry[e].key)
      end
      zr_mark(HEntry[e].value)
      e += HEntry.size
    end
  end

  # Gives the block of `h` back, and starts an empty table in the cell.
  #: (value) -> void
  def zr_hash_release(h)
    if zr_hash_block_p(h)
      zr_sized_xfree(RHash[h].entries, zr_hash_block_bytes(RHash[h].cap))
    end
    zr_hash_reset(h, zr_hash_room(h))
    RHash[h].gen = RHash[h].gen + 1
  end

  # Gives `h` room for `n` pairs, before they come. Returns false, and
  # changes nothing, when memory has none.
  #: (value, word) -> bool
  def zr_hash_reserve(h, n)
    if n <= RHash[h].cap
      return true
    end
    cap = zr_hash_cap_for(n)
    if cap > HASH_MOST || !zr_memory_p(zr_hash_block_bytes(cap))
      return false
    end
    zr_hash_resize(h, cap)
    true
  end

  # Makes room for one more entry in a table that has none left. Deleted
  # entries give their places, if they are half of the table or a small
  # table has one. Otherwise the table grows to two times its pairs, or
  # this returns false when memory has no room for that.
  #: (value) -> bool
  def zr_hash_grow(h)
    live = RHash[h].live
    cap = RHash[h].cap
    if live * 2 > cap && (cap > HASH_SMALL || live == cap)
      return zr_hash_reserve(h, live * 2)
    end
    zr_hash_pack(h)
    zr_hash_reindex(h)
    true
  end

  # Moves the live entries together. The index is not valid after this.
  #: (value) -> void
  def zr_hash_pack(h)
    to = RHash[h].entries
    from = to
    stop = from + (RHash[h].len * HEntry.size)
    while from < stop
      if zr_hash_live_p(from)
        if from != to
          zr_hash_move(to, from)
        end
        to += HEntry.size
      end
      from += HEntry.size
    end
    RHash[h].len = RHash[h].live
    RHash[h].first = 0
    RHash[h].gen = RHash[h].gen + 1
  end

  # Copies the entry at `from` to `to`.
  #: (ptr, ptr) -> void
  def zr_hash_move(to, from)
    HEntry[to].key = HEntry[from].key
    HEntry[to].value = HEntry[from].value
    HEntry[to].hash = HEntry[from].hash
  end
  inline :zr_hash_move

  # Moves the table to a block with room for `cap` pairs, which is more than
  # it has room for now.
  #: (value, word) -> void
  def zr_hash_resize(h, cap)
    if RHash[h].live != RHash[h].len
      zr_hash_pack(h)
    end
    from = RHash[h].entries
    if zr_hash_block_p(h)
      RHash[h].entries = zr_sized_xrealloc(from, zr_hash_block_bytes(RHash[h].cap), zr_hash_block_bytes(cap))
      RHash[h].cap = cap
    else
      zr_hash_block_new(h, cap)
      zr_copy_words(RHash[h].entries, from, RHash[h].len * (HEntry.size / 8))
    end
    RHash[h].gen = RHash[h].gen + 1
    zr_hash_reindex(h)
  end

  # The room of the smallest block for `n` pairs.
  #: (word) -> word
  def zr_hash_cap_for(n)
    cap = HASH_SMALL
    while cap < n
      cap *= 2
    end
    cap
  end

  # Gives `h` a new block with room for `cap` pairs. The caller writes the
  # entries and the index.
  #: (value, word) -> void
  def zr_hash_block_new(h, cap)
    RHash[h].entries = zr_xmalloc(zr_hash_block_bytes(cap))
    RHash[h].cap = cap
    zr_own(h)
  end

  # Puts a copy of the table of `from` in place of that of `h`.
  #: (value, value) -> void
  def zr_hash_copy_table(h, from)
    zr_hash_release(h)
    live = RHash[from].live
    if live > zr_hash_ar_bound(h)
      RBasic[h].flags = RBasic[h].flags | FL_HASH_ST
    end
    if live > RHash[h].cap
      zr_hash_block_new(h, zr_hash_cap_for(live))
    end
    cap = RHash[h].cap
    RHash[h].live = live
    if cap > HASH_SMALL && cap == RHash[from].cap
      # The codes and the places are the same, so the index is too.
      n = RHash[from].len
      zr_memcpy(RHash[h].entries, RHash[from].entries, n * HEntry.size)
      zr_memcpy(zr_hash_at(h, cap), zr_hash_at(from, cap), cap * 8)
      RHash[h].len = n
      RHash[h].first = RHash[from].first
    else
      zr_hash_copy_live(RHash[h].entries, from)
      RHash[h].len = live
      zr_hash_reindex(h)
    end
    zr_write_barrier_all(h)
  end

  # A new Hash with a copy of the table of `from`, and nothing else of it.
  # undef when memory has no room for a large one.
  #: (value) -> value
  def zr_hash_new_copy(from)
    n = RHash[from].live
    if n > HASH_SMALL && !zr_memory_made_p(zr_hash_outside(from))
      return zr_no_memory()
    end
    h = zr_hash_new_for(n > HASH_SMALL ? 0 : n)
    if n > HASH_SMALL || n != RHash[from].len
      zr_hash_copy_table(h, from)
      return h
    end
    e = RHash[from].entries
    to = RHash[h].entries
    stop = e + (n * HEntry.size)
    while e < stop
      zr_hash_move(to, e)
      e += HEntry.size
      to += HEntry.size
    end
    zr_hash_filled(h, n)
  end

  # Copies the live entries of `from` to `to`.
  #: (ptr, value) -> void
  def zr_hash_copy_live(to, from)
    e = RHash[from].entries
    stop = e + (RHash[from].len * HEntry.size)
    while e < stop
      if zr_hash_live_p(e)
        zr_hash_move(to, e)
        to += HEntry.size
      end
      e += HEntry.size
    end
  end

  # Moves the table of `from`, a new Hash that no program sees, to `h` in
  # place of its own.
  #: (value, value) -> void
  def zr_hash_take_table(h, from)
    if zr_hash_block_p(from)
      zr_hash_release(h)
      zr_own(h)
      RHash[h].entries = RHash[from].entries
      RHash[h].cap = RHash[from].cap
      RHash[h].len = RHash[from].len
      RHash[h].live = RHash[from].live
      zr_hash_reset(from, HASH_CELL_PAIRS)
      zr_write_barrier_all(h)
    else
      zr_hash_copy_table(h, from)
    end
  end

  # --- the index --------------------------------------------------------------

  # Makes the index of a table that has one. Its entries are all live.
  #: (value) -> void
  def zr_hash_reindex(h)
    cap = RHash[h].cap
    if cap <= HASH_SMALL
      return
    end
    e = RHash[h].entries
    index = zr_hash_at(h, cap)
    Libc.memset(index, Machine.i32(0), cap * 8)
    n = RHash[h].len
    i = 0
    while i < n
      i += 1
      zr_hash_index_put(index, (cap * 2) - 1, HEntry[e].hash, i)
      e += HEntry.size
    end
  end

  # Writes the word of entry `n`, counted from 1, with the code `code`.
  # `mask` is the number of the last place of the index.
  #: (ptr, word, word, word) -> void
  def zr_hash_index_put(index, mask, code, n)
    i = code & mask
    while Machine.u32(Machine.load32(index + (i * 4), 0)) != 0
      i = (i + 1) & mask
    end
    Machine.store32(index + (i * 4), 0, Machine.i32((code - (code & mask)) | n))
  end

  # Whether the word `w` of an index can be that of an entry with the code
  # `code`: the bits above the entry's number are those of the code.
  #: (word, word, word) -> bool
  def zr_hash_word_p(w, code, mask)
    Machine.u32(Machine.i32(w ^ code)) <= mask
  end
  inline :zr_hash_word_p

  # --- hash codes ---------------------------------------------------------------

  # Mixes a word into a hash code.
  #: (word) -> word
  def zr_hash_mix(x)
    x = Machine.mul_wrap(x ^ (x >> 31), 7046029254386353131)
    x ^ (x >> 29)
  end

  # Mixes two words into one: the two halves of their product, joined.
  #: (word, word) -> word
  def zr_hash_fold(x, y)
    low, high = Machine.umul_add(x, y, 0, 0)
    Machine.word(low ^ high)
  end
  inline :zr_hash_fold

  # The table keeps a code for each key: a word from 0 to HASH_CODE_MASK. A
  # key that is found by its word gets it with one multiplication (fold). What
  # its `hash` returns to a program is another number of the same 63 bits, which
  # zr_hash_of_code makes from the code. zr_code_of_hash goes the way back, and
  # mixes what a program's own `hash` returned. So a key whose `hash` is
  # `1.hash` has the code of the key 1, as in CRuby.
  HASH_CODE_MASK = 9223372036854775807
  HASH_FACTOR = 7046029254386353131

  # HASH_FACTOR * HASH_INVERSE is 1, modulo 2**63.
  HASH_INVERSE = 1018231460777725123

  # The bits of a code that count when codes are joined (zr_hash_join).
  HASH_JOINED = 72057594037927935

  # The two random words that all hash codes start from. Thus they are
  # different in each run, as in ruby, and a program cannot depend on one or
  # choose many keys with the same code.
  #: () -> ptr
  def zr_hash_seed
    Machine.static(:hash_seed, 16)
  end

  #: () -> word
  def zr_hash_seed_word
    Machine.load64(zr_hash_seed(), 0)
  end

  #: () -> void
  def zr_hash_seed_init
    word = Machine.shl_wrap(zr_os_random(), 32) | zr_os_random()
    Machine.store64(zr_hash_seed(), 0, word)
    Machine.store64(zr_hash_seed(), 8, zr_hash_fold(word ^ 7046029254386353131, word ^ 1469598103934665603))
  end

  # Hashes `n` bytes, two words at a time, as wyhash does. The last two
  # words can have bytes again that came before, and a text of 16 bytes or
  # fewer is only those two. So no loop goes over single bytes. The length
  # is part of the code, so a text and the same text with zero bytes after
  # it are different.
  #: (ptr, word) -> word
  def zr_bytes_hash(p, n)
    x = Machine.load64(zr_hash_seed(), 0)
    y = Machine.load64(zr_hash_seed(), 8) ^ n
    if n > 16
      last = p + (n - 16)
      while p < last
        x = zr_hash_fold(Machine.load64(p, 0) ^ y, Machine.load64(p, 8) ^ x)
        p += 16
      end
      return zr_hash_fold(Machine.load64(last, 0) ^ y, Machine.load64(last, 8) ^ x)
    end
    if n >= 8
      return zr_hash_fold(Machine.load64(p, 0) ^ y, Machine.load64(p + (n - 8), 0) ^ x)
    end
    if n >= 4
      return zr_hash_fold(Machine.u32(Machine.load32(p, 0)) ^ y, Machine.u32(Machine.load32(p + (n - 4), 0)) ^ x)
    end
    if n == 0
      return zr_hash_fold(y, x)
    end
    ends = Machine.u8(Machine.load8(p, 0)) | (Machine.u8(Machine.load8(p + (n - 1), 0)) << 16)
    zr_hash_fold(ends ^ (Machine.u8(Machine.load8(p + (n >> 1), 0)) << 8) ^ y, x)
  end

  # The code of the word `x`.
  #: (word) -> word
  def zr_hash_word_code(x)
    Machine.word(Machine.ptr(zr_hash_fold(x ^ zr_hash_seed_word(), HASH_FACTOR)) >> 1)
  end
  inline :zr_hash_word_code

  # What `hash` returns for a value with the code `code`.
  #: (word) -> value
  def zr_hash_of_code(code)
    x = Machine.mul_wrap(code ^ (code >> 32), HASH_INVERSE) & HASH_CODE_MASK
    Machine.value(Machine.shl_wrap(x ^ (x >> 32), 1) | 1)
  end

  # The code of a key whose `hash` returned the fixnum `hash`.
  #: (value) -> word
  def zr_code_of_hash(hash)
    x = Machine.word(Machine.ptr(Machine.word(hash)) >> 1)
    x = Machine.mul_wrap(x ^ (x >> 32), HASH_FACTOR) & HASH_CODE_MASK
    x ^ (x >> 32)
  end

  # Joins the code of one more part to `h`, which has the parts so far.
  #: (word, word) -> word
  def zr_hash_join(h, code)
    ((h * 31) + (code & HASH_JOINED)) & HASH_JOINED
  end
  inline :zr_hash_join

  # The same for the core library, which has the `hash` of the part.
  #: (value, value) -> value
  def zr_hash_join_m(h, hash)
    zr_fix(zr_hash_join(zr_fix2long(h), zr_code_of_hash(hash)))
  end

  # The code of the `len` bytes at `bytes`.
  #: (ptr, word) -> word
  def zr_bytes_code(bytes, len)
    Machine.word(Machine.ptr(zr_bytes_hash(bytes, len)) >> 1)
  end

  # The code of a String: its bytes', and its encoding's when not all of them
  # are ASCII (rb_str_hash).
  #: (value) -> word
  def zr_str_code(s)
    code = zr_bytes_code(RString[s].ptr, RString[s].len)
    if zr_str_ascii_only(s) || RString[s].len == 0
      return code
    end
    code ^ (zr_str_encoding_index(s) + 1)
  end

  # The code of a value that needs no Ruby code for it: what is no cell, a
  # String, a Float and a Regexp. Any other gets the code of its address.
  #: (value) -> word
  def zr_value_code(key)
    if zr_special_p(key)
      return zr_word_code(key)
    end
    t = zr_type(key)
    if t == T_STRING
      return zr_str_code(key)
    end
    if t == T_FLOAT
      # -0.0 is eql? to 0.0, which is no cell.
      d = zr_float_value(key)
      return d == Machine.f64(0) ? zr_word_code(Machine.value(FLONUM_ZERO)) : zr_hash_word_code(Machine.word(Machine.ptr(Machine.bits(d))))
    end
    if t == T_REGEXP
      return zr_hash_word_code(zr_value_code(RRegexp[key].source) ^ RRegexp[key].options)
    end
    zr_word_code(key)
  end

  # What `hash` returns for such a value.
  #: (value) -> value
  def zr_value_hash(key)
    zr_hash_of_code(zr_value_code(key))
  end

  # Whether `h` finds `key` by its word: a key that is no cell, and each key
  # under compare_by_identity.
  #: (value, value) -> bool
  def zr_hash_by_word_p(h, key)
    zr_special_p(key) || (RBasic[h].flags & FL_IDENTITY) != 0
  end
  inline :zr_hash_by_word_p

  # The code of a key that a table finds by its word.
  #: (value) -> word
  def zr_word_code(key)
    zr_hash_word_code(Machine.word(key))
  end

  # Writes the table's code of a key to `out`: from the value itself when it
  # needs no Ruby code, else from the object's own `hash`. Returns false
  # when that raised, with the exception pending.
  #: (value, value, ptr) -> bool
  def zr_key_hash(h, key, out)
    if zr_hash_by_word_p(h, key)
      Machine.store64(out, 0, zr_word_code(key))
      return true
    end
    # any_hash: a String hashes with no send, whatever its class.
    t = zr_type(key)
    if t == T_STRING || t == T_FLOAT || (t == T_REGEXP && zr_basic_method_p(key, Machine.id(:hash)))
      Machine.store64(out, 0, zr_value_code(key))
      return true
    end
    # Kernel#hash gives the code of the object's id, or a bignum's own hash.
    if zr_key_builtin_p(key, Machine.id(:hash), Machine.addr(:zr_obj_hash))
      Machine.store64(out, 0, zr_big_p(key) ? zr_code_of_hash(zr_big_hash(key)) : zr_obj_id_code(key))
      return true
    end
    r = Machine.value(QNIL)
    if t == T_ARRAY && zr_basic_method_p(key, Machine.id(:hash)) && !zr_trace_sends_p()
      r = zr_ary_leaf_hash(key)
    end
    if r == QNIL
      r = zr_hash_fold_int(zr_send(key, Machine.id(:hash), 0, 0))
      if r == QUNDEF
        return false
      end
    end
    Machine.store64(out, 0, zr_code_of_hash(r))
    true
  end

  # What a `hash` method gave, as a fixnum (obj_any_hash): a bignum folds
  # through its own hash, and any other value that is no fixnum converts
  # with to_int (rb_to_int). Undef stays, and so does an error on the way.
  #: (value) -> value
  def zr_hash_fold_int(r)
    while r != QUNDEF && !zr_fixnum_p(r)
      if zr_big_p(r)
        r = zr_send(r, Machine.id(:hash), 0, 0)
      elsif zr_float_p(r)
        r = zr_send(r, Machine.id(:to_int), 0, 0)
      else
        r = zr_to_int(r)
      end
    end
    r
  end

  # Whether `key`'s method `mid` is the builtin at `builtin`. The table's
  # own identity rule already gives the same result as that builtin.
  #: (value, word, ptr) -> bool
  def zr_key_builtin_p(key, mid, builtin)
    e = zr_find_method(zr_class_of(key), mid)
    e != 0 && MEntry[e].fn == builtin
  end

  # CRuby's rb_hash: a Symbol, a fixnum, true, false, nil, a String, a
  # Bignum or a Float hashes without a send, even when its class redefines
  # `hash`. Anything else answers its own `hash`, folded to a fixnum.
  #: (value) -> value
  def zr_rb_hash(v)
    if zr_big_p(v)
      return zr_big_hash(v)
    end
    if zr_special_p(v) || zr_float_p(v) || zr_type(v) == T_STRING
      return zr_value_hash(v)
    end
    # rb_check_funcall_basic_kw: Kernel#hash itself, called directly,
    # while no TracePoint hears the call it would make.
    e = zr_find_method(zr_box_view(zr_class_of(v)), Machine.id(:hash))
    if e != 0 && MEntry[e].fn == Machine.addr(:zr_obj_hash) && !zr_trace_sends_p()
      return zr_obj_hash(v, 0, 0, Machine.value(QNIL), Machine.value(QNIL))
    end
    zr_hash_fold_int(zr_send(v, Machine.id(:hash), 0, 0))
  end

  # Whether `v` hashes with no call, and cannot reach another object: a value
  # that is no cell, a Float or a String.
  #: (value) -> bool
  def zr_leaf_code_p(v)
    zr_special_p(v) || zr_type(v) == T_STRING || zr_type(v) == T_FLOAT
  end
  inline :zr_leaf_code_p

  # What Array#hash returns for the Array `a` (lib/zr/runtime/core/array.rb)
  # if that needs no Ruby code (zr_quiet_hash). Else nil.
  #: (value) -> value
  def zr_ary_leaf_hash(a)
    zr_quiet_hash(RArray[a].len, RArray[a].ptr, 1)
  end

  # What Array#hash returns for the `n` values at `p`, if the `hash` of each
  # needs no Ruby code: that of a leaf (zr_leaf_code_p), Kernel's, or
  # with `deep` Array's of an Array of such values. Else nil. No value reaches
  # itself then, so this needs no recursion guard.
  #: (word, ptr, word) -> value
  def zr_quiet_hash(n, p, deep)
    h = 7
    i = 0
    while i < n
      v = Machine.value(Machine.load64(p + (i * 8), 0))
      code = 0
      if zr_leaf_code_p(v)
        code = zr_value_code(v)
      elsif zr_trace_sends_p()
        return Machine.value(QNIL)
      elsif zr_key_builtin_p(v, Machine.id(:hash), Machine.addr(:zr_obj_hash))
        code = zr_big_p(v) ? zr_code_of_hash(zr_big_hash(v)) : zr_obj_id_code(v)
      elsif deep != 0 && zr_type(v) == T_ARRAY && zr_basic_method_p(v, Machine.id(:hash))
        inner = zr_quiet_hash(RArray[v].len, RArray[v].ptr, 0)
        return inner if inner == QNIL
        code = zr_code_of_hash(inner)
      else
        return Machine.value(QNIL)
      end
      h = zr_hash_join(h, code)
      i += 1
    end
    zr_fix(h)
  end

  # --- equal keys -----------------------------------------------------------------

  # Whether two keys are the same key. It uses `eql?` for the builtin types
  # here, the object's own `eql?` for an object with an ivar table (Struct,
  # Data and the program's classes) and for any key whose class has one,
  # and identity for all others. An `eql?` that raises gives KEY_RAISED,
  # with the exception pending.
  #: (value, value) -> word
  def zr_key_eql(a, b)
    if a == b
      return KEY_SAME
    end
    # rb_eql(a, b): the key looked up decides. A Float, an immediate, a
    # String, an Array and a Regexp answer by their builtin eql?, which
    # is false for a key of another type; any other key's own eql? runs,
    # whatever the stored key is.
    if zr_float_p(a)
      return zr_float_p(b) && zr_float_value(a) == zr_float_value(b) ? KEY_SAME : KEY_DIFFERENT
    end
    if zr_special_p(a)
      return KEY_DIFFERENT
    end
    # rb_any_cmp: two plain Strings never send it.
    if RBasic[a].klass == zr_global(G_STRING) && zr_plain_str_p(b)
      return zr_key_eql_str(a, b)
    end
    t = zr_type(a)
    if (t == T_STRING || t == T_ARRAY || t == T_REGEXP) && zr_basic_method_p(a, Machine.id(:eql?))
      return zr_key_eql_type(a, b, t)
    end
    # Kernel#eql? is identity, which the first check already did. Any
    # other eql? belongs to the key, for all types of object.
    if zr_key_builtin_p(a, Machine.id(:eql?), Machine.addr(:zr_obj_eql_p))
      return KEY_DIFFERENT
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(b))
    r = zr_send(a, Machine.id(:eql?), 1, slot)
    if r == QUNDEF
      return KEY_RAISED
    end
    r != QNIL && r != QFALSE ? KEY_SAME : KEY_DIFFERENT
  end

  # The builtin eql? of two Strings.
  #: (value, value) -> word
  def zr_key_eql_str(a, b)
    zr_bytes_eq(RString[a].ptr, RString[a].len, RString[b].ptr, RString[b].len) && zr_str_comparable(a, b) ? KEY_SAME : KEY_DIFFERENT
  end

  # The builtin eql? of the String, Array or Regexp `a`, of type `t`.
  #: (value, value, word) -> word
  def zr_key_eql_type(a, b, t)
    if zr_special_p(b) || t != zr_type(b)
      return KEY_DIFFERENT
    end
    if t == T_STRING
      return zr_key_eql_str(a, b)
    end
    if t == T_ARRAY
      if RArray[a].len != RArray[b].len
        return KEY_DIFFERENT
      end
      # The same two Arrays found again inside their own comparison is a
      # recursion, and the result is equal (rb_exec_recursive_paired).
      if zr_guard_enter_paired(a, b, Machine.id(:eql?))
        return KEY_SAME
      end
      same = zr_key_eql_elements(a, b)
      zr_guard_leave(a, Machine.id(:eql?))
      return same
    end
    RRegexp[a].options == RRegexp[b].options ? zr_key_eql(RRegexp[a].source, RRegexp[b].source) : KEY_DIFFERENT
  end

  # Whether two Arrays of the same length contain the same keys, element
  # by element. Each step reads the lengths again, because an `eql?` can
  # change either Array.
  #: (value, value) -> word
  def zr_key_eql_elements(a, b)
    i = 0
    while i < RArray[a].len
      if i >= RArray[b].len
        return KEY_DIFFERENT
      end
      same = zr_key_eql(zr_ary_at(a, i), zr_ary_at(b, i))
      if same != KEY_SAME
        return same
      end
      i += 1
    end
    KEY_SAME
  end

  # --- a key's entry ----------------------------------------------------------------

  # The live entry of `key`, 0 when there is none, or HASH_RAISED. An empty
  # Hash asks the key for nothing.
  #: (value, value) -> ptr
  def zr_hash_entry(h, key)
    e = zr_hash_quick(h, key)
    e == HASH_OTHER ? zr_hash_entry_any(h, key) : e
  end

  # The same for a key that no Ruby code runs for: one that `h` finds by its
  # word, or a plain String. HASH_OTHER for any other key.
  #: (value, value) -> ptr
  def zr_hash_quick(h, key)
    if zr_hash_by_word_p(h, key)
      return zr_hash_find_word(h, key)
    end
    if zr_plain_str_p(key)
      return zr_hash_find_text(h, key, zr_str_code(key))
    end
    Machine.ptr(HASH_OTHER)
  end

  # zr_hash_entry for any key.
  #: (value, value) -> ptr
  def zr_hash_entry_any(h, key)
    if RHash[h].live == 0
      return 0
    end
    zr_hash_entry_hashed(h, key)
  end

  # zr_hash_entry for a deletion and for a Set, whose lookups in ruby ask a
  # key for its `hash` also when the table is empty.
  #: (value, value) -> ptr
  def zr_hash_entry_asked(h, key)
    e = zr_hash_quick(h, key)
    e == HASH_OTHER ? zr_hash_entry_hashed(h, key) : e
  end

  #: (value, value) -> ptr
  def zr_hash_entry_hashed(h, key)
    code = Machine.slot(8)
    unless zr_key_hash(h, key, code)
      return Machine.ptr(HASH_RAISED)
    end
    zr_hash_find_any(h, key, Machine.load64(code, 0))
  end

  # The entry of `key` for a caller that has its code (zr_key_hash).
  #: (value, value, word) -> ptr
  def zr_hash_find(h, key, code)
    if zr_hash_by_word_p(h, key)
      return zr_hash_find_word(h, key)
    end
    if zr_plain_str_p(key)
      e = zr_hash_find_text(h, key, code)
      if e != HASH_OTHER
        return e
      end
    end
    zr_hash_find_any(h, key, code)
  end

  # The entry of a key that `h` finds by its word.
  #: (value, value) -> ptr
  def zr_hash_find_word(h, key)
    e = RHash[h].entries
    cap = RHash[h].cap
    if cap <= HASH_SMALL
      stop = e + (RHash[h].len * HEntry.size)
      while e < stop
        if HEntry[e].key == key
          return e
        end
        e += HEntry.size
      end
      return Machine.word(key) == FLONUM_ZERO ? zr_hash_find_zero(h) : Machine.ptr(0)
    end
    index = e + (cap * HEntry.size)
    mask = (cap * 2) - 1
    code = zr_word_code(key)
    i = code & mask
    while true
      w = Machine.u32(Machine.load32(index + (i * 4), 0))
      if w == 0
        return Machine.word(key) == FLONUM_ZERO ? zr_hash_find_zero(h) : Machine.ptr(0)
      end
      if zr_hash_word_p(w, code, mask)
        at = e + (((w & mask) - 1) * HEntry.size)
        if HEntry[at].key == key
          return at
        end
      end
      i = (i + 1) & mask
    end
    0
  end

  # The entry of 0.0 in a Hash without that key. It can have -0.0, which is
  # another object and eql? to 0.0.
  #: (value) -> ptr
  def zr_hash_find_zero(h)
    if (RBasic[h].flags & FL_IDENTITY) != 0
      return 0
    end
    at = Machine.slot(8)
    Machine.store64(at, 0, 0)
    code = zr_word_code(Machine.value(FLONUM_ZERO))
    while true
      e = zr_hash_next(h, code, at)
      if e == 0 || (zr_float_p(HEntry[e].key) && zr_float_value(HEntry[e].key) == Machine.f64(0))
        return e
      end
    end
    0
  end
  slow :zr_hash_find_zero

  # The entry of the plain String `key`. Its bytes answer for it, so no Ruby
  # code runs. HASH_OTHER when an entry with the same code has another type
  # of key.
  #: (value, value, word) -> ptr
  def zr_hash_find_text(h, key, code)
    e = RHash[h].entries
    cap = RHash[h].cap
    if cap <= HASH_SMALL
      stop = e + (RHash[h].len * HEntry.size)
      while e < stop
        if HEntry[e].hash == code
          same = zr_hash_text_p(HEntry[e].key, key)
          if same != KEY_DIFFERENT
            return same == KEY_SAME ? e : Machine.ptr(HASH_OTHER)
          end
        end
        e += HEntry.size
      end
      return 0
    end
    index = e + (cap * HEntry.size)
    mask = (cap * 2) - 1
    i = code & mask
    while true
      w = Machine.u32(Machine.load32(index + (i * 4), 0))
      if w == 0
        return 0
      end
      if zr_hash_word_p(w, code, mask)
        at = e + (((w & mask) - 1) * HEntry.size)
        if HEntry[at].hash == code
          same = zr_hash_text_p(HEntry[at].key, key)
          if same != KEY_DIFFERENT
            return same == KEY_SAME ? at : Machine.ptr(HASH_OTHER)
          end
        end
      end
      i = (i + 1) & mask
    end
    0
  end

  # Whether the key `k` of an entry is the plain String `key`. KEY_RAISED
  # when `k` is of another type, so that `key` is asked with eql?.
  #: (value, value) -> word
  def zr_hash_text_p(k, key)
    if k == key
      return KEY_SAME
    end
    if k == QUNDEF
      return KEY_DIFFERENT
    end
    zr_plain_str_p(k) ? zr_key_eql_str(key, k) : KEY_RAISED
  end

  # The entry of any other key. The key's own `eql?` can add to the table or
  # delete from it. The search then starts again, as CRuby's st does when it
  # finds that the entries or their count changed (ptr_equal_check). An
  # `eql?` that changes the table each time never ends the lookup, in CRuby
  # too.
  #: (value, value, word) -> ptr
  def zr_hash_find_any(h, key, code)
    at = Machine.slot(8)
    Machine.store64(at, 0, 0)
    gen = RHash[h].gen
    len = RHash[h].len
    live = RHash[h].live
    while true
      e = zr_hash_next(h, code, at)
      if e == 0
        return e
      end
      # st EQUAL(key, stored): the key looked up answers eql?.
      same = zr_key_eql(key, HEntry[e].key)
      if same == KEY_RAISED
        return Machine.ptr(HASH_RAISED)
      end
      if RHash[h].gen != gen || RHash[h].len != len || RHash[h].live != live
        gen = RHash[h].gen
        len = RHash[h].len
        live = RHash[h].live
        Machine.store64(at, 0, 0)
      elsif same == KEY_SAME
        return e
      end
    end
    0
  end

  # The next live entry with the code `code`, or 0. `at` has how many places
  # the search has read: entries, or words of the index.
  #: (value, word, ptr) -> ptr
  def zr_hash_next(h, code, at)
    n = Machine.load64(at, 0)
    cap = RHash[h].cap
    if cap <= HASH_SMALL
      while n < RHash[h].len
        e = zr_hash_at(h, n)
        n += 1
        if HEntry[e].hash == code && zr_hash_live_p(e)
          Machine.store64(at, 0, n)
          return e
        end
      end
      return 0
    end
    index = zr_hash_at(h, cap)
    mask = (cap * 2) - 1
    from = code & mask
    while true
      w = Machine.u32(Machine.load32(index + (((from + n) & mask) * 4), 0))
      if w == 0
        return 0
      end
      n += 1
      if zr_hash_word_p(w, code, mask)
        e = zr_hash_at(h, (w & mask) - 1)
        if HEntry[e].hash == code && zr_hash_live_p(e)
          Machine.store64(at, 0, n)
          return e
        end
      end
    end
    0
  end

  # Returns the value for `key` in an internal table of the runtime, or
  # undef when there is none. The key must be a Symbol, a fixnum or a
  # String, so the lookup runs no Ruby code and cannot raise.
  #: (value, value) -> value
  def zr_hash_lookup(h, key)
    e = zr_hash_entry(h, key)
    if e == HASH_RAISED
      zr_bug(Machine.bytes("zr_hash_lookup: a key that runs Ruby code\n"), 42)
    end
    if e == 0
      return Machine.value(QUNDEF)
    end
    HEntry[e].value
  end

  # The number of the first live entry of `h`, or `len`. Deleted entries
  # stay in their places until the table grows, so a program that takes
  # its pairs from the front would go over all of them each time. `first`
  # keeps how far the last search came, as st's entries_start does.
  #: (value) -> word
  def zr_hash_first(h)
    i = RHash[h].first
    while i < RHash[h].len && !zr_hash_live_p(zr_hash_at(h, i))
      i += 1
    end
    RHash[h].first = i
    i
  end

  # --- changes ------------------------------------------------------------------------

  # `h[key] = value` for the runtime. Returns the value, or undef when the
  # key's own `hash` or `eql?` raised.
  #: (value, value, value) -> value
  def zr_hash_store(h, key, value)
    if zr_hash_by_word_p(h, key)
      e = zr_hash_find_word(h, key)
      if e == 0
        return zr_hash_append(h, key, zr_word_code(key), value)
      end
      return zr_hash_change(h, e, value)
    end
    zr_hash_store_any(h, key, value)
  end

  # The same for a key that `h` does not find by its word.
  #: (value, value, value) -> value
  def zr_hash_store_any(h, key, value)
    slot = Machine.slot(8)
    unless zr_key_hash(h, key, slot)
      return Machine.value(QUNDEF)
    end
    code = Machine.load64(slot, 0)
    e = zr_hash_find(h, key, code)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if e == 0
      return zr_hash_append(h, zr_hash_own_key(h, key, code), code, value)
    end
    zr_hash_change(h, e, value)
  end

  # Gives the entry `e` of `h` another value.
  #: (value, ptr, value) -> value
  def zr_hash_change(h, e, value)
    HEntry[e].value = value
    zr_write_barrier(h, value)
    value
  end
  inline :zr_hash_change

  # The key that `h` stores for `key`. As RHASH_STRING_KEY_P and
  # rb_hash_key_str have it, an unfrozen key of class String (a singleton
  # class too) is stored as a frozen copy -- the fstring of its bytes when
  # it is bare (no singleton class, no ivars). A key of a subclass is
  # stored as it is, and so is each key of a Hash that compares by identity.
  #: (value, value, word) -> value
  def zr_hash_own_key(h, key, code)
    if !zr_cell_p(key, T_STRING) || zr_frozen_p(key) || (RBasic[h].flags & (FL_IDENTITY | FL_WEAKKEY)) != 0
      return key
    end
    if zr_real_class(key) != zr_global(G_STRING)
      return key
    end
    if RBasic[key].klass == zr_global(G_STRING) && (RBasic[key].flags & FL_EXIVAR) == 0
      return zr_fstring_copy(key, code)
    end
    copy = zr_str_exact_copy(zr_str_new(RString[key].ptr, RString[key].len), key)
    RBasic[copy].flags = RBasic[copy].flags | FL_FREEZE
    copy
  end

  # A Hash that is an st_table in CRuby, which `assoc` and a few others
  # search in another way, and ObjectSpace.dump tells. CRuby keeps the pairs
  # of a small Hash in its own slot, in an array table (ar_table). It moves
  # them to an st_table for good once the slot is full
  # (RHASH_AR_TABLE_MAX_BOUND). The slot of an empty Hash holds two pairs. A
  # Hash that is made for three to eight takes a larger one, and the flag
  # bits at HASH_AR_SHIFT say how many pairs that one holds.
  FL_HASH_ST = 1 << 16
  HASH_AR_MAX = 2
  HASH_AR_SIZE = 8
  HASH_AR_SHIFT = 22
  HASH_AR_MASK = 15

  # The flag bits of a Hash that CRuby makes for `n` pairs. A slot holds 2,
  # 3, 4, 6 or 8 of them.
  #: (word) -> word
  def zr_hash_ar_flags(n)
    if n <= HASH_AR_MAX
      return 0
    end
    n > HASH_AR_SIZE ? FL_HASH_ST : (n + ((n >> 2) & n & 1)) << HASH_AR_SHIFT
  end

  # Makes the array table of `h`, which has few pairs yet, that of a Hash for
  # `n` pairs.
  #: (value, word) -> void
  def zr_hash_set_ar_bound(h, n)
    RBasic[h].flags = (RBasic[h].flags & (0 - (HASH_AR_MASK << HASH_AR_SHIFT) - 1)) | zr_hash_ar_flags(n)
  end

  # How many pairs the array table of `h` holds.
  #: (value) -> word
  def zr_hash_ar_bound(h)
    n = (RBasic[h].flags >> HASH_AR_SHIFT) & HASH_AR_MASK
    n == 0 ? HASH_AR_MAX : n
  end

  # Adds a new entry for `key`, with the code `code`, after the last
  # entry. The caller knows that the key is not in `h`, so no method of
  # the key runs. Returns undef when memory has no room for the entry.
  #: (value, value, word, value) -> value
  def zr_hash_append(h, key, code, value)
    live = RHash[h].live
    if live >= HASH_AR_MAX && live >= zr_hash_ar_bound(h)
      RBasic[h].flags = RBasic[h].flags | FL_HASH_ST
    end
    if RHash[h].len == RHash[h].cap && !zr_hash_grow(h)
      return zr_no_memory()
    end
    n = RHash[h].len
    e = zr_hash_at(h, n)
    HEntry[e].key = key
    HEntry[e].value = value
    HEntry[e].hash = code
    zr_write_barrier(h, key)
    zr_write_barrier(h, value)
    RHash[h].len = n + 1
    RHash[h].live = live + 1
    cap = RHash[h].cap
    if cap > HASH_SMALL
      zr_hash_index_put(zr_hash_at(h, cap), (cap * 2) - 1, code, n + 1)
    end
    value
  end

  # Takes the live entry `e` of `h` out, and returns its value. A Hash that
  # has no pair after that gives its block back, as an st table that
  # deletes its last entry shrinks. One that an iteration walks keeps it
  # until the walk ends.
  #: (value, ptr) -> value
  def zr_hash_remove(h, e)
    v = HEntry[e].value
    zr_hash_kill(h, e)
    if RHash[h].live == 0 && RHash[h].iter == 0
      zr_hash_release(h)
    end
    v
  end

  # Deletes the live entry `e` of `h`, and gives no memory back.
  #: (value, ptr) -> void
  def zr_hash_kill(h, e)
    HEntry[e].key = Machine.value(QUNDEF)
    HEntry[e].value = Machine.value(QNIL)
    RHash[h].live = RHash[h].live - 1
    # The next pair can have the place of the last one, if no index names it.
    last = RHash[h].len - 1
    if RHash[h].cap <= HASH_SMALL && e == zr_hash_at(h, last)
      RHash[h].len = last
      RHash[h].gen = RHash[h].gen + 1
    end
  end

  # Takes every pair out, also of a frozen Hash. The block stays, as
  # st_clear keeps it.
  #: (value) -> value
  def zr_hash_empty(h)
    RHash[h].len = 0
    RHash[h].live = 0
    RHash[h].first = 0
    RHash[h].gen = RHash[h].gen + 1
    zr_hash_reindex(h)
    h
  end

  # Computes the code of each key again, after compare_by_identity. No key
  # runs a method of its own for that code.
  #: (value) -> void
  def zr_hash_recode(h)
    zr_hash_pack(h)
    e = RHash[h].entries
    stop = e + (RHash[h].len * HEntry.size)
    while e < stop
      HEntry[e].hash = zr_word_code(HEntry[e].key)
      e += HEntry.size
    end
    zr_hash_reindex(h)
  end
end
