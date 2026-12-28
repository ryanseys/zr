# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

require_relative "encoding_tables"

module Prism
  module Ruby
    # encoding.c: the functions that the lexer calls on the encoding of a
    # source, for the 90 encodings that prism knows. Each takes the binary
    # source, a byte offset and the bytes left from there (C's `n`, which
    # can be 0 or less).
    module Encodings
      # The bits of ASCII_TABLE.
      ALPHABETIC = 1
      ALPHANUMERIC = 2
      UPPERCASE = 4

      # pm_unicode_codepoint_properties, for one property: whether `ranges`
      # (UNICODE_UPPERCASE or UNICODE_DIGIT) hold the code point in the
      # Unicode of the given Ruby version. A binary search over them.
      def self.codepoint_in?(codepoint, ranges, version)
        low = 0
        high = ranges.size / 3
        while low < high
          middle = (low + high) / 2
          index = middle * 3
          if codepoint < ranges[index]
            high = middle
          elsif codepoint > ranges[index + 1]
            low = middle + 1
          else
            return ranges[index + 2] <= version
          end
        end
        false
      end

      # pm_encoding_unicode_digit_p
      def self.unicode_digit?(codepoint, version) = codepoint_in?(codepoint, UNICODE_DIGIT, version)

      # pm_encoding_ascii_alpha_p, pm_encoding_ascii_alnum_p and
      # pm_encoding_ascii_upper_p
      def self.ascii_alpha?(byte) = ASCII_TABLE.getbyte(byte).anybits?(ALPHABETIC)
      def self.ascii_alnum?(byte) = ASCII_TABLE.getbyte(byte).anybits?(ALPHANUMERIC)
      def self.ascii_upper?(byte) = ASCII_TABLE.getbyte(byte).anybits?(UPPERCASE)

      # pm_encoding_concat: the encoding of two strings joined, where nil is
      # that of a string that is all ASCII; false when they do not go
      # together.
      def self.concat(left, right)
        return left if right.nil?

        left.nil? || left.equal?(right) ? right : false
      end

      # A pm_encoding_t of the single-byte kind, and the base of the others.
      class Encoding
        attr_reader :name

        # `uppercase` is a bit for each byte from 0x80 that is an uppercase
        # letter, or nil.
        def initialize(name, uppercase = nil)
          @name = name.freeze
          @uppercase = uppercase
        end

        # pm_encoding_multibyte_p
        def multibyte? = false

        # pm_encoding_char_width: the bytes of the next character, or 0 when
        # they form none.
        def char_width(_source, _at, n) = n > 0 ? 1 : 0

        # pm_encoding_char_prefix_p: whether the bytes start a character that
        # needs more of them.
        def char_prefix?(_source, _at, _n) = false

        # pm_encoding_unicode_codepoint: a whole character's code point, or -1
        # in an encoding that is not Unicode's.
        def unicode_codepoint(_source, _at, _width) = -1

        # pm_encoding_isupper_char: whether the next character begins a
        # constant name in the given version of Ruby.
        def isupper_char(source, at, n, _version)
          return false if n <= 0

          byte = source.getbyte(at)
          return Encodings.ascii_upper?(byte) if byte < 0x80
          return false if @uppercase.nil?

          @uppercase.getbyte((byte - 0x80) >> 3)[byte & 7] == 1
        end

        def inspect = "#<#{self.class.name} #{@name}>"
      end

      # US-ASCII, where a byte from 0x80 is no character.
      class ASCII < Encoding
        def char_width(source, at, n) = n > 0 && source.getbyte(at) < 0x80 ? 1 : 0
      end

      # UTF-8 and its variants, over the pm_utf_8_dfa state machine.
      class UTF8 < Encoding
        def multibyte? = true

        # pm_encoding_utf_8_char_width
        def char_width(source, at, n)
          state = 0
          [n, 4].min.times do |index|
            state = UTF_8_DFA[256 + state * 16 + UTF_8_DFA[source.getbyte(at + index)]]
            return index + 1 if state == 0
          end
          0
        end

        # pm_encoding_utf_8_char_prefix_p
        def char_prefix?(source, at, n)
          return false if n <= 0 || n >= 4

          state = 0
          n.times do |index|
            state = UTF_8_DFA[256 + state * 16 + UTF_8_DFA[source.getbyte(at + index)]]
            return false if state <= 1
          end
          true
        end

        # pm_utf_8_codepoint, 0 when the bytes form no character.
        def unicode_codepoint(source, at, n)
          state = 0
          codepoint = 0
          [n, 4].min.times do |index|
            byte = source.getbyte(at + index)
            type = UTF_8_DFA[byte]
            codepoint = state != 0 ? (byte & 0x3F) | (codepoint << 6) : (0xFF >> type) & byte
            state = UTF_8_DFA[256 + state * 16 + type]
            return codepoint if state == 0
          end
          0
        end

        # pm_encoding_utf_8_isupper_char
        def isupper_char(source, at, n, version)
          return false if n == 0

          byte = source.getbyte(at)
          return Encodings.ascii_upper?(byte) if byte < 0x80

          Encodings.codepoint_in?(unicode_codepoint(source, at, n), UNICODE_UPPERCASE, version)
        end
      end

      # An encoding whose characters above ASCII have the forms in FORMS.
      class Multibyte < Encoding
        def initialize(name, forms)
          super(name)
          @forms = forms
          @uppercase_forms = forms.select(&:first).freeze
        end

        def multibyte? = true

        # PM_ENCODING_FORMS_CHAR_WIDTH
        def char_width(source, at, n)
          return 0 if n <= 0
          return 1 if source.getbyte(at) < 0x80

          @forms.each do |form|
            width = form.size / 2
            return width if width <= n && form?(form, source, at, width)
          end
          0
        end

        # PM_ENCODING_FORMS_CHAR_PREFIX
        def char_prefix?(source, at, n)
          return false if n <= 0 || source.getbyte(at) < 0x80

          @forms.any? { |form| form.size / 2 > n && form?(form, source, at, n) }
        end

        # PM_ENCODING_FORMS_ISUPPER_CHAR
        def isupper_char(source, at, n, _version)
          return false if n <= 0

          byte = source.getbyte(at)
          return Encodings.ascii_upper?(byte) if byte < 0x80

          @uppercase_forms.any? { |form| form.size / 2 <= n && form?(form, source, at, form.size / 2) }
        end

        private

        # Whether the first `count` bytes are in the form's ranges.
        def form?(form, source, at, count)
          count.times do |index|
            byte = source.getbyte(at + index)
            return false if byte < form[index * 2 + 1] || byte > form[index * 2 + 2]
          end
          true
        end
      end

      # CESU-8: UTF-8's forms, with surrogate pairs as two three-byte
      # sequences.
      class CESU8 < Multibyte
        # pm_cesu_8_codepoint
        def unicode_codepoint(source, at, width)
          b = ->(i) { source.getbyte(at + i) }
          case width
          when 1 then b.(0)
          when 2 then ((b.(0) & 0x1F) << 6) | (b.(1) & 0x3F)
          when 3 then ((b.(0) & 0xF) << 12) | ((b.(1) & 0x3F) << 6) | (b.(2) & 0x3F)
          else 0x10000 + (((b.(1) & 0xF) << 16) | ((b.(2) & 0x3F) << 10) | ((b.(4) & 0xF) << 6) | (b.(5) & 0x3F))
          end
        end

        def isupper_char(source, at, n, version)
          width = char_width(source, at, n)
          return false if width == 0
          return Encodings.ascii_upper?(source.getbyte(at)) if width == 1

          Encodings.codepoint_in?(unicode_codepoint(source, at, width), UNICODE_UPPERCASE, version)
        end
      end

      # pm_encodings, by pm_encoding_type_t name.
      ALL = ENCODINGS.to_h do |id, (name, kind, uppercase)|
        encoding =
          case kind
          when :UTF_8 then UTF8.new(name)
          when :CESU_8 then CESU8.new(name, FORMS.fetch(kind))
          when :ASCII then ASCII.new(name)
          when :SINGLE_BYTE then Encoding.new(name, uppercase && UPPERCASE_BITS.fetch(uppercase))
          else Multibyte.new(name, FORMS.fetch(kind))
          end
        [id, encoding.freeze]
      end.freeze

      UTF_8 = ALL.fetch(:UTF_8)
      US_ASCII = ALL.fetch(:US_ASCII)
      ASCII_8BIT = ALL.fetch(:ASCII_8BIT)
      EUC_JP = ALL.fetch(:EUC_JP)
      WINDOWS_31J = ALL.fetch(:WINDOWS_31J)

      # pm_encoding_kind_t, by name.
      KINDS = ENCODINGS.to_h { |_id, (name, kind, _uppercase)| [name, kind] }.freeze
      private_constant :KINDS

      def self.kind(encoding) = KINDS.fetch(encoding.name)

      LOOKUP = NAMES.to_h { |name, id| [name.downcase(:ascii), ALL.fetch(id)] }.freeze
      private_constant :LOOKUP

      # pm_encoding_find: the encoding that a magic comment or an option
      # gives, or nil. Case does not matter.
      def self.find(bytes)
        bytes = bytes.b.downcase(:ascii)
        return UTF_8 if bytes == "utf-8"

        bytes.bytesize >= 3 ? LOOKUP[bytes] : nil
      end
    end
  end
end
