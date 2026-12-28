# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # Prism::StringQuery's native half (extension.c's string_query_*, over
    # prism.c's pm_string_query_*): whether a String is a local variable,
    # constant or method name in its own encoding.
    module StringQuery
      # The operator method names, by length.
      OPERATORS = %w[& ` ! ^ > < - % | + / * ~ != !~ [] == =~ >= >> <= << ** === <=> []=].freeze

      # pm_keyword_p
      KEYWORDS = %w[
        __ENCODING__ __FILE__ __LINE__ BEGIN END alias and begin break case class def defined? do else elsif end ensure
        false for if in module next nil not or redo rescue retry return self super then true undef unless until when
        while yield
      ].freeze

      module_function

      # pm_string_query_local
      def local?(string, **keywords) = slice_type(string, keywords) == :local

      # pm_string_query_constant
      def constant?(string, **keywords) = slice_type(string, keywords) == :constant

      # pm_string_query_method_name
      def method_name?(string, **keywords)
        case slice_type(string, keywords)
        when :local
          # A numbered parameter is not a method name.
          bytes = string.b
          bytes.bytesize != 2 || bytes.getbyte(0) != 0x5F || bytes.getbyte(1) == 0x30 || !bytes.getbyte(1).between?(0x30, 0x39)
        when :constant, :method_name then true
        else OPERATORS.include?(string.b)
        end
      end

      # pm_string_query_keyword
      def keyword?(string, **keywords)
        arguments(string, keywords)
        KEYWORDS.include?(string.b)
      end

      # string_query_arguments and string_query_version: the prism encoding
      # of the String, and the version to answer for.
      def arguments(string, keywords)
        Options.check_type(string, String)
        version = nil
        keywords.each do |key, value|
          raise ArgumentError, "unknown keyword: #{key.inspect}" unless key == :version

          version = value
        end
        unless version.nil?
          text = String.try_convert(version)
          raise TypeError, "no implicit conversion of #{{ true => "true", false => "false" }.fetch(version) { version.class.name }} into String" if text.nil?
        end

        encoding = Encodings.find(string.encoding.name)
        # The query reads the encoding before a version number.
        number = %w[current nearest].include?(text&.b) || encoding ? version_of(text) : nil
        raise ArgumentError, "Invalid or non ascii-compatible encoding".b if encoding.nil?

        [encoding, number]
      end

      def version_of(text) = text.nil? ? Options.nearest_version : Options.read_version(text)

      # pm_slice_type: :local or :constant for an identifier, by its first
      # character; :method_name for one ending in !, ? or =; else :none.
      def slice_type(string, keywords)
        encoding, version = arguments(string, keywords)

        source = string.b
        length = source.bytesize
        return :none if length == 0

        width = name_width(encoding, source, 0, length)
        return :none if width == 0 || source.getbyte(0).between?(0x30, 0x39)

        type = encoding.isupper_char(source, 0, length, version) ? :constant : :local
        cursor = width
        while cursor < length
          width = name_width(encoding, source, cursor, length)
          break if width == 0

          cursor += width
        end

        # A !, ? or = may end a method name.
        if [0x21, 0x3F, 0x3D].include?(source.getbyte(cursor))
          cursor += 1
          type = :method_name
        end
        cursor == length ? type : :none
      end

      # The width of a character that may continue a name: an ASCII letter
      # or digit, an underscore, or any character that is not ASCII.
      def name_width(encoding, source, at, length)
        case source.getbyte(at)
        when 0x80.. then encoding.char_width(source, at, length - at)
        when 0x30..0x39, 0x41..0x5A, 0x5F, 0x61..0x7A then 1
        else 0
        end
      end
    end
  end
end
