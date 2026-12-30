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
  # (zr_pieces, zr_piece_next), and the String so far (zr_piece_append).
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
    # The String so far: its bytes, its encoding, the coderange that ruby
    # has for it (0 if it has none), and whether all of it is ASCII.
    attr_accessor :size #: word
    attr_accessor :encoding #: word
    attr_accessor :known #: word
    attr_accessor :ascii #: word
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
    Piece[piece].size = 0
    Piece[piece].known = 0
    Piece[piece].ascii = 1
    i = 0
    while i < n
      zr_piece_next(piece)
      if Piece[piece].cr == 0
        zr_piece_scan(piece)
      end
      if i == 0
        Piece[piece].encoding = Piece[piece].index
      end
      if Piece[piece].cr != FL_CR_7BIT || Piece[piece].encoding != ENC_UTF8 || Piece[piece].known == FL_CR_BROKEN
        if !zr_piece_append(piece)
          return zr_str_join_incompatible(zr_str_set_index(zr_str_room(0), Piece[piece].encoding), zr_str_set_index(zr_str_room(0), Piece[piece].index))
        end
        # rb_str_concat_literals: text in US-ASCII takes any other encoding
        # of a part.
        if Piece[piece].encoding == ENC_USASCII
          zr_piece_take_encoding(piece)
        end
      end
      Piece[piece].size = Piece[piece].size + Piece[piece].len
      i += 1
    end
    s = zr_str_made(Piece[piece].size)
    return s if s == QUNDEF
    zr_str_set_index(s, Piece[piece].encoding)
    # One part alone is copied with what ruby knows of it (rb_str_resurrect).
    zr_str_set_coderange(s, n == 1 ? Piece[piece].cr : Piece[piece].known)
    zr_pieces(piece, words, text, argv)
    to = RString[s].ptr
    i = 0
    while i < n
      zr_piece_next(piece)
      zr_piece_write(piece, to)
      to += Piece[piece].len
      i += 1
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
        Piece[piece].len = zr_literal_len(word)
        Piece[piece].index = zr_literal_encoding(word)
        Piece[piece].cr = zr_literal_coderange(word)
        return
      end
    end
    v = Machine.value(Machine.load64(Piece[piece].argv, 0))
    Piece[piece].argv = Piece[piece].argv + 8
    zr_piece_value(piece, v)
  end

  # Makes `v` this part: a String, or a small Integer or a Symbol, whose
  # text zr_piece_write writes. A String keeps its coderange, as in ruby.
  #: (ptr, value) -> void
  def zr_piece_value(piece, v)
    if zr_fixnum_p(v)
      n = zr_fix2long(v)
      Piece[piece].ptr = 0
      Piece[piece].number = n
      Piece[piece].len = zr_decimal_count(zr_word_size(n)) + (n < 0 ? 1 : 0)
      Piece[piece].index = ENC_USASCII
      Piece[piece].cr = FL_CR_7BIT
    elsif zr_symbol_p(v)
      id = zr_sym2id(v)
      ptr = zr_symbol_name_ptr(id)
      len = zr_symbol_name_len(id)
      index = zr_symbol_encoding_index(id)
      # The encoding is as in zr_sym_string. A name can be broken in US-ASCII,
      # UTF-16 and UTF-32 (zr_str_to_sym). zr_piece_scan finds the coderange
      # of the last two.
      wide = !zr_enc_ascii_compat_p(index)
      ascii = !wide && zr_ascii_p(ptr, len)
      Piece[piece].ptr = ptr
      Piece[piece].len = len
      Piece[piece].index = ascii ? ENC_USASCII : index
      Piece[piece].cr = wide ? 0 : (ascii ? FL_CR_7BIT : (index == ENC_USASCII ? FL_CR_BROKEN : FL_CR_VALID))
    else
      if (RBasic[v].flags & FL_CR_MASK) == 0
        zr_str_valid_p(v)
      end
      Piece[piece].ptr = RString[v].ptr
      Piece[piece].len = RString[v].len
      Piece[piece].index = zr_str_encoding_index(v)
      Piece[piece].cr = RBasic[v].flags & FL_CR_MASK
    end
  end

  # Writes the text of this part at `to`.
  #: (ptr, ptr) -> void
  def zr_piece_write(piece, to)
    if Piece[piece].ptr == 0
      zr_long_digits(Piece[piece].number, to)
    else
      zr_copy_bytes(to, Piece[piece].ptr, Piece[piece].len)
    end
  end

  # Finds the coderange of a part that is the name of a Symbol in UTF-16 or
  # UTF-32.
  #: (ptr) -> void
  def zr_piece_scan(piece)
    s = zr_str_new_at(Piece[piece].ptr, Piece[piece].len, Piece[piece].index)
    zr_str_valid_p(s)
    Piece[piece].cr = RBasic[s].flags & FL_CR_MASK
  end

  # Appends this part to the String so far, for its encoding and its
  # coderange, or returns false if the two encodings cannot join. This is
  # rb_str_buf_append. Ruby knows the coderange only after an append that
  # has to look at it, and forgets that text is broken with the next append
  # (str_modify_keep_cr). `scrub` and ObjectSpace.dump show what it knows.
  #: (ptr) -> bool
  def zr_piece_append(piece)
    index = Piece[piece].encoding
    known = Piece[piece].known == FL_CR_BROKEN ? 0 : Piece[piece].known
    other = Piece[piece].index
    cr = Piece[piece].cr
    plain = zr_plain_encoding_p(index)
    if plain && cr == FL_CR_VALID && other == index
      known = known == FL_CR_VALID ? known : zr_str_coderange_and(known, cr)
    elsif !plain || cr != FL_CR_7BIT
      # rb_enc_cr_str_buf_cat
      had = Piece[piece].size == 0 ? FL_CR_7BIT : known
      if index != other && (!zr_enc_ascii_compat_p(index) || !zr_enc_ascii_compat_p(other))
        if Piece[piece].len != 0
          return false if Piece[piece].size != 0
          index = other
          known = cr
        end
      else
        if index != other && cr != FL_CR_7BIT
          return false if Piece[piece].ascii == 0
          had = FL_CR_7BIT
        end
        if had == FL_CR_7BIT
          index = cr == FL_CR_7BIT ? index : other
          known = cr
        elsif had == FL_CR_VALID
          known = cr == FL_CR_7BIT ? had : cr
        elsif Piece[piece].len != 0
          known = 0
        end
      end
    end
    Piece[piece].encoding = index
    Piece[piece].known = known
    # Empty UTF-16 text is not in the coderange of ASCII, but adds nothing.
    if cr != FL_CR_7BIT && Piece[piece].len != 0
      Piece[piece].ascii = 0
    end
    true
  end

  # Gives the String so far the encoding of this part (rb_enc_copy). Text
  # that ruby knows as ASCII is ASCII in any encoding that holds it.
  #: (ptr) -> void
  def zr_piece_take_encoding(piece)
    index = Piece[piece].index
    if Piece[piece].encoding != index
      Piece[piece].encoding = index
      if Piece[piece].known != FL_CR_7BIT || !zr_enc_ascii_compat_p(index)
        Piece[piece].known = 0
      end
    end
  end
end
