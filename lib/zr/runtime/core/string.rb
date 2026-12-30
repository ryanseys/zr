# frozen_string_literal: true

# String methods. The kernel has the loops over the bytes of a text, in
# every encoding: subscripts, searches, lines, characters and the ends of a
# text. The methods here convert the arguments, and do what no plain text
# needs, such as case mapping and character sets outside ASCII.
class String
  include Comparable

  # A character, `length` of them, the text of a Range of them, of a String that
  # is in the receiver, or of a Regexp's match or one of its groups.
  def [](index, length = (one = true; nil))
    one ? Primitive.zr_str_aref_m(self, index) : Primitive.zr_str_aref2_m(self, index, length)
  end
  alias slice []

  # The kernel walks the text, and reads the block of each of these itself.
  # Without one, `chars`, `bytes` and `codepoints` give an Array.
  def chars = Primitive.zr_str_chars_m(self)
  def bytes = Primitive.zr_str_bytes_m(self)
  def codepoints = Primitive.zr_str_codepoints_m(self)

  def each_char
    return to_enum(:each_char) { Primitive.zr_str_length_m(self) } unless block_given?

    Primitive.zr_str_chars_m(self)
  end

  def each_byte
    return to_enum(:each_byte) { Primitive.zr_str_bytesize(self) } unless block_given?

    Primitive.zr_str_bytes_m(self)
  end

  def each_codepoint
    return to_enum(:each_codepoint) { Primitive.zr_str_length_m(self) } unless block_given?

    Primitive.zr_str_codepoints_m(self)
  end

  def bytesize = Primitive.zr_str_bytesize(self)

  # The index converts as NUM2LONG converts one: a Float is truncated,
  # `to_int` is called, and a Bignum out of range is refused.
  def getbyte(i) = Primitive.zr_str_byte_at(self, Primitive.zr_index_operand_m(i))

  # The index converts as getbyte's index does and is checked first.
  # Then the byte converts as rb_to_int converts one, and its low eight
  # bits are written. The return value is the byte as it was given.
  # rb_str_setbyte: the index, then the byte, convert before the frozen
  # check, and the range check is last.
  def setbyte(i, byte)
    at = Primitive.zr_index_operand_m(i)
    value = to_integer(byte) & 0xff
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    size = Primitive.zr_str_bytesize(self)
    raise IndexError, "index #{at} out of string" if at >= size || at < -size

    Primitive.zr_str_setbyte(self, at, value)
    byte
  end

  def ord = Primitive.zr_str_ord(self)

  # rb_str_start_with takes any number of prefixes. One is the usual call,
  # and more go to more_args.
  def start_with?(prefix = (none = true; nil))
    Primitive.attr! :more_args
    none ? false : Primitive.zr_str_start_with_m(self, prefix)
  end

  def end_with?(suffix = (none = true; nil))
    Primitive.attr! :more_args
    none ? false : Primitive.zr_str_end_with_m(self, suffix)
  end

  def delete_prefix(prefix) = Primitive.zr_str_delete_prefix_m(self, prefix, false)

  def delete_suffix(suffix) = Primitive.zr_str_delete_suffix_m(self, suffix, false)

  # rb_str_replace: the frozen check comes before the conversion.
  def replace(other)
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    Primitive.zr_str_replace(self, Primitive.zr_str_operand(other))
  end

  # Takes the part that `[]` returns out of the receiver.
  def slice!(index = (given = 0; nil), length = (given ||= 1; nil))
    Primitive.attr! :more_args
    raise ArgumentError, wrong_arity(0, 1..2) if (given ||= 2) == 0

    given == 1 ? Primitive.zr_str_slice_m(self, index) : Primitive.zr_str_slice2_m(self, index, length)
  end

  # `value` takes the place of the part that `[]` returns.
  def []=(index, length, value = (pair = true; length))
    if pair then Primitive.zr_str_aset_m(self, index, value)
    else Primitive.zr_str_aset2_m(self, index, length, value)
    end
    value
  end

  # A copy whose bytes are its characters (CRuby's ASCII-8BIT).
  def b = Primitive.zr_str_b_m(self)

  def clear = Primitive.zr_str_discard(self)

  # One argument is the usual call. More go to more_args.
  def prepend(text = (none = true; nil))
    Primitive.attr! :more_args
    return Primitive.zr_str_aset2_m(self, 0, 0, text) unless none

    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    self
  end

  # rb_str_insert: -1 appends, and any other negative index counts from
  # after the last character.
  def insert(index, other)
    index = Primitive.zr_index_operand_m(index)
    return Primitive.zr_str_append(self, Primitive.zr_str_operand(other)) if index == -1

    Primitive.zr_str_aset2_m(self, index < 0 ? index + 1 : index, 0, other)
  end

  # The case methods that the kernel maps: by their tables' order
  # (zr_str_case_utf8_m) and, for ASCII text, by zr_str_map_case's kinds.
  CASE_KINDS = { up: 0, down: 1, title: 2, swap: 3 }.freeze
  KERNEL_CASE = { up: 1, down: 2, swap: 3, title: 4 }.freeze
  private_constant :CASE_KINDS, :KERNEL_CASE

  # The four case mappings, each character through the Unicode tables.
  # `:ascii` leaves everything above 127 alone, `:turkic` gives the
  # dotted and dotless i their own rules, and `:fold` is downcasing
  # for comparison. `:lithuanian` reads as the plain mapping, as it
  # does in ruby. Two optional parameters and `given`; more go to
  # more_args, which says "too many options" as check_case_options does.
  def upcase(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    (Primitive.zr_str_case_plain(self, 1) if given == 0) || mapped_case(:up, case_mode(:up, given || 2, option, other))
  end

  def downcase(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    (Primitive.zr_str_case_plain(self, 2) if given == 0) || mapped_case(:down, case_mode(:down, given || 2, option, other))
  end

  def capitalize(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    mode = case_mode(:title, given || 2, option, other)
    # rb_str_capitalize returns an empty String itself, not a copy.
    return self if Primitive.zr_str_bytesize(self) == 0

    (Primitive.zr_str_case_plain(self, 4) if given == 0) || mapped_case(:title, mode)
  end

  def swapcase(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    (Primitive.zr_str_case_plain(self, 3) if given == 0) || mapped_case(:swap, case_mode(:swap, given || 2, option, other))
  end

  # The bang forms read their options, then refuse a frozen receiver,
  # then map, as rb_str_upcase_bang does; nil when nothing changed.
  def upcase!(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    recased(:up, case_mode(:up, given || 2, option, other))
  end

  def downcase!(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    recased(:down, case_mode(:down, given || 2, option, other))
  end

  def capitalize!(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    recased(:title, case_mode(:title, given || 2, option, other))
  end

  def swapcase!(option = (given = 0; nil), other = (given ||= 1; nil))
    Primitive.attr! :more_args
    recased(:swap, case_mode(:swap, given || 2, option, other))
  end

  def reverse! = Primitive.zr_str_take(self, OWN[:reverse].bind_call(self))
  def delete!(*sets) = shrunk(OWN[:delete].bind_call(self, *sets))
  def strip!(selector = (none = true; nil))
    Primitive.attr! :more_args
    none ? Primitive.zr_str_strip_m(self, 3, true) : strip_selected([selector], 3, true)
  end

  def lstrip!(selector = (none = true; nil))
    Primitive.attr! :more_args
    none ? Primitive.zr_str_strip_m(self, 1, true) : strip_selected([selector], 1, true)
  end

  def rstrip!(selector = (none = true; nil))
    Primitive.attr! :more_args
    none ? Primitive.zr_str_strip_m(self, 2, true) : strip_selected([selector], 2, true)
  end

  def chomp!(separator = $/)
    Primitive.attr! :more_args
    Primitive.zr_str_chomp_m(self, separator, true)
  end

  def chop! = Primitive.zr_str_chop_m(self, true)
  def squeeze!(*sets) = shrunk(OWN[:squeeze].bind_call(self, *sets))

  # Whitespace and NUL come off the left end (1), the right end (2), or both
  # (3). With selectors, the characters that they pick come off instead, as
  # `delete` picks them. More selectors than one go to more_args.
  def strip(selector = (none = true; nil))
    Primitive.attr! :more_args
    none ? Primitive.zr_str_strip_m(self, 3, false) : strip_selected([selector], 3, false)
  end

  def lstrip(selector = (none = true; nil))
    Primitive.attr! :more_args
    none ? Primitive.zr_str_strip_m(self, 1, false) : strip_selected([selector], 1, false)
  end

  def rstrip(selector = (none = true; nil))
    Primitive.attr! :more_args
    none ? Primitive.zr_str_strip_m(self, 2, false) : strip_selected([selector], 2, false)
  end

  # rb_must_asciicompat: the methods that read ASCII digits refuse text
  # in UTF-16, UTF-32 or a dummy encoding. An ASCII-only text is in an
  # ASCII-compatible encoding.
  def ascii_compatible!
    Primitive.attr! :hidden
    return if Primitive.zr_str_ascii_only_m(self)

    enc = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{enc}" unless enc.ascii_compatible?
  end

  # The `strip` of the characters that `selectors` pick. lstrip_offset_table
  # and rstrip_offset_table read each character as a code point.
  def strip_selected(selectors, sides, change)
    Primitive.attr! :hidden
    modifiable if change
    member = charset_test(selectors)
    # A selector's to_str can freeze the receiver.
    modifiable if change
    from = 0
    to = Primitive.zr_str_bytesize(self)
    if sides != 2
      from += Primitive.zr_str_char_len_at_m(self, from) while from < to && member.call(Primitive.zr_str_ord_at_m(self, from))
    end
    if sides != 1
      Primitive.zr_str_end_check_m(self)
      while to > from
        head = Primitive.zr_str_last_head_m(self, from, to)
        break unless member.call(Primitive.zr_str_ord_at_m(self, head))

        to = head
      end
    end
    Primitive.zr_str_part_m(self, from, to, change)
  end

  def chomp(separator = $/) = Primitive.zr_str_chomp_m(self, separator, false)

  def chop = Primitive.zr_str_chop_m(self, false)

  # An empty String in the receiver's encoding, which a result built a
  # piece at a time keeps when every piece is plain ASCII or none is left.
  def empty_like
    Primitive.attr! :hidden
    Primitive.zr_str_empty_m(self)
  end

  def squeeze(*sets)
    text = Primitive.zr_str_squeeze_set(self, sets)
    return text if text

    member = sets.empty? ? nil : charset_test(sets)
    # single_byte_optimizable: the bytes of US-ASCII text are read as bytes,
    # also those above 127.
    bytes = Encoding::US_ASCII.equal?(Encoding.at(Primitive.zr_str_encoding_index_m(self)))
    out = empty_like
    last = nil
    kept = 0
    each_char_at do |i, n|
      cp = bytes ? Primitive.zr_str_byte_at(self, i) : Primitive.zr_str_ord_at_m(self, i)
      if cp == last && (member.nil? || member.call(cp))
        out << byteslice_of(kept, i - kept) if i > kept
        kept = i + n
      end
      last = cp
    end
    out << byteslice_of(kept, Primitive.zr_str_bytesize(self) - kept) if Primitive.zr_str_bytesize(self) > kept
    out
  end

  # rb_default_rs: the separator `$/` until a program sets another.
  # Lines split at this object read it in the text's own encoding, so
  # a UTF-16 text splits at its own newline.
  # It is made on first use because the Encoding constants come later in this file.
  DEFAULT_RS = []
  private_constant :DEFAULT_RS

  def self.default_rs
    Primitive.attr! :hidden
    DEFAULT_RS[0] ||= "\n".b.force_encoding(Encoding::US_ASCII).freeze
  end

  # rb_str_enumerate_lines: the lines up to and including `separator`. nil
  # keeps the whole text, "" makes paragraphs, which blank lines end, and
  # `chomp` takes the separators off. A block gets them as each_line's does:
  # the kernel reads the block of this frame.
  def lines(separator = $/, chomp: false)
    Primitive.zr_str_lines_m(self, separator, chomp)
  end

  # The separator for the lines of a text whose encoding does not go together
  # with ASCII: the default one is written in the encoding of the text.
  def self.line_separator(text, separator)
    Primitive.attr! :hidden
    separator.equal?(default_rs) ? OWN[:encode].bind_call(separator, Encoding.at(Primitive.zr_str_encoding_index_m(text))) : separator
  end

  # rb_str_each_line: with no block, any arguments go to the enumerator,
  # before the arity check.
  def each_line(*args, chomp: (nochomp = true; false))
    return nochomp ? to_enum(:each_line, *args) : to_enum(:each_line, *args, chomp: chomp) unless block_given?
    raise ArgumentError, wrong_arity(args.size, 0..1) if args.size > 1

    Primitive.zr_str_lines_m(self, args.empty? ? $/ : args[0], chomp)
  end

  # CRuby's four splits: awk (nil or " "), characters (""), a String
  # and a Regexp. A positive limit caps the pieces; a negative one keeps
  # trailing empty pieces; zero drops them.
  def split(pattern = nil, limit = 0)
    unless 0.equal?(limit)
      limit = Integer.send(:int_operand, limit)
      if limit == 1
        empty = Primitive.zr_str_bytesize(self) == 0
        return empty ? [] : [copied] unless block_given?

        yield copied unless empty
        return self
      end
    end
    pattern = String.send(:separator, pattern) unless String === pattern || Regexp === pattern
    Primitive.zr_str_split_m(self, pattern, limit)
  end

  # What a split looks for when it gets no String and no Regexp: what to_str
  # gives, or what `$;` holds for nil. nil is a split on blanks.
  def self.separator(pattern)
    Primitive.attr! :hidden
    return quoted_pattern(pattern) unless nil.equal?(pattern)

    pattern = $;
    return nil if nil.equal?(pattern)

    pattern = String.try_convert(pattern) || raise(TypeError, +"value of $; must be String or Regexp") unless String === pattern || Regexp === pattern
    Warning.send(:deprecated, "$; is set to non-nil value")
    pattern
  end
  private_class_method :separator

  # `sub`: replaces the first match with `replacement` (with its `\1`,
  # `\k<name>`, `\0` and `\&` filled in), with the Hash's entry for the
  # match, or with the block's return value (with `$~` set).
  #
  # The kernel reads the block of this frame. Two optional parameters and
  # `given`, the count of arguments, not a rest Array, so a call allocates
  # nothing. More go to more_args.
  def sub(pattern = (given = 0; nil), replacement = (given ||= 1; nil))
    Primitive.attr! :more_args
    sub_arity(given, block_given?) if given
    replacement = String.send(:replacement, replacement) unless given || String === replacement
    Primitive.zr_str_sub_m(self, String.send(:checked_pattern, pattern), replacement, false) || copied
  end

  # rb_str_sub_bang's rb_check_arity: two arguments, or one with a block.
  def sub_arity(given, block)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(given, block ? 1..2 : 2) unless block && given == 1
  end

  # What replaces a match: a Hash (or what to_hash gives), or else a String.
  # nil converts too, and raises.
  def self.replacement(value)
    Primitive.attr! :hidden
    Hash.try_convert(value) || Primitive.zr_str_operand(value)
  end
  private_class_method :replacement

  # The calls with more arguments than the parameters of a method take
  # (`Primitive.attr! :more_args`).
  def more_args(name, *args, &block)
    Primitive.attr! :hidden
    case name
    when :start_with?, :end_with?
      # Walked without Array's own methods: the runtime itself calls these
      # two, so a program that redefines Array#each must not change them.
      i = 0
      while i < Primitive.zr_ary_len_m(args)
        affix = Primitive.zr_ary_at_m(args, i)
        return true if name == :start_with? ? Primitive.zr_str_start_with_m(self, affix) : Primitive.zr_str_end_with_m(self, affix)

        i += 1
      end
      return false
    when :match
      # Each argument goes to the pattern's own match.
      found = String.send(:pattern_of, args[0]).__send__(:match, self, *args.drop(1))
      return block && !nil.equal?(found) ? yield(found) : found
    when :prepend
      Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
      text = empty_like
      i = 0
      while i < Primitive.zr_ary_len_m(args)
        Primitive.zr_str_append(text, Primitive.zr_str_operand(Primitive.zr_ary_at_m(args, i)))
        i += 1
      end
      return Primitive.zr_str_aset2_m(self, 0, 0, text)
    when :upcase, :downcase, :capitalize, :swapcase, :upcase!, :downcase!, :capitalize!, :swapcase!
      raise ArgumentError, +"too many options"
    when :tr, :tr!
      tr_arity(args.size)
    when :slice!, :gsub!, :chomp!
      Primitive.zr_frozen_error(self) if name != :slice! && Primitive.zr_modify_frozen_m(self)
      raise ArgumentError, wrong_arity(args.size, name == :chomp! ? 0..1 : 1..2)
    when :strip, :strip!
      return strip_selected(args, 3, name == :strip!)
    when :lstrip, :lstrip!
      return strip_selected(args, 1, name == :lstrip!)
    when :rstrip, :rstrip!
      return strip_selected(args, 2, name == :rstrip!)
    end
    sub_arity(args.size, !block.nil?)
  end
  private :more_args

  def gsub(pattern, replacement = (none = true; nil))
    return to_enum(:gsub, pattern) if none && !block_given?

    replacement = String.send(:replacement, replacement) unless none || String === replacement
    Primitive.zr_str_gsub_m(self, String.send(:checked_pattern, pattern), replacement, false) || copied
  end

  # A match makes the receiver the result and returns it, even when the
  # text comes out the same. The arguments are looked at before the frozen
  # check.
  def sub!(pattern = (given = 0; nil), replacement = (given ||= 1; nil))
    Primitive.attr! :more_args
    sub_arity(given, block_given?) if given
    replacement = String.send(:replacement, replacement) unless given || String === replacement
    pattern = String.send(:checked_pattern, pattern)
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    Primitive.zr_str_sub_m(self, pattern, replacement, true)
  end

  # rb_str_gsub_bang: the frozen check comes first of all.
  def gsub!(pattern = (given = 0; nil), replacement = (given ||= 1; nil))
    Primitive.attr! :more_args
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    raise ArgumentError, wrong_arity(0, 1..2) if given == 0
    return to_enum(:gsub!, pattern) if given && !block_given?

    replacement = String.send(:replacement, replacement) unless given || String === replacement
    Primitive.zr_str_gsub_m(self, String.send(:checked_pattern, pattern), replacement, true)
  end

  # `include?`, and a String `[]`, search the way `index` does.
  def include?(other) = !nil.equal?(Primitive.zr_str_find_m(self, Primitive.zr_str_operand(other), 0))

  # rb_str_index_m: the start is looked at first. One outside the text finds
  # nothing, and clears `$~` for a Regexp.
  def index(needle, start = 0)
    start = Primitive.zr_str_place_m(self, start, false) unless 0.equal?(start)
    return Regexp === needle ? Primitive.zr_backref_set(nil) : nil if nil.equal?(start)
    return Primitive.zr_regexp_index_m(needle, self, start, false, false) if Regexp === needle

    at = Primitive.zr_str_find_m(self, Primitive.zr_str_operand(needle), start)
    at && Primitive.zr_str_byte_to_char(self, at)
  end

  # rb_str_rindex_m: a start past the end is the end.
  def rindex(needle, start = (none = true; nil))
    start = none ? Primitive.zr_str_bytesize(self) : Primitive.zr_str_place_m(self, start, true)
    return Regexp === needle ? Primitive.zr_backref_set(nil) : nil if nil.equal?(start)
    return Primitive.zr_regexp_index_m(needle, self, start, true, false) if Regexp === needle

    at = Primitive.zr_str_rfind_m(self, Primitive.zr_str_operand(needle), start)
    at && Primitive.zr_str_byte_to_char(self, at)
  end

  # str_rindex: the last start at or before byte `s` where `sub`'s bytes
  # sit at a character's start. A hit inside a character moves the search
  # to the start of that character.
  def str_rindex(sub, s, enc)
    Primitive.attr! :hidden
    slen = sub.bytesize
    return s if slen == 0

    bytes = OWN[:b].bind_call(self)
    onig = Regexp.encoder(enc)
    e = bytes.bytesize
    lead = sub.getbyte(0)
    searchlen = s + 1
    while searchlen > 0
      hit = searchlen - 1
      hit -= 1 while hit >= 0 && bytes.getbyte(hit) != lead
      break if hit < 0

      adjusted = onig.left_adjust_char_head(bytes, 0, hit, e)
      if hit != adjusted
        searchlen = adjusted + 1
        next
      end
      return hit if bytes.byteslice(hit, slen) == sub

      searchlen = hit
    end
    nil
  end

  # The characters are walked by byte offset and read as code points:
  # no String a character, as `rb_str_count` makes none.
  def count(*sets)
    found = Primitive.zr_str_count_set(self, sets)
    return found if found
    raise ArgumentError, wrong_arity(0, 1..) if sets.empty?

    member = charset_test(sets)
    n = 0
    each_char_at { |i, _| n += 1 if member.call(Primitive.zr_str_ord_at_m(self, i)) }
    n
  end

  # The runs of characters kept are copied whole: a delete that keeps
  # most of the text copies it in a few pieces.
  def delete(*sets)
    # rb_str_delete_bang: an empty String is done before the arguments
    # are counted or read.
    return String.new(self) if Primitive.zr_str_bytesize(self) == 0

    text = Primitive.zr_str_delete_set(self, sets)
    return text if text
    raise ArgumentError, wrong_arity(0, 1..) if sets.empty?

    member = charset_test(sets)
    out = empty_like
    kept = 0
    each_char_at do |i, n|
      next unless member.call(Primitive.zr_str_ord_at_m(self, i))

      out << byteslice_of(kept, i - kept) if i > kept
      kept = i + n
    end
    out << byteslice_of(kept, Primitive.zr_str_bytesize(self) - kept) if Primitive.zr_str_bytesize(self) > kept
    out
  end

  # Each character's byte offset and length, in order.
  def each_char_at
    Primitive.attr! :hidden
    i = 0
    size = Primitive.zr_str_bytesize(self)
    while i < size
      n = Primitive.zr_str_char_len_at_m(self, i)
      yield i, n
      i += n
    end
  end

  # The bit operations of ruby 4.1 (Feature #22118) take the bytes as a
  # string of bits, numbered from the least significant bit of each byte,
  # or from the most with `lsb_first: false`. A count clamps to the bits
  # there are; writes raise for bits past the end.
  #
  # `bit_get` reads one bit, or `length` bits from an offset or a Range of
  # them as one Integer. Bits past the end give nil. The first bit is the
  # Integer's lowest, or its highest with `lsb_first: false`.
  def bit_get(*args, **opts)
    raise ArgumentError, wrong_arity(args.size, 1..2) unless args.size.between?(1, 2)

    lsb = bit_lsb_first(opts)
    if args.size == 1 && !args[0].is_a?(Range)
      bit = bit_read(bit_offset(args[0]), lsb)
      return bit.nil? ? nil : (bit ? 1 : 0)
    end
    total = Primitive.zr_str_bytesize(self) * 8
    if args[0].is_a?(Range)
      raise ArgumentError, +"bit length not allowed with a Range" if args.size == 2

      region = bit_region(args[0], total)
      return nil unless region

      beg, len = region
    else
      beg = bit_offset(args[0])
      len = bit_length(args[1])
      return nil if beg > total
    end
    return nil if len > total - beg
    return 0 if len == 0

    word, drop = bit_window(beg, len, lsb)
    (word >> drop) & ((1 << len) - 1)
  end

  def bit_set?(*args, **opts) = bit_at(args, opts)

  # rb_str_bit_put: the bits of an Integer, as many as the bits at an
  # offset (one, or `length`) or in a Range. An Integer with more bits is
  # a RangeError.
  def bit_put(*args, **opts)
    raise ArgumentError, wrong_arity(args.size, 2..3) unless args.size.between?(2, 3)

    lsb = bit_lsb_first(opts)
    target = args[0]
    if target.is_a?(Range)
      raise ArgumentError, +"bit length not allowed with a Range" if args.size == 3

      bounds = bit_range_bounds(target)
    else
      beg = bit_offset(target)
      len = args.size == 3 ? bit_length(args[1]) : 1
    end
    value = implicit_integer(args.last)
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    beg, len = bit_target(target, bounds, beg, len, args.size == 2)
    if value < 0 || value >> len != 0
      raise RangeError, "#{Primitive.zr_fixnum_p_m(value) ? value : "bignum"} out of #{len}-bit range"
    end
    return self if len == 0

    word, drop = bit_window(beg, len, lsb)
    word = (word & ~(((1 << len) - 1) << drop)) | (value << drop)
    first = beg / 8
    last = (beg + len - 1) / 8
    (first..last).each { |i| OWN[:setbyte].bind_call(self, i, (word >> (8 * (lsb ? i - first : last - i))) & 255) }
    self
  end

  # rb_str_bit_index: the offset of the first bit that is `bit` (0 or 1),
  # in the whole String, from an offset, in `length` bits from it, or in a
  # Range.
  def bit_index(*args, **opts)
    raise ArgumentError, wrong_arity(args.size, 1..3) unless args.size.between?(1, 3)

    lsb = bit_lsb_first(opts)
    bit = implicit_integer(args[0])
    unless bit == 0 || bit == 1
      raise ArgumentError, Primitive.zr_fixnum_p_m(bit) ? "expected 0 or 1 as bit: #{bit}" : +"expected 0 or 1 as bit"
    end

    total = Primitive.zr_str_bytesize(self) * 8
    if args[1].is_a?(Range)
      raise ArgumentError, +"bit length not allowed with a Range" if args.size == 3

      region = bit_region(args[1], total)
      return nil unless region

      beg, len = region
    else
      beg = args.size > 1 ? bit_offset(args[1]) : 0
      len = bit_length(args[2]) if args.size == 3
      return nil if beg >= total

      len ||= total - beg
    end
    stop = len > total - beg ? total : beg + len
    # A byte with no such bit is passed whole.
    none = bit == 1 ? 0 : 255
    while beg < stop
      byte = Primitive.zr_str_byte_at(self, beg / 8)
      if byte == none
        beg += 8 - (beg % 8)
        next
      end
      return beg if (byte >> (lsb ? beg % 8 : 7 - (beg % 8))) & 1 == bit

      beg += 1
    end
    nil
  end

  def bit_set(*args, **opts) = bit_mutate(args, opts, 0)

  def bit_clear(*args, **opts) = bit_mutate(args, opts, 1)

  def bit_flip(*args, **opts) = bit_mutate(args, opts, 2)

  # rb_str_bit_count: every bit, or `length` bits from `offset`, or a
  # Range of them.
  def bit_count(*args, **opts)
    raise ArgumentError, wrong_arity(args.size, 0..2) if args.size > 2

    lsb = bit_lsb_first(opts)
    total = Primitive.zr_str_bytesize(self) * 8
    return Primitive.zr_str_bit_count_m(self, 0, total, true) if args.empty?

    if args[0].is_a?(Range)
      raise ArgumentError, +"bit length not allowed with a Range" if args.size == 2

      region = bit_region(args[0], total)
      return 0 unless region

      beg, len = region
    else
      raise ArgumentError, +"no bit length given" if args.size == 1

      beg = bit_offset(args[0])
      len = bit_length(args[1])
      return 0 if beg >= total
    end
    len = total - beg if len > total - beg
    len == 0 ? 0 : Primitive.zr_str_bit_count_m(self, beg, len, lsb)
  end

  def bitwise_not = Primitive.zr_str_bitwise_m(OWN[:b].bind_call(self), nil, 0)

  def bitwise_not!
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    Primitive.zr_str_bitwise_m(self, nil, 0)
  end

  def bitwise_and(other) = bitwise_with(other, 1, false)
  def bitwise_and!(other) = bitwise_with(other, 1, true)
  def bitwise_or(other) = bitwise_with(other, 2, false)
  def bitwise_or!(other) = bitwise_with(other, 2, true)
  def bitwise_xor(other) = bitwise_with(other, 3, false)
  def bitwise_xor!(other) = bitwise_with(other, 3, true)

  # rb_str_tr: `tr(selector, replacements)`, or, since ruby 4.1,
  # `tr(pairs)`, a Hash whose keys of one character each give way to their
  # values (tr_pairs). Two optional parameters and `given`, as sub has.
  def tr(from = (given = 0; nil), to = (given ||= 1; nil))
    Primitive.attr! :more_args
    tr_arity(given ||= 2)
    text = Primitive.zr_str_tr_set(self, from, to, false) if given == 2
    return text if text

    copy = String.new(self)
    given == 1 ? copy.send(:tr_pairs, from) : copy.send(:tr_trans, from, to, false)
    copy
  end

  def tr!(from = (given = 0; nil), to = (given ||= 1; nil))
    Primitive.attr! :more_args
    tr_arity(given ||= 2)
    (given == 1 ? tr_pairs(from) : tr_trans(from, to, false)) ? self : nil
  end

  # The arity check of rb_str_tr and rb_str_tr_bang: one argument or two.
  def tr_arity(given)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(given, 1..2) if given == 0 || given > 2
  end

  def tr_s!(from, to) = tr_trans(from, to, true) ? self : nil

  # The next string: the rightmost run of letters or digits counts up
  # with carries, a carry past its start adds a first letter or digit;
  # with none, the last character moves on. Beyond ASCII a character
  # counts as a letter or digit by its Unicode class, and steps by
  # codepoint.
  def succ
    index = Primitive.zr_str_encoding_index_m(self)
    if index <= 2 && Primitive.zr_str_ascii_only_m(self)
      out = Primitive.zr_str_succ_ascii(self)
      # US-ASCII and UTF-8 have no character that is the byte after 0x7f,
      # so "\x7f" carries there, as the walk below does.
      if Encoding.at(index) == Encoding::BINARY || Primitive.zr_str_ascii_only_m(out)
        return out if Primitive.zr_str_encoding_index_m(out) == index

        return OWN[:force_encoding].bind_call(out, Encoding.at(index))
      end
    end

    enc = Encoding.at(index)
    bytes = OWN[:b].bind_call(self)
    e = bytes.bytesize
    return copied if e == 0

    onig = Regexp.encoder(enc)
    s = e
    last_alnum = nil
    found_alnum = false
    carry = "\x01".b
    carry_pos = 0
    carry_len = 1
    neighbor = :found
    while (s = onig.prev_char_head(bytes, 0, s, e))
      if neighbor == :not_char && last_alnum
        was = bytes.getbyte(last_alnum)
        now = bytes.getbyte(s)
        break if ascii_alpha?(was) ? ascii_digit?(now) : ascii_digit?(was) && ascii_alpha?(now)
      end
      l = onig.precise_mbclen(bytes, s)
      next unless l > 0

      char = bytes.byteslice(s, l)
      neighbor, wrapped = succ_alnum_char(char, onig)
      next if neighbor == :not_char

      bytes[s, l] = char
      return bytes.force_encoding(enc) if neighbor == :found

      carry = wrapped
      last_alnum = s
      found_alnum = true
      carry_pos = s
      carry_len = l
    end
    unless found_alnum
      s = e
      while (s = onig.prev_char_head(bytes, 0, s, e))
        l = onig.precise_mbclen(bytes, s)
        next unless l > 0

        char = bytes.byteslice(s, l)
        neighbor = succ_char(char, onig)
        bytes[s, l] = char unless neighbor == :not_char
        return bytes.force_encoding(enc) if neighbor == :found

        char = bytes.byteslice(s, l)
        if onig.precise_mbclen(char, 0) != l
          succ_char(char, onig)
          bytes[s, l] = char
        end
        unless enc.ascii_compatible?
          carry = bytes.byteslice(s, l)
          carry_len = l
        end
        carry_pos = s
      end
    end
    (bytes.byteslice(0, carry_pos) << carry.byteslice(0, carry_len) << bytes.byteslice(carry_pos, e - carry_pos)).force_encoding(enc)
  end

  alias next succ

  def succ!
    Primitive.zr_str_take(self, OWN[:succ].bind_call(self))
  end

  alias next! succ!

  def ascii_alpha?(byte)
    Primitive.attr! :hidden
    (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
  end

  def ascii_digit?(byte)
    Primitive.attr! :hidden
    byte >= 0x30 && byte <= 0x39
  end

  # ONIGENC_CTYPE_ALPHA, _DIGIT and _PRINT (Regexp::Onig::CType).
  ONIG_ALPHA = 1
  ONIG_DIGIT = 4
  ONIG_PRINT = 7
  private_constant :ONIG_ALPHA, :ONIG_DIGIT, :ONIG_PRINT

  # enc_succ_char and enc_pred_char: the character `char` (a binary
  # String, changed in place) moved one on or back. A wide encoding
  # steps its code point; any other steps the bytes, carrying, until
  # they make a character of the same length. :found, :wrapped past the
  # last or first, or :not_char.
  def succ_char(char, onig, step = 1)
    Primitive.attr! :hidden
    len = char.bytesize
    if onig.min_len > 1
      return :not_char unless onig.precise_mbclen(char, 0) > 0

      code = onig.mbc_to_code(char, 0, len)
      return :not_char if step < 0 && code == 0

      code += step
      l = onig.code_to_mbclen(code)
      return :not_char if l == 0
      return :wrapped if l != len

      char.replace(onig.code_to_mbc(code))
      return onig.precise_mbclen(char, 0) > 0 ? :found : :not_char
    end
    wrap, fill = step > 0 ? [0xFF, 0] : [0, 0xFF]
    loop do
      i = len - 1
      while i >= 0 && char.getbyte(i) == wrap
        char.setbyte(i, fill)
        i -= 1
      end
      return :wrapped if i < 0

      char.setbyte(i, char.getbyte(i) + step)
      l = onig.precise_mbclen(char, 0)
      if l > 0
        return :found if l == len

        (l...len).each { |k| char.setbyte(k, wrap) }
      end
      next unless l == -1 && i < len - 1

      len2 = len - 1
      len2 -= 1 while len2 > 0 && onig.precise_mbclen(char.byteslice(0, len2), 0) == -1
      ((len2 + 1)...len).each { |k| char.setbyte(k, wrap) }
    end
  end

  # enc_succ_alnum_char: moves a letter or digit one step in its run of
  # letters or digits and returns [:found]. If it wraps to the first of
  # the run, it returns [:wrapped, carry]. It returns [:not_char] for any
  # other character, or for a run of one.
  def succ_alnum_char(char, onig)
    Primitive.attr! :hidden
    len = char.bytesize
    code = onig.mbc_to_code(char, 0, len)
    ctype = if onig.code_ctype?(code, ONIG_DIGIT) then ONIG_DIGIT
            elsif onig.code_ctype?(code, ONIG_ALPHA) then ONIG_ALPHA
            else return [:not_char]
            end
    save = char.dup
    # One gap is skipped, as U+03A2 lies between Greek capitals.
    2.times do
      return [:found] if succ_char(char, onig) == :found && onig.code_ctype?(onig.mbc_to_code(char, 0, len), ctype)
    end
    char.replace(save)
    range = 1
    loop do
      save = char.dup
      unless succ_char(char, onig, -1) == :found && onig.code_ctype?(onig.mbc_to_code(char, 0, len), ctype)
        char.replace(save)
        break
      end
      range += 1
    end
    return [:not_char] if range == 1

    carry = char.dup
    succ_char(carry, onig) if ctype == ONIG_DIGIT
    [:wrapped, carry]
  end

  def delete_prefix!(prefix) = Primitive.zr_str_delete_prefix_m(self, prefix, true)

  def delete_suffix!(suffix) = Primitive.zr_str_delete_suffix_m(self, suffix, true)

  # Bytes and Strings appended as they are, whatever the encodings.
  # rb_str_append_as_bytes: every part is checked before any byte goes
  # in, and the String must be modifiable even with no parts.
  def append_as_bytes(*parts)
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    parts.each do |part|
      next if part.is_a?(Integer) || part.is_a?(String)

      raise TypeError, "wrong argument type #{Primitive.zr_real_class(part)} (expected String or Integer)"
    end
    # The length is set once at the end, so self appends its first bytes.
    size = Primitive.zr_str_bytesize(self)
    parts.each do |part|
      if part.is_a?(Integer)
        Primitive.zr_str_push_byte(self, part & 0xFF)
      else
        (part.equal?(self) ? size : part.bytesize).times { |i| Primitive.zr_str_push_byte(self, part.getbyte(i)) }
      end
    end
    self
  end

  def crypt(salt)
    Warning.to_remove("String#crypt is deprecated and will be removed in Ruby 4.2; use the string-crypt gem instead")
    salt = Primitive.zr_str_operand(salt)
    # mustnot_wchar of the text, then of the salt.
    wide = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    raise ArgumentError, "wide char encoding: #{wide}" if Encoding.wide?(wide)
    raise ArgumentError, "wide char encoding: #{salt.encoding}" if Encoding.wide?(salt.encoding)
    raise ArgumentError, +"string contains null byte" if OWN[:include?].bind_call(OWN[:b].bind_call(self), "\0")
    raise ArgumentError, +"salt too short (need >=2 bytes)" if salt.bytesize < 2 || salt.getbyte(0) == 0 || salt.getbyte(1) == 0

    Primitive.zr_str_set_binary(Primitive.zr_str_crypt(self, salt))
  end

  alias dedup -@

  # The bytes from `start` (`length` of them, or a Range) replaced by
  # `text`'s, in place; the ends must sit on character boundaries.
  # rb_str_bytesplice: (range, str), (range, str, str_range),
  # (index, length, str) or (index, length, str, str_index, str_length).
  # Both sides are checked as str_check_beg_len checks them, on character
  # boundaries of each string.
  def bytesplice(*args)
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    n = args.size
    raise ArgumentError, wrong_arity(n, 2..5) unless (2..5).cover?(n)
    raise ArgumentError, "wrong number of arguments (given #{n}, expected 2, 3, or 5)" if n == 4

    if n == 2 || (n == 3 && !args[0].is_a?(Integer))
      start, length = splice_range(args[0], Primitive.zr_str_bytesize(self))
      text = Primitive.zr_str_operand(args[1])
      from, count = n == 2 ? [0, text.bytesize] : splice_range(args[2], text.bytesize)
    else
      start = Primitive.zr_index_operand_m(args[0])
      length = Primitive.zr_index_operand_m(args[1])
      text = Primitive.zr_str_operand(args[2])
      from, count = n == 3 ? [0, text.bytesize] : [Primitive.zr_index_operand_m(args[3]), Primitive.zr_index_operand_m(args[4])]
    end
    start, length = splice_bounds(start, length)
    from, count = text.send(:splice_bounds, from, count)
    Primitive.zr_frozen_error(self) if frozen?
    unless encoding == text.encoding
      common = Encoding.compatible?(self, text)
      raise Encoding::CompatibilityError, "incompatible character encodings: #{Encoding.shown(encoding)} and #{Encoding.shown(text.encoding)}" unless common

      force_encoding(common)
    end
    Primitive.zr_str_splice(self, start, length, text.byteslice(from, count))
  end

  # rb_sprintf's %"PRIsVALUE": each part joins the message in an encoding
  # that both share, and a part that shares none is converted into the
  # message's encoding, with a mark for what it cannot hold
  # (ruby__sfvextra).
  def self.message(*parts)
    Primitive.attr! :hidden
    parts.each_with_object(+"") do |part, out|
      part = part.to_s
      out << (Encoding.compatible?(out, part) ? part : part.encode(out.encoding, invalid: :replace, undef: :replace))
    end
  end
  private_class_method :message

  def self.try_convert(object)
    return object if String === object

    converted = Primitive.zr_check_call(object, :to_str)
    raise TypeError, cant_convert_gives(object, "String", :to_str, converted) unless converted.nil? || String === converted

    converted
  end

  def tr_s(from, to)
    text = Primitive.zr_str_tr_set(self, from, to, true)
    return text if text

    copy = String.new(self)
    copy.send(:tr_trans, from, to, true)
    copy
  end

  def upto(last, exclusive = (inclusive = true; false), &block)
    return inclusive ? to_enum(:upto, last) : to_enum(:upto, last, exclusive) unless block

    last = Primitive.zr_str_operand(last)
    # rb_str_upto_each: rb_enc_check of the two ends.
    Encoding.send(:incompatible, self, last) unless Encoding.compatible?(self, last)
    if Primitive.zr_str_bytesize(self) == 1 && last.bytesize == 1
      b = Primitive.zr_str_byte_at(self, 0)
      finish = last.getbyte(0)
      finish -= 1 if exclusive
      while b <= finish
        yield Primitive.zr_str_from_byte(b)
        b += 1
      end
      return self
    end
    if digits? && last.send(:digits?)
      n = to_i
      finish = last.to_i
      finish -= 1 if exclusive
      width = Primitive.zr_str_bytesize(self)
      while n <= finish
        text = n.to_s
        yield text.bytesize < width ? ("0" * (width - text.bytesize) + text).force_encoding(Encoding::US_ASCII) : text
        n += 1
      end
      return self
    end
    current = copied
    order = current <=> last
    return self if order > 0 || (exclusive && order == 0)

    after = last.send(:succ)
    until current == after
      following = exclusive || current != last ? current.send(:succ) : nil
      yield current
      break if following.nil?

      current = Primitive.zr_str_operand(following)
      break if exclusive && current == last
      break if current.bytesize > last.bytesize || current.empty?
    end
    self
  end

  # rb_str_upto_endless_each, the walk of `(str..)`: all digits count up
  # in US-ASCII at the receiver's width; any other text walks a plain
  # copy by succ, which it takes before each yield, and stops at an
  # empty String.
  def endless_upto
    Primitive.attr! :hidden
    if digits?
      width = Primitive.zr_str_bytesize(self)
      n = to_i
      while true
        text = n.to_s
        yield text.bytesize < width ? ("0" * (width - text.bytesize) + text).force_encoding(Encoding::US_ASCII) : text
        n += 1
      end
    end
    current = copied
    while true
      following = current.send(:succ)
      yield current
      current = Primitive.zr_str_operand(following)
      break if Primitive.zr_str_bytesize(current) == 0
    end
    self
  end

  # rb_str_partition: a String separator that matches is the middle
  # element itself; every other piece is new.
  def partition(sep)
    Primitive.zr_str_partition_m(self, String.send(:quoted_pattern, sep), false) || [copied, empty_like, empty_like]
  end

  def rpartition(sep)
    Primitive.zr_str_partition_m(self, String.send(:quoted_pattern, sep), true) || [empty_like, empty_like, copied]
  end

  def sum(bits = 16)
    bits = Integer.send(:int_operand, bits)
    total = 0
    OWN[:each_byte].bind_call(self) { |b| total += b }
    bits > 0 ? total & ((1 << bits) - 1) : total
  end

  def byteslice(index, length = (one = true; nil))
    one ? Primitive.zr_str_byte_aref_m(self, index) : Primitive.zr_str_byte_aref2_m(self, index, length)
  end

  # Each match in sequence, as rb_str_scan finds them: the whole match
  # when the pattern has no group, else the groups. An empty match steps
  # one character. The kernel reads the block of this frame.
  def scan(pattern) = Primitive.zr_str_scan_m(self, String.send(:checked_pattern, pattern))

  DUMP_ESCAPES = { 7 => "\\a", 8 => "\\b", 9 => "\\t", 10 => "\\n", 11 => "\\v", 12 => "\\f", 13 => "\\r", 27 => "\\e", 34 => "\\\"", 92 => "\\\\" }.freeze
  private_constant :DUMP_ESCAPES

  # Everything outside printable ASCII escaped, so the result reads
  # back as the same bytes: a whole character as \u, a stray byte as
  # \x.
  def dump
    return "#{OWN[:b].bind_call(self).dump}.dup.force_encoding(#{Encoding.at(Primitive.zr_str_encoding_index_m(self)).name.dump})".b unless Encoding.at(Primitive.zr_str_encoding_index_m(self)).ascii_compatible?

    # A character past ASCII shows its code point in UTF-8 alone; any
    # other encoding shows its bytes.
    utf8 = Encoding.at(Primitive.zr_str_encoding_index_m(self)).equal?(Encoding::UTF_8)
    out = +"\""
    i = 0
    while i < Primitive.zr_str_bytesize(self)
      b = Primitive.zr_str_byte_at(self, i)
      n = utf8 ? Primitive.zr_str_char_len_at_m(self, i) : 1
      if n > 1
        cp = byteslice_of(i, n).ord
        out << (cp > 0xFFFF ? format("\\u{%X}", cp) : format("\\u%04X", cp))
      elsif DUMP_ESCAPES.key?(b)
        out << DUMP_ESCAPES[b]
      elsif b == 35 && [123, 36, 64].include?(Primitive.zr_str_byte_at(self, i + 1))
        out << "\\#"
      elsif b < 32 || b >= 127
        out << format("\\x%02X", b)
      else
        out << Primitive.zr_str_from_byte(b)
      end
      i += n
    end
    out << "\""
    out.force_encoding(Encoding.at(Primitive.zr_str_encoding_index_m(self)))
  end

  UNIT_ESCAPES = { 34 => "\\\"", 92 => "\\\\", 10 => "\\n", 9 => "\\t", 13 => "\\r", 27 => "\\e", 7 => "\\a", 8 => "\\b", 12 => "\\f", 11 => "\\v" }.freeze
  private_constant :UNIT_ESCAPES

  # What ruby_escaped_char writes for a control character.
  CONTROL_ESCAPES = { 0 => "\\0", 10 => "\\n", 13 => "\\r", 9 => "\\t", 12 => "\\f", 11 => "\\v", 8 => "\\b", 7 => "\\a", 27 => "\\e", 127 => "\\c?" }.freeze
  UNICODE_NAMES = %w[UTF-8 UTF8-MAC CESU-8 UTF-16BE UTF-16LE UTF-32BE UTF-32LE UTF-16 UTF-32].freeze
  private_constant :CONTROL_ESCAPES, :UNICODE_NAMES

  # rb_str_escape: an inspect past ASCII in an encoding other than the
  # default external one, as rb_inspect shows it -- printable ASCII as
  # it is and every other character escaped, in US-ASCII.
  def escape
    Primitive.attr! :hidden
    unicode = Primitive.zr_table_member_p(UNICODE_NAMES, Encoding.at(Primitive.zr_str_encoding_index_m(self)).name)
    plain = unicode || Encoding.at(Primitive.zr_str_encoding_index_m(self)).ascii_compatible?
    out = String.new(encoding: Encoding::US_ASCII)
    OWN[:each_char].bind_call(self) do |char|
      unless char.valid_encoding?
        char.each_byte { |byte| out << format("\\x%02X", byte) }
        next
      end
      code = char.ord
      out << if (shown = CONTROL_ESCAPES[code]) then shown
             elsif plain && code.between?(0x20, 0x7E) then code.chr
             elsif unicode then format(code < 0x10000 ? "\\u%04X" : "\\u{%X}", code)
             else format(code < 0x100 ? "\\x%02X" : "\\x{%X}", code)
             end
    end
    out
  end

  # A UTF-16 or UTF-32 String inspected as ruby writes one: ASCII as it
  # is, every other character as \u, and bytes that make no character
  # as \x. A dummy name has no characters to show, so every byte is \x,
  # except a control byte that has its own escape, such as \n.
  def unit_inspect
    Primitive.attr! :hidden
    return "\"#{OWN[:each_byte].bind_call(self).map { |byte| byte < 32 && DUMP_ESCAPES[byte] || format('\x%02X', byte) }.join}\"" unless Encoding.wide?(Encoding.at(Primitive.zr_str_encoding_index_m(self)))

    chars = Primitive.zr_str_characters_m(self)
    out = +"\""
    chars.each_index do |i|
      char = chars[i]
      unless char.valid_encoding?
        char.each_byte { |byte| out << format("\\x%02X", byte) }
        next
      end
      point = char.ord
      after = chars[i + 1]
      out << if (escape = UNIT_ESCAPES[point]) then escape
             elsif point == 35 then after&.valid_encoding? && [123, 36, 64].include?(after.ord) ? "\\#" : "#"
             elsif point < 32 || point == 127 then format("\\u%04X", point)
             elsif point < 128 then Primitive.zr_str_from_byte(point)
             elsif point > 0xFFFF then format("\\u{%X}", point)
             else format("\\u%04X", point)
             end
    end
    out << "\""
  end

  # Whether inspect escapes this code point rather than showing it: one
  # above ASCII outside Onigmo's Print class.
  def self.unprintable?(point)
    Primitive.attr! :hidden
    point >= 128 && !Regexp.send(:print_code?, point)
  end
  private_class_method :unprintable?

  # A UTF-8 String inspected as ruby writes one: a character that has a
  # category of its own as it is, one that has none as \u, and bytes
  # that make no character as \x.
  def utf8_inspect
    Primitive.attr! :hidden
    # A character prints as itself only in the encoding that inspect
    # returns; UTF8-MAC and the carriers' UTF-8 show its code point.
    own = Primitive.zr_str_encoding_index_m(self) == Primitive.zr_inspect_index_m
    out = +"\""
    i = 0
    while i < Primitive.zr_str_bytesize(self)
      # The characters that print as themselves go over as one run.
      run = Primitive.zr_str_inspect_run_m(self, i, own)
      if run > i
        Primitive.zr_str_cat_range(out, self, i, run - i)
        i = run
        next
      end
      n = Primitive.zr_str_char_len_at_m(self, i)
      if n == 1
        byte = Primitive.zr_str_byte_at(self, i)
        out << if (escape = UNIT_ESCAPES[byte]) then escape
               elsif byte == 35 then [123, 36, 64].include?(Primitive.zr_str_byte_at(self, i + 1)) ? "\\#" : "#"
               elsif byte < 32 || byte == 127 then format("\\u%04X", byte)
               # A single byte above ASCII makes no character here, so
               # it represents itself, not a code point.
               elsif byte > 127 then format("\\x%02X", byte)
               else Primitive.zr_str_from_byte(byte)
               end
      else
        char = byteslice(i, n)
        if !char.valid_encoding?
          char.each_byte { |stray| out << format("\\x%02X", stray) }
        elsif !own || String.send(:unprintable?, char.ord)
          point = char.ord
          out << (point > 0xFFFF ? format("\\u{%X}", point) : format("\\u%04X", point))
        else
          out << char
        end
      end
      i += n
    end
    out << "\""
  end

  # A code point appended to a UTF-16 or UTF-32 String, as its code
  # units.
  def append_unit_point(point)
    Primitive.attr! :hidden
    raise RangeError, "#{point} out of char range" if point < 0
    raise RangeError, "invalid codepoint 0x#{format('%X', point)} in #{Encoding.at(Primitive.zr_str_encoding_index_m(self))}" if point > 0x10FFFF || (point >= 0xD800 && point <= 0xDFFF)

    append_point([point].pack("U").encode(Encoding.at(Primitive.zr_str_encoding_index_m(self))))
  end

  # Appends `char`, the text of a code point. As in rb_str_concat, a String
  # with bytes that nothing scanned stays so. The `<<` of a String would take
  # an empty one for known ASCII.
  def append_point(char)
    Primitive.attr! :hidden
    unknown = Primitive.zr_str_coderange_m(self) == 0
    self << char
    unknown ? Primitive.zr_str_forget_m(self) : self
  end

  # The text that `dump` wrote, read back; a trailing
  # `.force_encoding(...)` gives the encoding.
  # str_undump: the inverse of dump, byte by byte. Every error is a
  # RuntimeError, as CRuby raises them.
  def undump
    raise Encoding::CompatibilityError, "ASCII incompatible encoding: #{encoding}" unless encoding.ascii_compatible?
    raise RuntimeError, +"non-ASCII character detected" unless Primitive.zr_str_ascii_only_m(self)
    raise RuntimeError, +"string contains null byte" if include?("\0")

    bytes = b
    invalid = +"invalid dumped string; not wrapped with '\"' nor '\"...\".force_encoding(\"...\")' form"
    raise RuntimeError, invalid if bytes.bytesize < 2 || bytes.getbyte(0) != 0x22

    out = +"".b
    state = { utf8: false, binary: false }
    target = encoding
    i = 1
    loop do
      raise RuntimeError, +"unterminated dumped string" if i >= bytes.bytesize

      byte = bytes.getbyte(i)
      if byte == 0x22
        rest = bytes.byteslice(i + 1, bytes.bytesize - i - 1)
        break if rest.empty?

        rest = rest.delete_prefix(".dup") if rest.bytesize > 4
        head = ".force_encoding(\""
        raise RuntimeError, invalid unless rest.bytesize > head.bytesize && rest.start_with?(head)
        raise RuntimeError, +"dumped string contained Unicode escape but used force_encoding" if state[:utf8]

        name = rest.byteslice(head.bytesize, rest.bytesize - head.bytesize)
        close = name.index("\"")
        raise RuntimeError, invalid unless close && name.bytesize - close == 2 && name.end_with?("\")")

        target = Encoding.find(name.byteslice(0, close)) rescue raise(RuntimeError, +"dumped string has unknown encoding name")
        break
      end
      if byte == 0x5C
        i += 1
        raise RuntimeError, +"invalid escape" if i >= bytes.bytesize

        i = undump_escape(bytes, i, out, state)
        target = Encoding::UTF_8 if state[:utf8]
      else
        out << byte
        i += 1
      end
    end
    out.force_encoding(target)
  end

  # undump_after_backslash: the escape at `i`, onto `out`. Returns the
  # index after it.
  def undump_escape(bytes, i, out, state)
    Primitive.attr! :hidden
    c = bytes.getbyte(i)
    case c
    when 0x5C, 0x22, 0x23 then out << c
    when 0x6E then out << 10
    when 0x72 then out << 13
    when 0x74 then out << 9
    when 0x66 then out << 12
    when 0x76 then out << 11
    when 0x62 then out << 8
    when 0x61 then out << 7
    when 0x65 then out << 27
    when 0x75
      raise RuntimeError, +"hex escape and Unicode escape are mixed" if state[:binary]

      state[:utf8] = true
      i += 1
      raise RuntimeError, +"invalid Unicode escape" if i >= bytes.bytesize
      return undump_braced(bytes, i + 1, out) if bytes.getbyte(i) == 0x7B

      hex = bytes.byteslice(i, 4)[/\A\h*/]
      raise RuntimeError, +"invalid Unicode escape" unless hex.bytesize == 4

      out << undump_point(hex.to_i(16))
      return i + 4
    when 0x78
      i += 1
      raise RuntimeError, +"invalid hex escape" if i >= bytes.bytesize

      hex = bytes.byteslice(i, 2)[/\A\h*/]
      raise RuntimeError, +"invalid hex escape" unless hex.bytesize == 2

      byte = hex.to_i(16)
      # Only a byte past ASCII makes the string binary.
      if byte >= 0x80
        raise RuntimeError, +"hex escape and Unicode escape are mixed" if state[:utf8]

        state[:binary] = true
      end
      out << byte
      return i + 2
    else
      out << 0x5C << c
    end
    i + 1
  end

  # The `\u{...}` form: code points apart by spaces, up to the brace.
  def undump_braced(bytes, i, out)
    Primitive.attr! :hidden
    loop do
      raise RuntimeError, +"unterminated Unicode escape" if i >= bytes.bytesize
      return i + 1 if bytes.getbyte(i) == 0x7D

      if [0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D].include?(bytes.getbyte(i))
        i += 1
        next
      end
      hex = bytes.byteslice(i, bytes.bytesize - i)[/\A\h*/]
      raise RuntimeError, +"invalid Unicode escape" if hex.empty? || hex.bytesize > 6

      point = hex.to_i(16)
      raise RuntimeError, +"invalid Unicode codepoint (too large)" if point > 0x10FFFF

      out << undump_point(point)
      i += hex.bytesize
    end
  end

  def undump_point(point)
    Primitive.attr! :hidden
    raise RuntimeError, +"invalid Unicode codepoint" if point.between?(0xD800, 0xDFFF)

    point.chr(Encoding::UTF_8).b
  end

  def hex
    ascii_compatible!
    Primitive.zr_str_to_int(self, 16)
  end

  def oct
    ascii_compatible!
    Primitive.zr_str_to_int(self, -8)
  end

  def center(width, pad = (nopad = true)) = justify(width, nopad ? nil : pad, :center)

  def ljust(width, pad = (nopad = true)) = justify(width, nopad ? nil : pad, :left)

  def rjust(width, pad = (nopad = true)) = justify(width, nopad ? nil : pad, :right)

  def to_i(base = 10)
    ascii_compatible!
    base = Primitive.zr_index_operand_m(base)
    raise ArgumentError, "invalid radix #{base}" if base < 0 || base == 1 || base > 36

    Primitive.zr_str_to_int(self, base == 0 ? -10 : base)
  end

  # `casecmp` folds ASCII only; `casecmp?` folds all of Unicode. Two
  # Strings with no encoding in common return nil, as str_casecmp does.
  def casecmp(other)
    other = String.try_convert(other)
    encoding = other && Encoding.compatible?(self, other)
    return nil unless encoding
    # In UTF-8 and in a single-byte encoding, no byte of another character
    # is as low as an ASCII letter, so the order is that of the bytes.
    plain = encoding.equal?(Encoding::UTF_8) ? Primitive.zr_str_valid_p(self) && Primitive.zr_str_valid_p(other) : encoding.bytewise? && !encoding.dummy?
    return casecmp_characters(other) unless plain

    OWN[:<=>].bind_call(OWN[:downcase].bind_call(self, :ascii), OWN[:downcase].bind_call(other, :ascii))
  end

  # str_casecmp: two ASCII characters compare in lower case, and any other
  # two by their bytes.
  def casecmp_characters(other)
    Primitive.attr! :hidden
    mine = Primitive.zr_str_characters_m(self)
    theirs = Primitive.zr_str_characters_m(other)
    mine.each_index do |i|
      a = mine[i]
      b = theirs[i] or return 1
      if ascii_character?(a) && ascii_character?(b)
        a = a.ord.chr.downcase
        b = b.ord.chr.downcase
      end
      order = OWN[:<=>].bind_call(OWN[:b].bind_call(a), OWN[:b].bind_call(b))
      return order unless order == 0
    end
    mine.size == theirs.size ? 0 : -1
  end

  def ascii_character?(char)
    Primitive.attr! :hidden
    Primitive.zr_str_valid_p(char) && char.ord < 128
  end

  def casecmp?(other)
    other = String.try_convert(other)
    return nil unless other && Encoding.compatible?(self, other)

    OWN[:==].bind_call(OWN[:downcase].bind_call(self, :fold), OWN[:downcase].bind_call(other, :fold))
  end

  def chr = (Primitive.zr_str_bytesize(self) == 0) ? +"" : OWN[:[]].bind_call(self, 0)

  # Ruby runs `=~` as an instruction (opt_regexpmatch2), with no frame.
  def =~(other)
    Primitive.attr! :frameless
    return Primitive.zr_regexp_match_op_m(other, self) if Regexp === other
    raise TypeError, +"type mismatch: String given" if String === other

    other =~ self
  end

  # rb_str_match_m: a call of the pattern's own `match`, which a program
  # may define, with every argument after the pattern, and with no block:
  # the block gets what the call returns.
  def match(pattern = (given = 0; nil), pos = (given ||= 1; nil))
    Primitive.attr! :more_args
    raise ArgumentError, wrong_arity(0, 1..2) if given == 0

    pattern = String.send(:pattern_of, pattern) unless Regexp === pattern
    found = given ? pattern.__send__(:match, self) : pattern.__send__(:match, self, pos)
    block_given? && !nil.equal?(found) ? yield(found) : found
  end

  def match?(pattern, pos = 0)
    pattern = String.send(:pattern_of, pattern) unless Regexp === pattern
    0.equal?(pos) ? Primitive.zr_regexp_match_p_m(pattern, self, 0) : pattern.send(:matches?, self, pos)
  end

  # get_pat: a Regexp, or a String compiled as one.
  def self.pattern_of(pattern)
    Primitive.attr! :hidden
    pattern = quoted_pattern(pattern)
    Regexp === pattern ? pattern : Regexp.send(:regcomp, pattern)
  end
  private_class_method :pattern_of

  # get_pat_quoted: a Regexp, or a String (what to_str gives) that stays
  # text.
  def self.quoted_pattern(pattern)
    Primitive.attr! :hidden
    return pattern if Regexp === pattern || String === pattern

    String.try_convert(pattern) || raise(TypeError, "wrong argument type #{conversion_name(pattern)} (expected Regexp)")
  end

  # get_pat_quoted with its check: a String that is not valid in its
  # encoding raises the error of the Regexp that it would make.
  def self.checked_pattern(pattern)
    Primitive.attr! :hidden
    return pattern if Regexp === pattern

    pattern = quoted_pattern(pattern)
    Regexp.new(pattern) unless Regexp === pattern || Primitive.zr_str_valid_p(pattern)
    pattern
  end
  private_class_method :checked_pattern
  private_class_method :quoted_pattern

  def encoding = Encoding.at(Primitive.zr_str_encoding_index_m(self))

  def force_encoding(encoding)
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    # Encoding.find gives nil only for "internal" while it is unset, an
    # alias of BINARY to force_encoding (enc_set_default_encoding).
    index = Encoding.carried(Encoding.find(encoding) || Encoding::BINARY)
    # rb_str_force_encoding: the same encoding changes nothing, so the
    # String keeps its coderange.
    return self if index == Primitive.zr_str_encoding_index_m(self)

    Primitive.zr_str_set_index_m(self, index)
  end

  # A copy of the receiver's characters written in `target`. Every pair
  # meets in UTF-8, so a conversion between two other encodings is two
  # steps and reads as one in its errors.
  # With no target, str_transcode0 converts to the default internal
  # encoding, replacing what it cannot write; with none set, only a
  # decorator converts, within the receiver's own encoding.
  def encode(target = (implicit = true; Encoding.default_internal), source = nil, **options)
    if implicit
      return encoded_dup(copied) if target.nil? && options.empty?

      target ||= Encoding.at(Primitive.zr_str_encoding_index_m(self))
      explicit = options[:invalid] == :replace
      options = { invalid: :replace, undef: :replace, **options }
    end
    options = Encoding.send(:check_options, options)
    from, target = Encoding.pair(source.nil? ? Encoding.at(Primitive.zr_str_encoding_index_m(self)) : source, target)
    options = Encoding.send(:one_newline, options, from, target)
    Encoding.send(:check_replacement, self, from, target, options)
    # A conversion to or from stateless ISO-2022-JP runs on a converter,
    # whose own decorators escape and quote for `xml:`.
    through_converter = Encoding.send(:stateless?, from) || Encoding.send(:stateless?, target)
    # transcode_loop: a fallback that changes this String stops the
    # conversion (#22330).
    options = { **options, __source__: [self, Primitive.zr_str_bytesize(self)] } if options[:fallback] && !through_converter
    text = source.nil? ? plain : copied.force_encoding(from)
    text = escaped(text, options) unless through_converter
    # No conversion, but an `invalid: :replace` the caller wrote still
    # takes out the bytes that make no character; the one an encode with
    # no target implies does not (str_transcode0's
    # explicitly_invalid_replace).
    if from.equal?(target) && (!implicit || explicit) && options[:invalid] == :replace && !text.valid_encoding?
      text = text.scrub(Encoding.send(:replacement, target, options))
    end
    # The quotes around an attribute are characters of the text, so
    # they convert to the target with it. If they were written after the
    # conversion, they would contain the source's own bytes.
    if options[:xml] == :attr && !through_converter
      quote = Encoding.at(Primitive.zr_str_encoding_index_m(text)).ascii_compatible? ? +"\"" : "\"".encode(text.encoding)
      text = quote + text + quote
    end
    converted = encode_text(text, target, options, through_converter)
    # str_encode_associate: ruby holds that a transcoded String is never
    # broken, and its scan reads the bytes as ASCII-8BIT, so the result
    # is valid without a check, also where the target's own reading of
    # the bytes says otherwise (a Big5-HKSCS character from 0x87).
    encoded_dup(from.equal?(target) ? converted : Primitive.zr_str_mark_valid_m(converted))
  end

  # encoded_dup: the result has the receiver's class, which the C sets
  # on it with no initialize.
  def encoded_dup(text)
    Primitive.attr! :hidden
    klass = Primitive.zr_real_class(self)
    return text if klass.equal?(String)

    Primitive.zr_str_replace(klass.allocate, text)
  end
  private :encoded_dup

  # ruby's newline decorators work on the ASCII side of the
  # conversion: before it when the source is ASCII-compatible, after
  # it when only the target is, and through UTF-8 between two wide
  # encodings.
  def encode_text(text, target, options, through_converter)
    Primitive.attr! :hidden
    return Encoding.convert(text, target, options) unless options[:newline] && !through_converter
    return Encoding.convert(newlines(text, options), target, options) if text.encoding.ascii_compatible?
    return newlines(Encoding.convert(text, target, options), options) if target.ascii_compatible?

    Encoding.convert(newlines(Encoding.convert(text, Encoding::UTF_8, options), options), target, options)
  end
  private :encode_text

  # A code point appended to a String in a multibyte encoding: the bytes
  # that spell it, which the encoding must hold as one character.
  def append_mb_point(point)
    Primitive.attr! :hidden
    append_point(point.chr(Encoding.at(Primitive.zr_str_encoding_index_m(self))))
  end

  # A String in a multibyte encoding, as CRuby's rb_str_inspect writes
  # one. A character that represents no Unicode point prints as the
  # number of its own bytes. Bytes that make no character print one by
  # one. CESU-8's characters are Unicode's, and print as Unicode's.
  def mb_inspect
    Primitive.attr! :hidden
    index = Primitive.zr_str_encoding_index_m(self)
    encoding = Encoding.at(index)
    cesu = encoding.name == +"CESU-8"
    # In the result encoding, a printable character prints as itself.
    own = index == Primitive.zr_inspect_index_m
    out = own ? (+"\"").force_encoding(encoding) : +"\""
    run = +"".b
    OWN[:each_char].bind_call(self) do |char|
      if char.bytesize == 1 && char.getbyte(0) < 128
        run << char
        next
      end
      out << ascii_escaped(run, cesu)
      run = +"".b
      out << if own && char.valid_encoding? && char.match?(/[[:print:]]/)
               char
             elsif !char.valid_encoding?
               char.bytes.map { |byte| "\\x#{format('%02X', byte)}" }.join
             elsif cesu
               point = char.ord
               point > 0xFFFF ? format("\\u{%X}", point) : format("\\u%04X", point)
             elsif char.bytesize == 1
               # rb_str_buf_cat_escaped_char writes a one-byte
               # character as a byte.
               format("\\x%02X", char.getbyte(0))
             else
               "\\x{#{format('%X', char.ord)}}"
             end
    end
    out << ascii_escaped(run, cesu) << "\""
  end

  # An ASCII run escaped as any String is. The runtime's own inspect
  # returns this after the bytes are tagged as UTF-8.
  def ascii_escaped(run, unicode = false)
    Primitive.attr! :hidden
    return +"" if run.empty?

    shown = run.dup.force_encoding(Encoding::UTF_8).inspect
    shown = shown.byteslice(1, shown.bytesize - 2)
    return shown if unicode

    # An encoding that is not Unicode writes a control byte as a byte.
    shown.gsub(/\\(\\|u00([0-7][0-9A-F]))/) { $2 ? "\\x#{$2}" : $& }
  end

  # `xml: :text` writes the three characters XML reserves as entities,
  # and `:attr` the quote as well. A character the target has no room
  # for then becomes a numeric reference rather than an error.
  def escaped(text, options)
    Primitive.attr! :hidden
    marks = case options[:xml]
            when nil then return text
            when :text then { "&" => +"&amp;", "<" => +"&lt;", ">" => +"&gt;" }
            when :attr then { "&" => +"&amp;", "<" => +"&lt;", ">" => +"&gt;", "\"" => +"&quot;", "'" => +"&apos;" }
            else raise ArgumentError, "unexpected value for xml option: #{options[:xml]}"
            end
    pattern = /[#{Regexp.escape(marks.keys.join)}]/
    encoding = Encoding.at(Primitive.zr_str_encoding_index_m(text))
    # A wide encoding's text escapes in UTF-8, where the marks are.
    return text.encode(Encoding::UTF_8).gsub(pattern, marks).encode(encoding) unless encoding.ascii_compatible?

    # The escape reads bytes, as the converter does: a byte that is in no
    # character goes through as it is.
    text.b.gsub(pattern, marks).force_encoding(encoding)
  end

  # `newline:` and the older spellings of the same three choices
  # rewrite the line ends once the conversion is done.
  def newlines(text, options)
    Primitive.attr! :hidden
    case (kind = options[:newline])
    when nil then text
    when :universal, :lf then text.gsub(/\r\n|\r/, "\n")
    when :cr then text.gsub("\n", "\r")
    when :crlf then text.gsub("\n", "\r\n")
    else Encoding.send(:newline_decorator, kind) # refuses it, as a converter does
    end
  end

  # `String.new(source, encoding:, capacity:)`. The capacity is reserved,
  # as rb_str_init does, so the bytes that arrive fill it with no growth.
  #
  # With no source the String keeps its bytes, unless a capacity is
  # given, which discards the bytes. In both cases it keeps its
  # encoding. A new String is binary because `allocate` made it so.
  def initialize(string = (none = true), encoding: (same = true), capacity: 0)
    Primitive.attr! :ruby
    zr_fill(string, none, encoding, same, capacity)
  end

  # A `String.new` that is a call (rb_str_s_new) runs this, with no frame
  # of `initialize`.
  def zr_init(string = (none = true), encoding: (same = true), capacity: 0)
    Primitive.attr! :hidden
    zr_fill(string, none, encoding, same, capacity)
  end

  # str_init
  def zr_fill(string, none, encoding, same, capacity)
    Primitive.attr! :hidden
    string = Primitive.zr_str_operand(string) unless none
    capacity = Primitive.zr_index_operand_m(capacity)
    encoding = Encoding.find(encoding) || Encoding::BINARY unless same
    # A frozen String takes nothing that would change it, as CRuby's
    # rb_str_init checks.
    return self if none && same && capacity <= 0

    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    # As ruby, which reserves the capacity it is given.
    Primitive.zr_no_memory unless capacity <= 0 || Primitive.zr_memory_for_p(capacity)

    if none
      Primitive.zr_str_discard(self) if capacity > 0
    else
      Primitive.zr_str_initialize_m(self, string)
    end
    Primitive.zr_str_reserve_m(self, capacity) if capacity > 0
    return self if same

    # A copy with a capacity and in the encoding of its source has the
    # source's coderange. Any other String with an encoding has none.
    OWN[:force_encoding].bind_call(self, encoding)
    copied = !none && capacity > 0 && Primitive.zr_str_encoding_index_m(string) == Primitive.zr_str_encoding_index_m(self)
    Primitive.zr_str_forget_m(self) unless copied
    self
  end
  private :zr_init, :zr_fill

  # str_encode_bang: the frozen check comes before the arguments.
  def encode!(*args, **options)
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    Primitive.zr_str_replace(self, OWN[:encode].bind_call(self, *args, **options))
  end

  # UTF-16 and UTF-32 are never ASCII, not even empty.
  def ascii_only? = Primitive.zr_str_ascii_only_m(self)

  def valid_encoding? = Primitive.zr_str_valid_p(self)

  # Replaces every invalid byte with `replacement` (U+FFFD, or the
  # block's return value for the bad bytes).
  # enc_str_scrub: a block and a replacement together are refused first,
  # also for valid text, and a block that changes the String stops the
  # scrub (str_mod_check).
  def scrub(replacement = nil)
    raise ArgumentError, +"both of block and replacement given" if block_given? && !replacement.nil?
    # enc_str_scrub returns early only for a coderange that a scan kept,
    # and checks the replacement before it scans.
    return copied if Primitive.zr_str_known_clean_p(self)

    encoding = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    replacement = scrub_replacement(replacement, encoding) unless replacement.nil?
    return copied if Primitive.zr_str_valid_p(self)

    # U+FFFD in UTF-8 itself and in UTF-16 and UTF-32; "?" in every other
    # encoding, UTF8-MAC and CESU-8 as well.
    if replacement.nil? && !block_given?
      replacement = if Encoding.wide?(encoding) then "\uFFFD".encode(encoding)
                    elsif encoding.equal?(Encoding::UTF_8) then +"\uFFFD"
                    else +"?"
                    end
    end
    mb = Encoding.mb?(encoding)
    out = empty_like
    size = Primitive.zr_str_bytesize(self)
    i = 0
    while i < size
      step = Primitive.zr_str_char_len_at_m(self, i)
      piece = byteslice(i, step)
      if piece.valid_encoding?
        out << piece
      else
        if mb
          piece = byteslice(i, step = mb_scrub_len(i))
        elsif encoding.equal?(Encoding::UTF_8) || Encoding.send(:utf8_like?, encoding)
          piece = byteslice(i, step = utf8_scrub_len(i))
        end
        if block_given?
          given = yield(piece)
          raise RuntimeError, +"string modified" unless Primitive.zr_str_bytesize(self) == size

          out << scrub_replacement(given, encoding)
        else
          out << replacement
        end
      end
      i += step
    end
    out
  end

  # rb_enc_str_scrub's run of broken bytes at `at` in a multibyte
  # encoding: the rest of the text when a character stops inside it,
  # else the longest start of a character shorter than the encoding's
  # longest, or one byte.
  def mb_scrub_len(at)
    Primitive.attr! :hidden
    size = Primitive.zr_str_bytesize(self)
    return size - at if Primitive.zr_str_mb_precise_len_m(self, at, size) < -1

    clen = [Primitive.zr_str_mb_max_len_m(self), size - at].min
    return 1 if clen <= 2

    clen -= 1
    clen -= 1 while clen > 1 && Primitive.zr_str_mb_precise_len_m(self, at, at + clen) == -1
    clen
  end

  # mb_scrub_len for UTF-8, over rb_enc_precise_mbclen's answer for the
  # bytes from `at` to `stop`: a whole character, a character cut off at
  # `stop` (:more), or bytes that start no character (:bad).
  def utf8_scrub_len(at)
    Primitive.attr! :hidden
    size = Primitive.zr_str_bytesize(self)
    return size - at if utf8_precise(at, size) == :more

    clen = [4, size - at].min
    return 1 if clen <= 2

    clen -= 1
    clen -= 1 while clen > 1 && utf8_precise(at, at + clen) == :bad
    clen
  end

  def utf8_precise(at, stop)
    Primitive.attr! :hidden
    lead = Primitive.zr_str_byte_at(self, at)
    need, low, high = if lead < 0x80 then [1, 0x80, 0xBF]
                      elsif lead.between?(0xC2, 0xDF) then [2, 0x80, 0xBF]
                      elsif lead == 0xE0 then [3, 0xA0, 0xBF]
                      elsif lead == 0xED then [3, 0x80, 0x9F]
                      elsif lead.between?(0xE1, 0xEF) then [3, 0x80, 0xBF]
                      elsif lead == 0xF0 then [4, 0x90, 0xBF]
                      elsif lead.between?(0xF1, 0xF3) then [4, 0x80, 0xBF]
                      elsif lead == 0xF4 then [4, 0x80, 0x8F]
                      else return :bad
                      end
    k = 1
    while k < need
      return :more if at + k >= stop

      byte = Primitive.zr_str_byte_at(self, at + k)
      return :bad unless k == 1 ? byte.between?(low, high) : byte.between?(0x80, 0xBF)

      k += 1
    end
    need
  end

  # str_compat_and_valid: a replacement that is whole, and in the
  # receiver's encoding, or plain ASCII where ASCII is one byte.
  def scrub_replacement(text, encoding)
    Primitive.attr! :hidden
    text = Primitive.zr_convert_type(text, String, :to_str)
    raise ArgumentError, "replacement must be valid byte sequence '#{text.inspect}'" unless text.valid_encoding?
    unless text.ascii_only? ? !Encoding.wide?(encoding) : text.encoding.equal?(encoding)
      raise Encoding::CompatibilityError, "incompatible character encodings: #{Encoding.shown(encoding)} and #{Encoding.shown(text.encoding)}"
    end

    text
  end

  def scrub!(replacement = nil, &block)
    # enc_str_scrub checks the pair first. A valid String is then left
    # alone, frozen or not.
    raise ArgumentError, +"both of block and replacement given" if block && !replacement.nil?
    return self if Primitive.zr_str_known_clean_p(self)

    scrub_replacement(replacement, Encoding.at(Primitive.zr_str_encoding_index_m(self))) unless replacement.nil?
    return self if Primitive.zr_str_valid_p(self)

    mutate(OWN[:scrub].bind_call(self, replacement, &block))
    self
  end

  # rb_str_byteindex_m: the offset is checked before the needle converts.
  def byteindex(needle, start = 0)
    unless 0.equal?(start)
      start = Primitive.zr_index_operand_m(start)
      size = Primitive.zr_str_bytesize(self)
      start += size if start < 0
      return Regexp === needle ? Primitive.zr_backref_set(nil) : nil if start < 0 || start > size
      raise IndexError, "offset #{start} does not land on character boundary" unless Primitive.zr_str_char_head_m(self, start)
    end
    return Primitive.zr_regexp_index_m(needle, self, start, false, true) if Regexp === needle

    Primitive.zr_str_find_m(self, Primitive.zr_str_operand(needle), start)
  end

  def byterindex(needle, start = (none = true; nil))
    size = Primitive.zr_str_bytesize(self)
    if none
      start = size
    else
      start = Primitive.zr_index_operand_m(start)
      start += size if start < 0
      return Regexp === needle ? Primitive.zr_backref_set(nil) : nil if start < 0

      start = size if start > size
      raise IndexError, "offset #{start} does not land on character boundary" unless Primitive.zr_str_char_head_m(self, start)
    end
    return Primitive.zr_regexp_index_m(needle, self, start, true, true) if Regexp === needle

    Primitive.zr_str_rfind_m(self, Primitive.zr_str_operand(needle), start)
  end

  # Ruby's own normalize.rb does the work. A program that calls one of
  # these methods by name arms its load, which runs on the first call.
  NORMALIZER = []
  private_constant :NORMALIZER

  def self.normalizer=(load)
    Primitive.attr! :hidden
    NORMALIZER[0] = load
  end

  def unicode_normalize(form = :nfc) = normalizer.normalize(self, form)

  def unicode_normalize!(form = :nfc) = Primitive.zr_str_replace(self, OWN[:unicode_normalize].bind_call(self, form))

  def unicode_normalized?(form = :nfc) = normalizer.normalized?(self, form)

  def normalizer
    Primitive.attr! :hidden
    unless NORMALIZER[1]
      Primitive.zr_unimplemented(+"String#unicode_normalize through a name the program never spells") unless NORMALIZER[0]
      NORMALIZER[0].call
      NORMALIZER[1] = ::UnicodeNormalize
    end
    NORMALIZER[1]
  end

  # A grapheme cluster is what the regex engine's `\\X` matches from
  # each place in turn, as rb_str_enumerate_grapheme_clusters takes them.
  def each_grapheme_cluster(&block)
    return to_enum(:each_grapheme_cluster) { OWN[:grapheme_clusters].bind_call(self).size } unless block

    OWN[:grapheme_clusters].bind_call(self).each(&block)
    self
  end

  # A byte that is in no character is a cluster by itself. An encoding
  # that is not Unicode has only characters.
  def grapheme_clusters(&block)
    if block
      OWN[:grapheme_clusters].bind_call(self).each(&block)
      return self
    end

    encoding = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    return Primitive.zr_str_characters_m(self) unless Primitive.zr_table_member_p(GRAPHEMES, encoding.name)
    return wide_clusters unless encoding.ascii_compatible? && encoding.name != +"CESU-8"

    out = []
    at = 0
    size = Primitive.zr_str_bytesize(self)
    # get_reg_grapheme_cluster: `\X` compiled for the String's encoding.
    program = /\X/.send(:program_in, encoding)
    while at < size
      length = Primitive.zr_regexp_length_m(/\X/, program, self, at)
      break if length.nil? || length == 0

      out << Primitive.zr_str_byteslice(self, at, length)
      at += length
    end
    out
  end

  # The clusters of a UTF-16, UTF-32 or CESU-8 string: the engine reads
  # none of them as Unicode, so the clusters are found in UTF-8 and the
  # characters of the receiver taken in those counts.
  def wide_clusters
    Primitive.attr! :hidden
    chars = engine_units
    text = chars.map { |c| Primitive.zr_str_valid_p(c) ? c.encode(Encoding::UTF_8) : +"\uFFFD" }.join
    at = 0
    OWN[:grapheme_clusters].bind_call(text).map do |cluster|
      part = chars[at, Primitive.zr_str_length_m(cluster)].join
      at += Primitive.zr_str_length_m(cluster)
      part
    end
  end

  protected

  def byteslice_of(start, length)
    Primitive.attr! :hidden
    Primitive.zr_str_byteslice(self, start, length)
  end

  # The receiver's text in a new String, as rb_str_dup makes one: never
  # through String.new, which runs a program's initialize.
  def copied
    Primitive.attr! :hidden
    Primitive.zr_str_copy_m(self)
  end

  # The receiver as a plain String, which code written for String's own
  # bytes reads as the C reads a subclass's: never through its methods.
  def plain
    Primitive.attr! :hidden
    Primitive.zr_real_class(self).equal?(String) ? self : copied
  end

  # The units that the engine's `\X` walks in a UTF-16 or UTF-32 string:
  # a UTF-32 unit is 4 bytes, and a UTF-16 unit a character, or one byte
  # where a lone surrogate makes none. They end where a lead needs more
  # bytes than are left: `\X` matches no more there, and ruby's clusters
  # end. CESU-8's engine reads its characters.
  def engine_units
    Primitive.attr! :hidden
    name = Encoding.at(Primitive.zr_str_encoding_index_m(self)).name
    return Primitive.zr_str_characters_m(self) if name == +"CESU-8"

    little = name.end_with?("LE")
    wide = name.start_with?("UTF-32")
    size = Primitive.zr_str_bytesize(self)
    out = []
    at = 0
    while at < size
      length = wide ? (4 if size - at >= 4) : utf16_unit(at, size, little)
      break unless length

      out << Primitive.zr_str_byteslice(self, at, length)
      at += length
    end
    out
  end

  # The length of the UTF-16 unit at byte `at`, as utf16le_mbc_enc_len
  # and utf16be_mbc_enc_len give it, or nil where it needs more bytes.
  def utf16_unit(at, size, little)
    Primitive.attr! :hidden
    return if size - at < 2

    high = Primitive.zr_str_byte_at(self, little ? at + 1 : at)
    return 2 if high & 0xF8 != 0xD8
    return 1 unless high & 0xFC == 0xD8
    return if size - at < 4

    Primitive.zr_str_byte_at(self, little ? at + 3 : at + 2) & 0xFC == 0xDC ? 4 : 1
  end

  private

  # Membership in the intersection of `sets`, each a tr-style spec:
  # characters, `a-z` ranges, and a leading `^` for the complement.
  def charset_test(sets)
    Primitive.attr! :hidden
    tests = sets.map do |spec|
      ranges, negated = charset(joined(Primitive.zr_str_operand(spec)))
      negated ? ->(cp) { !charset_cover?(ranges, cp) } : ->(cp) { charset_cover?(ranges, cp) }
    end
    ->(cp) { tests.all? { |test| test.call(cp) } }
  end

  # The characters a tr spec names, as codepoint ranges in the order
  # they are written, and whether a leading `^` negates the set. A
  # range stays a range so that `"\\x00-\\x{10FFFF}"` costs one row.
  def charset(spec)
    Primitive.attr! :hidden
    cps = spec.codepoints
    negated = cps.size > 1 && cps[0] == 94
    cps.shift if negated
    ranges = []
    i = 0
    while i < cps.size
      if cps[i] == 92 && i + 1 < cps.size
        ranges << (cps[i + 1]..cps[i + 1])
        i += 2
      elsif i + 2 < cps.size && cps[i + 1] == 45
        raise ArgumentError, "invalid range \"#{char_of(cps[i], spec.encoding)}-#{char_of(cps[i + 2], spec.encoding)}\" in string transliteration" if cps[i] > cps[i + 2]

        ranges << (cps[i]..cps[i + 2])
        i += 3
      else
        ranges << (cps[i]..cps[i])
        i += 1
      end
    end
    [ranges, negated]
  end

  def charset_cover?(ranges, cp)
    Primitive.attr! :hidden
    ranges.any? { |range| cp >= range.begin && cp <= range.end }
  end

  # tr_trans, as CRuby runs it: each character of `src` maps to the
  # character at the same place in `repl` (trnext reads both, with ranges
  # and `\` escapes), the last of `repl` standing in for the rest, and a
  # `^` first maps every other character to the last of `repl`. With
  # `sflag`, a run of one replacement becomes one character. The receiver
  # changes in place. Returns whether it changed.
  def tr_trans(src, repl, sflag)
    Primitive.attr! :hidden
    src = Primitive.zr_str_operand(src)
    repl = Primitive.zr_str_operand(repl)
    return false if Primitive.zr_str_bytesize(self) == 0

    text = Primitive.zr_str_tr_set(self, src, repl, sflag)
    unless text.nil?
      modifiable
      Primitive.zr_str_replace(self, text) if text
      return text && true
    end
    return !mutate(OWN[:delete].bind_call(self, src)).nil? if Primitive.zr_str_bytesize(repl) == 0

    e1 = Encoding.compatible?(self, src) || Encoding.incompatible(self, src)
    e2 = Encoding.compatible?(self, repl) || Encoding.incompatible(self, repl)
    enc = e1 == e2 ? e1 : (Encoding.compatible?(src, repl) || Encoding.incompatible(src, repl))
    coder = Regexp.encoder(enc)
    from = OWN[:b].bind_call(src)
    to = OWN[:b].bind_call(repl)
    singlebyte = Primitive.zr_str_ascii_only_m(self) || Regexp.encoder(Encoding.at(Primitive.zr_str_encoding_index_m(self))).max_len == 1
    cflag = false
    trsrc = [0, false, 0, 0]
    if from.bytesize > 1 && (lead = coder.ascget(from, 0, enc.ascii_compatible?)) && lead[0] == 0x5E && lead[1] < from.bytesize
      cflag = true
      trsrc[0] = lead[1]
    end
    trrepl = [0, false, 0, 0]
    trans = Array.new(256)
    hash = nil
    last = 0
    if cflag
      trans.fill(1)
      while (c = trnext(trsrc, from, coder, enc))
        if c < 256
          trans[c] = nil
        else
          (hash ||= {})[c] = true
        end
      end
      nil while trnext(trrepl, to, coder, enc)
      last = trrepl[2]
      singlebyte = false if tr_codelen(last, coder, enc) != 1
      trans.map! { |t| t.nil? ? nil : last }
    else
      while (c = trnext(trsrc, from, coder, enc))
        r = trnext(trrepl, to, coder, enc) || trrepl[2]
        if c < 256
          trans[c] = r
          singlebyte = false if tr_codelen(r, coder, enc) != 1
        else
          (hash ||= {})[c] = r
        end
      end
    end
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    text = OWN[:b].bind_call(self)
    source = Regexp.encoder(e1)
    modify = false
    if !sflag && (coder.max_len == 1 || (singlebyte && hash.nil?))
      out = text.dup
      i = 0
      while i < text.bytesize
        c = text.getbyte(i)
        unless trans[c].nil?
          out.setbyte(i, (cflag ? last : trans[c]) & 0xFF)
          modify = true
        end
        i += 1
      end
    else
      out = "".b
      save = nil
      s = 0
      while s < text.bytesize
        clen = source.precise_mbclen(text, s)
        raise ArgumentError, "invalid byte sequence in #{e1}" if clen <= 0

        c0 = source.mbc_to_code(text, s, text.bytesize)
        c = if c0 < 256 then trans[c0]
            elsif hash
              found = hash[c0]
              if found.nil? then cflag ? last : nil
              elsif cflag then nil
              else found
              end
            else cflag && !sflag ? last : nil
            end
        s += clen if sflag
        if c.nil?
          save = nil
          piece = enc == e1 ? text.byteslice(sflag ? s - clen : s, clen) : tr_mbcput(c0, coder)
          modify = true if enc != e1 && text.byteslice(s, piece.bytesize) != piece
        else
          next if sflag && save == c

          save = c
          piece = tr_mbcput(c, coder)
          modify = true
        end
        out << piece
        s += clen unless sflag
      end
    end
    return false unless modify

    Primitive.zr_str_take(self, OWN[:force_encoding].bind_call(out, enc))
    true
  end

  # str_bit_get: the bit at an offset, true or false, or nil past the end.
  def bit_at(args, opts)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(args.size, 1) unless args.size == 1

    lsb = bit_lsb_first(opts)
    bit_read(bit_offset(args[0]), lsb)
  end

  def bit_read(offset, lsb)
    Primitive.attr! :hidden
    return nil if offset / 8 >= Primitive.zr_str_bytesize(self)

    (Primitive.zr_str_byte_at(self, offset / 8) >> (lsb ? offset % 8 : 7 - (offset % 8))) & 1 == 1
  end

  # The bytes that hold `len` bits from `beg` as one Integer, the first
  # byte lowest (highest when the most significant bit is the first), and
  # the count of its low bits that are outside those bits.
  def bit_window(beg, len, lsb)
    Primitive.attr! :hidden
    first = beg / 8
    last = (beg + len - 1) / 8
    hex = +""
    (first..last).each do |i|
      byte = Primitive.zr_str_byte_at(self, lsb ? first + last - i : i)
      hex << "0123456789abcdef".byteslice(byte >> 4) << "0123456789abcdef".byteslice(byte & 15)
    end
    [hex.to_i(16), lsb ? beg % 8 : 7 - ((beg + len - 1) % 8)]
  end

  # The bits that a write changes, [beg, len], once they are known to be
  # in the String. `single` is a write of one bit at an offset.
  def bit_target(target, bounds, beg, len, single)
    Primitive.attr! :hidden
    total = Primitive.zr_str_bytesize(self) * 8
    if bounds
      beg, len = bit_resolve(bounds, total)
      bit_range_out!(target) if beg.nil? || len > total - beg
      return [beg, len]
    end
    raise IndexError, "bit offset #{beg} out of string" if beg > total || (single && beg == total)
    raise IndexError, "bit offset #{beg} with length #{len} out of string" if len > total - beg

    [beg, len]
  end

  # str_bit_range_out_of_string: the Range is in the message when its two
  # ends are numbers that a bit offset can have.
  def bit_range_out!(range)
    Primitive.attr! :hidden
    shown = range.send(:bounds).first(2).all? do |bound|
      bound.nil? || Primitive.zr_fixnum_p_m(bound) || (bound.is_a?(Integer) && bound.between?(0, 0xFFFF_FFFF_FFFF_FFFF))
    end
    raise IndexError, shown ? "bit range #{range.inspect} out of string" : +"bit range out of string"
  end

  # str_mutate_bit: one bit, `length` bits from an offset, or a Range of
  # them. A write past the end raises, even one of no bits that starts
  # past it, and a frozen String refuses even an empty write.
  def bit_mutate(args, opts, op)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(args.size, 1..2) unless args.size.between?(1, 2)

    lsb = bit_lsb_first(opts)
    target = args[0]
    if args.size == 1 && !target.is_a?(Range)
      offset = bit_offset(target)
      Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
      raise IndexError, "bit offset #{offset} out of string" if offset / 8 >= Primitive.zr_str_bytesize(self)

      return Primitive.zr_str_bit_mutate_m(self, offset, 1, lsb, op)
    end
    if target.is_a?(Range)
      raise ArgumentError, +"bit length not allowed with a Range" if args.size == 2

      bounds = bit_range_bounds(target)
    else
      beg = bit_offset(target)
      len = bit_length(args[1])
    end
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    beg, len = bit_target(target, bounds, beg, len, false)
    return self if len == 0

    Primitive.zr_str_bit_mutate_m(self, beg, len, lsb, op)
  end

  # str_lsb_first_from_opts: the one keyword, true or false.
  def bit_lsb_first(opts)
    Primitive.attr! :hidden
    unless opts.empty? || (opts.size == 1 && opts.key?(:lsb_first))
      unknown = opts.keys - [:lsb_first]
      raise ArgumentError, "unknown keyword#{"s" if unknown.size > 1}: #{unknown.map(&:inspect).join(", ")}"
    end
    lsb = opts.fetch(:lsb_first, true)
    raise ArgumentError, "expected true or false as lsb_first: #{lsb.inspect}" unless true.equal?(lsb) || false.equal?(lsb)

    lsb
  end

  # str_bit_offset_convert: an offset that to_int gives, from 0 to the
  # largest 64-bit one. `range` is the Range that it is an end of.
  def bit_offset(index, range = nil)
    Primitive.attr! :hidden
    offset = implicit_integer(index)
    what = range ? "range" : "offset"
    if offset < 0
      raise IndexError, "bit #{what} out of string" unless Primitive.zr_fixnum_p_m(offset)

      bit_range_out!(range) if range
      raise IndexError, "bit offset #{offset} out of string"
    end
    raise ArgumentError, "bit #{what} out of representable range" if offset > 0xFFFF_FFFF_FFFF_FFFF

    offset
  end

  # str_bit_length_from_index: a length as an offset, but a negative one is
  # an ArgumentError.
  def bit_length(value)
    Primitive.attr! :hidden
    len = implicit_integer(value)
    raise ArgumentError, "negative bit length#{" #{len}" if Primitive.zr_fixnum_p_m(len)}" if len < 0
    raise ArgumentError, +"bit length out of representable range" if len > 0xFFFF_FFFF_FFFF_FFFF

    len
  end

  # str_bit_range_to_offsets: a Range's first bit, and the bit after its
  # last, or nil where it has no end.
  def bit_range_bounds(range)
    Primitive.attr! :hidden
    low, high, excl = range.send(:bounds)
    beg = low.nil? ? 0 : bit_offset(low, range)
    return [beg, nil] if high.nil?

    high = bit_offset(high, range)
    [beg, excl || high == 0xFFFF_FFFF_FFFF_FFFF ? high : high + 1]
  end

  # str_bit_range_resolve: [beg, len] of the bounds in `total` bits, or nil
  # when they start past the end. The length is not clamped.
  def bit_resolve(bounds, total)
    Primitive.attr! :hidden
    beg, stop = bounds
    return nil if beg > total

    stop = total if stop.nil?
    stop = beg if stop < beg
    [beg, stop - beg]
  end

  # A Range's bits read as a region of `total` bits.
  def bit_region(range, total)
    Primitive.attr! :hidden
    bit_resolve(bit_range_bounds(range), total)
  end

  # STR_DEFINE_BINARY_BITWISE_METHOD: `other` as a String of the same
  # length, then a new binary String, or the receiver changed in place.
  def bitwise_with(other, op, bang)
    Primitive.attr! :hidden
    other = Primitive.zr_str_operand(other)
    Primitive.zr_frozen_error(self) if bang && Primitive.zr_modify_frozen_m(self)
    if Primitive.zr_str_bytesize(self) != Primitive.zr_str_bytesize(other)
      raise ArgumentError, "operands must have the same length (#{Primitive.zr_str_bytesize(self)} vs #{Primitive.zr_str_bytesize(other)})"
    end
    Primitive.zr_str_bitwise_m(bang ? self : OWN[:b].bind_call(self), other, op)
  end

  # tr_trans_pairs (ruby 4.1): each key of `pairs`, a String of one
  # character, gives way to its value, a String of any length. The text
  # takes the encoding that the receiver, the keys and the values agree on
  # (tr_pair_encoding). Returns whether the text changed, which a key that
  # gives way to itself does too.
  def tr_pairs(pairs)
    Primitive.attr! :hidden
    raise TypeError, "wrong argument type #{conversion_name(pairs)} (expected Hash)" unless Hash === pairs

    enc = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    raise ArgumentError, "invalid byte sequence in #{enc}" unless Primitive.zr_str_valid_p(self)

    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    return false if Primitive.zr_str_bytesize(self) == 0 || pairs.empty?

    rows = []
    pairs.each { |key, value| rows << Primitive.zr_str_operand(key) << Primitive.zr_str_operand(value) }
    # A conversion can change this String, so its checks run again.
    enc = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    raise ArgumentError, "invalid byte sequence in #{enc}" unless Primitive.zr_str_valid_p(self)

    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    return false if Primitive.zr_str_bytesize(self) == 0

    ascii = Primitive.zr_str_ascii_only_m(self)
    i = 0
    while i < rows.size
      key = rows[i]
      value = rows[i + 1]
      [key, value].each do |part|
        raise ArgumentError, "invalid byte sequence in #{Encoding.at(Primitive.zr_str_encoding_index_m(part))}" unless Primitive.zr_str_valid_p(part)
      end
      raise ArgumentError, +"keys must be of size 1" unless Primitive.zr_str_bytesize(key) == 1 || Primitive.zr_str_length_m(key) == 1

      enc, ascii = tr_pair_encoding(enc, ascii, key)
      enc, ascii = tr_pair_encoding(enc, ascii, value)
      i += 2
    end
    coder = Regexp.encoder(enc)
    table = {}
    i = 0
    while i < rows.size
      key = OWN[:b].bind_call(rows[i])
      table[coder.mbc_to_code(key, 0, key.bytesize)] = OWN[:b].bind_call(rows[i + 1])
      i += 2
    end
    text = OWN[:b].bind_call(self)
    size = text.bytesize
    out = "".b
    modify = false
    s = 0
    while s < size
      clen = coder.precise_mbclen(text, s)
      raise ArgumentError, "invalid byte sequence in #{enc}" if clen <= 0

      repl = table[coder.mbc_to_code(text, s, size)]
      if repl.nil?
        out << text.byteslice(s, clen)
      else
        out << repl
        modify = true
      end
      s += clen
    end
    return false unless modify

    Primitive.zr_str_take(self, OWN[:force_encoding].bind_call(out, enc))
    true
  end

  # rb_enc_check_multi_str: the encoding of a text in `enc`, ASCII only
  # when `ascii`, once `str` joins it, and whether it stays ASCII only.
  def tr_pair_encoding(enc, ascii, str)
    Primitive.attr! :hidden
    return [enc, ascii] if Primitive.zr_str_bytesize(str) == 0

    other = Encoding.at(Primitive.zr_str_encoding_index_m(str))
    return [enc, ascii && Primitive.zr_str_ascii_only_m(str)] if enc.equal?(other)

    if enc.ascii_compatible? && other.ascii_compatible?
      return [enc, ascii] if other.equal?(Encoding::US_ASCII) || Primitive.zr_str_ascii_only_m(str)
      return [other, false] if enc.equal?(Encoding::US_ASCII) || ascii
    end
    raise Encoding::CompatibilityError, "incompatible character encodings: #{Encoding.shown(enc)} and #{Encoding.shown(other)}"
  end

  # trnext: the next character code of a tr set, or nil at its end.
  # `t` is [position, generating, now, max]: a range `a-z` hands out its
  # codes one at a time, and skips each that is no character of `enc`.
  def trnext(t, bytes, coder, enc)
    Primitive.attr! :hidden
    compat = enc.ascii_compatible?
    loop do
      if t[1]
        t[2] += 1
        t[2] += 1 while coder.code_to_mbclen(t[2]) <= 0 && t[2] != t[3]
        if t[2] < t[3]
          return t[2]
        end

        # At the end of the range: its last code, unless that is no
        # character, when the next part of the set follows.
        t[1] = false
        return t[3] if coder.code_to_mbclen(t[3]) > 0

        next
      end
      return nil if t[0] == bytes.bytesize

      ascii = coder.ascget(bytes, t[0], compat)
      t[0] += ascii[1] if ascii && ascii[0] == 0x5C && t[0] + ascii[1] < bytes.bytesize
      t[2] = tr_codepoint(bytes, t, coder, enc)
      dash = coder.ascget(bytes, t[0], compat)
      if dash && dash[0] == 0x2D && t[0] + dash[1] < bytes.bytesize
        t[0] += dash[1]
        c = tr_codepoint(bytes, t, coder, enc)
        if t[2] > c
          raise ArgumentError, "invalid range \"#{t[2].chr}-#{c.chr}\" in string transliteration" if t[2] < 0x80 && c < 0x80

          raise ArgumentError, +"invalid range in string transliteration"
        elsif t[2] < c
          t[1] = true
          t[3] = c
        end
      end
      return t[2]
    end
  end

  # rb_enc_codepoint_len: the code of the character at t's position,
  # which moves past it.
  def tr_codepoint(bytes, t, coder, enc)
    Primitive.attr! :hidden
    n = coder.precise_mbclen(bytes, t[0])
    raise ArgumentError, "invalid byte sequence in #{enc}" if n <= 0

    c = coder.mbc_to_code(bytes, t[0], bytes.bytesize)
    t[0] += n
    c
  end

  # rb_enc_codelen: the byte length of code `c`, an error only where the
  # encoding gives none at all.
  def tr_codelen(c, coder, enc)
    Primitive.attr! :hidden
    n = coder.code_to_mbclen(c)
    raise ArgumentError, "invalid codepoint 0x#{c.to_s(16)} in #{enc}" if n == 0

    n
  end

  # rb_enc_mbcput: the bytes of code `c`, as the encoding writes them.
  def tr_mbcput(c, coder)
    Primitive.attr! :hidden
    bytes = coder.respond_to?(:raw_code_to_mbc) ? coder.raw_code_to_mbc(c) : coder.code_to_mbc(c)
    return bytes.b unless bytes.is_a?(Integer)

    out = "".b
    out.prepend((c & 0xFF).chr) && (c >>= 8) while c > 0
    out.empty? ? "\0".b : out
  end

  def char_of(cp, enc)
    Primitive.attr! :hidden
    cp.chr(enc)
  end

  def digits?
    Primitive.attr! :hidden
    size = Primitive.zr_str_bytesize(self)
    i = 0
    while i < size
      byte = Primitive.zr_str_byte_at(self, i)
      return false if byte < 48 || byte > 57

      i += 1
    end
    size > 0
  end

  # The bytes that ISSPACE takes as space.
  SPACE_BYTES = [9, 10, 11, 12, 13, 32].freeze
  private_constant :SPACE_BYTES

  # rb_int_parse_cstr with an end pointer, as MatchData#integer_at calls
  # it: the number that `to_i` reads, or nil where the text has none. That is
  # where the text ends after its spaces, its sign or its radix prefix, or
  # where its first byte is no digit and nothing came before it. A base of
  # 0 reads the prefix; 1 and past 36 are no radix.
  def parsed_integer(base)
    Primitive.attr! :hidden
    raise ArgumentError, "invalid radix #{base}" if base == 1 || base > 36

    size = Primitive.zr_str_bytesize(self)
    i = 0
    i += 1 while i < size && SPACE_BYTES.include?(Primitive.zr_str_byte_at(self, i))
    i += 1 if i < size && (Primitive.zr_str_byte_at(self, i) == 43 || Primitive.zr_str_byte_at(self, i) == 45)
    return nil if i >= size

    if Primitive.zr_str_byte_at(self, i) == 48 && i + 1 < size
      letter = Primitive.zr_str_byte_at(self, i + 1) | 0x20
      prefixed = { 120 => 16, 98 => 2, 111 => 8, 100 => 10 }[letter]
      return nil if prefixed && (base == 0 || base == prefixed) && i + 2 >= size
    end
    first = Primitive.zr_str_byte_at(self, i)
    digit = if first >= 48 && first <= 57 then first - 48
            elsif first >= 97 && first <= 122 then first - 87
            elsif first >= 65 && first <= 90 then first - 55
            else 99
            end
    return nil if i == 0 && digit >= (base == 0 ? 10 : base)

    Primitive.zr_str_to_int(self, base == 0 ? -10 : base)
  end

  # The receiver becomes `result`; nil when no byte changes. The bytes
  # compare with no send, so a String#== that the program writes does
  # not run.
  def mutate(result)
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    return nil if Primitive.zr_str_same_bytes_m(result, self)

    Primitive.zr_str_take(self, result)
  end

  # Raises for a frozen receiver; warns once for a chilled one.
  def modifiable
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
  end

  # `mutate` for a bang form that only takes bytes away: the same size
  # means that it took none.
  def shrunk(result)
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    return nil if Primitive.zr_str_bytesize(result) == Primitive.zr_str_bytesize(self)

    Primitive.zr_str_take(self, result)
  end

  # A case mapping's bang form, its options read: frozen first, then the
  # map.
  def recased(kind, mode)
    Primitive.attr! :hidden
    Primitive.zr_frozen_error(self) if Primitive.zr_modify_frozen_m(self)
    result = mapped_case(kind, mode)
    return nil if Primitive.zr_str_same_bytes_m(result, self)

    Primitive.zr_str_take(self, result)
  end

  # rb_str_quote_unprintable: the text as it is when it is printable in
  # the encoding messages are shown in, else escaped.
  def quote_unprintable
    Primitive.attr! :hidden
    enc = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    shown = Encoding.default_internal || Encoding.default_external
    return escape if !enc.equal?(shown) && !(enc.ascii_compatible? && Primitive.zr_str_ascii_only_m(self))

    bytes = OWN[:b].bind_call(self)
    onig = Regexp.encoder(enc)
    at = 0
    while at < bytes.bytesize
      len = onig.precise_mbclen(bytes, at)
      return escape if len <= 0 || !onig.code_ctype?(onig.mbc_to_code(bytes, at, bytes.bytesize), ONIG_PRINT)

      at += len
    end
    self
  end

  def buf_incompatible(enc, other)
    Primitive.attr! :hidden
    raise Encoding::CompatibilityError, "incompatible character encodings: #{Encoding.shown(enc)} and #{Encoding.shown(other)}"
  end

  # The start and the length of a Range in `size` bytes.
  def splice_range(range, size)
    Primitive.attr! :hidden
    Primitive.zr_range_span_m(range, size) || raise(TypeError, "wrong argument type #{conversion_name(range)} (expected Range)".force_encoding(Encoding::BINARY))
  end

  # str_check_beg_len: a negative length, then an index outside the
  # string, raise; a length past the end is cut; both ends must fall on
  # character boundaries.
  def splice_bounds(start, length)
    Primitive.attr! :hidden
    size = Primitive.zr_str_bytesize(self)
    raise IndexError, "negative length #{length}" if length.negative?
    raise IndexError, "index #{start} out of string" if start > size || start + size < 0

    start += size if start.negative?
    length = size - start if length > size - start
    raise IndexError, "offset #{start} does not land on character boundary" unless Primitive.zr_str_char_head_m(self, start)
    raise IndexError, "offset #{start + length} does not land on character boundary" unless Primitive.zr_str_char_head_m(self, start + length)

    [start, length]
  end

  # The mode of a case method from its `given` options (0, 1 or 2),
  # checked as check_case_options checks them. `:lithuanian` has no
  # mapping of its own.
  def case_mode(kind, given, first, second)
    Primitive.attr! :hidden
    if given == 2
      raise ArgumentError, +"too many options" unless first == :turkic || first == :lithuanian
      raise ArgumentError, +"invalid second option" unless second == (first == :turkic ? :lithuanian : :turkic)

      return :turkic
    end

    return :full if given == 0 || first == :lithuanian
    raise ArgumentError, +"option :fold only allowed for downcasing" if first == :fold && kind != :down
    raise ArgumentError, +"invalid option" unless first == :ascii || first == :turkic || first == :fold

    first
  end

  # Each character mapped: the first through the title table for
  # `capitalize`, the rest through the lowercase one.
  def mapped_case(kind, mode)
    Primitive.attr! :hidden
    encoding = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    raise Encoding::CompatibilityError, "incompatible encoding with this operation: #{encoding}" if encoding.dummy?
    raise ArgumentError, +"input string invalid" unless Primitive.zr_str_valid_p(self) || cased_by_bytes?(kind, mode, encoding)
    # UTF-16, UTF-32 and CESU-8 case as the same characters do in UTF-8.
    if Encoding.wide?(encoding) || encoding.name == +"CESU-8"
      return OWN[:encode].bind_call(self, Encoding::UTF_8).send(:mapped_case, kind, mode).encode(encoding)
    end
    # UTF8-MAC and the carriers' UTF-8 hold the same bytes UTF-8 does.
    return copied.force_encoding(Encoding::UTF_8).send(:mapped_case, kind, mode).force_encoding(encoding) if Encoding.send(:utf8_like?, encoding)
    return recoded_case(kind, mode) if Encoding.cased?(encoding) && (mode == :turkic || !Primitive.zr_str_ascii_only_m(self))
    # An encoding with no case table of its own maps ASCII letters and
    # leaves every other byte (rb_str_ascii_casemap).
    return ascii_cased(kind, encoding) unless encoding.equal?(Encoding::UTF_8) || Encoding.cased?(encoding)
    return Primitive.zr_str_map_case_m(self, KERNEL_CASE[kind]) if mode != :turkic && Primitive.zr_str_ascii_check(self)
    # The fold is Onigmo's case fold, which the kernel reads.
    return Primitive.zr_str_fold_utf8_m(self) if mode == :fold

    return ascii_cased(kind, encoding) if mode == :ascii

    Primitive.zr_str_case_utf8_m(self, CASE_KINDS.fetch(kind), mode == :turkic)
  end

  # Whether ruby maps the bytes of a text, not its characters
  # (case_option_single_p). A character must be valid, a byte need not.
  # In a single-byte encoding a byte is a character, but in ASCII mode
  # swapcase reads those of US-ASCII, which end at 0x7f.
  def cased_by_bytes?(kind, mode, encoding)
    Primitive.attr! :hidden
    return kind != :swap && (encoding.equal?(Encoding::UTF_8) || Regexp.encoder(encoding).max_len == 1) if mode == :ascii

    Regexp.encoder(encoding).max_len == 1
  end

  # A byte of a longer character is left alone, even where it spells an
  # ASCII letter, as a Shift_JIS trail byte may.
  def ascii_cased(kind, encoding)
    Primitive.attr! :hidden
    out = +"".b
    first = true
    OWN[:each_char].bind_call(self) do |char|
      byte = char.getbyte(0)
      if char.bytesize == 1
        upper = byte.between?(65, 90)
        lower = byte.between?(97, 122)
        up = case kind
             when :up then lower
             when :swap then lower
             when :title then first && lower
             else false
             end
        down = case kind
               when :down, :fold then upper
               when :swap then upper
               when :title then !first && upper
               else false
               end
        byte += up ? -32 : (down ? 32 : 0)
        out << byte
      else
        out << char.b
      end
      first = false
    end
    out.force_encoding(encoding)
  end

  # A single-byte encoding cases its characters as Unicode does, over
  # their code points. A character whose new case the encoding has no
  # byte for stays as it was, and so does a byte it never defined.
  def recoded_case(kind, mode)
    Primitive.attr! :hidden
    target = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    out = +"".b
    chars = Primitive.zr_str_characters_m(self)
    chars.each_index do |i|
      char = chars[i]
      step = kind == :title && !i.zero? ? :down : kind
      out << (recased_char(char, step, mode, target) || char.b)
    end
    out.force_encoding(target)
  end

  def recased_char(char, kind, mode, target)
    Primitive.attr! :hidden
    wide = char.encode(Encoding::UTF_8)
    # The lower case table of each single-byte encoding with a dotted
    # capital I gives a plain i, where Unicode adds a combining dot.
    return "i".b if wide == "\u0130" && mode != :ascii && !%i[up title].include?(kind)

    wide.send(:mapped_case, kind, mode).encode(target).b
  rescue Encoding::UndefinedConversionError
    # An encoding with no dotless i maps an i as it does everywhere else.
    mode == :turkic ? recased_char(char, kind, :full, target) : nil
  end

  # rb_enc_check: a String argument must join with the receiver before
  # its bytes can be read as characters of one encoding. Two strings of
  # one encoding always join, which is the common way in.
  def joined(other)
    Primitive.attr! :hidden
    return other if Encoding.at(Primitive.zr_str_encoding_index_m(self)).equal?(other.encoding) || Encoding.compatible?(self, other)

    Encoding.incompatible(self, other)
  end
  private :joined

  # rb_str_justify: `pad` (nil for one space, in the encoding of the
  # text) repeated on the sides, whole copies and then the characters of
  # it that fit.
  def justify(width, pad, side)
    Primitive.attr! :hidden
    enc = Encoding.at(Primitive.zr_str_encoding_index_m(self))
    width = Primitive.zr_index_operand_m(width)
    if pad
      pad = Primitive.zr_str_operand(pad)
      enc = Encoding.compatible?(self, pad) || Encoding.incompatible(self, pad)
      fill = OWN[:b].bind_call(pad)
      fclen = Primitive.zr_str_length_m(pad)
      raise ArgumentError, +"zero width padding" if fill.empty? || fclen == 0
    else
      fill = enc.ascii_compatible? || enc.dummy? ? " ".b : tr_mbcput(0x20, Regexp.encoder(enc))
      fclen = 1
    end
    len = Primitive.zr_str_length_m(self)
    return copied if width < 0 || len >= width

    n = width - len
    llen = side == :left ? 0 : (side == :right ? n : n / 2)
    rlen = n - llen
    size = Primitive.zr_str_bytesize(self)
    llen2 = pad && fill.bytesize > 1 ? Primitive.zr_str_char_offset_m(pad, llen % fclen) : 0
    rlen2 = pad && fill.bytesize > 1 ? Primitive.zr_str_char_offset_m(pad, rlen % fclen) : 0
    raise ArgumentError, +"argument too big" if ((llen / fclen) + (rlen / fclen)) * fill.bytesize + llen2 + rlen2 + size >= 1 << 63

    out = padding(fill, llen, fclen, llen2) << OWN[:b].bind_call(self) << padding(fill, rlen, fclen, rlen2)
    OWN[:force_encoding].bind_call(out, enc)
    # The result keeps the text's coderange, and the pad's, unscanned.
    Primitive.zr_str_mark_valid_m(out) if Primitive.zr_str_valid_p(self) && (pad.nil? || Primitive.zr_str_valid_p(pad))
    out
  end

  def padding(fill, n, fclen, tail)
    Primitive.attr! :hidden
    return fill * n if fill.bytesize <= 1

    fill * (n / fclen) << fill.byteslice(0, n % fclen > 0 ? tail : 0)
  end

  # The method entries as they are at boot, which String's own methods
  # call as the C calls its functions: a subclass's or a program's
  # redefinition of one does not change what another reaches.
  OWN = %i[[] each_char each_byte each_codepoint end_with? start_with? index rindex lstrip strip rstrip succ reverse capitalize
           downcase upcase swapcase delete squeeze chomp chop sub scrub tr tr_s count lines each_line scan include?
           unicode_normalize encode force_encoding b grapheme_clusters setbyte <=> ==].to_h { |name| [name, instance_method(name)] }.freeze
  # The encodings whose characters rb_enc_unicode_p says are Unicode.
  GRAPHEMES = %w[UTF-8 UTF-16BE UTF-16LE UTF-32BE UTF-32LE UTF8-MAC CESU-8 UTF8-DoCoMo UTF8-KDDI UTF8-SoftBank].freeze
  private_constant :OWN, :GRAPHEMES
end

# An empty namespace at boot, as CRuby defines it; ruby's normalize.rb
# fills it on String#unicode_normalize's first call.
module UnicodeNormalize
end
