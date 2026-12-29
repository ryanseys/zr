# Derived from Onigmo (BSD-2-Clause); see THIRD_PARTY_NOTICES.md.
#
# Regexp on the Onigmo matcher of the kernel (lib/zr/runtime/kernel/onig_*.rb).
# A T_REGEXP cell contains the program that the core compiled. A search
# returns the byte offsets of all groups. The last match (`$~`) is in
# the frame record of the calling method, as in CRuby.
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
    RRegexp[re].variants = 0
    RRegexp[re].source = Machine.value(QNIL)
    RRegexp[re].options = 0
    RRegexp[re].names = Machine.value(QNIL)
    RRegexp[re].program = Machine.value(QNIL)
    RRegexp[re].alt = Machine.value(QNIL)
    RRegexp[re].limit = 0
    re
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
    RRegexp[re].alt = Machine.value(QNIL)
    RRegexp[re].limit = RRegexp[other].limit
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
    RRegexp[re].alt = Machine.value(QNIL)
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

  # The region that a search of `program` fills: 2 * (num_mem + 1) words,
  # in the scratch buffer that all searches share. `zr_regexp_region_free`
  # releases it.
  #: (ptr) -> ptr
  def zr_regexp_region_new(prog)
    zr_onig_scratch(0, (OnigProg[prog].num_mem + 1) * 16)
  end

  #: (ptr) -> void
  def zr_regexp_region_free(region)
    zr_onig_scratch_free(0, region)
  end

  # Searches `str` from byte `start` (backward to it when `backward`).
  # Returns nil, or [position, begin0, end0, begin1, end1, ...]: the byte
  # where the match started (before a `\K`), then the offsets of each
  # group, with -1 for a group that did not match. `program` is the one
  # that Regexp#program_for chose, or nil for the pattern's own.
  #: (value, value, value, value, value) -> value
  def zr_regexp_search(re, program, str, start, backward)
    if program == QNIL
      program = RRegexp[re].program
    end
    prog = RString[program].ptr
    region = zr_regexp_region_new(prog)
    base = RString[str].ptr
    stop = base + RString[str].len
    from = base + zr_fix2long(start)
    range = backward == QTRUE ? base : stop
    r = zr_onig_search(prog, base, stop, from, range, region, zr_regexp_limit_for(re))
    if r < 0
      zr_regexp_region_free(region)
      return zr_regexp_failed(r)
    end
    out = zr_region_offsets(region, OnigProg[prog].num_mem, r)
    zr_regexp_region_free(region)
    out
  end

  # The result of a search that found nothing (nil), or that the time
  # limit stopped.
  #: (word) -> value
  def zr_regexp_failed(r)
    if r != ONIGERR_TIMEOUT
      return Machine.value(QNIL)
    end
    error = zr_core_const(zr_core_class(Machine.id(:Regexp)), Machine.id(:TimeoutError))
    zr_raise_msg(error, Machine.bytes("regexp match timeout"), 20)
  end

  # Matches `str` at exactly byte `start`, as a `\A` anchor would.
  #: (value, value, value, value) -> value
  def zr_regexp_match_at(re, program, str, start)
    if program == QNIL
      program = RRegexp[re].program
    end
    prog = RString[program].ptr
    region = zr_regexp_region_new(prog)
    base = RString[str].ptr
    stop = base + RString[str].len
    r = zr_onig_match(prog, base, stop, base + zr_fix2long(start), region, zr_regexp_limit_for(re))
    if r < 0
      zr_regexp_region_free(region)
      return zr_regexp_failed(r)
    end
    out = zr_region_offsets(region, OnigProg[prog].num_mem, zr_fix2long(start))
    zr_regexp_region_free(region)
    out
  end

  # Makes [position, beg0, end0, ...] from a region of num_mem + 1 groups.
  #: (ptr, word, word) -> value
  def zr_region_offsets(region, num_mem, position)
    zr_region_offsets_after(region, num_mem, position, 0)
  end

  # The same offsets, for a match whose text starts `base` bytes into the
  # String, counted from the start of the String. -1 stays -1.
  #: (ptr, word, word, word) -> value
  def zr_region_offsets_after(region, num_mem, position, base)
    n = num_mem + 1
    out = zr_ary_new(n * 2 + 1)
    zr_ary_push(out, zr_fix(position + base))
    i = 0
    while i < n
      beg = Machine.word(Machine.load64(region + (i * 16), 0))
      stop = Machine.word(Machine.load64(region + (i * 16), 8))
      zr_ary_push(out, zr_fix(beg < 0 ? beg : beg + base))
      zr_ary_push(out, zr_fix(stop < 0 ? stop : stop + base))
      i += 1
    end
    out
  end

  # StringScanner's onig_match and onig_search. The text starts `base`
  # bytes into `str` (the scan pointer, or 0 for a fixed anchor). The
  # match is tried at byte `start`, or searched for from there to the end.
  # Offsets count from the start of the String.
  #: (value, value, value, value, value, value) -> value
  def zr_regexp_scan_in(re, program, str, base, start, search)
    if program == QNIL
      program = RRegexp[re].program
    end
    prog = RString[program].ptr
    region = zr_regexp_region_new(prog)
    origin = RString[str].ptr + zr_fix2long(base)
    stop = RString[str].ptr + RString[str].len
    at = RString[str].ptr + zr_fix2long(start)
    r = 0
    if search == QTRUE
      r = zr_onig_search(prog, origin, stop, at, stop, region, zr_regexp_limit_for(re))
    else
      r = zr_onig_match(prog, origin, stop, at, region, zr_regexp_limit_for(re))
    end
    if r < 0
      zr_regexp_region_free(region)
      return zr_regexp_failed(r)
    end
    position = search == QTRUE ? r : zr_fix2long(start) - zr_fix2long(base)
    out = zr_region_offsets_after(region, OnigProg[prog].num_mem, position, zr_fix2long(base))
    zr_regexp_region_free(region)
    out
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
    claim = zr_ary_new(3)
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

  # A regexp literal. The core compiles it the first time its site runs.
  # After that, the site gets the same frozen object from the literal
  # table, at the index of the site.
  #: (word, ptr, word, word, word) -> value
  def zr_regexp_literal(index, bytes, len, options, pinned)
    re = zr_site_literal(G_REGEXP_LITERALS, index)
    if re != QNIL
      return re
    end
    slot = Machine.roots(3)
    Machine.store64(slot, 0, Machine.word(zr_str_fstring(bytes, len, ENC_UTF8)))
    Machine.store64(slot, 8, Machine.word(zr_fix(options)))
    Machine.store64(slot, 16, Machine.word(pinned < 0 ? Machine.value(QNIL) : zr_fix(pinned)))
    # The compile is the core's own work, which ruby does as it parses:
    # a core send, which no TracePoint sees.
    re = zr_dispatch(0, zr_global(G_REGEXP), Machine.id(:literal), 3, slot, SEND_CORE, Machine.value(QNIL))
    return re if re == QUNDEF
    RBasic[re].flags = RBasic[re].flags | FL_FREEZE
    zr_site_literal_set(G_REGEXP_LITERALS, index, re)
    re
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

  # Returns the frame record whose `$~` the running code sees. A block
  # uses the one of the scope that it is written in (a block of the core
  # library too), an eval the one of its Binding or of the code that called
  # it, and a core method the one of its caller, unless it matches for its
  # own work (`owns_backref`): then the match stays in its own record and
  # the program's `$~` is left alone, as a C function's matches leave it.
  #: () -> ptr
  def zr_backref_home
    zr_backref_home_from(Task[zr_task()].top)
  end

  # The same, for code that runs in the frame `rec`. A block's frame keeps
  # the cell of its scope once it has found it, so the next access has it
  # at hand, and so has the next call of a block that calls itself
  # (zr_backref_around).
  #: (ptr) -> ptr
  def zr_backref_home_from(rec)
    block = Machine.ptr(0)
    while rec != 0 && Frame[rec].svars == QNIL
      meta = Frame[rec].meta
      if meta == 0
        break
      end
      kind = FrameMeta[meta].kind
      if (kind == KIND_BLOCK || kind == KIND_HIDDEN || kind == KIND_EVAL) && FrameMeta[meta].parent != 0
        up = zr_backref_around(rec)
        if up == rec
          break
        end
        if block == 0
          block = rec
        end
        rec = up
      elsif FrameMeta[meta].file_len != 0 || FrameMeta[meta].owns_backref != 0
        break
      else
        rec = Frame[rec].prev
      end
    end
    if block != 0 && rec != 0
      Frame[block].svars = Frame[rec].svars
    end
    rec
  end

  # One step from the frame `rec` of a block or an eval to the scope whose
  # `$~` it uses: the frame of the code that it is written in. It is `rec`
  # itself when that has the cell now, or when there is no frame and no
  # cell of the scope to share: then the `$~` is the call's own.
  #: (ptr) -> ptr
  def zr_backref_around(rec)
    meta = Frame[rec].meta
    up = Frame[rec].prev
    if FrameMeta[meta].kind == KIND_EVAL
      # The frame that runs the code has the cell of its Binding
      # (zr_binding_run), if it runs in one.
      if up != 0 && Frame[up].svars != QNIL && Frame[up].meta != 0 && FrameMeta[Frame[up].meta].file_len == 0
        Frame[rec].svars = Frame[up].svars
        return rec
      end
      return zr_backref_nearest(rec)
    end
    if Frame[rec].entry == 0
      # A block that a site runs inline has no Proc: its frame is above
      # the iterator's, which is above the site's (zr_iter_enter). The
      # body of a define_method method has none either.
      return FrameMeta[meta].twin == 0 ? Frame[up].prev : zr_backref_nearest(rec)
    end
    p = Machine.value(Frame[rec].entry)
    if (RBasic[p].flags & FL_PROC_SVARS) != 0
      Frame[rec].svars = zr_stack_svars(RProc[p].svars)
      return rec
    end
    if (RBasic[p].flags & FL_ISOLATED) != 0
      return rec
    end
    while up != 0
      if up == RProc[p].home && Frame[up].serial == RProc[p].serial
        return up
      end
      if up == RProc[p].ret_home && Frame[up].serial == RProc[p].ret_serial
        return up
      end
      if Frame[up].svars != QNIL && zr_backref_shared_p(up, p)
        Frame[rec].svars = Frame[up].svars
        return rec
      end
      up = Frame[up].prev
    end
    rec
  end

  # Whether the frame `rec`, which has a cell, is one of a block that is in
  # the same scope as the block `p`: a `return` in both leaves the same
  # frame.
  #: (ptr, value) -> bool
  def zr_backref_shared_p(rec, p)
    if !zr_block_frame_p(rec) || Frame[rec].entry == 0 || RProc[p].ret_serial == 0
      return false
    end
    q = Machine.value(Frame[rec].entry)
    (RBasic[q].flags & FL_ISOLATED) == 0 && RProc[q].ret_home == RProc[p].ret_home && RProc[q].ret_serial == RProc[p].ret_serial
  end

  # The nearest frame of the scope around the block or the eval that runs in
  # `rec`, or of a scope further out when that one has returned, or `rec`.
  #: (ptr) -> ptr
  def zr_backref_nearest(rec)
    meta = Frame[rec].meta
    while FrameMeta[meta].kind == KIND_BLOCK || FrameMeta[meta].kind == KIND_HIDDEN || FrameMeta[meta].kind == KIND_EVAL
      meta = FrameMeta[meta].parent
      if meta == 0
        return rec
      end
      up = Frame[rec].prev
      while up != 0 && Frame[up].meta != meta
        up = Frame[up].prev
      end
      if up != 0
        return up
      end
    end
    rec
  end

  # The def, class body or file that the block or eval scope `meta` is in.
  #: (ptr) -> ptr
  def zr_backref_scope_meta(meta)
    while meta != 0 && (FrameMeta[meta].kind == KIND_BLOCK || FrameMeta[meta].kind == KIND_HIDDEN || FrameMeta[meta].kind == KIND_EVAL)
      meta = FrameMeta[meta].parent
    end
    meta
  end

  # The `$~` and `$_` of the scope that called the core method that runs
  # now, as CRuby's ifunc keeps them in `svar_lep` when the method makes
  # its block. A block of the core library can run after its method
  # returned (an `each` that keeps the block calls it later). Then its
  # matches still set `$~` of that scope, through the cell this returns.
  #: () -> value
  def zr_backref_scope_m
    zr_scope_svars(Task[zr_task()].top)
  end

  # A match that a core block made sets the `$~` of the scope that
  # zr_backref_scope_m gave, as well as its own.
  #: (value) -> value
  def zr_backref_forward_m(svars)
    if svars != QNIL
      zr_ary_store(zr_stack_svars(svars), 0, zr_backref_get())
    end
    Machine.value(QNIL)
  end

  # The cell of the `$~` and `$_` of the scope that the code in the frame
  # `rec` is written in, for a Proc, a Binding or a core block that uses
  # them later, maybe on another stack (zr_stack_svars).
  #: (ptr) -> value
  def zr_scope_svars(rec)
    home = zr_backref_home_from(rec)
    cell = home == 0 ? zr_svars_new() : zr_svars(home)
    t = zr_task()
    cell == Task[t].root_svars ? Task[t].root_from : cell
  end

  # The cell that the stack which runs now uses for a scope whose own is
  # `cell`. The stack of a Thread or a Fiber has another one for the scope
  # of the block that it started with (rb_fiber_start sets ec->root_lep to
  # its lep, so its svars are in ec->root_svar).
  #: (value) -> value
  def zr_stack_svars(cell)
    t = zr_task()
    if cell != Task[t].root_from
      return cell
    end
    if Task[t].root_svars == QNIL
      Task[t].root_svars = zr_svars_new()
    end
    Task[t].root_svars
  end

  # Whether the frame `rec` with `serial` is on a stack that waits for
  # this one: this task's, the stack of each fiber that resumed this
  # fiber, or the main task's. Their records stay mapped while they wait.
  #: (ptr, word) -> bool
  def zr_frame_live_near(rec, serial)
    if zr_frame_live(rec, serial)
      return true
    end
    fiber = RFiber[zr_fiber_current()].prev
    while !zr_special_p(fiber)
      if zr_frame_on_stack(Task[RFiber[fiber].task].top, rec, serial)
        return true
      end
      fiber = RFiber[fiber].prev
    end
    zr_frame_on_stack(Task[Machine.static(:task, Task.size)].top, rec, serial)
  end

  #: (ptr, ptr, word) -> bool
  def zr_frame_on_stack(top, rec, serial)
    while top != 0
      if top == rec
        return Frame[top].serial == serial
      end
      top = Frame[top].prev
    end
    false
  end

  # The cell with the `$~` and `$_` of the frame, an Array that is made at
  # the first write of one of them.
  #: (ptr) -> value
  def zr_svars(home)
    if Frame[home].svars == QNIL
      Frame[home].svars = zr_svars_new()
    end
    Frame[home].svars
  end

  #: () -> value
  def zr_svars_new
    cell = zr_ary_new(2)
    zr_ary_push(cell, Machine.value(QNIL))
    zr_ary_push(cell, Machine.value(QNIL))
    cell
  end

  #: (ptr, word) -> value
  def zr_svar_get(home, i)
    cell = Frame[home].svars
    cell == QNIL ? Machine.value(QNIL) : zr_ary_at(cell, i)
  end

  #: (value) -> value
  def zr_backref_set(v)
    home = zr_backref_home()
    if home != 0
      zr_ary_store(zr_svars(home), 0, v)
    end
    v
  end

  # `$~ = v` from a program: `v` must be a MatchData or nil, as the hook
  # of Kernel checks.
  #: (value) -> value
  def zr_backref_assign(v)
    argv = Machine.slot(24)
    Machine.store64(argv, 0, Machine.word(zr_sym(Machine.id(:$~))))
    Machine.store64(argv, 8, Machine.word(zr_sym(Machine.id(:$~))))
    Machine.store64(argv, 16, Machine.word(v))
    if zr_core_send(zr_global(G_KERNEL), Machine.id(:hooked_global), 3, argv) == QUNDEF
      return Machine.value(QUNDEF)
    end
    zr_backref_set(v)
  end

  #: () -> value
  def zr_backref_get
    home = zr_backref_home()
    home == 0 ? Machine.value(QNIL) : zr_svar_get(home, 0)
  end

  # The String and the offsets of a MatchData, hidden instance variables
  # that `MatchData#matched` sets.
  #: (value) -> value
  def zr_match_string(m)
    zr_field_get(m, Machine.id(:string), Machine.static(:match_string, IvarCache.size))
  end

  inline :zr_match_string

  #: (value) -> value
  def zr_match_offsets(m)
    zr_field_get(m, Machine.id(:offsets), Machine.static(:match_offsets, IvarCache.size))
  end

  inline :zr_match_offsets

  # The registers of a match, read as CRuby's rb_reg_nth_match and
  # related functions read them. `$1`, `$&`, `` $` ``, `$'`, `$+` and the
  # `` of a replacement never call MatchData methods that a user defines.
  # `m` is a MatchData or nil. Its offsets are
  # `[position, begin0, end0, begin1, end1, ...]`, as the search made them
  # (lib/zr/runtime/core/regexp.rb, MatchData#matched).
  #: (value, value) -> value
  def zr_match_nth(m, n)
    if m == QNIL
      return Machine.value(QNIL)
    end
    offsets = zr_match_offsets(m)
    i = zr_fix2long(n) * 2 + 1
    if i < 1 || i >= RArray[offsets].len
      return Machine.value(QNIL)
    end
    b = zr_fix2long(zr_ary_at(offsets, i))
    if b < 0
      return Machine.value(QNIL)
    end
    s = zr_match_string(m)
    zr_str_piece(s, RString[s].ptr + b, zr_fix2long(zr_ary_at(offsets, i + 1)) - b)
  end

  # `$+`: the last group that matched, or nil when no group matched.
  #: (value) -> value
  def zr_match_last(m)
    if m == QNIL
      return Machine.value(QNIL)
    end
    offsets = zr_match_offsets(m)
    i = (RArray[offsets].len - 1) / 2 - 1
    while i > 0 && zr_fix2long(zr_ary_at(offsets, i * 2 + 1)) < 0
      i -= 1
    end
    if i == 0
      return Machine.value(QNIL)
    end
    zr_match_nth(m, zr_fix(i))
  end

  # `` $` ``: the text before the match.
  #: (value) -> value
  def zr_match_pre(m)
    if m == QNIL
      return Machine.value(QNIL)
    end
    s = zr_match_string(m)
    zr_str_piece(s, RString[s].ptr, zr_fix2long(zr_ary_at(zr_match_offsets(m), 1)))
  end

  # `$'`: the text after the match.
  #: (value) -> value
  def zr_match_post(m)
    if m == QNIL
      return Machine.value(QNIL)
    end
    s = zr_match_string(m)
    e = zr_fix2long(zr_ary_at(zr_match_offsets(m), 2))
    zr_str_piece(s, RString[s].ptr + e, RString[s].len - e)
  end

  # `$_`, the last line read, is next to `$~`.
  #: (value) -> value
  def zr_lastline_set(v)
    home = zr_backref_home()
    if home != 0
      zr_ary_store(zr_svars(home), 1, v)
    end
    v
  end

  #: () -> value
  def zr_lastline_get
    home = zr_backref_home()
    home == 0 ? Machine.value(QNIL) : zr_svar_get(home, 1)
  end
end
