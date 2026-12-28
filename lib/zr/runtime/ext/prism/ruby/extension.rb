# frozen_string_literal: true
# shareable_constant_value: literal

# Derived from prism's C (MIT); see THIRD_PARTY_NOTICES.md.

module Prism
  module Ruby
    # extension.c: the entry points of prism's C extension over the Ruby
    # parser. Each returns what the C returns, down to the encoding and
    # frozenness of each String, and raises what the C raises for a bad
    # argument.
    class << self
      # The size of pm_source_stream_read's line buffer.
      STREAM_LINE_SIZE = 4096
      # The bytes that parse_stream_fgets leaves free in the buffer: `gets`
      # may end past its limit to finish a multibyte character.
      STREAM_MAX_ENC_LEN = 6

      # Prism.dump
      def dump(source, **keywords) = dump_input(source, string_options(source, keywords))

      # Prism.dump_file
      def dump_file(filepath, **keywords) = dump_input(*file_options(filepath, keywords))

      # Prism.lex
      def lex(source, **keywords) = parse_lex_input(source, string_options(source, keywords), nil, false)

      # Prism.lex_file
      def lex_file(filepath, **keywords) = parse_lex_input(*file_options(filepath, keywords), false)

      # Prism.parse
      def parse(source, **keywords) = parse_input(source, string_options(source, keywords))

      # Prism.parse_file
      def parse_file(filepath, **keywords) = parse_input(*file_options(filepath, keywords))

      # Prism.profile: the parse alone.
      def profile(source, **keywords)
        profile_input(source, string_options(source, keywords))
        nil
      end

      # Prism.profile_file
      def profile_file(filepath, **keywords)
        profile_input(*file_options(filepath, keywords))
        nil
      end

      # Prism.parse_stream: pm_parse_stream over an object that responds to
      # gets and eof?. The reader stops at each line that may be the end
      # marker. Only the lexer knows if it is one, so the lines read so far
      # parse again until the parse finds its __END__.
      def parse_stream(stream, **keywords)
        options = Options.new(**keywords)
        buffer = String.new(encoding: ::Encoding::BINARY)
        eof = parse_stream_read(buffer, stream, options)
        parser = Parser.new(buffer, options)
        node = parse_tree(parser)

        while !eof && parser.data_loc.nil?
          eof = parse_stream_read(buffer, stream, options)
          parser = Parser.new(buffer, options)
          node = parse_tree(parser)
        end

        raise_error_check(parser, options, nil)
        parse_result(ParseResult, parser, node, options.freeze?)
      end

      # Prism.parse_comments
      def parse_comments(source, **keywords) = parse_input_comments(source, string_options(source, keywords))

      # Prism.parse_file_comments
      def parse_file_comments(filepath, **keywords) = parse_input_comments(*file_options(filepath, keywords))

      # Prism.parse_lex
      def parse_lex(source, **keywords) = parse_lex_input(source, string_options(source, keywords), nil, true)

      # Prism.parse_lex_file
      def parse_lex_file(filepath, **keywords) = parse_lex_input(*file_options(filepath, keywords), true)

      # Prism.parse_success?
      def parse_success?(source, **keywords) = parse_input_success?(source, string_options(source, keywords))

      # Prism.parse_failure?
      def parse_failure?(source, **keywords) = !parse_success?(source, **keywords)

      # Prism.parse_file_success?
      def parse_file_success?(filepath, **keywords) = parse_input_success?(*file_options(filepath, keywords))

      # Prism.parse_file_failure?
      def parse_file_failure?(filepath, **keywords) = !parse_file_success?(filepath, **keywords)

      # The tokens of a source as the lex callback sees them, with no parser
      # behind the lexer: `[type, start, length, lex_state]` each, the last
      # one EOF. Tokens whose kind the parser decides differ from Prism.lex's.
      def lex_tokens(source, **keywords)
        parser = Parser.new(source, Options.new(**keywords))
        tokens = []
        parser.lex_callback = ->(type, start, finish, state) { tokens << [type, start, finish - start, state] }
        parser.send(:scope_push, true)
        loop do
          parser.send(:lex)
          break if parser.instance_variable_get(:@current_type) == :EOF
        end
        tokens
      end

      private

      # string_options: the source's type is checked before the keywords are
      # read.
      def string_options(source, keywords)
        Options.check_type(source, String)
        Options.new(**keywords)
      end

      # file_options: the source, the options with the path as the
      # filepath, and the path's encoding. The path is anything rb_get_path
      # takes (a String, or an object with to_path or to_str), read up to a
      # NUL as a C string.
      def file_options(filepath, keywords)
        path = encode_ospath(File.path(filepath))
        options = Options.new(path, **keywords)
        [read_file(path.b[/\A[^\0]*/n]), options, path.encoding]
      end

      # rb_str_encode_ospath: on macOS and Windows a path in an encoding
      # other than binary and UTF-8 is converted to UTF-8 when it can be.
      def encode_ospath(path)
        return path unless RUBY_PLATFORM.match?(/darwin|mswin|mingw/)
        return path if path.encoding == ::Encoding::BINARY || path.encoding == ::Encoding::UTF_8

        path.encode(::Encoding::UTF_8)
      rescue EncodingError
        path
      end

      # pm_string_file_init, with the errno of a failure raised against the
      # path.
      def read_file(path)
        File.open(path, "rb") do |file|
          raise Errno::EISDIR if file.stat.directory?

          file.read
        end
      rescue SystemCallError => e
        raise SystemCallError.new(path, e.errno)
      end

      # dump_input
      def dump_input(source, options, path_encoding = nil)
        parser = Parser.new(source, options)
        node = parse_tree(parser)
        raise_error_check(parser, options, path_encoding)
        result = result_create(ParseResult, parser, node, parser.ruby_encoding, source_finish(parser, false), false)
        value = Dump.parse(result, encoding_name: parser.encoding.name, pool: parser.constant_pool, negative_zeros: parser.negative_zeros)
        freeze_if(options.freeze?, value)
      end

      # parse_input
      def parse_input(source, options, path_encoding = nil)
        parser = Parser.new(source, options)
        node = parse_tree(parser)
        raise_error_check(parser, options, path_encoding)
        parse_result(ParseResult, parser, node, options.freeze?)
      end

      # parse_input_comments
      def parse_input_comments(source, options, path_encoding = nil)
        parser = Parser.new(source, options)
        parse_tree(parser)
        raise_error_check(parser, options, path_encoding)
        source_finish(parser, options.freeze?).comments
      end

      # parse_input_success_p
      def parse_input_success?(source, options, path_encoding = nil)
        parser = Parser.new(source, options)
        parser.parse
        raise_error_check(parser, options, path_encoding)
        parser.errors.empty?
      end

      # profile_input
      def profile_input(source, options, path_encoding = nil)
        parser = Parser.new(source, options)
        parser.parse
        raise_error_check(parser, options, path_encoding)
      end

      # check_raise_error_option: with the raise_error option, the errors
      # of a parse raise as one exception of the class their level names,
      # whose message shows them in the source. A SyntaxError's path is the
      # filepath, in the encoding of the path given (else UTF-8).
      def raise_error_check(parser, options, path_encoding)
        return if parser.errors.empty? || options.raise_error.zero?

        message, level = ErrorsFormat.format(parser, options.raise_error)
        message.force_encoding(level == :load ? ::Encoding.find("locale") : parser.ruby_encoding)

        case level
        when :syntax
          error = SyntaxError.new(message)
          error.instance_variable_set(:@path, options.filepath.to_s.dup.force_encoding(path_encoding || ::Encoding::UTF_8))
          raise error
        when :argument then raise ArgumentError, message
        when :stack then raise SystemStackError, message
        when :encoding_compatibility then raise ::Encoding::CompatibilityError, message
        else
          error = LoadError.new(message)
          error.instance_variable_set(:@path, nil)
          raise error
        end
      end

      # pm_parse. The nodes hold the Source as they are made, so one is made
      # before the parse, and made again when a magic comment changes the
      # encoding, which it can do only before the first node. source_finish
      # gives it what the parse finds.
      def parse_tree(parser)
        parser.node_source = source_new(parser)
        parser.encoding_changed_callback = -> { parser.node_source = source_new(parser) }
        parser.parse
      end

      # pm_source_new, before the parse.
      def source_new(parser)
        Source.for(parser.source.b.force_encoding(parser.ruby_encoding), parser.start_line, [], [], [], [], 0)
      end

      # The rest of pm_source_new, then the comments. The line offsets are an
      # Array under `freeze: true`, else the packed 32-bit words that
      # Source#offsets unpacks when it is first read.
      def source_finish(parser, freeze)
        source = parser.node_source
        source.replace_offsets(freeze ? parser.newlines.freeze : parser.newlines.pack("L*"))
        source.replace_checksum(parser.checksum)
        if freeze
          source.source.freeze
          source.freeze
        end
        source_comments(parser, source, freeze)
        source
      end

      # parser_comments and parser_attachments: the Source's lists filled in.
      # The ranges keep, for each node that owns comments, the index where
      # they begin at its node id and the index where they end at the next.
      def source_comments(parser, source, freeze)
        comments = source.comments
        parser.comments.each do |type, start, finish|
          comments << freeze_if(freeze, (type == :inline ? InlineComment : EmbDocComment).new(location(source, start, finish - start, freeze)))
        end

        if (attached = parser.comment_attachments)
          source.comment_attachments.concat(attached.attachments.map { |index| comments[index] })
          ranges = source.comment_ranges
          attached.ranges.each_with_index do |(index, length), node_id|
            next if length.zero?

            ranges[node_id] = index
            ranges[node_id + 1] = index + length
          end
        end

        [comments, source.comment_attachments, source.comment_ranges].each(&:freeze) if freeze
      end

      # parse_lex_input: a LexResult of Tokens, each with the lex state
      # after it, or with `return_nodes` a ParseLexResult of the tree and
      # the Tokens. The Source is made before the parse over the source as
      # binary. The tokens take the parser's first encoding until a magic
      # comment changes it, and the tokens lexed before it are made again
      # in the new one.
      def parse_lex_input(source, options, path_encoding, return_nodes)
        parser = Parser.new(source, options)
        freeze = options.freeze?
        string = parser.source.b
        offsets = []
        ruby_source = Source.for(string, parser.start_line, offsets, [], [], [])
        tokens = []
        encoding = parser.ruby_encoding

        # parse_lex_encoding_changed_callback: the token keeps its location
        # as it was made, packed or not.
        parser.encoding_changed_callback = lambda do
          encoding = parser.ruby_encoding
          tokens.map! do |token|
            value = freeze_if(freeze, token.value.dup.force_encoding(encoding))
            freeze_if(freeze, Prism::Token.new(ruby_source, token.type, value, token.instance_variable_get(:@location),
                                                 token.instance_variable_get(:@state)))
          end
        end
        # parse_lex_token: pm_token_new
        parser.lex_callback = lambda do |type, start, finish, state|
          value = freeze_if(freeze, parser.source.byteslice(start, finish - start).force_encoding(encoding))
          location = freeze ? location(ruby_source, start, finish - start, true) : (start << 32) | (finish - start)
          tokens << freeze_if(freeze, Prism::Token.new(ruby_source, type, value, location, state))
        end
        parser.node_source = ruby_source
        node = parser.parse
        raise_error_check(parser, options, path_encoding)

        string.force_encoding(parser.ruby_encoding)
        ruby_source.replace_encoding(parser.ruby_encoding)
        offsets.concat(parser.newlines)
        ruby_source.replace_checksum(parser.checksum)
        [string, offsets, ruby_source, tokens].each(&:freeze) if freeze
        source_comments(parser, ruby_source, freeze)

        if return_nodes
          value = freeze_if(freeze, [AST.new(ruby_source, encoding, freeze).build(node), tokens])
          result_create(ParseLexResult, parser, value, encoding, ruby_source, freeze)
        else
          result_create(LexResult, parser, tokens, encoding, ruby_source, freeze)
        end
      end

      # A ParseResult of a parsed tree, as parse_input makes it.
      def parse_result(type, parser, node, freeze)
        encoding = parser.ruby_encoding
        source = source_finish(parser, freeze)
        result_create(type, parser, AST.new(source, encoding, freeze).build(node), encoding, source, freeze)
      end

      # rb_class_new_instance_freeze and its kin: the value, frozen under
      # `freeze: true`.
      def freeze_if(freeze, value) = freeze ? value.freeze : value

      # parse_result_create
      def result_create(type, parser, value, encoding, source, freeze)
        freeze_if(freeze, type.new(value, magic_comments(parser, source, freeze), data_loc(parser, source, freeze),
                                   diagnostics(parser.errors, ParseError, encoding, source, freeze),
                                   diagnostics(parser.warnings, ParseWarning, encoding, source, freeze), parser.continuable?, source))
      end

      # parser_location
      def location(source, start, length, freeze) = freeze_if(freeze, Location.new(source, start, length))

      # parser_magic_comments
      def magic_comments(parser, source, freeze)
        magic_comments = parser.magic_comments.map do |key_start, key_length, value_start, value_length|
          freeze_if(freeze, MagicComment.new(location(source, key_start, key_length, freeze), location(source, value_start, value_length, freeze)))
        end
        freeze_if(freeze, magic_comments)
      end

      # parser_data_loc
      def data_loc(parser, source, freeze)
        start, finish = parser.data_loc
        start && location(source, start, finish - start, freeze)
      end

      # parser_errors and parser_warnings
      def diagnostics(list, type, encoding, source, freeze)
        diagnostics = list.map do |diagnostic|
          message = diagnostic.message.dup.force_encoding(encoding).freeze
          freeze_if(freeze, type.new(diagnostic.id, message, location(source, diagnostic.start, diagnostic.end - diagnostic.start, freeze), diagnostic.level))
        end
        freeze_if(freeze, diagnostics)
      end

      # pm_source_stream_read: lines appended to the buffer until the end of
      # the stream (true) or an __END__ line (false), which does not count
      # while the shebang of a script is still to be found. parse_stream_fgets
      # asks for `gets(4090)`, takes nil or anything that is no String as
      # the end, and keeps at most 4095 bytes. A line with no newline is
      # read on unless the stream is at its end; eof? counts as true for any
      # value but false, because C tests the VALUE itself.
      def parse_stream_read(buffer, stream, options)
        line_start = buffer.bytesize
        search_shebang = false

        while (chunk = String.try_convert(stream.gets(STREAM_LINE_SIZE - STREAM_MAX_ENC_LEN)))
          chunk = chunk.b.byteslice(0, STREAM_LINE_SIZE - 1)
          # An empty string is no line, and no end either: stop.
          break if chunk.empty?

          buffer << chunk
          newline = chunk.end_with?("\n")
          next if !newline && stream.eof? == false

          first_line = line_start == 0
          line = SourceLine.scan(buffer.byteslice(line_start..), first_line)
          line_start = buffer.bytesize

          if first_line
            search_shebang = options.shebang_search?(line.shebang)
          elsif line.shebang == :ruby
            search_shebang = false
          end

          return false if line.end_marker && !search_shebang
          break unless newline
        end
        true
      end
    end

    class AST
      using Reify

      def initialize(source, encoding, freeze)
        @source = source
        @encoding = encoding
        @freeze = freeze
        @constants = {}.compare_by_identity
      end

      def freeze? = @freeze

      # pm_ast_new: each node of the tree, parents first.
      def build(root)
        stack = [root]
        while (node = stack.pop)
          node.reify(self)
          stack.concat(node.compact_child_nodes)
        end
        root
      end

      # pm_string_new
      def string(string)
        return string if string.frozen? && string.encoding == @encoding

        string = string.dup if string.frozen?
        string.force_encoding(@encoding).freeze
      end

      # The constant pool's Symbols: a name not valid in the encoding reads
      # `:?`, as rb_str_intern refuses it.
      def constant(symbol)
        return if symbol.nil?

        @constants[symbol] ||= begin
          name = symbol.name.b.force_encoding(@encoding)
          name.valid_encoding? ? name.to_sym : :"?"
        end
      end

      def constants(symbols) = symbols.map! { |symbol| constant(symbol) }

      # pm_location_new under `freeze: true`
      def location(packed) = Location.new(@source, packed >> 32, packed & 0xFFFF_FFFF).freeze
    end
  end
end
