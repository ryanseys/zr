# frozen_string_literal: true

# Derived from the C of CRuby and of its gems (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.
#
# StringScanner: a position in a string and a match at it. Ruby ships
# this as a C extension (strscan.so) and a small part in ruby
# (strscan/strscan.rb, which strscan.rb requires after this file). This
# file is the C part, over the same Regexp engine that the runtime
# already includes.
#
# The struct of the C, and the functions that read and write it, are in
# lib/zr/runtime/kernel/string_scanner.rb. A scanner has the struct in the
# hidden slot @scan, so a program sees no instance variable on it, and
# `instance_variables` has only the program's own. @scan is nil until the
# scanner has a string.
class StringScanner
  Error = Class.new(StandardError)

  # T_DATA, of a type that is not frozen-shareable.
  Ractor.send(:data_class!, self)
  # strscan 3.1.9 no longer defines Id, or ScanError on Object.
  Version = "3.2.1"

  # `fixed_anchor:` is read from the second argument, a Hash that the
  # caller's keywords make too, and taken out of it (rb_get_kwargs). Any
  # other second argument is the old `dup` flag, which has no effect.
  def initialize(string, options = nil)
    fixed = false
    unless nil.equal?(options) || nil.equal?(options = Hash.try_convert(options))
      fixed = Primitive.zr_hash_take_m(options, :fixed_anchor)
      unknown = options.keys
      raise ArgumentError, "unknown keyword#{'s' if unknown.size > 1}: #{unknown.map(&:inspect).join(', ')}".b unless unknown.empty?
    end
    @scan = Primitive.zr_scan_new_m(Primitive.zr_str_operand(string), fixed ? true : false)
    self
  end

  def self.must_C_version = self

  def string = Primitive.zr_scan_text_m(@scan)

  def string=(text)
    text = Primitive.zr_str_operand(text)
    if nil.equal?(@scan)
      @scan = Primitive.zr_scan_new_m(text, false)
    else
      Primitive.zr_scan_read_m(@scan, text)
    end
    text
  end

  def reset
    Primitive.zr_scan_restart_m(@scan, false)
    self
  end

  def terminate
    Primitive.zr_scan_restart_m(@scan, true)
    self
  end

  # strscan_concat: the string itself grows, as rb_str_append grows it.
  def concat(more)
    text = Primitive.zr_scan_text_m(@scan)
    Primitive.zr_str_append(text, Primitive.zr_str_operand(more))
    self
  end

  alias << concat

  # In bytes.
  def pos = Primitive.zr_scan_pos_m(@scan)

  def pos=(byte)
    Primitive.zr_scan_seek_m(@scan, byte)
  end

  alias pointer pos
  alias pointer= pos=

  def charpos = Primitive.zr_scan_charpos_m(@scan)

  def beginning_of_line? = Primitive.zr_scan_bol_m(@scan)

  alias bol? beginning_of_line?

  # The first six give the text or its length, and move the pointer or not.
  # 4 is a match at the pointer only, 2 the text, and 1 moves the pointer.
  def scan(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 7)
  def check(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 6)
  def skip(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 5)
  def match?(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 4)
  def scan_until(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 3)
  def check_until(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 2)
  def skip_until(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 1)
  def exist?(pattern) = Primitive.zr_scan_run_m(@scan, pattern, 0)

  def scan_full(pattern, advance, answer)
    Primitive.zr_scan_run_m(@scan, pattern, 4 + (answer ? 2 : 0) + (advance ? 1 : 0))
  end

  def search_full(pattern, advance, answer)
    Primitive.zr_scan_run_m(@scan, pattern, (answer ? 2 : 0) + (advance ? 1 : 0))
  end

  def getch = Primitive.zr_scan_step_m(@scan, 0)

  # The raw byte at the pointer, which is part of a character when the
  # string has a multibyte one.
  def get_byte = Primitive.zr_scan_step_m(@scan, 1)

  # The same byte as an Integer.
  def scan_byte = Primitive.zr_scan_step_m(@scan, 2)

  def peek(len) = Primitive.zr_scan_peek_m(@scan, len)
  def peek_byte = Primitive.zr_scan_peek_byte_m(@scan)

  def unscan
    return self if Primitive.zr_scan_unscan_m(@scan)

    raise Error, "unscan failed: previous match record not exist"
  end

  def eos? = Primitive.zr_scan_eos_m(@scan)
  def rest? = !Primitive.zr_scan_eos_m(@scan)
  def rest = Primitive.zr_scan_rest_m(@scan)
  def rest_size = Primitive.zr_scan_rest_size_m(@scan)

  def size = Primitive.zr_scan_size_m(@scan)
  def matched? = !Primitive.zr_scan_size_m(@scan).nil?
  def matched = Primitive.zr_scan_matched_m(@scan)
  def matched_size = Primitive.zr_scan_matched_size_m(@scan)
  def pre_match = Primitive.zr_scan_pre_m(@scan)
  def post_match = Primitive.zr_scan_post_m(@scan)
  def captures = Primitive.zr_scan_captures_m(@scan)

  # A group by number or by name. The match of a string, a character or a
  # byte has only the group 0, the whole match.
  def [](index) = Primitive.zr_scan_aref_m(@scan, index)

  def values_at(*indexes)
    return nil unless Primitive.zr_scan_size_m(@scan)

    indexes.map { |index| Primitive.zr_scan_aref_m(@scan, index) }
  end

  # strscan_integer_at: the group, read as rb_int_parse_cstr reads it (as
  # to_i does, but nil with no digit), or nil where the group is empty,
  # did not take part, or lies past the end of a string that shrank.
  def integer_at(specifier, base = 10)
    Primitive.zr_scan_text_m(@scan)
    base = Primitive.zr_int_operand_m(base)
    text = Primitive.zr_scan_aref_m(@scan, specifier)
    text && !text.empty? ? text.send(:parsed_integer, base) : nil
  end

  # The names of the last Regexp that a scan tried, matched or not. Of
  # several groups with one name, the last one that took part counts.
  def named_captures
    captures = {}
    regexp = Primitive.zr_scan_regexp_m(@scan)
    regexp&.named_captures&.each do |name, numbers|
      captures[name.b] = numbers.reduce(nil) { |found, number| Primitive.zr_scan_aref_m(@scan, number) || found }
    end
    captures
  end

  # `#<StringScanner 5/11 "test " @ "strin...">`: the position, the five
  # bytes on each side of the pointer, and the rest of the text. A
  # scanner that has taken nothing shows no text, and one at the end
  # says only that.
  def inspect
    name = Primitive.zr_real_class(self)
    text = if nil.equal?(@scan) then "#<#{name} (uninitialized)>"
           elsif Primitive.zr_scan_eos_m(@scan) then "#<#{name} fin>"
           else
             at = Primitive.zr_scan_pos_m(@scan)
             before = "#{Primitive.zr_scan_shown_m(@scan, false).dump} " unless at == 0
             "#<#{name} #{at}/#{Primitive.zr_str_bytesize(Primitive.zr_scan_text_m(@scan))} #{before}@ #{Primitive.zr_scan_shown_m(@scan, true).dump}>"
           end
    # rb_sprintf's text, which has an encoding only from the name.
    Primitive.zr_str_ascii_only_m(text) ? text.force_encoding(Encoding::BINARY) : text
  end

  def fixed_anchor? = Primitive.zr_scan_fixed_m(@scan)

  private

  # `[+-]?\d+` and `[+-]?(0x)?[0-9a-fA-F]+`, which strscan.rb's
  # `scan_integer` calls.
  def scan_base10_integer = Primitive.zr_scan_integer_m(@scan, 10)
  def scan_base16_integer = Primitive.zr_scan_integer_m(@scan, 16)

  # A copy scans the same string from the same place.
  def initialize_copy(other)
    raise TypeError, "wrong argument type #{Primitive.zr_real_class(other)} (expected StringScanner)" unless StringScanner === other

    @scan = Primitive.zr_scan_copy_m(Primitive.zr_hidden_get(other, :scan)) unless equal?(other)
    self
  end
end
