# frozen_string_literal: true

# The walks over the characters, the bytes and the code points of a String.
# Each reads the block of the frame on top, which is that of the core method
# that called it: with one the walk yields, with none it gives an Array.

module Zr::Kern
  # `s.chars` and `s.each_char` (rb_str_enumerate_chars).
  #: (value) -> value
  def zr_str_chars_m(s)
    blk = zr_given_block()
    if blk == QNIL
      return zr_str_characters_m(s)
    end
    # The block can change `s`.
    text = zr_str_frozen_copy(s)
    n = RString[text].len
    single = zr_str_single_byte_p(text)
    at = 0
    while at < n
      size = single ? 1 : zr_str_char_len_at(text, at)
      r = zr_yield1(blk, zr_str_subseq(text, RString[text].ptr + at, size))
      return r if r == QUNDEF
      at += size
    end
    s
  end

  # The characters of `s` in an Array.
  #: (value) -> value
  def zr_str_characters_m(s)
    n = RString[s].len
    single = zr_str_single_byte_p(s)
    out = zr_ary_made(single ? n : zr_str_char_count(s))
    return out if out == QUNDEF
    at = 0
    while at < n
      size = single ? 1 : zr_str_char_len_at(s, at)
      zr_ary_push(out, zr_str_subseq(s, RString[s].ptr + at, size))
      return Machine.value(QUNDEF) if zr_memory_due() == QUNDEF
      at += size
    end
    out
  end

  # `s.bytes` and `s.each_byte` (rb_str_enumerate_bytes). The block sees each
  # change of `s` that it makes.
  #: (value) -> value
  def zr_str_bytes_m(s)
    blk = zr_given_block()
    if blk == QNIL
      return zr_str_byte_list(s)
    end
    at = 0
    while at < RString[s].len
      r = zr_yield1(blk, zr_fix(Machine.u8(Machine.load8(RString[s].ptr + at, 0))))
      return r if r == QUNDEF
      at += 1
    end
    s
  end

  #: (value) -> value
  def zr_str_byte_list(s)
    n = RString[s].len
    out = zr_ary_made(n)
    return out if out == QUNDEF
    from = RString[s].ptr
    to = RArray[out].ptr
    i = 0
    while i < n
      Machine.store64(to + (i * 8), 0, Machine.word(zr_fix(Machine.u8(Machine.load8(from + i, 0)))))
      i += 1
    end
    RArray[out].len = n
    out
  end

  # `s.codepoints` and `s.each_codepoint` (rb_str_enumerate_codepoints). Broken
  # bytes raise where the walk meets them.
  #: (value) -> value
  def zr_str_codepoints_m(s)
    if zr_str_single_byte_p(s)
      return zr_str_bytes_m(s)
    end
    blk = zr_given_block()
    out = blk == QNIL ? zr_ary_made(zr_str_char_count(s)) : Machine.value(QNIL)
    return out if out == QUNDEF
    text = blk == QNIL ? s : zr_str_frozen_copy(s)
    plain = zr_enc_ascii_compat_p(zr_str_encoding_index(text))
    n = RString[text].len
    at = 0
    while at < n
      size = 1
      point = zr_fix(Machine.u8(Machine.load8(RString[text].ptr + at, 0)))
      unless plain && zr_fix2long(point) < 128
        size = zr_str_char_len_at(text, at)
        point = zr_str_ord_at_m(text, zr_fix(at))
        return point if point == QUNDEF
      end
      if blk == QNIL
        zr_ary_push(out, point)
      else
        r = zr_yield1(blk, point)
        return r if r == QUNDEF
      end
      at += size
    end
    blk == QNIL ? out : s
  end
end
