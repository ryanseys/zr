# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # pm_options_t, read from the keywords of a Prism call as the C
    # extension reads them (extension.c build_options_i), with its errors.
    # The messages of those errors are binary, as rb_raise makes them.
    class Options
      # pm_options_version_t
      VERSION_CRUBY_3_3 = 1
      VERSION_CRUBY_3_4 = 2
      VERSION_CRUBY_4_0 = 3
      VERSION_CRUBY_4_1 = 4
      VERSION_LATEST = VERSION_CRUBY_4_1

      # PM_OPTIONS_FROZEN_STRING_LITERAL_*
      FROZEN_STRING_LITERAL_DISABLED = -1
      FROZEN_STRING_LITERAL_UNSET = 0
      FROZEN_STRING_LITERAL_ENABLED = 1

      # PM_OPTIONS_COMMAND_LINE_*
      COMMAND_LINE = { "a" => 0x1, "e" => 0x2, "l" => 0x4, "n" => 0x8, "p" => 0x10, "x" => 0x20 }

      # The range of a C int.
      INT = -(2**31)..(2**31 - 1)

      # The range of a C long.
      LONG = -(2**63)..(2**63 - 1)

      # PM_OPTIONS_SCOPE_FORWARDING_*
      FORWARDING = { :* => 0x1, :** => 0x2, :& => 0x4, :"..." => 0x8 }

      # A scope an eval parses inside: local names as Strings, and what the
      # scope forwards.
      EvalScope = Struct.new(:locals, :forwarding)

      attr_reader :filepath, :line, :encoding, :frozen_string_literal, :command_line, :version, :scopes, :raise_error

      # extract_options. A path given on its own wins over the keyword.
      def initialize(filepath = nil, **keywords)
        @filepath = filepath.nil? ? nil : Options.check_type(filepath, String)
        @line = 1
        @encoding = nil
        @encoding_locked = false
        @frozen_string_literal = FROZEN_STRING_LITERAL_UNSET
        @command_line = 0
        @version = Options.nearest_version
        @main_script = false
        @partial_script = false
        @freeze = false
        @attach_comments = false
        @raise_error = 0
        @scopes = []
        keywords.each { |key, value| read(key, value) }
        # A conversion can change the String, so its bytes are taken last.
        @filepath = @filepath.dup.freeze unless @filepath.nil?
      end

      # rb_raise's error for a `text` that shows a value of the program: C
      # takes the value as a C string.
      def self.invalid(text, value)
        ArgumentError.new(value.to_s.include?("\0") ? "string contains null byte".b : "#{text}#{value}".b)
      end

      def encoding_locked? = @encoding_locked
      def main_script? = @main_script
      def partial_script? = @partial_script
      def freeze? = @freeze
      def attach_comments? = @attach_comments

      # pm_options_shebang_search_p: whether parsing starts at the first
      # shebang line that names ruby, given the `shebang` of the first line.
      def shebang_search?(shebang)
        return false if @command_line.anybits?(COMMAND_LINE["e"]) || shebang == :ruby

        @command_line.anybits?(COMMAND_LINE["x"]) || (shebang == :other && @main_script && @scopes.empty?)
      end

      # Check_Type: the value, or the TypeError of one not of the type.
      def self.check_type(value, type, expected = type.name)
        raise TypeError, "wrong argument type #{value.class} (expected #{expected})".b unless value.is_a?(type)

        value
      end

      # options_version_set_nearest: the version of the running ruby, or the
      # closest one that prism knows.
      def self.nearest_version
        version_number(RUBY_VERSION.byteslice(0, 3)) || (RUBY_VERSION < "3.3" ? VERSION_CRUBY_3_3 : VERSION_LATEST)
      end

      # pm_options_version_parse: the version that the text names, or nil.
      def self.version_number(text)
        case text
        when "3.3", /\A3\.3\.\d+\z/ then VERSION_CRUBY_3_3
        when "3.4", /\A3\.4\.\d+\z/ then VERSION_CRUBY_3_4
        when "3.5", "4.0", /\A(?:3\.5|4\.0)\.\d+\z/ then VERSION_CRUBY_4_0
        when "4.1", /\A4\.1\.\d+\z/ then VERSION_CRUBY_4_1
        when "latest" then VERSION_LATEST
        end
      end

      # The version a `version` keyword names, or the ArgumentError or
      # CurrentVersionError of one that prism does not know.
      def self.read_version(text)
        case text.b
        when "current" then version_number(RUBY_VERSION.byteslice(0, 3)) || raise(CurrentVersionError, RUBY_VERSION)
        when "nearest" then nearest_version
        else version_number(text.b) || raise(invalid("invalid version: ", text))
        end
      end

      private

      # build_options_i
      def read(key, value)
        case key
        when :filepath
          unless value.nil?
            string(value)
            @filepath ||= value
          end
        when :encoding
          if value == false
            @encoding_locked = true
          elsif !value.nil?
            encoding = value.is_a?(::Encoding) ? value : ::Encoding.find(value)
            raise ArgumentError, "unknown encoding name - #{value}".b if encoding.nil?
            raise ArgumentError, "invalid source encoding".b unless encoding.ascii_compatible?

            @encoding = encoding.name
          end
        when :line then @line = int(value) unless value.nil?
        when :frozen_string_literal
          @frozen_string_literal = value ? FROZEN_STRING_LITERAL_ENABLED : FROZEN_STRING_LITERAL_DISABLED unless value.nil?
        when :version then @version = Options.read_version(string(value)) unless value.nil?
        when :scopes then @scopes = read_scopes(value) unless value.nil?
        when :command_line then @command_line = read_command_line(string(value)) unless value.nil?
        when :main_script then @main_script = value ? true : false unless value.nil?
        when :partial_script then @partial_script = value ? true : false unless value.nil?
        when :freeze then @freeze = value ? true : false unless value.nil?
        when :attach_comments then @attach_comments = value ? true : false unless value.nil?
        when :raise_error then @raise_error = read_raise_error(value) unless value.nil?
        else raise Options.invalid("unknown keyword: ", key)
        end
      end

      # check_string
      def string(value) = Options.check_type(value, String)

      # NUM2INT: the value as a long (rb_num2long), then in an int's range.
      def int(value)
        long =
          if value.is_a?(Float)
            raise RangeError, "float #{format("%-.10g", value)} out of range of integer".b unless value.finite? && LONG.cover?(value.truncate)

            value.truncate
          else
            # Ruby's own conversion error, in UTF-8 as ruby makes it.
            name = { true => "true", false => "false" }.fetch(value) { value.class.name }
            integer = Integer.try_convert(value) || raise(TypeError, "no implicit conversion of #{name} into Integer")
            raise RangeError, "bignum too big to convert into 'long'".b unless LONG.cover?(integer)

            integer
          end
        raise RangeError, "integer #{long} too #{long.negative? ? "small" : "big"} to convert to 'int'".b unless INT.cover?(long)

        long
      end

      # pm_errors_format_type_t of the raise_error option. True picks color
      # on a terminal (style under NO_COLOR) and plain otherwise.
      def read_raise_error(value)
        if value == true
          return ErrorsFormat::PLAIN unless $stderr.respond_to?(:tty?) && $stderr.tty?

          no_color = ENV["NO_COLOR"]
          return no_color.nil? || no_color.empty? ? ErrorsFormat::COLOR : ErrorsFormat::STYLE
        end

        case Options.check_type(value, Symbol)
        when :plain then ErrorsFormat::PLAIN
        when :style then ErrorsFormat::STYLE
        when :color then ErrorsFormat::COLOR
        else raise Options.invalid("invalid raise_error value: ", value)
        end
      end

      def read_command_line(text)
        text.b.each_char.reduce(0) do |flags, char|
          flags | COMMAND_LINE.fetch(char) { raise ArgumentError, "invalid command line flag: '#{char}'".b }
        end
      end

      # build_options_scopes
      def read_scopes(value)
        Options.check_type(value, Array)

        value.map do |scope|
          locals, forwarding =
            case scope
            when Array then [scope, 0]
            when Prism::Scope then scope_parts(scope)
            else raise TypeError, "wrong argument type #{scope.class} (expected Array or Prism::Scope)".b
            end
          EvalScope.new(locals.map { |local| symbol(local).name }, forwarding)
        end
      end

      def scope_parts(scope)
        locals = scope.instance_variable_get(:@locals)
        Options.check_type(locals, Array)

        names = scope.instance_variable_get(:@forwarding)
        Options.check_type(names, Array)

        forwarding = names.reduce(0) do |flags, name|
          flags | FORWARDING.fetch(symbol(name)) { raise ArgumentError, "invalid forwarding value: #{name}".b }
        end
        [locals, forwarding]
      end

      def symbol(value) = Options.check_type(value, Symbol)
    end
  end
end
