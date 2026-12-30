module Zr::Kern
  # The methods of Hash. Its table is in lib/zr/runtime/kernel/hash_table.rb.

  G_KEY_ERROR = 31

  # Returns the value for a missing key: the default proc's result, or the
  # default.
  #: (value, value) -> value
  def zr_hash_default(h, key)
    if (RBasic[h].flags & FL_HASH_PROC) != 0
      return zr_yield2(RHash[h].ifnone, h, key)
    end
    RHash[h].ifnone
  end

  #: (value, word, ptr, value, value) -> value
  def zr_hash_aref(recv, argc, argv, cref, blk)
    zr_hash_get(recv, Machine.value(Machine.load64(argv, 0)))
  end

  # `h[key]`.
  #: (value, value) -> value
  def zr_hash_get(h, key)
    e = zr_hash_quick(h, key)
    if e > HASH_OTHER
      return HEntry[e].value
    end
    e == 0 ? zr_hash_missing(h, key) : zr_hash_get_any(h, key)
  end

  # The same for a key that can have Ruby code to run.
  #: (value, value) -> value
  def zr_hash_get_any(h, key)
    e = zr_hash_entry_any(h, key)
    if e == 0
      return zr_hash_missing(h, key)
    end
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    HEntry[e].value
  end

  # Returns the value for a missing `key`, as rb_hash_default_value does.
  # If the receiver has its own `default`, it calls it. Otherwise it
  # returns the default proc's result or the default.
  #: (value, value) -> value
  def zr_hash_missing(h, key)
    if zr_hash_own_default_p(h)
      return zr_hash_default(h, key)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(key))
    zr_send(h, Machine.id(:default), 1, slot)
  end

  # Whether `h` answers to `default` with ruby's own method.
  #: (value) -> bool
  def zr_hash_own_default_p(h)
    if RBasic[h].klass == zr_global(G_HASH)
      return (Machine.gates & GATE_HASH_DEFAULT) == 0
    end
    zr_basic_method_p(h, Machine.id(:default))
  end

  #: (value, word, ptr, value, value) -> value
  def zr_hash_aset(recv, argc, argv, cref, blk)
    zr_hash_set(recv, Machine.value(Machine.load64(argv, 0)), Machine.value(Machine.load64(argv, 8)))
  end

  # `h[key] = value`.
  #: (value, value, value) -> value
  def zr_hash_set(h, key, value)
    if (RBasic[h].flags & FL_FREEZE) != 0
      return zr_frozen_error(h)
    end
    if RHash[h].iter != 0
      return zr_hash_set_walked(h, key, value)
    end
    zr_hash_store(h, key, value)
  end

  # The same while an iteration walks `h`, which can get no new key then.
  #: (value, value, value) -> value
  def zr_hash_set_walked(h, key, value)
    e = zr_hash_entry_asked(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    e == 0 ? zr_hash_iterated(h) : zr_hash_change(h, e, value)
  end

  # The error of a new key in a Hash that an iteration walks.
  #: (value) -> value
  def zr_hash_iterated(h)
    zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("can't add a new key into hash during iteration"), 46)
  end
  slow :zr_hash_iterated

  # --- subscripts by a literal key ------------------------------------------

  # What a site such as `h[:name]` or `h["name"] = v` keeps, whose key is a
  # Symbol or a String literal (`Sends#keyed`). The Hashes that one place of
  # a program works on mostly have their pairs in the same order. So the
  # site first looks at the entry that had the key the last time, and calls
  # the functions here when another key has that place.
  class KeySite < Layout
    # The number of that entry.
    attr_accessor :at #: word
    # The frozen String of a String literal, 0 before the first call, and
    # its code (zr_value_code).
    attr_accessor :text #: value
    attr_accessor :code #: word
  end

  # Keeps the place of the entry `e` of `h`.
  #: (value, ptr, ptr) -> void
  def zr_hash_keep_place(h, e, site)
    KeySite[site].at = zr_hash_number(h, e)
  end

  # `h[key]` for the Symbol `key`.
  #: (value, value, ptr) -> value
  def zr_hash_aref_sym(h, key, site)
    e = zr_hash_find_word(h, key)
    if e == 0
      return zr_hash_missing(h, key)
    end
    zr_hash_keep_place(h, e, site)
    HEntry[e].value
  end

  # `h[key] = value` for the Symbol `key`.
  #: (value, value, value, ptr) -> value
  def zr_hash_aset_sym(h, key, value, site)
    if (RBasic[h].flags & FL_FREEZE) != 0
      return zr_frozen_error(h)
    end
    e = zr_hash_find_word(h, key)
    if e == 0
      if RHash[h].iter != 0
        return zr_hash_iterated(h)
      end
      return zr_hash_append(h, key, zr_word_code(key), value)
    end
    zr_hash_keep_place(h, e, site)
    zr_hash_change(h, e, value)
  end

  # `h["name"]` for a literal of `len` bytes at `bytes`, with the encoding
  # `index`. It makes no String for the literal. Returns NO_ANSWER when
  # something can see that String: a Hash that compares by identity, or the
  # code that gives the default.
  #: (value, ptr, ptr, word, word) -> value
  def zr_hash_aref_text(h, site, bytes, len, index)
    if (RBasic[h].flags & FL_IDENTITY) != 0
      return Machine.value(NO_ANSWER)
    end
    if Machine.word(KeySite[site].text) == 0
      zr_key_site_fill(site, bytes, len, index)
    end
    e = zr_hash_find_text(h, KeySite[site].text, KeySite[site].code)
    if e > HASH_OTHER
      zr_hash_keep_place(h, e, site)
      return HEntry[e].value
    end
    if e == HASH_OTHER
      return Machine.value(NO_ANSWER)
    end
    (RBasic[h].flags & FL_HASH_PROC) != 0 || !zr_hash_own_default_p(h) ? Machine.value(NO_ANSWER) : RHash[h].ifnone
  end

  # `h["name"] = value` for such a literal, or NO_ANSWER.
  #: (value, value, ptr, ptr, word, word) -> value
  def zr_hash_aset_text(h, value, site, bytes, len, index)
    if (RBasic[h].flags & (FL_FREEZE | FL_IDENTITY)) != 0
      return Machine.value(NO_ANSWER)
    end
    if Machine.word(KeySite[site].text) == 0
      zr_key_site_fill(site, bytes, len, index)
    end
    e = zr_hash_find_text(h, KeySite[site].text, KeySite[site].code)
    if e > HASH_OTHER
      zr_hash_keep_place(h, e, site)
      return zr_hash_change(h, e, value)
    end
    if e == HASH_OTHER
      return Machine.value(NO_ANSWER)
    end
    if RHash[h].iter != 0
      return zr_hash_iterated(h)
    end
    zr_hash_append(h, KeySite[site].text, KeySite[site].code, value)
  end

  #: (ptr, ptr, word, word) -> void
  def zr_key_site_fill(site, bytes, len, index)
    text = zr_str_pinned(bytes, len, index)
    KeySite[site].code = zr_value_code(text)
    KeySite[site].text = text
  end
  slow :zr_key_site_fill

  # `Hash#fetch` with no default. A key that the Hash has is found with no
  # Ruby code for each usual kind of key.
  #: (value, value) -> value
  def zr_hash_fetch1(h, key)
    e = zr_hash_quick(h, key)
    if e > HASH_OTHER
      return HEntry[e].value
    end
    zr_hash_fetch(h, key, Machine.value(QUNDEF), zr_given_block(), e)
  end

  # The same with a default.
  #: (value, value, value) -> value
  def zr_hash_fetch2(h, key, default)
    e = zr_hash_quick(h, key)
    if e > HASH_OTHER
      return HEntry[e].value
    end
    zr_hash_fetch(h, key, default, zr_given_block(), e)
  end

  # The value of `key`, or what the block `blk` gives for the key, or
  # `default`. A KeyError when there is none of them: `blk` is nil then, and
  # `default` is undef. `found` is what zr_hash_quick gave for the key.
  #: (value, value, value, value, ptr) -> value
  def zr_hash_fetch(h, key, default, blk, found)
    if found == HASH_OTHER
      found = zr_hash_entry_any(h, key)
    end
    if found == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if found != 0
      return HEntry[found].value
    end
    if blk != QNIL
      return zr_yield1(blk, key)
    end
    default == QUNDEF ? zr_hash_key_missing(h, key) : default
  end

  # The KeyError of `fetch`.
  #: (value, value) -> value
  def zr_hash_key_missing(h, key)
    s = zr_inspect(key)
    return s if s == QUNDEF
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, Machine.bytes("key not found: "), 15)
    # rb_str_ellipsize(desc, 65): a long key shows its first 62
    # characters and "...".
    if zr_str_char_count(s) > 65
      zr_buf_push(b, RString[s].ptr, zr_str_char_offset(s, 62))
      zr_buf_push(b, Machine.bytes("..."), 3)
    else
      zr_buf_str(b, s)
    end
    e = zr_exc_new(zr_global(G_KEY_ERROR), zr_buf_take_at(b, ENC_BINARY))
    zr_exc_detail(e, Machine.id(:key), key)
    zr_exc_detail(e, Machine.id(:receiver), h)
    zr_exc_raise(e)
  end
  slow :zr_hash_key_missing

  # `Hash#key?`.
  #: (value, value) -> value
  def zr_hash_key_p_m(h, key)
    e = zr_hash_quick(h, key)
    if e != HASH_OTHER
      return zr_bool(e != 0)
    end
    zr_hash_key_p_any(h, key)
  end

  # The same for a key whose own methods answer.
  #: (value, value) -> value
  def zr_hash_key_p_any(h, key)
    e = zr_hash_entry_any(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    zr_bool(e != 0)
  end

  # Takes `key` out of `h`, a frozen one too, as rb_get_kwargs takes an option
  # out. Returns its value, or nil.
  #: (value, value) -> value
  def zr_hash_take_m(h, key)
    e = zr_hash_entry(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    e == 0 ? Machine.value(QNIL) : zr_hash_remove(h, e)
  end

  # rb_hash_shift: takes the first pair out and returns it, or nil. The
  # entry goes without a lookup, so also when its key changed after it was
  # stored.
  #: (value) -> value
  def zr_hash_shift(h)
    i = zr_hash_first(h)
    if i == RHash[h].len
      return Machine.value(QNIL)
    end
    pair = zr_hash_assoc(zr_hash_at(h, i))
    zr_hash_remove(h, zr_hash_at(h, i))
    pair
  end

  # Returns the live count as a fixnum, for core code that must not
  # dispatch.
  #: (value) -> value
  def zr_hash_len_m(h)
    zr_fix(RHash[h].live)
  end

  #: (value) -> value
  def zr_hash_empty_p_m(h)
    zr_bool(RHash[h].live == 0)
  end

  # A Symbol key prints as `key: value`, with quotes when its name is not
  # a plain identifier. Any other key prints as `key => value`.
  #: (value) -> bool
  def zr_symbol_key_simple_p(key)
    if !zr_symbol_p(key)
      return false
    end
    id = zr_sym2id(key)
    p = zr_symbol_name_ptr(id)
    n = zr_symbol_name_len(id)
    if n == 0 || zr_symbol_tag(id) != 0
      return false
    end
    c = Machine.u8(Machine.load8(p, 0))
    unless (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || c == 95 || c >= 128
      return false
    end
    i = 1
    while i < n
      c = Machine.u8(Machine.load8(p + i, 0))
      unless zr_alnum_p(c) || c == 95 || c >= 128
        if i == n - 1 && (c == 63 || c == 33)
          return true
        end
        return false
      end
      i += 1
    end
    true
  end

  #: (value, word, ptr, value, value) -> value
  def zr_hash_inspect(recv, argc, argv, cref, blk)
    if RHash[recv].live == 0
      return zr_usascii_str_new(Machine.bytes("{}"), 2)
    end
    if zr_guard_enter(recv, Machine.id(:inspect))
      return zr_usascii_str_new(Machine.bytes("{...}"), 5)
    end
    # The walk is an iteration, so an `inspect` cannot add a pair.
    zr_hash_iter_enter(recv)
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_byte(b, 123)
    # The text gets the first key's encoding, and each next piece is
    # appended to it, as inspect_i does.
    index = ENC_USASCII
    ascii = true
    first = true
    i = 0
    while i < RHash[recv].len
      e = zr_hash_at(recv, i)
      if zr_hash_live_p(e)
        unless first
          zr_buf_push(b, Machine.bytes(", "), 2)
        end
        # The pair as it is now: the key's `inspect` can take it out.
        key = HEntry[e].key
        value = HEntry[e].value
        id = zr_symbol_p(key) ? zr_sym2id(key) : 0
        # A name outside ASCII is plain only in inspect's encoding, by its
        # characters; that check is in Ruby.
        if zr_symbol_p(key) && !zr_bytes_ascii_only_p(zr_symbol_name_ptr(id), zr_symbol_name_len(id))
          s = zr_core_send(key, Machine.id(:key_inspect), 0, 0)
          if s == QUNDEF
            zr_buf_free(b)
            zr_hash_inspected(recv)
            return s
          end
          index = zr_enc_append_str(first ? zr_symbol_encoding_index(id) : index, ascii, Buf[b].len, s)
          ascii = ascii && zr_str_ascii_bytes_p(s)
          zr_buf_str(b, s)
          zr_buf_push(b, Machine.bytes(": "), 2)
        elsif zr_symbol_p(key)
          if first
            index = ENC_USASCII
          elsif zr_symbol_name_len(id) > 0
            index = zr_enc_append(index, ascii, Buf[b].len, ENC_USASCII, true)
          end
          if zr_symbol_key_simple_p(key)
            zr_buf_sym(b, zr_sym2id(key))
          elsif !zr_buf_str_escaped(b, zr_symbol_name_ptr(id), zr_symbol_name_len(id), zr_symbol_tag(id) != 0)
            zr_hash_inspected(recv)
            return zr_no_memory()
          end
          zr_buf_push(b, Machine.bytes(": "), 2)
        else
          s = zr_inspect(key)
          if s == QUNDEF
            zr_buf_free(b)
            zr_hash_inspected(recv)
            return s
          end
          index = first ? zr_str_encoding_index(s) : zr_enc_append_str(index, ascii, Buf[b].len, s)
          ascii = ascii && zr_str_ascii_bytes_p(s)
          zr_buf_str(b, s)
          zr_buf_push(b, Machine.bytes(" => "), 4)
        end
        s = zr_inspect(value)
        if s == QUNDEF
          zr_buf_free(b)
          zr_hash_inspected(recv)
          return s
        end
        index = zr_enc_append_str(index, ascii, Buf[b].len, s)
        ascii = ascii && zr_str_ascii_bytes_p(s)
        zr_buf_str(b, s)
        first = false
      end
      i += 1
    end
    zr_buf_byte(b, 125)
    r = zr_hash_inspected(recv)
    if r == QUNDEF
      zr_buf_free(b)
      return r
    end
    zr_str_set_index(zr_buf_take(b), index)
  end

  # Ends the walk of `inspect`.
  #: (value) -> value
  def zr_hash_inspected(h)
    zr_guard_leave(h, Machine.id(:inspect))
    zr_hash_iter_leave(h)
  end

  # `==`: the same keys, and each value is `==` to the other.
  #: (value, word, ptr, value, value) -> value
  def zr_hash_eq(recv, argc, argv, cref, blk)
    zr_hash_equal(recv, Machine.value(Machine.load64(argv, 0)), Machine.id(:==))
  end

  # `eql?`: the same keys, and each value is `eql?` to the other.
  #: (value, word, ptr, value, value) -> value
  def zr_hash_eql(recv, argc, argv, cref, blk)
    zr_hash_equal(recv, Machine.value(Machine.load64(argv, 0)), Machine.id(:eql?))
  end

  # hash_equal: `by` is the method that compares the values. The order of
  # the pairs does not matter.
  #: (value, value, word) -> value
  def zr_hash_equal(recv, other, by)
    if zr_special_p(other)
      return Machine.value(QFALSE)
    end
    if zr_type(other) != T_HASH
      return zr_eq_by_conversion(recv, other, Machine.id(:to_hash), by)
    end
    if RHash[recv].live != RHash[other].live
      return Machine.value(QFALSE)
    end
    # A Hash that compares keys by identity is not equal to one that
    # compares them with eql?, unless both are empty.
    if RHash[recv].live != 0 && (RBasic[recv].flags & FL_IDENTITY) != (RBasic[other].flags & FL_IDENTITY)
      return Machine.value(QFALSE)
    end
    # The same two Hashes compared again inside their own comparison is a
    # recursion, and the result is equal (rb_exec_recursive_paired).
    if recv == other || zr_guard_enter_paired(recv, other, by)
      return Machine.value(QTRUE)
    end
    zr_hash_iter_enter(recv)
    r = zr_hash_equal_entries(recv, other, by)
    zr_guard_leave(recv, by)
    if zr_hash_iter_leave(recv) == QUNDEF
      return Machine.value(QUNDEF)
    end
    r
  end

  #: (value, value, word) -> value
  def zr_hash_equal_entries(recv, other, by)
    i = 0
    while i < RHash[recv].len
      e = zr_hash_at(recv, i)
      if zr_hash_live_p(e)
        # The key's `eql?` can take the pair out of `recv`.
        value = HEntry[e].value
        found = zr_hash_entry_like(other, recv, e)
        if found == HASH_RAISED
          return Machine.value(QUNDEF)
        end
        if found == 0
          return Machine.value(QFALSE)
        end
        r = by == Machine.id(:==) ? zr_rb_equal(value, HEntry[found].value) : zr_rb_eql(value, HEntry[found].value)
        if r != QTRUE
          return r
        end
      end
      i += 1
    end
    Machine.value(QTRUE)
  end

  # The pairs that `Hash.new(capacity:)` makes room for at most. A table with
  # more grows when they come.
  HASH_CAPACITY_MOST = 1 << 20

  # `Hash#initialize`: `Hash.new`, `Hash.new(default)`, `Hash.new { |hash, key| }`.
  # rb_hash_init: sets a default proc from the block, or the default value
  # `ifnone`. A block and `ifnone` cannot both be given. `unset` is true
  # when no default value was given. The capacity only reserves space.
  # The block is that of the frame on top, `Hash#initialize`'s own.
  #: (value, value, value, value) -> value
  def zr_hash_init(recv, capacity, unset, ifnone)
    blk = zr_given_block()
    if zr_modify_frozen_p(recv)
      return zr_frozen_error(recv)
    end
    if capacity != zr_fix(0)
      out = Machine.slot(8)
      r = zr_index_operand(capacity, out)
      return r if r == QUNDEF
      room = Machine.load64(out, 0)
      if room > zr_hash_ar_bound(recv) && RHash[recv].live == 0 && RHash[recv].iter == 0
        zr_hash_set_ar_bound(recv, room)
        zr_hash_reserve(recv, room < HASH_CAPACITY_MOST ? room : HASH_CAPACITY_MOST)
      end
    end
    if blk != QNIL
      if unset != QTRUE
        return zr_wrong_arity(1, 0)
      end
      r = zr_hash_set_default_proc(recv, zr_block_proc(blk))
      return r == QUNDEF ? r : recv
    end
    zr_hash_set_ifnone(recv, unset == QTRUE ? Machine.value(QNIL) : ifnone, 0)
    recv
  end

  # Makes `{k => v, ...}` from `n` pairs in `argv`.
  #: (word, ptr) -> value
  def zr_hash_of(n, argv)
    zr_hash_store_pairs(zr_hash_new_for(n), n, argv)
  end

  # Makes `{a: v, ...}` from a table of keywords, which has their count and
  # then their ids, all of them different, and from the values in `argv`.
  # So no key is looked up.
  #: (ptr, ptr) -> value
  def zr_hash_of_keywords(table, argv)
    n = Machine.load64(table, 0)
    h = zr_hash_new_filled(n)
    e = RHash[h].entries
    stop = table + (n * 8)
    # The new Hash is a young cell, so its entries need no write barrier.
    while table < stop
      key = zr_sym(Machine.load64(table, 8))
      HEntry[e].key = key
      HEntry[e].value = Machine.value(Machine.load64(argv, 0))
      HEntry[e].hash = zr_word_code(key)
      table += 8
      argv += 8
      e += HEntry.size
    end
    zr_hash_filled(h, n)
  end

  # Ends the making of `h`, whose first `n` entries are written, each with a
  # key of its own.
  #: (value, word) -> value
  def zr_hash_filled(h, n)
    RHash[h].len = n
    RHash[h].live = n
    if n > HASH_SMALL
      zr_hash_reindex(h)
    end
    h
  end

  # Stores `n` pairs from `argv` into `h` in order, as core#hash_merge_ptr
  # inserts a run of literal pairs after all their values have run.
  #: (value, word, ptr) -> value
  def zr_hash_store_pairs(h, n, argv)
    i = 0
    while i < n
      r = zr_hash_store(h, Machine.value(Machine.load64(argv + (i * 16), 0)), Machine.value(Machine.load64(argv + (i * 16), 8)))
      return r if r == QUNDEF
      i += 1
    end
    h
  end

  # The keywords that a method declares are `n` symbol ids at `ids`. The
  # call's keywords are `hash`, or nil when the call passed none.
  #: (value, word) -> value
  def zr_kw_get(hash, id)
    if hash == QNIL
      return Machine.value(QUNDEF)
    end
    zr_hash_lookup(hash, zr_sym(id))
  end

  #: (ptr, word, word) -> bool
  def zr_kw_declared(ids, n, id)
    i = 0
    while i < n
      if Machine.load64(ids + (i * 8), 0) == id
        return true
      end
      i += 1
    end
    false
  end

  # Raises `missing keyword: :a` or `missing keywords: :a, :b` for the
  # required keywords that are not in `hash`. Returns nil when all are
  # there.
  #: (value, ptr, word) -> value
  def zr_kw_missing(hash, ids, n)
    count = 0
    i = 0
    while i < n
      if zr_kw_get(hash, Machine.load64(ids + (i * 8), 0)) == QUNDEF
        count += 1
      end
      i += 1
    end
    if count == 0
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, count == 1 ? Machine.bytes("missing keyword: ") : Machine.bytes("missing keywords: "), count == 1 ? 17 : 18)
    seen = 0
    i = 0
    while i < n
      id = Machine.load64(ids + (i * 8), 0)
      if zr_kw_get(hash, id) == QUNDEF
        if seen > 0
          zr_buf_push(b, Machine.bytes(", "), 2)
        end
        zr_buf_byte(b, 58)
        zr_buf_sym(b, id)
        seen += 1
      end
      i += 1
    end
    zr_raise_arity(b)
  end

  # `**nil`: raises for any keyword.
  #: (value) -> value
  def zr_kw_none(hash)
    if hash == QNIL || RHash[hash].live == 0
      return Machine.value(QNIL)
    end
    zr_kw_refused()
  end

  # The error of a keyword for a `**nil`. CRuby raises it before it makes
  # the frame of the method (setup_parameters_complex), so a backtrace
  # starts at the caller.
  #: () -> value
  def zr_kw_refused
    t = zr_task()
    rec = Task[t].top
    Task[t].top = Frame[rec].prev
    r = zr_raise_msg(zr_global(G_ARGUMENT_ERROR), Machine.bytes("no keywords accepted"), 20)
    Task[t].top = rec
    r
  end

  # Raises `unknown keyword: :x` or `unknown keywords: :x, :y` for the
  # keys of `hash` that the method does not declare. Returns nil when
  # there are none.
  #: (value, ptr, word) -> value
  def zr_kw_unknown(hash, ids, n)
    if hash == QNIL
      return Machine.value(QNIL)
    end
    count = 0
    i = 0
    while i < RHash[hash].len
      e = zr_hash_at(hash, i)
      if zr_hash_live_p(e) && !(zr_symbol_p(HEntry[e].key) && zr_kw_declared(ids, n, zr_sym2id(HEntry[e].key)))
        count += 1
      end
      i += 1
    end
    if count == 0
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, count == 1 ? Machine.bytes("unknown keyword: ") : Machine.bytes("unknown keywords: "), count == 1 ? 17 : 18)
    seen = 0
    i = 0
    while i < RHash[hash].len
      e = zr_hash_at(hash, i)
      if zr_hash_live_p(e) && !(zr_symbol_p(HEntry[e].key) && zr_kw_declared(ids, n, zr_sym2id(HEntry[e].key)))
        if seen > 0
          zr_buf_push(b, Machine.bytes(", "), 2)
        end
        s = zr_inspect(HEntry[zr_hash_at(hash, i)].key)
        if s == QUNDEF
          zr_buf_free(b)
          return s
        end
        zr_buf_str(b, s)
        seen += 1
      end
      i += 1
    end
    zr_raise_arity(b)
  end

  # A call's keyword table (`zr_kw_pass`) has the count, then the ids.
  # Returns the position of `id` in it, or -1.
  #: (ptr, word) -> word
  def zr_kw_tab_index(tab, id)
    n = Machine.load64(tab, 0)
    i = 0
    while i < n
      if Machine.load64(tab + 8 + (i * 8), 0) == id
        return i
      end
      i += 1
    end
    0 - 1
  end

  # Fills a def's keyword shape cache for the call's table: the position
  # of each of the `m` keywords that the def declares (`ids`), or -1. It
  # fills it one time for each table, after the same checks as for a Hash.
  # `mode` 0 raises for an undeclared keyword, 1 gives it to a `**rest`,
  # and 2 (`**nil`) raises for any keyword. Returns nil, or undef with the
  # error pending and the shape cache unchanged.
  #: (ptr, ptr, ptr, word, ptr, word, word) -> value
  def zr_kw_shape(shape, tab, ids, m, required, nreq, mode)
    if Machine.load64(shape, 0) == Machine.word(tab)
      return Machine.value(QNIL)
    end
    r = zr_kw_missing_tab(tab, required, nreq)
    return r if r == QUNDEF
    if mode == 2 && Machine.load64(tab, 0) > 0
      return zr_kw_refused()
    end
    if mode == 0
      r = zr_kw_unknown_tab(tab, ids, m)
      return r if r == QUNDEF
    end
    k = 0
    while k < m
      Machine.store64(shape + 8 + (k * 8), 0, zr_kw_tab_index(tab, Machine.load64(ids + (k * 8), 0)))
      k += 1
    end
    Machine.store64(shape, 0, Machine.word(tab))
    Machine.value(QNIL)
  end

  # `zr_kw_missing` for a table.
  #: (ptr, ptr, word) -> value
  def zr_kw_missing_tab(tab, ids, n)
    count = 0
    i = 0
    while i < n
      if zr_kw_tab_index(tab, Machine.load64(ids + (i * 8), 0)) < 0
        count += 1
      end
      i += 1
    end
    if count == 0
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, count == 1 ? Machine.bytes("missing keyword: ") : Machine.bytes("missing keywords: "), count == 1 ? 17 : 18)
    seen = 0
    i = 0
    while i < n
      id = Machine.load64(ids + (i * 8), 0)
      if zr_kw_tab_index(tab, id) < 0
        if seen > 0
          zr_buf_push(b, Machine.bytes(", "), 2)
        end
        zr_buf_byte(b, 58)
        zr_buf_sym(b, id)
        seen += 1
      end
      i += 1
    end
    zr_raise_arity(b)
  end

  # `zr_kw_unknown` for a table.
  #: (ptr, ptr, word) -> value
  def zr_kw_unknown_tab(tab, ids, m)
    n = Machine.load64(tab, 0)
    count = 0
    i = 0
    while i < n
      if !zr_kw_declared(ids, m, Machine.load64(tab + 8 + (i * 8), 0))
        count += 1
      end
      i += 1
    end
    if count == 0
      return Machine.value(QNIL)
    end
    b = Machine.slot(Buf.size)
    zr_buf_init(b)
    zr_buf_push(b, count == 1 ? Machine.bytes("unknown keyword: ") : Machine.bytes("unknown keywords: "), count == 1 ? 17 : 18)
    seen = 0
    i = 0
    while i < n
      id = Machine.load64(tab + 8 + (i * 8), 0)
      if !zr_kw_declared(ids, m, id)
        if seen > 0
          zr_buf_push(b, Machine.bytes(", "), 2)
        end
        s = zr_inspect(zr_sym(id))
        if s == QUNDEF
          zr_buf_free(b)
          return s
        end
        zr_buf_str(b, s)
        seen += 1
      end
      i += 1
    end
    zr_raise_arity(b)
  end

  # `**rest` from a table: a Hash of the values in `vals` whose keywords
  # the method does not declare.
  #: (ptr, ptr, ptr, word) -> value
  def zr_kw_rest_tab(tab, vals, ids, m)
    if m == 0
      return zr_hash_of_keywords(tab, vals)
    end
    n = Machine.load64(tab, 0)
    out = zr_hash_new_filled(n)
    i = 0
    while i < n
      id = Machine.load64(tab + 8 + (i * 8), 0)
      if !zr_kw_declared(ids, m, id)
        key = zr_sym(id)
        zr_hash_append(out, key, zr_word_code(key), Machine.value(Machine.load64(vals + (i * 8), 0)))
      end
      i += 1
    end
    out
  end

  # `**rest`: the keywords of `hash` that the method does not declare. The
  # entries are copied with their codes, as rb_hash_dup does. A key's own
  # `hash` ran at the call and does not run again here. As a copy, the
  # rest keeps the Hash's class, default, compare_by_identity and instance
  # variables, which shows since ruby 4.1 passes a lone `**h` as h itself.
  #: (value, ptr, word) -> value
  def zr_kw_rest(hash, ids, n)
    if hash == QNIL
      return zr_hash_new()
    end
    if n == 0
      return zr_hash_dup_m(hash)
    end
    out = zr_copy_cell(hash)
    zr_hash_copy_ifnone(out, hash)
    if (RBasic[hash].flags & FL_IDENTITY) != 0
      RBasic[out].flags = RBasic[out].flags | FL_IDENTITY
    end
    i = 0
    while i < RHash[hash].len
      e = zr_hash_at(hash, i)
      if zr_hash_live_p(e) && !(zr_symbol_p(HEntry[e].key) && zr_kw_declared(ids, n, zr_sym2id(HEntry[e].key)))
        r = zr_hash_append(out, HEntry[e].key, HEntry[e].hash, HEntry[e].value)
        return r if r == QUNDEF
      end
      i += 1
    end
    out
  end

  # The kwrest of a call's keywords Hash. A Hash that the call built for
  # itself (`mut`, KW_MUT) becomes the kwrest, without the declared
  # keywords, with no copy.
  #: (value, ptr, word, word) -> value
  def zr_kw_rest_mut(hash, ids, n, mut)
    if mut == 0 || hash == QNIL
      return zr_kw_rest(hash, ids, n)
    end
    i = 0
    while i < n
      # A Symbol key hashes with no call, so no entry search raises.
      e = zr_hash_entry(hash, zr_sym(Machine.load64(ids + (i * 8), 0)))
      if e != 0 && e != HASH_RAISED
        zr_hash_remove(hash, e)
      end
      i += 1
    end
    hash
  end

  #: (value, ptr, word, word) -> value
  def zr_kw_rest_of_mut(hash, ids, n, mut)
    if hash == QNIL
      return zr_global(G_EMPTY_KWREST)
    end
    zr_kw_rest_mut(hash, ids, n, mut)
  end

  G_EMPTY_KWREST = 77

  # A def's `**rest` that its body only spreads (`Hir::Escape.spread_only?`):
  # with no keywords, the one frozen empty Hash, which the def never
  # shows; else `zr_kw_rest`.
  #: (value, ptr, word) -> value
  def zr_kw_rest_of(hash, ids, n)
    if hash == QNIL
      return zr_global(G_EMPTY_KWREST)
    end
    zr_kw_rest(hash, ids, n)
  end

  # rb_to_hash_type: `value` itself when it is a Hash, else what its
  # `to_hash` gives, which must be a Hash.
  #: (value) -> value
  def zr_hash_convert(other)
    if zr_cell_p(other, T_HASH)
      return other
    end
    if !zr_special_p(other) && zr_find_method(zr_class_of(other), Machine.id(:to_hash)) != 0
      converted = zr_send(other, Machine.id(:to_hash), 0, 0)
      return converted if converted == QUNDEF
      if zr_cell_p(converted, T_HASH)
        return converted
      end
      return zr_raise_gives(other, Machine.bytes("Hash"), 4, Machine.bytes("#to_hash gives "), 15, converted)
    end
    zr_raise_no_conversion(other, Machine.bytes("Hash"), 4)
  end

  # A call's keywords of a `**value` alone, which the call lends
  # (zr_kw_argc_lent): a Hash goes as it is, and is copied only where the
  # callee keeps it. No callee sees an empty Hash, so `f(**{})` makes no
  # Hash, as CRuby's VM passes no keywords.
  #: (value) -> value
  def zr_kw_lend(value)
    # `**nil` passes no keywords either.
    if value == QNIL
      return zr_global(G_EMPTY_KWREST)
    end
    zr_hash_convert(value)
  end

  # `**value` in a hash literal or a call: adds the value's pairs. The
  # value must be a Hash (nil adds nothing).
  #: (value, value) -> value
  def zr_hash_update(h, other)
    if other == QNIL
      return h
    end
    other = zr_hash_convert(other)
    return other if other == QUNDEF
    i = 0
    while i < RHash[other].len
      e = zr_hash_at(other, i)
      if zr_hash_live_p(e)
        r = zr_hash_store(h, HEntry[e].key, HEntry[e].value)
        return r if r == QUNDEF
      end
      i += 1
    end
    h
  end

  # The keywords of an array literal made only of `**` splats. Returns
  # `[h]` to splat into the literal, or `[]` when `h` is empty, because
  # CRuby's pushtoarraykwsplat adds no element for an empty Hash.
  #: (value) -> value
  def zr_ary_kw_element(h)
    if RHash[h].live == 0
      return zr_ary_new(0)
    end
    a = zr_ary_new(1)
    zr_ary_push(a, h)
    a
  end

  # The primitives that lib/zr/runtime/core/hash.rb uses.
  #: (value) -> value
  def zr_hash_default_proc(h)
    (RBasic[h].flags & FL_HASH_PROC) != 0 ? RHash[h].ifnone : Machine.value(QNIL)
  end

  # Sets the default value of `h`, or its default proc when `proc` is
  # FL_HASH_PROC and not 0.
  #: (value, value, word) -> void
  def zr_hash_set_ifnone(h, v, proc)
    RBasic[h].flags = (RBasic[h].flags & (0 - 1 - FL_HASH_PROC)) | proc
    RHash[h].ifnone = v
  end

  # Gives `h` the default value or the default proc of `from`.
  #: (value, value) -> void
  def zr_hash_copy_ifnone(h, from)
    zr_hash_set_ifnone(h, RHash[from].ifnone, RBasic[from].flags & FL_HASH_PROC)
  end

  #: (value, value) -> value
  def zr_hash_set_default(h, v)
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    zr_hash_set_ifnone(h, v, 0)
    v
  end

  # set_proc_default: a lambda must take two arguments.
  #: (value, value) -> value
  def zr_hash_set_default_proc(h, p)
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    if p != QNIL && RProc[p].lambda != 0
      n = zr_fix2long(zr_proc_arity(p, 0, Machine.ptr(0), Machine.value(QNIL), Machine.value(QNIL)))
      if n != 2 && (n >= 0 || n < 0 - 3)
        b = Machine.slot(Buf.size)
        zr_buf_init(b)
        zr_buf_push(b, Machine.bytes("default_proc takes two arguments (2 for "), 40)
        zr_buf_long(b, n < 0 ? 0 - n - 1 : n)
        zr_buf_byte(b, 41)
        return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
      end
    end
    zr_hash_set_ifnone(h, p, p == QNIL ? 0 : FL_HASH_PROC)
    p
  end

  # Removes all entries. The defaults stay.
  #: (value) -> value
  def zr_hash_clear(h)
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    zr_hash_empty(h)
  end

  # `compare_by_identity`: after this, a key matches only itself.
  #: (value) -> value
  def zr_hash_compare_by_identity(h)
    if (RBasic[h].flags & FL_IDENTITY) != 0
      return h
    end
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    if RHash[h].iter != 0
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("compare_by_identity during iteration"), 36)
    end
    RBasic[h].flags = RBasic[h].flags | FL_IDENTITY
    zr_hash_recode(h)
    h
  end

  # An iteration of `h` that is not a walk of its table: the block of
  # `update`, which runs inside the update of the receiver.
  #: (value) -> value
  def zr_hash_iter_enter(h)
    RHash[h].iter = RHash[h].iter + 1
    h
  end

  # hash_iter_lev_dec: ends an iteration of `h`, and returns `h`. An
  # iteration that a continuation went back into can have ended already.
  #: (value) -> value
  def zr_hash_iter_leave(h)
    if RHash[h].iter == 0
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("iteration level underflow"), 25)
    end
    RHash[h].iter = RHash[h].iter - 1
    h
  end

  #: (value) -> value
  def zr_hash_iterating_p(h)
    zr_bool(RHash[h].iter != 0)
  end

  # `rehash`: computes the codes again after keys changed in the table. As
  # rb_hash_rehash does, it adds each pair to a new table while `h` counts as
  # iterated, so a key's own `hash` and `eql?` cannot add to `h`. Keys that
  # came to be eql? fold into the first one, which takes the last value.
  #: (value) -> value
  def zr_hash_rehash(h)
    if RHash[h].iter != 0
      return zr_raise_msg(zr_global(G_RUNTIME_ERROR), Machine.bytes("rehash during iteration"), 23)
    end
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    fresh = zr_hash_new()
    zr_hash_reserve(fresh, RHash[h].live)
    RBasic[fresh].flags = RBasic[fresh].flags | (RBasic[h].flags & FL_IDENTITY)
    RHash[h].iter = RHash[h].iter + 1
    i = 0
    ok = true
    while ok && i < RHash[h].len
      e = zr_hash_at(h, i)
      ok = !zr_hash_live_p(e) || zr_hash_put(fresh, HEntry[e].key, HEntry[e].value)
      i += 1
    end
    if zr_hash_iter_leave(h) == QUNDEF || !ok
      return Machine.value(QUNDEF)
    end
    zr_hash_take_table(h, fresh)
    h
  end

  # Adds a pair to `h`, or gives the entry of a key that is there the new
  # value. The key goes in as it is, also a String. Returns false when a
  # key's own `hash` or `eql?` raised, and when memory has no room.
  #: (value, value, value) -> bool
  def zr_hash_put(h, key, value)
    code = Machine.slot(8)
    unless zr_key_hash(h, key, code)
      return false
    end
    e = zr_hash_find(h, key, Machine.load64(code, 0))
    if e == HASH_RAISED
      return false
    end
    if e == 0
      return zr_hash_append(h, key, Machine.load64(code, 0), value) != QUNDEF
    end
    zr_hash_change(h, e, value)
    true
  end

  #: (value) -> value
  def zr_hash_identity_p(h)
    zr_bool((RBasic[h].flags & FL_IDENTITY) != 0)
  end

  # The default value alone: nil when there is a default proc.
  #: (value) -> value
  def zr_hash_default_value(h)
    (RBasic[h].flags & FL_HASH_PROC) != 0 ? Machine.value(QNIL) : RHash[h].ifnone
  end

  # `h[key]`, `h[key] = value`, `key?`, `fetch` and `replace` for the core.
  # They use the table directly, as rb_hash_aref, rb_hash_aset,
  # rb_hash_has_key, rb_hash_fetch and rb_hash_replace do, and never call a
  # method that a subclass can replace.
  #: (value, value) -> value
  def zr_hash_aref_m(h, key)
    zr_hash_get(h, key)
  end

  #: (value, value, value) -> value
  def zr_hash_aset_m(h, key, value)
    zr_hash_set(h, key, value)
  end

  # rb_enum_tally_up: counts `key` in `h`. The key goes in as it is, also an
  # unfrozen String. A count that is there must be an Integer. Ruby takes the
  # largest fixnum for one that is not.
  #: (value, value) -> value
  def zr_hash_tally_m(h, key)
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
      return zr_hash_append(h, key, code, zr_fix(1))
    end
    n = HEntry[e].value
    if zr_fixnum_p(n) && n != zr_fix(4611686018427387903)
      HEntry[e].value = Machine.value(Machine.word(n) + 2)
      return n
    end
    zr_hash_tally_big(h, key, n)
  end

  # The same for a count that is no small Integer.
  #: (value, value, value) -> value
  def zr_hash_tally_big(h, key, n)
    unless zr_big_p(n)
      b = Machine.slot(Buf.size)
      zr_buf_init(b)
      zr_buf_push(b, Machine.bytes("wrong argument type "), 20)
      zr_buf_cname(b, n)
      zr_buf_push(b, Machine.bytes(" (expected Integer)"), 19)
      return zr_raise_buf(zr_global(G_TYPE_ERROR), b)
    end
    slot = Machine.slot(8)
    Machine.store64(slot, 0, Machine.word(zr_fix(1)))
    n = zr_int_plus(n, 1, slot, Machine.value(QNIL), Machine.value(QNIL))
    return n if n == QUNDEF
    zr_hash_store(h, key, n)
  end
  slow :zr_hash_tally_big

  # rb_set_add_no_check, for a Hash that stands in for ruby's hidden Set:
  # adds `key` as it is (no frozen copy of a String) when the Hash does
  # not hold it, with one call of the key's `hash`. True when it added.
  #: (value, value, value) -> value
  def zr_hash_add_new_m(h, key, value)
    slot = Machine.slot(8)
    unless zr_key_hash(h, key, slot)
      return Machine.value(QUNDEF)
    end
    code = Machine.load64(slot, 0)
    e = zr_hash_find(h, key, code)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if e != 0
      return Machine.value(QFALSE)
    end
    r = zr_hash_append(h, key, code, value)
    r == QUNDEF ? r : Machine.value(QTRUE)
  end

  # The key in `h` that is `eql?` to `key`, or nil.
  #: (value, value) -> value
  def zr_hash_stored_key_m(h, key)
    e = zr_hash_entry(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    e == 0 ? Machine.value(QNIL) : HEntry[e].key
  end

  # Whether the table of a Set has `key`.
  #: (value, value) -> value
  def zr_hash_set_lookup_m(h, key)
    e = zr_hash_entry_asked(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    zr_bool(e != 0)
  end

  # True when the key was in the set, which no longer holds it.
  #: (value, value) -> value
  def zr_hash_set_delete_m(h, key)
    e = zr_hash_entry_asked(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if e == 0
      return Machine.value(QFALSE)
    end
    zr_hash_remove(h, e)
    Machine.value(QTRUE)
  end

  #: (value, value) -> value
  def zr_hash_replace_m(h, other)
    zr_hash_copy_from(h, other)
  end

  # Takes `key` out of `h`: its value, or nil when it is not there.
  #: (value, value) -> value
  def zr_hash_delete_m(h, key)
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    e = zr_hash_entry_asked(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    e == 0 ? Machine.value(QNIL) : zr_hash_remove(h, e)
  end

  # `Hash#delete`. The block of the method gives the answer for a key that is
  # not there.
  #: (value, value) -> value
  def zr_hash_delete1(h, key)
    if zr_modify_frozen_p(h)
      return zr_frozen_error(h)
    end
    e = zr_hash_entry_asked(h, key)
    if e == HASH_RAISED
      return Machine.value(QUNDEF)
    end
    if e != 0
      return zr_hash_remove(h, e)
    end
    blk = zr_given_block()
    blk == QNIL ? blk : zr_yield1(blk, key)
  end
end
