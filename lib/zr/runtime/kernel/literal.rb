module Zr::Kern
  # Array and Hash literals whose values are all literals too. The compiler
  # writes the values as a table (`Lower#literal_table`), and the site makes
  # the object with one call, as CRuby does with duparray and duphash. So a
  # value costs no code at the site, and no slot in its record.
  #
  # The table has one word for each value: the Value itself, or for a String
  # a word that has LITERAL_TEXT in its low byte, which no Value has:
  #
  #   bit  8      each run makes a new String (else the one frozen String)
  #   bit  9      the new String is chilled
  #   bits 10-11  its coderange, as in the flags of a String
  #   bits 12-18  the index of its encoding
  #   bits 19-31  how many bytes it has
  #   bits 32-62  where they start in the text that all Strings of the table
  #               share
  LITERAL_TEXT = 28
  LITERAL_NEW = 1 << 8
  LITERAL_CHILLED = 1 << 9
  LITERAL_CODERANGE_SHIFT = 10
  LITERAL_ENCODING_SHIFT = 12
  LITERAL_BYTES_SHIFT = 19
  LITERAL_BYTES_MAX = 8191
  LITERAL_AT_SHIFT = 32

  # An Array of the `n` values in the table at `words`, whose Strings have
  # their bytes at `text`.
  #: (word, ptr, ptr) -> value
  def zr_ary_of_literals(n, words, text)
    a = zr_ary_new(n)
    zr_ary_push_literals(a, n, words, text)
    a
  end

  #: (value, word, ptr, ptr) -> void
  def zr_ary_push_literals(a, n, words, text)
    i = 0
    while i < n
      zr_ary_push(a, zr_literal_value(words + (i * 8), text))
      i += 1
    end
  end

  # A Hash of the `n` pairs in the table at `words`.
  #: (word, ptr, ptr) -> value
  def zr_hash_of_literals(n, words, text)
    zr_hash_store_literals(zr_hash_new(), n, words, text)
  end

  # Stores the pairs in `h`. A Hash keeps the frozen String of a key's text,
  # so no new String is made for a key.
  #: (value, word, ptr, ptr) -> value
  def zr_hash_store_literals(h, n, words, text)
    i = 0
    while i < n
      at = words + (i * 16)
      key = Machine.load64(at, 0)
      if (key & 255) == LITERAL_TEXT && (key & LITERAL_NEW) != 0
        k = zr_str_fstring(zr_literal_bytes(key, text), zr_literal_len(key), zr_literal_encoding(key))
      else
        k = zr_literal_value(at, text)
      end
      r = zr_hash_store(h, k, zr_literal_value(at + 8, text))
      return r if r == QUNDEF
      i += 1
    end
    h
  end

  # The value of the word at `at`. The first run of a site makes the frozen
  # Strings of its table, and puts each in the place of its word. They live
  # as long as the program, because the collector does not read the table.
  #: (ptr, ptr) -> value
  def zr_literal_value(at, text)
    word = Machine.load64(at, 0)
    if (word & 255) != LITERAL_TEXT
      return Machine.value(word)
    end
    bytes = zr_literal_bytes(word, text)
    len = zr_literal_len(word)
    index = zr_literal_encoding(word)
    if (word & LITERAL_NEW) == 0
      s = zr_str_pinned(bytes, len, index)
      Machine.store64(at, 0, Machine.word(s))
      return s
    end
    s = zr_str_new_at(bytes, len, index)
    zr_str_set_coderange(s, zr_literal_coderange(word))
    if (word & LITERAL_CHILLED) != 0
      return zr_str_chill(s)
    end
    s
  end

  #: (word, ptr) -> ptr
  def zr_literal_bytes(word, text)
    text + (word >> LITERAL_AT_SHIFT)
  end
  inline :zr_literal_bytes

  #: (word) -> word
  def zr_literal_len(word)
    (word >> LITERAL_BYTES_SHIFT) & LITERAL_BYTES_MAX
  end
  inline :zr_literal_len

  #: (word) -> word
  def zr_literal_encoding(word)
    (word >> LITERAL_ENCODING_SHIFT) & 127
  end
  inline :zr_literal_encoding

  #: (word) -> word
  def zr_literal_coderange(word)
    ((word >> LITERAL_CODERANGE_SHIFT) & 3) * FL_CR_7BIT
  end
  inline :zr_literal_coderange
end
