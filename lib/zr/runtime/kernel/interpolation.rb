# frozen_string_literal: true

module Zr::Kern
  # `"a#{b}c"`. The site makes the text of each value before it runs the next
  # part, and then joins all parts with one call. So the String is made once,
  # with the size that it needs, and the literal parts cost no code there.

  # The text of the value `v`, as vm_objtostring and
  # rb_obj_as_string_result give it: a String is its own, and any other
  # value gets `to_s`. A small Integer and a Symbol whose `to_s` is ruby's
  # own stay as they are, because zr_str_interp writes their text.
  #: (value) -> value
  def zr_interp_text(v)
    if zr_interp_plain_p(v) || (zr_fixnum_p(v) && zr_interp_core_p(v))
      return v
    end
    zr_obj_as_string(v)
  end

  # Whether `v` is its own text under refinements too: a String, and a
  # Symbol if the program did not redefine Symbol#to_s. Any other value
  # gets a refined `to_s`.
  #: (value) -> bool
  def zr_interp_plain_p(v)
    if zr_symbol_p(v)
      return zr_interp_core_p(v)
    end
    !zr_special_p(v) && (RBasic[v].flags & T_MASK) == T_STRING
  end

  # Whether a small Integer or a Symbol `v` still has the `to_s` that ruby
  # gives its class. If the program removed it, `to_s` finds the one of
  # Kernel, which is ruby's own too.
  #: (value) -> bool
  def zr_interp_core_p(v)
    e = zr_find_method(zr_class_of(v), Machine.id(:to_s))
    e != 0 && MEntry[e].core != 0 && MEntry[e].fn != Machine.addr(:zr_obj_to_s)
  end

  # The part that a walk over the parts of an interpolation stands at
  # (zr_pieces, zr_piece_next).
  class Piece < Layout
    # Where the next part is: its word, or 0 if each part is a value, and
    # the next value. `text` has the bytes of the literals.
    attr_accessor :words #: ptr
    attr_accessor :argv #: ptr
    attr_accessor :text #: ptr
    # This part: its bytes, or 0 for the digits of `number`, and how many
    # they are, with their encoding and their coderange.
    attr_accessor :ptr #: ptr
    attr_accessor :number #: word
    attr_accessor :len #: word
    attr_accessor :index #: word
    attr_accessor :cr #: word
  end

  # Joins `n` parts to a new String. `words` has a word for each: the word
  # of a literal, whose bytes are at `text` (literal.rb), or 0 for the next
  # of the `argc` values at `argv`. Without `words`, each part is a value.
  # The values are texts (zr_interp_text). Only the last one can be any
  # object: no part runs after it, so this makes its text.
  #: (word, ptr, ptr, word, ptr) -> value
  def zr_str_interp(n, words, text, argc, argv)
    if argc > 0
      last = argv + ((argc - 1) * 8)
      v = zr_interp_text(Machine.value(Machine.load64(last, 0)))
      return v if v == QUNDEF
      Machine.store64(last, 0, Machine.word(v))
    end
    piece = Machine.slot(Piece.size)
    zr_pieces(piece, words, text, argv)
    zr_piece_next(piece)
    len = Piece[piece].len
    index = Piece[piece].index
    cr = Piece[piece].cr
    i = 1
    while i < n
      zr_piece_next(piece)
      if Piece[piece].index != index
        joined = zr_piece_join(piece, index, cr, len, i, words, text, argv)
        if joined == ENC_NONE
          return zr_str_join_incompatible(zr_str_set_index(zr_str_room(0), index), zr_str_set_index(zr_str_room(0), Piece[piece].index))
        end
        index = joined
      end
      cr = zr_str_coderange_and(cr, Piece[piece].cr)
      len += Piece[piece].len
      i += 1
    end
    s = zr_str_room(len)
    zr_pieces(piece, words, text, argv)
    to = RString[s].ptr
    i = 0
    while i < n
      zr_piece_next(piece)
      if Piece[piece].ptr == 0
        zr_long_digits(Piece[piece].number, to)
      else
        zr_copy_bytes(to, Piece[piece].ptr, Piece[piece].len)
      end
      to += Piece[piece].len
      i += 1
    end
    zr_str_set_index(s, index)
    if zr_enc_ascii_compat_p(index)
      zr_str_set_coderange(s, cr)
    end
    s
  end

  # Puts `piece` before the first part.
  #: (ptr, ptr, ptr, ptr) -> void
  def zr_pieces(piece, words, text, argv)
    Piece[piece].words = words
    Piece[piece].text = text
    Piece[piece].argv = argv
  end

  # Goes to the next part.
  #: (ptr) -> void
  def zr_piece_next(piece)
    if Piece[piece].words != 0
      word = Machine.load64(Piece[piece].words, 0)
      Piece[piece].words = Piece[piece].words + 8
      if word != 0
        Piece[piece].ptr = zr_literal_bytes(word, Piece[piece].text)
        Piece[piece].index = zr_literal_encoding(word)
        zr_piece_size(piece, zr_literal_len(word), zr_literal_coderange(word))
        return
      end
    end
    v = Machine.value(Machine.load64(Piece[piece].argv, 0))
    Piece[piece].argv = Piece[piece].argv + 8
    if zr_fixnum_p(v)
      n = zr_fix2long(v)
      Piece[piece].ptr = 0
      Piece[piece].number = n
      Piece[piece].index = ENC_USASCII
      zr_piece_size(piece, zr_decimal_count(zr_word_size(n)) + (n < 0 ? 1 : 0), FL_CR_7BIT)
    elsif zr_symbol_p(v)
      id = zr_sym2id(v)
      ptr = zr_symbol_name_ptr(id)
      len = zr_symbol_name_len(id)
      index = zr_symbol_encoding_index(id)
      # The same as in zr_sym_to_s. Only a US-ASCII name can be broken
      # (zr_str_to_sym).
      ascii = zr_enc_ascii_compat_p(index) && zr_ascii_p(ptr, len)
      Piece[piece].ptr = ptr
      Piece[piece].index = ascii ? ENC_USASCII : index
      zr_piece_size(piece, len, ascii ? FL_CR_7BIT : (index == ENC_USASCII ? 0 : FL_CR_VALID))
    else
      Piece[piece].ptr = RString[v].ptr
      Piece[piece].index = zr_str_encoding_index(v)
      zr_piece_size(piece, RString[v].len, RBasic[v].flags & FL_CR_MASK)
    end
  end

  # An empty part counts as ASCII, whatever its encoding is.
  #: (ptr, word, word) -> void
  def zr_piece_size(piece, len, cr)
    Piece[piece].len = len
    Piece[piece].cr = len == 0 ? FL_CR_7BIT : cr
  end
  inline :zr_piece_size

  # The encoding of the first `i` parts, which have `len` bytes in `index`
  # and the coderange `cr`, with a part in another encoding after them, or
  # ENC_NONE if the two cannot join (rb_enc_cr_str_buf_cat). Text in
  # US-ASCII takes any other encoding of a part (rb_str_concat_literals).
  #: (ptr, word, word, word, word, ptr, ptr, ptr) -> word
  def zr_piece_join(piece, index, cr, len, i, words, text, argv)
    other = Piece[piece].index
    joined = index
    if Piece[piece].len != 0
      plain = Piece[piece].cr == FL_CR_7BIT || (Piece[piece].cr == 0 && zr_ascii_p(Piece[piece].ptr, Piece[piece].len))
      ascii = plain || cr == FL_CR_7BIT || (cr == 0 && zr_pieces_ascii_p(i, words, text, argv))
      joined = zr_enc_append(index, ascii, len, other, plain)
    end
    joined == ENC_USASCII ? other : joined
  end

  # Whether the first `n` parts have only bytes below 0x80.
  #: (word, ptr, ptr, ptr) -> bool
  def zr_pieces_ascii_p(n, words, text, argv)
    piece = Machine.slot(Piece.size)
    zr_pieces(piece, words, text, argv)
    i = 0
    while i < n
      zr_piece_next(piece)
      if Piece[piece].cr != FL_CR_7BIT && !zr_ascii_p(Piece[piece].ptr, Piece[piece].len)
        return false
      end
      i += 1
    end
    true
  end
end
