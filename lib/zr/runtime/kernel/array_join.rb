# frozen_string_literal: true

module Zr::Kern
  # Array#join of elements that have a text without any code of the program:
  # Strings, numbers, Symbols, nil, true and false. The text is made once,
  # with the size that it needs.

  # `ary.join(sep)`, where `sep` is a String or nil and `ary` is not empty.
  # Returns nil when an element needs a send, or when the encodings of two
  # texts cannot join: the core's own join makes the sends and the error.
  #: (value, value) -> value
  def zr_ary_join_plain(ary, sep)
    s = zr_join_strings(ary, sep)
    return s if s != QNIL
    strings = true
    # The kinds of elements whose class has ruby's own methods, as a mask.
    known = 0
    texts = ary
    n = RArray[ary].len
    i = 0
    while i < n
      v = zr_ary_at(ary, i)
      if !zr_cell_p(v, T_STRING)
        strings = false
        kind = zr_fixnum_p(v) ? 1 : (zr_symbol_p(v) ? 2 : 0)
        if (known & kind) == 0
          return Machine.value(QNIL) if !zr_join_own_p(v)
          known = known | kind
        end
        if kind == 0
          text = zr_obj_as_string(v)
          return text if text == QUNDEF
          if texts == ary
            texts = zr_ary_subseq(ary, 0, n)
            return texts if texts == QUNDEF
          end
          zr_ary_store(texts, i, text)
        end
      end
      i += 1
    end
    zr_join_texts(texts, sep, strings)
  end

  # ary_join_fast: the join of Strings that share one of ruby's three plain
  # encodings, with a separator that fits it. Else nil.
  #: (value, value) -> value
  def zr_join_strings(ary, sep)
    v = zr_ary_at(ary, 0)
    return Machine.value(QNIL) if !zr_cell_p(v, T_STRING)
    index = zr_str_encoding_index(v)
    return Machine.value(QNIL) if !zr_plain_encoding_p(index)
    n = RArray[ary].len
    cr = FL_CR_7BIT
    len = 0
    between = 0
    if sep != QNIL
      mark = zr_str_coderange(sep)
      return Machine.value(QNIL) if zr_str_encoding_index(sep) != index && mark != FL_CR_7BIT
      if n > 1
        cr = mark
      end
      between = RString[sep].len
      len = between * (n - 1)
    end
    i = 0
    while i < n
      v = zr_ary_at(ary, i)
      return Machine.value(QNIL) if !zr_cell_p(v, T_STRING) || zr_str_encoding_index(v) != index
      cr = zr_str_coderange_and(cr, zr_str_coderange(v))
      len += RString[v].len
      i += 1
    end
    s = zr_str_made(len)
    return s if s == QUNDEF
    zr_str_set_index(s, index)
    zr_str_set_coderange(s, cr)
    to = RString[s].ptr
    i = 0
    while i < n
      if i > 0 && between > 0
        zr_copy_bytes(to, RString[sep].ptr, between)
        to += between
      end
      v = zr_ary_at(ary, i)
      zr_copy_bytes(to, RString[v].ptr, RString[v].len)
      to += RString[v].len
      i += 1
    end
    s
  end

  # Whether ruby makes the text of `v` with its own methods only: `v` has a
  # `to_s` of ruby, and no conversion to a String or an Array. No other
  # object than a number, a Symbol, nil, true or false counts here, and
  # none counts while a TracePoint could see the call of `to_s`.
  #: (value) -> bool
  def zr_join_own_p(v)
    return false if !zr_special_p(v) && !zr_cell_p(v, T_FLOAT) && !zr_cell_p(v, T_BIGNUM)
    return false if zr_trace_sends_p()
    klass = zr_class_of(v)
    e = zr_find_method(klass, Machine.id(:to_s))
    e != 0 && MEntry[e].core != 0 && MEntry[e].fn != Machine.addr(:zr_obj_to_s) &&
      zr_find_method(klass, Machine.id(:to_str)) == 0 && zr_find_method(klass, Machine.id(:to_ary)) == 0 &&
      zr_core_answers_p(klass, Machine.id(:respond_to?)) && zr_core_answers_p(klass, Machine.id(:respond_to_missing?)) &&
      zr_core_answers_p(klass, Machine.id(:method_missing))
  end

  # Whether the method `mid` of `klass` is ruby's own, or none.
  #: (value, word) -> bool
  def zr_core_answers_p(klass, mid)
    e = zr_find_method(klass, mid)
    e == 0 || MEntry[e].core != 0
  end

  # The join of `texts`, which are Strings, small Integers and Symbols, by
  # the rules of ary_join_0 and ary_join_1. `strings` says that each element
  # was a String: then ruby starts from a String that it knows to be ASCII.
  #: (value, value, bool) -> value
  def zr_join_texts(texts, sep, strings)
    piece = Machine.slot(Piece.size)
    Piece[piece].size = 0
    Piece[piece].known = 0
    Piece[piece].ascii = 1
    n = RArray[texts].len
    count = sep == QNIL ? n : (n * 2) - 1
    i = 0
    while i < count
      zr_join_part(piece, texts, sep, i)
      if Piece[piece].cr == 0
        zr_piece_scan(piece)
      end
      first = i == 0 && !zr_cell_p(zr_ary_at(texts, 0), T_STRING)
      if i == 0
        Piece[piece].encoding = first ? ENC_USASCII : Piece[piece].index
        Piece[piece].known = strings && zr_enc_ascii_compat_p(Piece[piece].index) ? FL_CR_7BIT : 0
      end
      if Piece[piece].cr != FL_CR_7BIT || !zr_plain_encoding_p(Piece[piece].encoding) || Piece[piece].known == FL_CR_BROKEN
        return Machine.value(QNIL) if !zr_piece_append(piece)
      end
      if first
        zr_piece_take_encoding(piece)
      end
      Piece[piece].size = Piece[piece].size + Piece[piece].len
      i += 1
    end
    s = zr_str_made(Piece[piece].size)
    return s if s == QUNDEF
    zr_str_set_index(s, Piece[piece].encoding)
    zr_str_set_coderange(s, Piece[piece].known)
    to = RString[s].ptr
    i = 0
    while i < count
      zr_join_part(piece, texts, sep, i)
      zr_piece_write(piece, to)
      to += Piece[piece].len
      i += 1
    end
    s
  end

  # Goes to the part `i` of a join: each second one is the separator, if
  # there is one.
  #: (ptr, value, value, word) -> void
  def zr_join_part(piece, texts, sep, i)
    if sep == QNIL
      zr_piece_value(piece, zr_ary_at(texts, i))
    elsif (i & 1) == 1
      zr_piece_value(piece, sep)
    else
      zr_piece_value(piece, zr_ary_at(texts, i >> 1))
    end
  end
end
