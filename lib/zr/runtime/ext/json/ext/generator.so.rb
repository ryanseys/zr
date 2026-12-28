# frozen_string_literal: true

# Derived from the C half of the json gem (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.

Object.send(:native_module, :JSON)

# json's generator.c, in ruby. The gem's own ruby (json/common and
# json/ext/generator/state, vendored in vendor/ruby) uses it
# as it uses the C extension: JSON::Ext::Generator::State with
# the fields that generator.c keeps in its struct, its accessors, and
# the walk that writes a document.
#
# The port serves json 2.20 to 3.2 too. The generator.c of 2.x has 3.0's
# interface and escape_slash besides: there a hash with a String and a
# Symbol for one key warns, unless an option allows or refuses it, and
# an unknown option is ignored. Before 3.1 a binary String that is UTF-8
# is written with a warning; before 3.2 script_safe escapes `/` and the
# two line separators; before 3.3 max_nesting may be negative, and indent
# is written with no newline before it.
require "json/common"

module JSON
  module Ext
    module Generator
      # rb_convert_type: `val`, or the value of its `method`, as a `klass`.
      def self.convert_type(val, klass, method)
        Primitive.attr! :hidden
        return val if val.is_a?(klass)

        implicit = %i[to_int to_ary to_str to_sym to_hash to_proc to_io].include?(method)
        unless val.respond_to?(method, true)
          raise TypeError, "#{implicit ? 'no implicit conversion of' : "can't convert"} #{conversion_name(val)} into #{klass}"
        end

        converted = val.__send__(method)
        return converted if converted.is_a?(klass)

        raise TypeError, cant_convert_gives(val, klass, method, converted)
      end
      private_class_method :convert_type

      # json_num2size
      def self.num2size(num, name)
        Primitive.attr! :hidden
        value = Primitive.zr_index_operand_m(num)
        unless value.between?(-0x8000_0000, 0x7fff_ffff)
          raise RangeError, "integer #{value} too #{value.negative? ? 'small' : 'big'} to convert to 'int'"
        end
        raise ArgumentError, "#{name} must be >= 0 (got #{value})" if value.negative?

        value
      end
      private_class_method :num2size

      class State
        # generator.c's JSON_Generator_State. A State keeps it out of the
        # program's sight, as the C struct is, so `to_h` lists only the
        # instance variables a program set.
        Fields = Struct.new(:indent, :space, :space_before, :object_nl, :array_nl, :as_json, :max_nesting, :depth,
                            :buffer_initial_length, :allow_duplicate_key, :allow_nan, :ascii_only,
                            :script_safe, :strict, :sort_keys, :rfc8785)
        # The C string escapes, and the bytes each class of escape reads.
        ESCAPES = { '"' => '\\"', "\\" => "\\\\", "/" => "\\/", "\b" => "\\b", "\f" => "\\f", "\n" => "\\n", "\r" => "\\r",
                    "\t" => "\\t" }.freeze
        # The version of the gem's own ruby, as 303 for 3.3.
        SINCE = JSON::VERSION.split(".").then { |major, minor| (major.to_i * 100) + minor.to_i }
        JSON2 = SINCE < 300
        BASIC = /["\\\x00-\x1f]/
        ASCII_ONLY = /["\\\x00-\x1f]|[^\x00-\x7f]/
        if SINCE < 302
          SCRIPT_SAFE = %r{["\\/\x00-\x1f\u2028\u2029]}
          ASCII_ONLY_SCRIPT_SAFE = %r{["\\/\x00-\x1f]|[^\x00-\x7f]}
        else
          # unsafe_html_tag_p: a `<` that opens a comment or a script tag. It
          # sets a bit of each byte to compare, which also takes 0x0f for `/`.
          SCRIPT_SAFE = %r{["\\\x00-\x1f]|<(?=!--|[/\x0f]?[sS][cC][rR][iI][pP][tT])}
          ASCII_ONLY_SCRIPT_SAFE = Regexp.union(SCRIPT_SAFE, /[^\x00-\x7f]/)
        end
        FBUFFER_INITIAL_LENGTH_DEFAULT = 1024
        private_constant :Fields, :ESCAPES, :BASIC, :SCRIPT_SAFE, :ASCII_ONLY, :ASCII_ONLY_SCRIPT_SAFE,
                         :FBUFFER_INITIAL_LENGTH_DEFAULT, :JSON2, :SINCE

        class << self
          # cState_from_state_s
          def from_state(opts)
            return opts if opts.is_a?(self)
            return new(opts) if opts.is_a?(Hash)

            State.new
          end

          def default_sort_keys_proc=(proc)
            raise TypeError, "sort_key_proc must be a Proc" unless proc.is_a?(Proc)
            raise ArgumentError, "sort_key_proc can only be set once" if @default_sort_keys_proc

            @default_sort_keys_proc = proc
          end

          if SINCE >= 301
            def rfc8785_number_formatter_proc=(proc)
              raise TypeError, "rfc8785_number_formatter_proc must be a Proc" unless proc.is_a?(Proc)
              raise ArgumentError, "rfc8785_number_formatter_proc can only be set once" if @rfc8785_number_formatter_proc

              @rfc8785_number_formatter_proc = proc
            end

            def rfc8785_sort_keys_proc=(proc)
              raise TypeError, "rfc8785_sort_keys_proc must be a Proc" unless proc.is_a?(Proc)
              raise ArgumentError, "rfc8785_sort_keys_proc can only be set once" if @rfc8785_sort_keys_proc

              @rfc8785_sort_keys_proc = proc
            end
          end

          def default_sort_keys_proc
            Primitive.attr! :hidden
            Primitive.zr_hidden_get(State, :default_sort_keys_proc)
          end

          def rfc8785_number(num)
            Primitive.attr! :hidden
            Primitive.zr_hidden_get(State, :rfc8785_number_formatter_proc).call(num)
          end

          def rfc8785_sort_keys(hash, strict, as_json)
            Primitive.attr! :hidden
            Primitive.zr_hidden_get(State, :rfc8785_sort_keys_proc).call(hash, strict, as_json)
          end

          # cState_m_generate: a document from `opts`, with no State made
          # for it.
          def generate(obj, opts, io)
            Writer.new(State.send(:configured, opts), io, fallback: true).run(obj)
          end

          def _generate_no_fallback(obj, opts, io)
            Writer.new(State.send(:configured, opts), io, fallback: false).run(obj)
          end

          private

          def fresh_fields
            Primitive.attr! :hidden
            # allow_duplicate_key is nil in json 2.x until an option sets
            # it: JSON_DEPRECATED, which warns.
            Fields.new(false, false, false, false, false, false, 100, 0, FBUFFER_INITIAL_LENGTH_DEFAULT, JSON2 ? nil : false,
                       false, false, false, false, false, false)
          end

          def configured(opts)
            Primitive.attr! :hidden
            fields = fresh_fields
            State.send(:configure_fields, fields, opts, nil)
            fields
          end

          # configure_state, for the State `owner` when one has the fields:
          # what converts an option may freeze it.
          def configure_fields(fields, config, owner)
            Primitive.attr! :hidden
            return unless config
            raise TypeError, "wrong argument type #{conversion_name(config)} (expected Hash)" unless config.is_a?(Hash)

            unknown = []
            Primitive.zr_hash_foreach(config) do |key, val|
              key = :script_safe if JSON2 && key == :escape_slash
              case key
              when :indent then fields.indent = string_config(val)
              when :space then fields.space = string_config(val)
              when :space_before then fields.space_before = string_config(val)
              when :object_nl then fields.object_nl = string_config(val)
              when :array_nl then fields.array_nl = string_config(val)
              when :max_nesting
                max = max_nesting_config(val)
                Primitive.zr_frozen_error(owner) if owner&.frozen?
                fields.max_nesting = max
              when :allow_nan then fields.allow_nan = val ? true : false
              when :ascii_only then fields.ascii_only = val ? true : false
              when :depth
                depth = depth_config(val)
                Primitive.zr_frozen_error(owner) if owner&.frozen?
                fields.depth = depth
              when :buffer_initial_length then initial_length(fields, val)
              when :script_safe then fields.script_safe = val ? true : false
              when :strict then fields.strict = val ? true : false
              when :allow_duplicate_key then fields.allow_duplicate_key = val ? true : false
              when :as_json
                proc = val ? as_json_config(val) : false
                Primitive.zr_frozen_error(owner) if owner&.frozen?
                fields.as_json = proc
              when :sort_keys then fields.sort_keys = sort_keys_config(val)
              else
                if key == :rfc8785 && SINCE >= 301
                  fields.rfc8785 = val ? true : false
                else
                  unknown << key
                end
              end
            end
            unless unknown.empty? || JSON2
              raise ArgumentError, "unknown keyword: #{unknown[0]}" if unknown.size == 1

              raise ArgumentError, "unknown keywords: #{unknown.join(', ')}"
            end
            validate_rfc8785(fields)
          end

          def validate_rfc8785(fields)
            Primitive.attr! :hidden
            return unless fields.rfc8785

            option = %i[indent space space_before object_nl array_nl ascii_only script_safe allow_nan].find { |name| fields[name] }
            raise ArgumentError, "#{option} cannot be used with rfc8785" if option
          end

          def string_config(config)
            Primitive.attr! :hidden
            return false unless config
            raise TypeError, "wrong argument type #{conversion_name(config)} (expected String)" unless config.is_a?(String)

            config.empty? ? false : String.new(config).freeze
          end

          def as_json_config(value)
            Primitive.attr! :hidden
            return JSON::Ext::Generator.send(:convert_type, value, Proc, :to_proc) if SINCE < 301
            return value if value.is_a?(Proc)

            proc = value.__send__(:to_proc) if value.respond_to?(:to_proc, true)
            raise TypeError, "as_json must be a Proc" unless proc.is_a?(Proc)

            proc
          end

          def max_nesting_config(num)
            Primitive.attr! :hidden
            return 0 unless num

            SINCE < 303 ? Primitive.zr_index_operand_m(num) : Generator.send(:num2size, num, "max_nesting")
          end

          def depth_config(num)
            Primitive.attr! :hidden
            return 0 unless num
            return Generator.send(:num2size, num, "depth") if SINCE >= 303

            depth = Primitive.zr_index_operand_m(num)
            raise ArgumentError, "depth must be >= 0 (got #{depth})" if depth.negative?
            raise ArgumentError, "depth is too large (got #{depth})" if depth > 0x7fff_ffff

            depth
          end

          def initial_length(fields, length)
            Primitive.attr! :hidden
            raise TypeError, "wrong argument type #{conversion_name(length)} (expected Integer)" unless Primitive.zr_fixnum_p_m(length)

            fields.buffer_initial_length = length if length.positive?
          end

          def sort_keys_config(value)
            Primitive.attr! :hidden
            return value if value.is_a?(Proc)
            return State.default_sort_keys_proc if value == true
            raise TypeError, "The `sort_keys` argument must be a boolean or a Proc" if value

            false
          end
        end

        def initialize(*)
          warn "The json gem extension was loaded with the stdlib ruby code. You should upgrade rubygems with `gem update --system`"
          self
        end
        alias initialize initialize

        def initialize_copy(orig)
          Primitive.zr_frozen_error(self) if frozen?
          return self if equal?(orig)

          Primitive.zr_state_set(self, :__fields__, orig.send(:fields).dup)
          self
        end

        def indent = fields.indent || "".freeze
        def space = fields.space || "".freeze
        def space_before = fields.space_before || "".freeze
        def object_nl = fields.object_nl || "".freeze
        def array_nl = fields.array_nl || "".freeze

        def indent=(indent)
          fields!.indent = State.send(:string_config, indent)
          nil
        end

        def space=(space)
          fields!.space = State.send(:string_config, space)
          nil
        end

        def space_before=(space_before)
          fields!.space_before = State.send(:string_config, space_before)
          nil
        end

        def object_nl=(object_nl)
          fields!.object_nl = State.send(:string_config, object_nl)
          nil
        end

        def array_nl=(array_nl)
          fields!.array_nl = State.send(:string_config, array_nl)
          nil
        end

        def as_json = fields.as_json

        def as_json=(as_json)
          fields!
          proc = State.send(:as_json_config, as_json)
          fields!.as_json = proc
          nil
        end

        def max_nesting = fields.max_nesting

        def max_nesting=(depth)
          fields!
          depth = State.send(:max_nesting_config, depth)
          fields!.max_nesting = depth
          nil
        end

        def script_safe = fields.script_safe
        alias script_safe? script_safe

        def script_safe=(enable)
          fields!.script_safe = enable ? true : false
          nil
        end

        if JSON2
          alias escape_slash script_safe
          alias escape_slash? script_safe
          alias escape_slash= script_safe=
        end

        def strict = fields.strict
        alias strict? strict

        def strict=(enable)
          fields!.strict = enable ? true : false
          nil
        end

        def check_circular? = fields.max_nesting != 0

        def allow_nan? = fields.allow_nan

        def allow_nan=(enable)
          fields!.allow_nan = enable ? true : false
          nil
        end

        def ascii_only? = fields.ascii_only

        def ascii_only=(enable)
          fields!.ascii_only = enable ? true : false
          nil
        end

        def depth = fields.depth

        def depth=(depth)
          fields!
          depth = State.send(:depth_config, depth)
          fields!.depth = depth
          nil
        end

        def buffer_initial_length = fields.buffer_initial_length

        def buffer_initial_length=(length)
          State.send(:initial_length, fields!, length)
          nil
        end

        def generate(*args)
          raise ArgumentError, wrong_arity(args.size, 1..2) unless args.size.between?(1, 2)

          Writer.new(fields, args[1], fallback: true).run(args[0])
        end

        def _generate_no_fallback(*args)
          raise ArgumentError, wrong_arity(args.size, 1..2) unless args.size.between?(1, 2)

          Writer.new(fields, args[1], fallback: false).run(args[0])
        end

        def sort_keys = fields.sort_keys

        def sort_keys=(value)
          fields!.sort_keys = State.send(:sort_keys_config, value)
        end

        if SINCE >= 301
          def rfc8785? = fields.rfc8785

          def rfc8785=(value)
            fields!.rfc8785 = value ? true : false
          end
        end

        private

        def _configure(opts)
          State.send(:configure_fields, fields!, opts, self)
          self
        end

        def allow_duplicate_key? = fields.allow_duplicate_key

        # The fields, made as cState_s_allocate makes them the first time
        # a State is read.
        def fields
          Primitive.attr! :hidden
          Primitive.zr_hidden_get(self, :__fields__) || Primitive.zr_state_set(self, :__fields__, State.send(:fresh_fields))
        end

        def fields!
          Primitive.attr! :hidden
          Primitive.zr_frozen_error(self) if frozen?
          fields
        end

        # generate_json_data and the generate_json_* walk over one buffer.
        class Writer
          def initialize(fields, io, fallback:)
            @fields = fields
            @io = io
            @fallback = fallback
            @depth = fields.depth
            @vstate = nil
            @out = +""
          end

          # generate_json_try: the document, or the IO it went to.
          def run(obj)
            State.send(:validate_rfc8785, @fields)
            value(obj, @fallback)
            return @out unless @io

            @io.write(@out)
            @io.flush if SINCE < 303 || @io.respond_to?(:flush)
            @io
          end

          private

          # generate_json_general: a native value written as itself, and
          # anything else through its to_json, or as_json in strict mode.
          def value(obj, fallback)
            as_json_called = false
            # Whether `obj` is a String to write, whatever its class.
            text = false
            loop do
              unless text
                case obj
                when nil then return @out << "null"
                when false then return @out << "false"
                when true then return @out << "true"
                when Integer then return @fields.rfc8785 ? canonical(obj) : @out << obj.to_s
                when Symbol
                  obj = @fields.strict ? obj.name : own_json(obj)
                  return unless obj

                  text = true
                when Float then return float(obj)
                when Hash
                  return object(obj) unless fallback && !obj.instance_of?(Hash)
                when Array
                  return array(obj) unless fallback && !obj.instance_of?(Array)
                when String
                  text = !fallback || obj.instance_of?(String)
                when Fragment
                  return fragment(obj) if obj.instance_of?(Fragment)
                end
              end
              if text
                return raw_string(obj) if valid_string?(obj)
                raise_error(obj, "source sequence is illegal/malformed utf-8") if as_json_called

                obj = valid_encoding(obj, false, false)
                as_json_called = true
                text = false
              elsif @fields.strict
                raise_error(obj, "#{Class === obj ? obj.singleton_class : Primitive.zr_class_of(obj)} not allowed in JSON") unless @fields.as_json && !as_json_called

                obj = call_as_json(obj, false)
                as_json_called = true
              else
                obj = own_json(obj)
                return unless obj

                text = true
              end
            end
          end

          # JSON.on_mixed_keys_hash, which in json 2.x also says whether to
          # raise or to warn.
          def mixed_keys(obj)
            return JSON.send(:on_mixed_keys_hash, obj) unless JSON2

            JSON.send(:on_mixed_keys_hash, obj, @fields.allow_duplicate_key == false)
          end

          def fragment(obj)
            text = obj.json
            raise TypeError, "wrong argument type #{conversion_name(text)} (expected String)" unless text.is_a?(String)

            @out << text
          end

          # generate_call_to_json: writes what the object's to_json gives.
          # Returns the object's to_s, to write, when it has no to_json.
          def own_json(obj)
            return json_to_s(obj) unless obj.respond_to?(:to_json)

            text = call_to_json(obj)
            raise TypeError, "wrong argument type #{conversion_name(text)} (expected String)" unless text.is_a?(String)

            @out << text
            nil
          end

          def json_to_s(obj) = Primitive.zr_str_operand(obj.to_s)

          # generate_json_rfc8785_number
          def canonical(num)
            text = State.send(:rfc8785_number, num)
            raise TypeError, "wrong argument type #{conversion_name(text)} (expected String)" unless text.is_a?(String)

            @out << text
          end

          # json_call_to_json: the object's own to_json, given a State that
          # represents this walk at its depth.
          def call_to_json(obj)
            unless @vstate
              @vstate = State.allocate
              Primitive.zr_state_set(@vstate, :__fields__, @fields.dup)
            end
            @vstate.send(:fields).depth = @depth
            obj.to_json(@vstate)
          end

          def call_as_json(object, is_key) = @fields.as_json.call(object, is_key)

          def raise_error(invalid, message)
            raise GeneratorError.new(message.dup.force_encoding(Encoding::UTF_8), invalid)
          end

          # valid_json_string_p
          def valid_string?(str)
            return true if str.ascii_only?

            str.valid_encoding? && (str.encoding == Encoding::UTF_8 || str.encoding == Encoding::US_ASCII)
          end

          # ensure_valid_encoding and convert_invalid_encoding
          def valid_encoding(str, as_json_called, is_key)
            return str if valid_string?(str)

            if !as_json_called && @fields.strict && @fields.as_json
              coerced = call_as_json(str, false)
              unless coerced.equal?(str)
                if coerced.is_a?(String)
                  raise_error(str, "source sequence is illegal/malformed utf-8") unless valid_string?(coerced)
                elsif is_key
                  raise_error(coerced, "#{coerced.class} not allowed as object key in JSON")
                end
                return coerced
              end
            end
            if SINCE < 301 && str.encoding == Encoding::BINARY
              utf8 = str.dup.force_encoding(Encoding::UTF_8)
              return utf8 if utf8.ascii_only?

              if utf8.valid_encoding?
                warn "JSON.generate: UTF-8 string passed as BINARY, this will raise an encoding error in json 3.0"
                return utf8
              end
            end
            begin
              text = str.encode(Encoding::UTF_8)
            rescue StandardError => e
              raise_error(str, e.message)
            end
            return text if SINCE < 301
            raise TypeError, "wrong argument type #{conversion_name(text)} (expected String)" unless text.is_a?(String)

            raise_error(text, "source sequence is illegal/malformed utf-8") unless valid_string?(text)
            text
          end

          # raw_generate_json_string: the escapes that the state requests.
          def raw_string(str)
            raise_error(str, "source sequence is illegal/malformed utf-8") unless str.valid_encoding?

            text = str.encoding == Encoding::UTF_8 ? str : str.dup.force_encoding(Encoding::UTF_8)
            pattern = if @fields.ascii_only
                        @fields.script_safe ? ASCII_ONLY_SCRIPT_SAFE : ASCII_ONLY
                      else
                        @fields.script_safe ? SCRIPT_SAFE : BASIC
                      end
            @out << '"'
            if text.match?(pattern)
              @out << text.gsub(pattern) { |c| escaped(c) }
            else
              @out << text
            end
            @out << '"'
          end

          def escaped(char)
            ESCAPES.fetch(char) do
              code = char.ord
              if code < 0x10000
                format("\\u%04x", code)
              else
                code -= 0x10000
                format("\\u%04x\\u%04x", 0xD800 + (code >> 10), 0xDC00 + (code & 0x3FF))
              end
            end
          end

          def increase_depth
            max = @fields.max_nesting
            if max != 0 && @depth >= max
              deep = SINCE < 301 ? @depth : @depth + 1
              raise NestingError, "nesting of #{deep} is too deep. Did you try to serialize objects with circular references?"
            end
            @depth += 1
          end

          # What starts a line `depth` deep, where a newline `nl` does. Before
          # json 3.3 an entry is indented with no newline too.
          def indent(depth, newline)
            @out << (@fields.indent * depth) if @fields.indent && (newline || SINCE < 303)
          end

          def object(obj)
            if @fields.rfc8785
              obj = State.send(:rfc8785_sort_keys, obj, @fields.strict, @fields.as_json || nil)
              raise TypeError, "wrong argument type #{conversion_name(obj)} (expected Hash)" unless obj.is_a?(Hash)
            elsif @fields.sort_keys
              obj = @fields.sort_keys.call(obj)
              raise TypeError, "wrong argument type #{conversion_name(obj)} (expected Hash)" unless obj.is_a?(Hash)
            end
            depth = increase_depth
            if obj.empty?
              @out << "{}"
              @depth -= 1
              return
            end

            @out << "{"
            first = true
            first_type = nil
            mixed = false
            Primitive.zr_hash_foreach(obj) do |key, val|
              type = key_type(key)
              if first
                first = false
                first_type = type
              else
                @out << ","
              end
              @out << @fields.object_nl if @fields.object_nl
              indent(depth, @fields.object_nl)
              mixed = key(key, type, obj, first_type, mixed)
              @out << @fields.space_before if @fields.space_before
              @out << ":"
              @out << @fields.space if @fields.space
              value(val, true)
            end
            depth = (@depth -= 1)
            if @fields.object_nl
              @out << @fields.object_nl
              indent(depth, true)
            end
            @out << "}"
          end

          def key_type(key)
            case key
            when String then :string
            when Symbol then :symbol
            else :other
            end
          end

          # The key's text. `first_type` is what the first key of `hash` is, and
          # `mixed` whether JSON has seen the hash for its mixed keys; returns
          # whether it has now.
          def key(key, type, hash, first_type, mixed)
            as_json_called = false
            loop do
              if type == :other && @fields.strict
                raise_error(key, "#{key.class} not allowed as object key in JSON") unless @fields.as_json && !as_json_called

                key = call_as_json(key, true)
                type = key_type(key)
                as_json_called = true
                next
              end
              if !mixed && (type == :other ? SINCE >= 302 : first_type != type)
                mixed = true
                mixed_keys(hash) unless @fields.allow_duplicate_key
              end
              text = case type
                     when :string then key.instance_of?(String) ? key : string_of(key)
                     when :symbol then key.name
                     else Generator.send(:convert_type, key, String, :to_s)
                     end
              text = valid_encoding(text, as_json_called, true)
              text.instance_of?(String) ? raw_string(text) : value(text, true)
              return mixed
            end
          end

          # convert_string_subclass
          def string_of(key)
            text = key.to_s
            return text if text.is_a?(String)

            raise TypeError, "can't convert #{key.class} to String (#{key.class}#to_s gives #{text.class})"
          end

          def array(obj)
            depth = increase_depth
            if obj.empty?
              @out << "[]"
              @depth -= 1
              return
            end

            @out << "["
            @out << @fields.array_nl if @fields.array_nl
            i = 0
            while i < obj.size
              if i > 0
                @out << ","
                @out << @fields.array_nl if @fields.array_nl
              end
              indent(depth, @fields.array_nl)
              value(Primitive.zr_ary_at_m(obj, i), true)
              i += 1
            end
            @depth = (depth -= 1)
            if @fields.array_nl
              @out << @fields.array_nl
              indent(depth, true)
            end
            @out << "]"
          end

          def float(obj)
            if obj.infinite? || obj.nan?
              unless @fields.allow_nan
                if @fields.strict && @fields.as_json
                  cast = call_as_json(obj, false)
                  unless cast.equal?(obj)
                    increase_depth
                    value(cast, true)
                    @depth -= 1
                    return
                  end
                end
                raise_error(obj, "#{json_to_s(obj)} not allowed in JSON")
              end
              @out << json_to_s(obj)
              return
            end
            return canonical(obj) if @fields.rfc8785

            @out << Primitive.zr_fpconv_dtoa(obj)
          end
        end
        private_constant :Writer

      end
    end
  end
end

require "json/ext/generator/state"
