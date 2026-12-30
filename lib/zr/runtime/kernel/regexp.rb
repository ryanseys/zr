# Derived from Onigmo (BSD-2-Clause); see THIRD_PARTY_NOTICES.md.
#
# Regexp on the Onigmo matcher of the kernel (lib/zr/runtime/kernel/onig_*.rb).
# A T_REGEXP cell contains the program that the core compiled. A search
# leaves its match in `$~` of the calling method
# (lib/zr/runtime/kernel/backref.rb).
#
# The matcher, its encoders, tables and stack (lib/zr/runtime/kernel/onig_*.rb)
# and the parser, tree setup, optimizer and compiler of the core
# (lib/zr/runtime/core/regexp/onig/*) are Onigmo, the regular expression engine
# of CRuby, written again in Ruby:
#
#   Copyright (c) 2002-2013 K.Kosako <sndgk393 AT ybb DOT ne DOT jp>
#   Copyright (c) 2011-2016 K.Takata <kentkt AT csc DOT jp>
#   All rights reserved.
#
#   Redistribution and use in source and binary forms, with or without
#   modification, are permitted provided that the following conditions
#   are met:
#   1. Redistributions of source code must retain the above copyright
#      notice, this list of conditions and the following disclaimer.
#   2. Redistributions in binary form must reproduce the above copyright
#      notice, this list of conditions and the following disclaimer in the
#      documentation and/or other materials provided with the distribution.
#
#   THIS SOFTWARE IS PROVIDED BY THE AUTHOR AND CONTRIBUTORS ``AS IS'' AND
#   ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
#   IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
#   ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR OR CONTRIBUTORS BE LIABLE
#   FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
#   DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
#   OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
#   HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT
#   LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY
#   OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF
#   SUCH DAMAGE.

