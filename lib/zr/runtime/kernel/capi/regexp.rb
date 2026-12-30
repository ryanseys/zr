module Zr::Kern
  # The C API's Regexps and MatchData.

  # rb_reg_new and rb_reg_new_str: `Regexp.new(source, options)`, of the
  # `len` bytes at `source` or of a String.
  #: (ptr, word, i32) -> value
  def rb_reg_new(source, len, options)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_str_size(len)
    zr_capi_reg_new(zr_str_new(source, len), options)
  end

  #: (value, i32) -> value
  def rb_reg_new_str(source, options)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_reg_new(source, options)
  end

  #: (value, i32) -> value
  def zr_capi_reg_new(source, options)
    args = Machine.slot(16)
    Machine.store64(args, 0, Machine.word(source))
    Machine.store64(args, 8, Machine.word(zr_fix(Machine.sword(options))))
    zr_c_result(zr_core_send(zr_core_class(Machine.id(:Regexp)), Machine.id(:new), 2, args))
  end

  # rb_reg_match: `re =~ str`.
  #: (value, value) -> value
  def rb_reg_match(re, str)
    Machine.gates_enter
    zr_c_entered()
    zr_capi_call1(re, Machine.id(:=~), str)
  end

  # rb_reg_nth_match: group `nth` of the MatchData `match` (nil for none,
  # or for nil).
  #: (i32, value) -> value
  def rb_reg_nth_match(nth, match)
    Machine.gates_enter
    zr_c_entered()
    if match == QNIL
      return match
    end
    zr_c_result(zr_match_count(match) == 0 ? zr_match_uninitialized() : zr_match_nth(match, Machine.sword(nth)))
  end

  # rb_reg_search: the byte where `re` first matches `str` at or after byte
  # `pos` (or, `reverse`, at or before it), or -1.
  #: (value, value, word, i32) -> word
  def rb_reg_search(re, str, pos, reverse)
    Machine.gates_enter
    zr_c_entered()
    at = Machine.slot(8)
    found = zr_regexp_find(zr_backref_home(), re, str, TEXT_KEPT, pos, Machine.sword(reverse) != 0, at)
    zr_c_result(found) == QNIL ? -1 : Machine.load64(at, 0)
  end

  # rb_match_busy: no later search writes over the MatchData `match`.
  #: (value) -> void
  def rb_match_busy(match)
    Machine.gates_enter
    zr_c_entered()
    zr_match_keep(match)
  end

  # rb_match_ensure_onig: RMATCH_REGS calls it, then reads the registers
  # in ruby's struct RMatch in the MatchData's cell. zr's cell is smaller
  # (match.rb), so the macro cannot work: C gets NotImplementedError before
  # it reads the cell.
  #: (value) -> void
  def rb_match_ensure_onig(match)
    Machine.gates_enter
    zr_c_entered()
    zr_c_raise(zr_core_class(Machine.id(:NotImplementedError)), Machine.bytes("zr has no RMATCH_REGS: a MatchData keeps its registers in a layout of its own"), 77)
  end

  # rb_lastline_get and rb_lastline_set: `$_` of the Ruby code that called
  # the C method; rb_backref_get and rb_backref_set: its `$~`.
  #: () -> value
  def rb_lastline_get
    Machine.gates_enter
    zr_c_entered()
    zr_lastline_get()
  end

  #: (value) -> void
  def rb_lastline_set(v)
    Machine.gates_enter
    zr_c_entered()
    zr_lastline_set(v)
  end

  #: () -> value
  def rb_backref_get
    Machine.gates_enter
    zr_c_entered()
    zr_backref_get()
  end

  #: (value) -> void
  def rb_backref_set(v)
    Machine.gates_enter
    zr_c_entered()
    zr_backref_set(v)
  end

  # rb_enc_reg_new: `Regexp.new` of `len` bytes in the encoding `enc`, and
  # rb_reg_regcomp: of a String with no options.
  #: (ptr, word, ptr, i32) -> value
  def rb_enc_reg_new(source, len, enc, options) = zr_capi_reg_new(zr_str_new_at(source, len, zr_capi_enc_index(enc)), options)

  #: (value) -> value
  def rb_reg_regcomp(source) = zr_capi_reg_new(source, Machine.i32(0))

  # rb_reg_quote: `Regexp.escape(str)`.
  #: (value) -> value
  def rb_reg_quote(str) = zr_capi_call1(zr_core_class(Machine.id(:Regexp)), Machine.id(:escape), str)

  # rb_reg_match2: `~re`, a match with `$_`.
  #: (value) -> value
  def rb_reg_match2(re) = zr_capi_call0(re, Machine.id(:~))

  #: (value) -> i32
  def rb_reg_options(re) = Machine.i32(zr_fix2long(zr_capi_call0(re, Machine.id(:options))))

  # The parts of a match, nil for no match: rb_reg_last_match is `$&`,
  # rb_reg_match_pre and rb_reg_match_post the text around it, and
  # rb_reg_match_last `$+`.
  #: (value) -> value
  def rb_reg_last_match(match) = zr_capi_match_part(match, Machine.id(:to_s))

  #: (value) -> value
  def rb_reg_match_pre(match) = zr_capi_match_part(match, Machine.id(:pre_match))

  #: (value) -> value
  def rb_reg_match_post(match) = zr_capi_match_part(match, Machine.id(:post_match))

  #: (value) -> value
  def rb_reg_match_last(match)
    Machine.gates_enter
    zr_c_entered()
    match == QNIL ? match : zr_c_result(zr_match_last(match))
  end

  #: (value, word) -> value
  def zr_capi_match_part(match, mid)
    match == QNIL ? match : zr_capi_call0(match, mid)
  end

  # rb_reg_nth_defined: whether group `nth` took part in the match, nil
  # when there is no such group.
  #: (i32, value) -> value
  def rb_reg_nth_defined(nth, match)
    Machine.gates_enter
    zr_c_entered()
    if match == QNIL
      return match
    end
    n = Machine.sword(nth)
    count = zr_match_count(match)
    if n < 0
      n += count
      if n <= 0
        return Machine.value(QNIL)
      end
    end
    n < count ? zr_bool(zr_match_begin(match, n) >= 0) : Machine.value(QNIL)
  end

  # rb_memcicmp: memcmp(3) with no regard to the case of ASCII letters.
  #: (ptr, ptr, word) -> i32
  def rb_memcicmp(a, b, len)
    Machine.gates_enter
    i = 0
    while i < len
      d = zr_capi_fold(Machine.u8(Machine.load8(a + i, 0))) - zr_capi_fold(Machine.u8(Machine.load8(b + i, 0)))
      if d != 0
        return Machine.i32(d)
      end
      i += 1
    end
    Machine.i32(0)
  end
end