module Zr::Kern
  # `program` is the pattern compiled for the encoding of the source, as
  # the program String of lib/zr/runtime/core/regexp/onig/program.rb. `alt` is
  # nil or the Hash of programs that Regexp#program_for compiled again for
  # subjects in other encodings. `names` contains
  # [[name, [group numbers]], ...]. `limit` is the timeout of the pattern
  # in nanoseconds, or 0 for none.
  #
  # `ascii_program` is what the last match of an ASCII text ran, and
  # `ascii_index` the encoding of that text, or -1 before the first one.
  # `wide_program` and `wide_index` are the same for a text with other
  # characters. So only the first match of a kind of text chooses.
  #
  # The first fields are CRuby's struct RRegexp, which C reads inline:
  # `source` is RREGEXP_SRC; `variants` is ruby's list of compiles for
  # other encodings, always empty here (`alt` has them). C's regex_t
  # (RREGEXP_PTR) is the address just past them, which C passes back to
  # onig_search and the like (capi/regex.rb).
  class RRegexp < Layout
    attr_reader :basic #: RBasic
    attr_accessor :source #: value
    attr_accessor :variants #: word
    attr_accessor :options #: word
    attr_accessor :program #: value
    attr_accessor :names #: value
    attr_accessor :alt #: value
    attr_accessor :limit #: word
    attr_accessor :ascii_index #: word
    attr_accessor :ascii_program #: value
    attr_accessor :wide_index #: word
    attr_accessor :wide_program #: value
  end

  T_REGEXP = 6
  G_REGEXP = 42
  G_REGEXP_LITERALS = 43

  # `Regexp.allocate`: a regexp cell with no pattern. All readers report
  # it as uninitialized until an `initialize` puts a pattern in it. This
  # is CRuby's rb_reg_s_alloc. A Regexp subclass also allocates with it,
  # so the empty cell that its initialize fills is a real regexp from the
  # start.
  #: (value) -> value
  def zr_regexp_alloc(klass)
    re = zr_alloc_owner(T_REGEXP, klass, RRegexp.size)
    zr_regexp_empty(re)
    re
  end

  # A new cell has no pattern.
  #: (value) -> void
  def zr_regexp_empty(re)
    RRegexp[re].variants = 0
    RRegexp[re].source = Machine.value(QNIL)
    RRegexp[re].options = 0
    RRegexp[re].names = Machine.value(QNIL)
    RRegexp[re].program = Machine.value(QNIL)
    RRegexp[re].limit = 0
    zr_regexp_forget(re)
  end

  # Nothing is compiled for other encodings, and no text was matched.
  #: (value) -> void
  def zr_regexp_forget(re)
    RRegexp[re].alt = Machine.value(QNIL)
    RRegexp[re].ascii_index = -1
    RRegexp[re].ascii_program = Machine.value(QNIL)
    RRegexp[re].wide_index = -1
    RRegexp[re].wide_program = Machine.value(QNIL)
  end

  # Copies the pattern of `other` into the empty cell `re`: its source,
  # options, names and program. These never change, so the copy shares
  # them. The copy compiles its own programs for other encodings.
  #: (value, value) -> value
  def zr_regexp_copy_from(re, other)
    RRegexp[re].source = RRegexp[other].source
    RRegexp[re].options = RRegexp[other].options
    RRegexp[re].names = RRegexp[other].names
    RRegexp[re].program = RRegexp[other].program
    RRegexp[re].limit = RRegexp[other].limit
    zr_regexp_forget(re)
    re
  end

  # The compile of `source` under the option `bits` that the host makes
  # with CRuby, or nil (lib/zr/machine/host/walk/regexps.rb). A binary has
  # none: the core compiles each pattern itself (`Regexp.compiled`).
  #: (value, value) -> value
  def zr_regexp_host_compile(source, bits)
    Machine.value(QNIL)
  end

  # Puts the compiled `program` into the empty cell `re`, with the
  # `options` (Ruby's bits) that it was compiled with, `shown` (the text
  # as written, which the Regexp reports as its source) and its `names`.
  #: (value, value, value, value, value) -> value
  def zr_regexp_seat(re, program, shown, options, names)
    RRegexp[re].program = program
    zr_regexp_forget(re)
    RRegexp[re].source = shown
    RRegexp[re].options = zr_fix2long(options)
    RRegexp[re].names = names
    re
  end

  # The programs compiled for other encodings: nil or a Hash.
  #: (value) -> value
  def zr_regexp_alt(re)
    RRegexp[re].alt
  end

  #: (value, value) -> value
  def zr_regexp_alt_set(re, programs)
    RRegexp[re].alt = programs
    programs
  end

  # The number of groups that the program captures.
  #: (value) -> value
  def zr_regexp_captures(re)
    zr_fix(OnigProg[RString[RRegexp[re].program].ptr].num_mem)
  end

  # The named groups: [[name, [group numbers]], ...].
  #: (value) -> value
  def zr_regexp_names(re)
    RRegexp[re].names
  end

  # The pattern's own program.
  #: (value) -> value
  def zr_regexp_program(re)
    RRegexp[re].program
  end

  # The program for matches of `text`, or undef after an error
  # (rb_reg_prepare_re).
  #: (value, value) -> value
  def zr_regexp_program_for(re, text)
    program = zr_regexp_ready(re, text)
    program == QNIL ? zr_regexp_prepare(re, text) : program
  end

  # The program that the last match of a text like `text` ran, or nil.
  #: (value, value) -> value
  def zr_regexp_ready(re, text)
    cr = zr_str_coderange(text)
    index = zr_str_encoding_index(text)
    if cr == FL_CR_7BIT
      return RRegexp[re].ascii_index == index ? RRegexp[re].ascii_program : Machine.value(QNIL)
    end
    cr == FL_CR_VALID && RRegexp[re].wide_index == index ? RRegexp[re].wide_program : Machine.value(QNIL)
  end

  # The core finds the program, or compiles it: Regexp#program_for.
  #: (value, value) -> value
  def zr_regexp_prepare(re, text)
    argv = Machine.slot(8)
    Machine.store64(argv, 0, Machine.word(text))
    zr_dispatch(0, re, Machine.id(:program_for), 1, argv, SEND_CORE, Machine.value(QNIL))
  end
  slow :zr_regexp_prepare

  # Matches of texts like `text` run `program` from now on.
  #: (value, value, value) -> value
  def zr_regexp_keep_m(re, text, program)
    if zr_str_coderange(text) == FL_CR_7BIT
      RRegexp[re].ascii_index = zr_str_encoding_index(text)
      RRegexp[re].ascii_program = program
    else
      RRegexp[re].wide_index = zr_str_encoding_index(text)
      RRegexp[re].wide_program = program
    end
    program
  end

  # A region of this many groups is on the stack: 2 words a group. A
  # pattern with more groups takes the buffer that all searches share.
  REGION_GROUPS = 16

  # rb_reg_search: searches `text` from byte `from` to its end, or if `back`
  # from there to its start. The match is `$~` of the frame `home` from now
  # on, and the result, which can be spare. nil is no match, and undef an
  # error.
  #
  # `how` is one of the TEXT_ values. `position` is 0, or takes the byte that
  # the search matched at, which is before a `\K`.
  #: (ptr, value, value, word, word, bool, ptr) -> value
  def zr_regexp_find(home, re, text, how, from, back, position)
    if from < 0 || from > RString[text].len
      zr_backref_clear(home)
      return Machine.value(QNIL)
    end
    program = zr_regexp_program_for(re, text)
    return program if program == QUNDEF
    prog = RString[program].ptr
    groups = OnigProg[prog].num_mem + 1
    region = Machine.slot(REGION_GROUPS * 16)
    if groups > REGION_GROUPS
      region = zr_onig_scratch(0, groups * 16)
      return zr_no_memory() if region == 0
    end
    base = RString[text].ptr
    stop = base + RString[text].len
    r = zr_onig_search(prog, base, stop, base + from, back ? base : stop, region, zr_regexp_limit_for(re))
    found = Machine.value(QNIL)
    if r >= 0
      found = zr_backref_put(home, re, text, region, groups, how)
      if position != 0
        Machine.store64(position, 0, r)
      end
    elsif r != ONIG_MISMATCH
      found = zr_regexp_failed(r)
    else
      zr_backref_clear(home)
    end
    if groups > REGION_GROUPS
      zr_onig_scratch_free(0, region)
    end
    found
  end

  # Raises the error of a search or a match that ended with the code `r`,
  # one below ONIG_MISMATCH: it took too long, or memory had no room for
  # its stack.
  #: (word) -> value
  def zr_regexp_failed(r)
    if r == ONIGERR_MEMORY
      return zr_no_memory()
    end
    error = zr_core_const(zr_core_class(Machine.id(:Regexp)), Machine.id(:TimeoutError))
    zr_raise_msg(error, Machine.bytes("regexp match timeout"), 20)
  end
  slow :zr_regexp_failed

  # What the core calls (lib/zr/runtime/core/regexp.rb, string.rb).

  # The MatchData of a search, or nil.
  #: (value, value, value, value) -> value
  def zr_regexp_search_m(re, text, from, back)
    m = zr_regexp_find(zr_backref_home(), re, text, TEXT_KEPT, zr_fix2long(from), back == QTRUE, Machine.ptr(0))
    zr_special_p(m) ? m : zr_match_keep(m)
  end

  # `re =~ text`: the character that the search matched at, or nil. false
  # for a `text` that is no String.
  #: (value, value) -> value
  def zr_regexp_match_op_m(re, text)
    if !zr_cell_p(text, T_STRING)
      return Machine.value(QFALSE)
    end
    at = Machine.slot(8)
    m = zr_regexp_find(zr_backref_home(), re, text, TEXT_KEPT, 0, false, at)
    if zr_special_p(m)
      return m
    end
    position = zr_fix(Machine.load64(at, 0))
    zr_str_known_ascii_p(text) ? position : zr_str_byte_to_char(text, position)
  end

  # `re === text`: true or false, or nil for a `text` that is no String.
  #: (value, value) -> value
  def zr_regexp_eqq_m(re, text)
    if !zr_cell_p(text, T_STRING)
      return Machine.value(QNIL)
    end
    m = zr_regexp_find(zr_backref_home(), re, text, TEXT_KEPT, 0, false, Machine.ptr(0))
    return m if m == QUNDEF
    zr_bool(m != QNIL)
  end

  # Whether a search from byte `from` finds anything. `$~` stays as it is.
  #: (value, value, value) -> value
  def zr_regexp_match_p_m(re, text, from)
    program = zr_regexp_program_for(re, text)
    return program if program == QUNDEF
    base = RString[text].ptr
    stop = base + RString[text].len
    r = zr_onig_search(RString[program].ptr, base, stop, base + zr_fix2long(from), stop, Machine.ptr(0), zr_regexp_limit_for(re))
    if r < ONIG_MISMATCH
      return zr_regexp_failed(r)
    end
    zr_bool(r >= 0)
  end

  # Where the match of a search begins, as a byte offset or as the number of
  # a character, or nil.
  #: (value, value, value, value, value) -> value
  def zr_regexp_index_m(re, text, from, back, bytes)
    m = zr_regexp_find(zr_backref_home(), re, text, TEXT_KEPT, zr_fix2long(from), back == QTRUE, Machine.ptr(0))
    if zr_special_p(m)
      return m
    end
    at = zr_fix(zr_match_begin(m, 0))
    bytes == QTRUE || zr_str_known_ascii_p(text) ? at : zr_str_byte_to_char(text, at)
  end

  # rb_str_subpat: `text[re, n]`, the text of the group with the number or
  # the name `n`, or nil.
  #: (value, value, value) -> value
  def zr_regexp_group_m(re, text, n)
    m = zr_regexp_find(zr_backref_home(), re, text, TEXT_KEPT, 0, false, Machine.ptr(0))
    if zr_special_p(m)
      return m
    end
    i = zr_match_index(m, n, false)
    i == MATCH_NO_INDEX ? Machine.value(QUNDEF) : zr_match_nth(m, i)
  end

  # Whether `text` begins with a match (rb_reg_start_with_p).
  #: (value, value) -> value
  def zr_regexp_start_m(re, text)
    home = zr_backref_home()
    program = zr_regexp_program_for(re, text)
    return program if program == QUNDEF
    prog = RString[program].ptr
    groups = OnigProg[prog].num_mem + 1
    region = zr_onig_scratch(0, groups * 16)
    return zr_no_memory() if region == 0
    base = RString[text].ptr
    r = zr_onig_match(prog, base, base + RString[text].len, base, region, zr_regexp_limit_for(re))
    if r >= 0
      zr_backref_put(home, re, text, region, groups, TEXT_KEPT)
    elsif r == ONIG_MISMATCH
      zr_backref_clear(home)
    end
    zr_onig_scratch_free(0, region)
    r < ONIG_MISMATCH ? zr_regexp_failed(r) : zr_bool(r >= 0)
  end

  # The length of the match of `program` at exactly byte `at`, or nil.
  #: (value, value, value, value) -> value
  def zr_regexp_length_m(re, program, text, at)
    base = RString[text].ptr
    r = zr_onig_match(RString[program].ptr, base, base + RString[text].len, base + zr_fix2long(at), Machine.ptr(0), zr_regexp_limit_for(re))
    if r < ONIG_MISMATCH
      return zr_regexp_failed(r)
    end
    r < 0 ? Machine.value(QNIL) : zr_fix(r)
  end

  # Adds `n` to the offsets of each group that took part.
  #: (ptr, word, word) -> void
  def zr_region_shift(region, groups, n)
    i = 0
    while i < groups * 2
      at = Machine.load64(region + (i * 8), 0)
      if at >= 0
        Machine.store64(region + (i * 8), 0, at + n)
      end
      i += 1
    end
  end

  # The maximum time in nanoseconds for a match of `re`: its own timeout,
  # else Regexp.timeout, else 0 for no limit.
  #: (value) -> word
  def zr_regexp_limit_for(re)
    RRegexp[re].limit != 0 ? RRegexp[re].limit : Machine.load64(Machine.static(:regexp_limit, 8), 0)
  end

  #: (value) -> void
  def zr_mark_regexp(re)
    zr_mark(RRegexp[re].source)
    zr_mark(RRegexp[re].names)
    zr_mark(RRegexp[re].program)
    zr_mark(RRegexp[re].alt)
    zr_mark(RRegexp[re].ascii_program)
    zr_mark(RRegexp[re].wide_program)
  end

  # A regexp has no memory outside the heap.
  #: (value) -> void
  def zr_release_regexp(re)
  end

  #: (value) -> value
  def zr_regexp_source(re)
    RRegexp[re].source
  end

  #: (value) -> value
  def zr_regexp_options(re)
    zr_fix(RRegexp[re].options)
  end

  # `/#{x}/o`: the regexp of the site, made once. It is nil until the
  # site runs, and then the caller makes it. As in vm_once_dispatch, the
  # first fiber to run the site claims it: another fiber that runs the
  # site meanwhile waits for the regexp. The claim names the fiber and
  # the frame that runs the site. A frame that leaves before it makes the
  # regexp (a throw out of the interpolation) ends its claim, and the
  # next run makes the regexp again.
  #: (word) -> value
  def zr_regexp_once(index)
    while true
      kept = zr_site_literal(G_REGEXP_LITERALS, index)
      if kept != QNIL
        return kept
      end
      claim = zr_site_literal(G_REGEXP_LITERALS, zr_regexp_once_claim_key(index))
      if claim == QNIL || zr_ary_at(claim, 0) == zr_fiber_current() || !zr_regexp_once_making_p(claim)
        break
      end
      # Thread.pass would leave a sleeping maker asleep: a tick of sleep
      # lets the scheduler wake it.
      tick = Machine.roots(1)
      Machine.store64(tick, 0, Machine.word(zr_float_new(Machine.f64(ONCE_WAIT_BITS))))
      r = zr_core_send(zr_fiber_current(), Machine.id(:sleep), 1, tick)
      return r if r == QUNDEF
    end
    top = Task[zr_task()].top
    claim = zr_ary_hidden_new(3)
    zr_ary_push(claim, zr_fiber_current())
    zr_ary_push(claim, zr_fix(Machine.word(top)))
    zr_ary_push(claim, zr_fix(zr_frame_serial(top)))
    zr_site_literal_set(G_REGEXP_LITERALS, zr_regexp_once_claim_key(index), claim)
    Machine.value(QNIL)
  end

  # 0.001, the seconds that a fiber waits for a claim at a time.
  ONCE_WAIT_BITS = 0x3F50624DD2F1A9FC

  # The literal table keeps a site's claim at the negative key of the site.
  #: (word) -> word
  def zr_regexp_once_claim_key(index)
    0 - 1 - index
  end

  # Whether the frame of a claim is still on its fiber's stack.
  #: (value) -> bool
  def zr_regexp_once_making_p(claim)
    t = RFiber[zr_ary_at(claim, 0)].task
    if t == 0
      return false
    end
    frame = Machine.ptr(zr_fix2long(zr_ary_at(claim, 1)))
    serial = zr_fix2long(zr_ary_at(claim, 2))
    rec = Task[t].top
    while rec != 0
      if rec == frame
        return Frame[rec].serial == serial
      end
      rec = Frame[rec].prev
    end
    false
  end

  # Keeps the regexp that the site made, ends the claim, and returns the
  # site's regexp.
  #: (word, value) -> value
  def zr_regexp_once_set(index, re)
    zr_site_literal_set(G_REGEXP_LITERALS, zr_regexp_once_claim_key(index), Machine.value(QNIL))
    kept = zr_site_literal(G_REGEXP_LITERALS, index)
    if kept != QNIL
      return kept
    end
    zr_site_literal_set(G_REGEXP_LITERALS, index, re)
    re
  end

  # A regexp literal, which the core compiles.
  #: (ptr, ptr, word, word, word) -> value
  def zr_regexp_literal(cell, bytes, len, options, pinned)
    slot = Machine.roots(3)
    Machine.store64(slot, 0, Machine.word(zr_str_fstring(bytes, len, ENC_UTF8)))
    Machine.store64(slot, 8, Machine.word(zr_fix(options)))
    Machine.store64(slot, 16, Machine.word(pinned < 0 ? Machine.value(QNIL) : zr_fix(pinned)))
    # The compile is the core's own work, which ruby does as it parses:
    # a core send, which no TracePoint sees.
    re = zr_dispatch(0, zr_global(G_REGEXP), Machine.id(:literal), 3, slot, SEND_CORE, Machine.value(QNIL))
    return re if re == QUNDEF
    RBasic[re].flags = RBasic[re].flags | FL_FREEZE
    zr_literal_keep(cell, re)
  end

  # Sets a timeout in nanoseconds (0 for none): the timeout of `re`, or
  # Regexp.timeout when `re` is nil. Returns the timeout.
  #: (value, value) -> value
  def zr_regexp_limit_set(re, nanoseconds)
    if re == QNIL
      Machine.store64(Machine.static(:regexp_limit, 8), 0, zr_fix2long(nanoseconds))
    else
      RRegexp[re].limit = zr_fix2long(nanoseconds)
    end
    nanoseconds
  end

  #: (value) -> value
  def zr_regexp_limit(re)
    zr_fix(re == QNIL ? Machine.load64(Machine.static(:regexp_limit, 8), 0) : RRegexp[re].limit)
  end
end
