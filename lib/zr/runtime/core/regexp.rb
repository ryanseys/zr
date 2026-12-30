# frozen_string_literal: true

# Regexp and MatchData over Regexp::Onig (lib/zr/runtime/core/regexp/onig, the
# compiler) and the kernel's matcher (lib/zr/runtime/kernel/onig_*.rb). A match
# is a cell that the kernel fills (lib/zr/runtime/kernel/match.rb). The last
# match is in the calling method's frame (`$~`), which the kernel reads and
# writes.
class Regexp
  # What a match past `Regexp.timeout` raises.
  class TimeoutError < RegexpError; end

  IGNORECASE = 1
  EXTENDED = 2
  MULTILINE = 4
  FIXEDENCODING = 16
  NOENCODING = 32


  # `Regexp.new` is `Class#new`, as it is in CRuby: `allocate` makes the
  # husk and this seats the pattern in it. A subclass whose own
  # initialize builds the source therefore keeps the source it handed to
  # `super`.
  def initialize(source, options = nil, timeout: nil)
    Primitive.zr_frozen_error(self) if frozen?
    raise TypeError, +"already initialized regexp" unless Primitive.zr_regexp_source(self).nil?

    copied = source.is_a?(Regexp)
    if copied
      Primitive.zr_warn_here_m("flags ignored") unless options.nil?
      options = source.options
      source = source.source
    end
    # reg_init_args: StringValue of anything else.
    source = Primitive.zr_str_operand(source) unless source.is_a?(String)

    Regexp.send(:seat, self, source, Regexp.send(:option_bits, options), warns: !copied)
    Primitive.zr_regexp_limit_set(self, Regexp.send(:nanoseconds, timeout))
    self
  end

  # The option bits an `options` argument names, as CRuby's
  # reg_extract_args reads it.
  def self.option_bits(options)
    Primitive.attr! :hidden
    case options
    when nil, false then 0
    when true then IGNORECASE
    when Integer then options & (IGNORECASE | EXTENDED | MULTILINE | FIXEDENCODING | NOENCODING)
    when String
      bits = 0
      options.each_char do |c|
        bits |= { "i" => IGNORECASE, "x" => EXTENDED, "m" => MULTILINE }.fetch(c) { raise ArgumentError, "unknown regexp option: #{options}" }
      end
      bits
    else
      # reg_extract_args: a String spelling, else any other value is a
      # flag for ignorecase (rb_bool_expected warns under $VERBOSE).
      if (text = String.try_convert(options))
        return option_bits(text)
      end

      Primitive.zr_warn_here_m("expected true or false as ignorecase: #{options.inspect}") if $VERBOSE
      IGNORECASE
    end
  end
  private_class_method :option_bits

  # Whether Onigmo's Print class holds the code point `code`.
  # String#inspect escapes a character above ASCII outside it.
  def self.print_code?(code)
    Primitive.attr! :hidden
    Onig::Unicode.in_code_range?(Onig::Unicode.ranges(Onig::Unicode.properties.fetch("print")), code)
  end
  private_class_method :print_code?

  # A literal's Regexp, for the kernel's literal table. A flag letter
  # that gives an encoding pins the pattern to it. The compiler printed
  # the pattern's warnings when the file started, as ruby's parser does.
  def self.literal(source, bits, pinned)
    Primitive.attr! :hidden
    compile_source(pinned_source(source, pinned), bits, warns: false)
  end
  private_class_method :literal

  # `/a#{b}c/u`: the same, built once each time the literal runs.
  def self.interpolated(fragments, bits, pinned)
    Primitive.attr! :hidden
    compile_source(pinned_source(joined(fragments, bits), pinned), bits).freeze
  end

  # rb_reg_preprocess_dregexp: the fragments of a dynamic pattern joined,
  # each read in its own encoding, and the whole in the one they fix.
  def self.joined(fragments, bits)
    Primitive.attr! :hidden
    fixed = nil
    out = nil
    fragments.each do |fragment|
      encoding = fragment.encoding
      if bits & NOENCODING != 0 && encoding != Encoding::BINARY
        raise RegexpError, +"/.../n has a non escaped non ASCII character in non ASCII-8BIT script" unless fragment.ascii_only?

        encoding = Encoding::BINARY
      end
      begin
        _, found = Pattern.preprocess(fragment, encoding, bits & EXTENDED != 0)
      rescue RegexpError => e
        raise ArgumentError, e.message
      end
      if found
        raise RegexpError, "encoding mismatch in dynamic regexp : #{fixed.name} and #{found.name}" if fixed && fixed != found

        fixed = found
      end
      out = out ? out << fragment : fragment.dup
    end
    raise ArgumentError, +"no arguments given" if out.nil?

    fixed ? out.force_encoding(fixed) : out
  end
  private_class_method :joined

  # reg_fragment_setenc: a flag letter's encoding is the source's.
  def self.pinned_source(source, pinned)
    Primitive.attr! :hidden
    pinned ? source.dup.force_encoding(Encoding.at(pinned).send(:load)) : source
  end
  private_class_method :pinned_source

  # `source` compiled with the option `bits`, set in the husk `re`. A
  # RegexpError gives the reason, then the pattern as written with its
  # flags. A pattern that `warns` prints the engine's warnings. A Regexp
  # (not an instance of a subclass) is frozen from then on, as
  # rb_reg_initialize freezes it.
  def self.seat(re, source, bits, warns: true)
    Primitive.attr! :hidden
    source = source.send(:plain)
    source = source.dup.freeze unless source.frozen?
    encoding, bits, program, names, warnings = compiled(source, bits)
    # reg_set_source: the source reads in the pattern's encoding.
    source = source.dup.force_encoding(encoding).freeze unless source.encoding == encoding
    Primitive.zr_regexp_seat(re, program, source, bits, name_rows(names, encoding))
    Primitive.zr_state_set(re, :encoding, encoding)
    freeze_plain(re)
    warn_of(warnings) if warns
    re
  rescue Onig::Failure => e
    # The parser's warnings before the error print first.
    warn_of(warning_rows(e.warnings)) if warns
    raise RegexpError, e.message
  end
  private_class_method :seat

  # OBJ_FREEZE of a Regexp whose class is Regexp itself. It sends no
  # `freeze`.
  def self.freeze_plain(re)
    Primitive.attr! :hidden
    Primitive.zr_literal_freeze(re) if Primitive.zr_real_class(re).equal?(Regexp)
  end
  private_class_method :freeze_plain

  # `source` compiled with the option `bits`, as [encoding, bits, program,
  # names, warnings]: the program that the kernel's matcher reads
  # (Onig::Program), the named groups as [name, [group numbers]], and the
  # warnings as [verbose, text]. On the host, CRuby runs this same
  # compiler (`zr_regexp_host_compile`); a binary compiles here.
  def self.compiled(source, bits)
    Primitive.attr! :hidden
    if (done = Primitive.zr_regexp_host_compile(source, bits))
      index, bits, program, names, warnings = done
      return [Encoding.at(index), bits, program.freeze, names, warnings]
    end

    # A program that builds the same pattern again and again (Regexp.new
    # in a loop) compiles it once. The result is frozen and shared, and
    # holds the warnings, which print again for each Regexp. The key names
    # the encoding: an Encoding as a key would take an object_id.
    key = [source, source.encoding.name, bits].freeze
    programs = Primitive.zr_hidden_get(self, :programs) || Primitive.zr_state_set(self, :programs, {})
    found = programs[key]
    return found if found

    encoding, bits, compiled, warnings = Pattern.compile(source, bits)
    names = compiled.name_table.to_a.map { |name, entry| [name, entry.back_refs] }
    programs.shift if programs.size >= PROGRAMS_KEPT
    programs[key] = [encoding, bits, Onig::Program.pack(compiled).freeze, names.freeze, warning_rows(warnings).freeze].freeze
  end
  private_class_method :compiled

  # How many compiled patterns `compiled` keeps; the oldest goes first.
  PROGRAMS_KEPT = 256
  private_constant :PROGRAMS_KEPT

  # A Regexp of this class over `source`: the husk and its pattern in
  # one step, which the literal table and the copies use.
  def self.compile_source(source, bits, warns: true)
    Primitive.attr! :hidden
    seat(allocate, source, bits, warns: warns)
  end
  private_class_method :compile_source

  # The named groups of a compile, [[name, [group numbers]], ...] in
  # definition order, the names in the pattern's encoding.
  def self.name_rows(names, encoding)
    Primitive.attr! :hidden
    names.map { |name, refs| [name.dup.force_encoding(encoding).freeze, refs.dup.freeze].freeze }.freeze
  end
  private_class_method :name_rows

  # The warnings of a compile as [verbose, text] pairs (`warn_of`).
  def self.warning_rows(warnings)
    Primitive.attr! :hidden
    warnings.rows.map { |row| [row.verbose, row.text] }
  end
  private_class_method :warning_rows

  # What the engine warned of as it compiled the pattern (re_warn), each
  # warning naming the engine's text as Onigmo writes it. One ruby
  # gives only when verbose waits for $VERBOSE.
  def self.warn_of(warnings)
    Primitive.attr! :hidden
    warnings.each do |verbose, text|
      next if verbose && !$VERBOSE

      Primitive.zr_warn_here_m(text)
    end
  end
  private_class_method :warn_of

  # rb_reg_init_copy: what `dup` and `clone` fill a husk with (the
  # other Regexp's pattern, which the copy shares), and a refusal for
  # a Regexp that already has one. reg_copy freezes a Regexp copy, so
  # even `clone(freeze: false)` gives a frozen one.
  def initialize_copy(other)
    return self if equal?(other)

    Primitive.zr_frozen_error(self) if frozen?
    raise TypeError, +"initialize_copy should take same class object" unless other.instance_of?(self.class)
    raise TypeError, +"already initialized regexp" unless Primitive.zr_regexp_source(self).nil?

    Primitive.zr_regexp_copy_from(self, other)
    Regexp.send(:freeze_plain, self)
    self
  end
  private :initialize_copy

  # rb_reg_prepare_re: the program that a match of `text` runs. The engine
  # reads the pattern in one encoding at a time. A subject that needs
  # another encoding than the pattern's compiles the pattern again under
  # it. The Regexp keeps each compile by encoding, or its refusal, which
  # each match that uses it raises again. The kernel calls this when the
  # last text was of another kind.
  def program_for(text)
    Primitive.attr! :hidden
    pattern
    index = Primitive.zr_str_encoding_index_m(text)
    ascii = Primitive.zr_str_ascii_only_m(text)
    raise ArgumentError, "invalid byte sequence in #{Encoding.at(index)}" unless ascii || Primitive.zr_str_valid_p(text)

    enc, warning = Pattern.prepared_encoding(encoding, options, Encoding.at(index), ascii)
    # A subject the pattern cannot read: the error in place of the
    # warning, raised from this hidden frame.
    raise warning if enc.nil?

    Primitive.zr_warn_here_m(warning) if warning
    program = program_in(enc)
    # A program that warns is not kept: ruby warns on every match with it.
    warning ? program : Primitive.zr_regexp_keep_m(self, text, program)
  end

  # The program of the pattern for `enc`: its own, or the pattern compiled
  # again. That compile prints its warnings once.
  def program_in(enc)
    Primitive.attr! :hidden
    own = encoding
    return Primitive.zr_regexp_program(self) if enc == own

    programs = programs_kept
    entry = programs[enc]
    if entry.nil?
      entry = begin
        compiled, warnings = Pattern.recompile(pattern, options, own, enc)
        [Onig::Program.pack(compiled).freeze].freeze
      rescue ArgumentError, RegexpError => e
        [nil, e.class, e.message].freeze
      end
      programs[enc] = entry
      Regexp.send(:warn_of, Regexp.send(:warning_rows, warnings)) if warnings
    end
    raise entry[1], entry[2] if entry[0].nil?

    entry[0]
  end

  # The programs of the pattern by encoding.
  def programs_kept
    Primitive.attr! :hidden
    programs = Primitive.zr_regexp_alt(self)
    Primitive.zr_regexp_alt_set(self, programs = {}) unless programs
    programs
  end
  private :program_for, :program_in, :programs_kept

  def self.compile(*args, **options) = new(*args, **options)

  # String#b as it is at boot, which the C never calls on a String.
  STRING_B = String.instance_method(:b)
  private_constant :STRING_B

  # The Onigmo encoder a String in `encoding` is read with, for String's
  # own methods: Onig itself stays Regexp's.
  def self.encoder(encoding)
    Primitive.attr! :hidden
    Onig::Enc.reader(encoding)
  end

  # What rb_reg_quote writes for each metacharacter it escapes.
  QUOTED = {
    0x5B => "\\[", 0x5D => "\\]", 0x7B => "\\{", 0x7D => "\\}", 0x28 => "\\(", 0x29 => "\\)", 0x7C => "\\|", 0x2D => "\\-",
    0x2A => "\\*", 0x2E => "\\.", 0x5C => "\\\\", 0x3F => "\\?", 0x2B => "\\+", 0x5E => "\\^", 0x24 => "\\$", 0x23 => "\\#",
    0x20 => "\\ ", 0x09 => "\\t", 0x0A => "\\n", 0x0D => "\\r", 0x0C => "\\f", 0x0B => "\\v",
  }.freeze
  private_constant :QUOTED

  # rb_reg_quote: a String whose regexp meaning is its own characters,
  # read one character at a time in its own encoding and written back in
  # it. Text of plain ASCII is returned in US-ASCII.
  def self.escape(text)
    text = text.is_a?(Symbol) ? text.to_s : Primitive.zr_str_operand(text)
    enc = text.encoding
    compat = enc.ascii_compatible?
    ascii_only = compat && Primitive.zr_str_ascii_only_m(text)
    bytes = STRING_B.bind_call(text)
    onig = Onig::Enc.reader(enc)
    out = nil
    at = 0
    while at < bytes.bytesize
      c, clen = onig.ascget(bytes, at, compat)
      if c.nil?
        len = onig.precise_mbclen(bytes, at)
        raise RegexpError, +"invalid multibyte character" if len <= 0

        out << bytes.byteslice(at, len) if out
        at += len
        next
      end
      quoted = QUOTED[c]
      out ||= bytes.byteslice(0, at) if quoted
      if out
        piece = quoted || c.chr
        out << (compat || enc.dummy? ? piece : piece.encode(enc).b)
      end
      at += clen
    end
    out ||= bytes
    out.force_encoding(ascii_only ? Encoding::US_ASCII : enc)
  end

  def self.quote(text) = escape(text)

  # rb_reg_s_union: the patterns joined by `|`, in the one encoding they
  # agree on: an ASCII-incompatible one, else a fixed one, else binary.
  # Each `|` is written in the encoding the source has so far.
  def self.union(*patterns)
    listed = patterns.size == 1 ? Array.try_convert(patterns[0]) : nil
    patterns = listed if listed
    return new(+"(?!)") if patterns.empty?

    if patterns.size == 1
      return Regexp.try_convert(patterns[0]) || new(escape(patterns[0]))
    end

    ascii_only = false
    fixed = nil
    incompatible = nil
    agree = lambda do |held, encoding|
      raise ArgumentError, "incompatible encodings: #{held.name} and #{encoding.name}" if held && held != encoding

      encoding
    end
    source = nil
    source_encoding = nil
    patterns.each_index do |i|
      pattern = patterns[i]
      if i.positive?
        source << (source_encoding.ascii_compatible? || source_encoding.dummy? ? "|" : "|".encode(source_encoding).b)
      end
      if (regexp = Regexp.try_convert(pattern))
        encoding = regexp.encoding
        if !encoding.ascii_compatible? then incompatible = agree.call(incompatible, encoding)
        elsif regexp.fixed_encoding? then fixed = agree.call(fixed, encoding)
        else ascii_only = true
        end
        text = regexp.send(:unterminated_s)
      else
        pattern = Primitive.zr_str_operand(pattern)
        encoding = pattern.encoding
        if !encoding.ascii_compatible? then incompatible = agree.call(incompatible, encoding)
        elsif Primitive.zr_str_ascii_only_m(pattern) then ascii_only = true
        else fixed = agree.call(fixed, encoding)
        end
        text = escape(pattern)
      end
      if incompatible
        raise ArgumentError, "ASCII incompatible encoding: #{incompatible.name}" if ascii_only
        raise ArgumentError, "incompatible encodings: #{incompatible.name} and #{fixed.name}" if fixed
      end
      if i.zero?
        source = text.b
        source_encoding = text.encoding
      else
        source << text.b
      end
    end
    new(source.force_encoding(incompatible || fixed || Encoding::BINARY))
  end

  # The last match, or one of its groups (match_backref_number).
  def self.last_match(index = (all = true; nil))
    all ? $~ : Primitive.zr_backref_aref_m(index)
  end

  # rb_reg_regcomp: the Regexp that a String stands for. ruby keeps the last
  # one, and gives it again for the same bytes in the encoding that the
  # Regexp has.
  def self.regcomp(text)
    Primitive.attr! :hidden
    return compile_source(text, 0) if Primitive.zr_ractor_task_p_m

    last = Primitive.zr_hidden_get(self, :last_compiled)
    return last if last && last.encoding == text.encoding && last.send(:pattern).b == text.b

    Primitive.zr_state_set(self, :last_compiled, compile_source(text, 0))
  end
  private_class_method :regcomp

  def self.try_convert(object)
    return object if object.is_a?(Regexp)
    return nil unless object.respond_to?(:to_regexp)

    converted = object.to_regexp
    raise TypeError, cant_convert_gives(object, "Regexp", :to_regexp, converted) unless converted.nil? || converted.is_a?(Regexp)

    converted
  end

  # rb_reg_source: a new String each call, which the caller may change.
  def source = pattern.dup

  def options
    pattern
    Primitive.zr_regexp_options(self)
  end

  # `Regexp.allocate` returns an object with no pattern in it. Ruby
  # reports that here, at the first read, not at the first match.
  def pattern
    Primitive.attr! :hidden
    text = Primitive.zr_regexp_source(self)
    raise TypeError, +"uninitialized Regexp" unless text

    text
  end
  private :pattern

  def casefold? = options & IGNORECASE != 0

  # reg_names_iter: each name in the pattern's encoding.
  def names = name_rows.map { |name, _| name.b.force_encoding(encoding) }

  # reg_named_captures_iter writes each name as bytes.
  def named_captures = name_rows.to_h { |name, groups| [name.b, [*groups]] }

  def timeout = Regexp.send(:seconds, Primitive.zr_regexp_limit(self))

  # `/n` or a binary source reads the pattern as bytes. A pattern that
  # contains a byte past ASCII, written out or escaped, is a binary
  # pattern. One that does not is plain ASCII that any string can match.
  # The encoding the pattern took when it was set; an allocated Regexp
  # has none and reads as binary.
  def encoding = Primitive.zr_hidden_get(self, :encoding) || Encoding::BINARY

  def fixed_encoding?
    return false unless Primitive.zr_regexp_source(self)

    options & FIXEDENCODING != 0
  end

  # rb_reg_equal: the same object, or the same pattern bytes under the
  # same options and encoding.
  def ==(other)
    return true if equal?(other)
    return false unless other.is_a?(Regexp)

    engine = IGNORECASE | EXTENDED | MULTILINE
    pattern.b == other.send(:pattern).b && options & engine == other.options & engine && fixed_encoding? == other.fixed_encoding? &&
      encoding == other.encoding
  end

  def bytewise?
    Primitive.attr! :hidden
    options & NOENCODING != 0 || pattern.encoding == Encoding::BINARY
  end
  private :bytewise?

  alias eql? ==

  # rb_reg_hash: the /n flag does not count.
  def hash = [source, options & ~NOENCODING].hash

  def to_s = Pattern.str_with_term(pattern, encoding, options, "/")

  # rb_reg_str_with_term with no terminator, as Regexp.union writes each
  # part: a `/` keeps no backslash.
  def unterminated_s
    Primitive.attr! :hidden
    Pattern.str_with_term(pattern, encoding, options, nil)
  end
  private :unterminated_s

  def inspect
    return Object.instance_method(:to_s).bind_call(self) unless Primitive.zr_regexp_source(self)

    Pattern.desc(pattern, encoding, options)
  end

  # The MatchData for `text` from character `pos`, or nil; `$~` is set
  # either way.
  def match(text, pos = 0)
    result = matched(text, pos)
    return result unless block_given? && result

    yield result
  end

  # reg_match_pos: `match` with no frame of its own. The position goes
  # through NUM2LONG first, as rb_reg_match_m reads it.
  def matched(text, pos = 0)
    Primitive.attr! :hidden
    pos = Primitive.zr_index_operand_m(pos)
    return Primitive.zr_backref_set(nil) if nil.equal?(text)

    text = subject(text)
    unless 0.equal?(pos)
      # rb_str_offset: a position past the end is the end.
      pos = Primitive.zr_str_place_m(text, pos, true)
      return Primitive.zr_backref_set(nil) if nil.equal?(pos)
    end
    search(text, pos, false)
  end
  private :matched

  # reg_operand: a Symbol's name, else what to_str gives.
  def subject(text)
    Primitive.attr! :hidden
    return text if text.is_a?(String)

    text.is_a?(Symbol) ? text.to_s : Primitive.zr_str_operand(text)
  end
  private :subject

  def match?(text, pos = 0)
    return Primitive.zr_regexp_match_p_m(self, text, 0) if String === text && 0.equal?(pos)

    matches?(text, pos)
  end

  # rb_reg_match_p, which String#match? calls in C: no frame of match?.
  # The position goes through NUM2LONG first, so a Bignum is a
  # RangeError even with no text.
  def matches?(text, pos)
    Primitive.attr! :hidden
    pos = Primitive.zr_index_operand_m(pos)
    return false if nil.equal?(text)

    text = subject(text)
    # rb_str_subpos: there is no position past the end.
    pos = Primitive.zr_str_place_m(text, pos, false) unless 0.equal?(pos)
    pos ? Primitive.zr_regexp_match_p_m(self, text, pos) : false
  end
  private :matches?

  # The character the search matched at (before a `\K`), or nil. Ruby
  # runs `=~` as an instruction (opt_regexpmatch2), with no frame.
  def =~(text)
    Primitive.attr! :frameless
    found = Primitive.zr_regexp_match_op_m(self, text)
    false.equal?(found) ? start_in(text) : found
  end

  # `=~` for a subject that is no String.
  def start_in(text)
    Primitive.attr! :hidden
    text.nil? ? Primitive.zr_backref_set(nil) : Primitive.zr_regexp_match_op_m(self, subject(text))
  end
  private :start_in

  # reg_operand: a Symbol's name, or what to_str gives.
  def ===(text)
    found = Primitive.zr_regexp_eqq_m(self, text)
    return found unless found.nil?

    text = text.is_a?(Symbol) ? text.to_s : String.try_convert(text)
    unless text
      Primitive.zr_backref_set(nil)
      return false
    end
    Primitive.zr_regexp_eqq_m(self, text)
  end

  # rb_reg_match2, `~ re`: the match against `$_`.
  def ~
    line = $_
    line.is_a?(String) ? Primitive.zr_regexp_match_op_m(self, line) : Primitive.zr_backref_set(nil)
  end

  # False for what memoization cannot cover: backreferences, subexp
  # calls and the absence operator.
  def self.linear_time?(regexp, options = nil, timeout: nil)
    Primitive.zr_warn_here_m("flags ignored") if regexp.is_a?(Regexp) && !options.nil?
    regexp = new(regexp, options) unless regexp.is_a?(Regexp)
    !backref?(regexp.source, Primitive.zr_regexp_captures(regexp))
  end

  # The linear matcher gives up on a backreference, a subexpression call,
  # the absent operator, or a capture inside a lookahead. Inside a `[...]`
  # class `\1` is an octal escape and `\k` is a literal k, so a class
  # contains none of them.
  def self.backref?(source, captures)
    Primitive.attr! :hidden
    in_class = false
    groups = []
    i = 0
    while i < source.size
      c = source[i]
      if c == +"\\"
        return true if !in_class && backref_escape?(source, i + 1, captures)

        i += 1
      elsif c == +"["
        in_class = true
      elsif c == +"]"
        in_class = false
      elsif c == +"(" && !in_class
        return true if source[i, 3] == +"(?~"

        kind = group_kind(source, i)
        return true if kind == :capture && groups.include?(:ahead)

        groups << kind
      elsif c == +")" && !in_class
        groups.pop
      end
      i += 1
    end
    false
  end
  private_class_method :backref?

  # What the group that opens at `i` is: a lookahead, a capture (plain or
  # named), or any other group.
  def self.group_kind(source, i)
    Primitive.attr! :hidden
    return :capture unless source[i + 1] == +"?"
    return :ahead if source[i + 2] == +"=" || source[i + 2] == +"!"
    return :capture if source[i + 2] == +"'" || (source[i + 2] == +"<" && source[i + 3] != +"=" && source[i + 3] != +"!")

    :other
  end
  private_class_method :group_kind

  # `\k<n>`, `\k'n'`, `\g<n>`, `\g'n'`, and a digit run that refers to a
  # group of the pattern. A run past the last group, or one that starts
  # with a zero, is an octal escape.
  def self.backref_escape?(source, i, captures)
    Primitive.attr! :hidden
    c = source[i]
    return (source[i + 1] == +"<" || source[i + 1] == +"'") if c == +"k" || c == +"g"
    return false unless c && c >= +"1" && c <= +"9"

    digits = source[i..].slice(/\A\d+/)
    digits.to_i <= captures
  end
  private_class_method :backref_escape?

  # The seconds that any match can take, unless its pattern sets its own.
  def self.timeout = seconds(Primitive.zr_regexp_limit(nil))

  def self.timeout=(seconds)
    Primitive.zr_regexp_limit_set(nil, nanoseconds(seconds))
    seconds
  end

  # set_timeout: nil for no limit, else a positive number of seconds,
  # kept as whole nanoseconds.
  def self.nanoseconds(seconds)
    Primitive.attr! :hidden
    return 0 if seconds.nil?

    given = Float.send(:num2dbl, seconds)
    raise ArgumentError, "invalid timeout: #{seconds}" unless given.positive?

    # double2hrtime saturates; Infinity has no Integer.
    nanoseconds = given * 1e9
    nanoseconds >= LIMIT_MAX ? LIMIT_MAX : nanoseconds.to_i
  end

  def self.seconds(nanoseconds)
    Primitive.attr! :hidden
    return nil if nanoseconds.zero?
    # The kernel keeps a Fixnum, so its largest limit stands for ruby's.
    return HRTIME_MAX / 1e9 if nanoseconds == LIMIT_MAX

    nanoseconds / 1e9
  end

  # The largest limit the kernel keeps (2**62 - 1), and the largest that
  # ruby's rb_hrtime_t holds (2**64 - 1). They are literals: this file
  # loads before Integer#** can reach Rational.
  LIMIT_MAX = 0x3FFF_FFFF_FFFF_FFFF
  HRTIME_MAX = 0xFFFF_FFFF_FFFF_FFFF
  private_constant :LIMIT_MAX, :HRTIME_MAX
  private_class_method :nanoseconds, :seconds

  private

  # The named groups in definition order: [[name, [group numbers]], ...].
  def name_rows
    Primitive.attr! :hidden
    pattern
    Primitive.zr_regexp_names(self)
  end

  # The match at byte `from`, searching forward, or backward to it. It is
  # `$~` from now on.
  def search(text, from, backward)
    Primitive.attr! :hidden
    Primitive.zr_regexp_search_m(self, text, from, backward)
  end

  # The engine is Regexp's own, as Onigmo is CRuby's C.
  private_constant :Onig
end

class MatchData
  # A MatchData comes from a match, never from a constructor, so ruby
  # takes both spellings away.
  class << self
    undef_method :allocate, :new
  end

  # name_to_backref_error: there is no group `name`.
  def self.undefined_group(name)
    Primitive.attr! :hidden
    raise IndexError, "undefined group name reference: ".b << "#{name}".send(:quote_unprintable)
  end
  private_class_method :undefined_group

  # A MatchData copies the match it is given, of its own kind only.
  private def initialize_copy(other)
    return self if equal?(other)

    super
    Primitive.zr_match_copy_m(self, other)
  end

  # match_regexp: the Regexp of a String pattern is made on first use.
  def regexp
    Primitive.zr_match_regexp_m(self) ||
      Primitive.zr_match_regexp_set(self, Regexp.send(:regcomp, Regexp.escape(Primitive.zr_match_aref_m(self, 0))))
  end

  def string = Primitive.zr_match_text_m(self)

  def names
    regexp = Primitive.zr_match_regexp_m(self)
    regexp ? regexp.names : []
  end

  def size = Primitive.zr_match_size_m(self)

  alias length size

  def to_a = Primitive.zr_match_groups_m(self, 0)

  def captures = Primitive.zr_match_groups_m(self, 1)

  alias deconstruct captures

  def named_captures(symbolize_names: false) = captures_by_name({}, symbolize_names)

  # Fewer names than keys return an empty Hash; a key with no group ends
  # the walk.
  def deconstruct_keys(keys)
    regexp = Primitive.zr_match_regexp_m(self)
    return {} unless regexp

    names = regexp.send(:name_rows).size
    return captures_by_name(Primitive.zr_hash_new_for_m(Hash, names), true) if keys.nil?
    raise TypeError, "wrong argument type #{conversion_name(keys)} (expected Array)" unless keys.is_a?(Array)
    return {} if keys.size > names

    out = Primitive.zr_hash_new_for_m(Hash, keys.size)
    keys.each do |key|
      raise TypeError, "wrong argument type #{conversion_name(key)} (expected Symbol)" unless key.is_a?(Symbol)

      value = Primitive.zr_match_key_m(self, key)
      break if false.equal?(value)

      out[key] = value
    end
    out
  end

  # A group by number (a negative one counts back over the groups, never
  # reaching the whole match), by name, or a run of them.
  def [](index, length = nil)
    return groups_from(index, length) unless length.nil?

    group = Primitive.zr_match_aref_m(self, index)
    return group unless false.equal?(group)

    range = Primitive.zr_range_duck_m(index)
    range ? Primitive.zr_match_groups_m(self, 0)[range] : Primitive.zr_match_aref_m(self, Integer.send(:int_operand, index))
  end

  def values_at(*indexes)
    groups = Primitive.zr_match_groups_m(self, 0)
    out = []
    indexes.each do |index|
      group = Primitive.zr_match_aref_m(self, index)
      if !false.equal?(group)
        out << group
      elsif !Primitive.zr_ary_put_range_m(out, groups, index)
        out << Primitive.zr_match_aref_m(self, Integer.send(:int_operand, index))
      end
    end
    out
  end

  # Where group `index` begins and ends, in characters or in bytes. A
  # group past the last one is an IndexError, not nil.
  def begin(index) = Primitive.zr_match_begin_m(self, index, false)

  def end(index) = Primitive.zr_match_end_m(self, index, false)

  def offset(index) = Primitive.zr_match_offset_m(self, index, false)

  def bytebegin(index) = Primitive.zr_match_begin_m(self, index, true)

  def byteend(index) = Primitive.zr_match_end_m(self, index, true)

  def byteoffset(index) = Primitive.zr_match_offset_m(self, index, true)

  def match(index) = Primitive.zr_match_nth_m(self, index)

  def match_length(index) = Primitive.zr_match_width_m(self, index)

  # match_integer_at (ruby 4.1): group `index` read as an Integer in
  # `base`, as rb_int_parse_cstr reads it (String#parsed_integer). A
  # group that did not take part, past the last, or one that a negative
  # index puts at 0 or before, is nil, and then no radix is checked. Two
  # optional parameters and `given`; more go to more_args.
  def integer_at(index = (given = 0; nil), base = (given ||= 1; 10))
    Primitive.attr! :more_args
    size = Primitive.zr_match_size_m(self)
    raise ArgumentError, +"wrong number of arguments (given 0, expected 1..2)" if (given ||= 2) == 0

    number = if Primitive.zr_fixnum_p_m(index) then Integer.send(:int_operand, index)
             else Primitive.zr_match_number_m(self, index) || MatchData.send(:undefined_group, index)
             end
    base = Integer.send(:int_operand, base) if given == 2
    raise ArgumentError, "invalid radix #{base}" if base < 0

    number = size if number < 0 && number + size <= 0
    group = number < size ? Primitive.zr_match_aref_m(self, number) : nil
    group && (group.b.send(:parsed_integer, base) || 0)
  end

  def pre_match = Primitive.zr_match_pre_m(self)

  def post_match = Primitive.zr_match_post_m(self)

  def to_s = Primitive.zr_match_aref_m(self, 0)

  def ==(other)
    return true if equal?(other)
    return false unless other.is_a?(MatchData) && Primitive.zr_match_made_m(self) && Primitive.zr_match_made_m(other)

    string == other.string && regexp == other.regexp && Primitive.zr_match_offsets_eq_m(self, other)
  end

  alias eql? ==

  def hash = [string, regexp, Primitive.zr_match_offsets_m(self)].hash

  def inspect
    return Object.instance_method(:to_s).bind_call(self) unless Primitive.zr_match_made_m(self)

    name = Primitive.zr_class_path(Primitive.zr_real_class(self))
    regexp = Primitive.zr_match_regexp_m(self)
    return Primitive.zr_obj_form("#<#{name}: #{Primitive.zr_match_aref_m(self, 0)}>") unless regexp

    names = group_names(regexp)
    out = Primitive.zr_obj_form("#<#{name}")
    number = 0
    size = Primitive.zr_match_size_m(self)
    while number < size
      out << " "
      if number > 0
        # ruby adds the bytes of the name, whatever their encoding is.
        out.append_as_bytes(names[number] || number.to_s)
        out << ":"
      end
      out << Primitive.zr_match_aref_m(self, number).inspect
      number += 1
    end
    out << ">"
  end

  private

  # match_ary: the name of each group by its number, nil for a group that
  # has none. No `each` here: a program can replace it.
  def group_names(regexp)
    Primitive.attr! :hidden
    names = []
    rows = regexp.send(:name_rows)
    at = 0
    while at < rows.size
      row, numbers = rows[at]
      index = 0
      while index < numbers.size
        names[numbers[index]] = row
        index += 1
      end
      at += 1
    end
    names
  end

  # Puts the named groups in the Hash `out`; of groups with the same name,
  # the last one that took part. A String pattern has none.
  def captures_by_name(out, symbolize)
    Primitive.attr! :hidden
    regexp = Primitive.zr_match_regexp_m(self)
    return out unless regexp

    rows = regexp.send(:name_rows)
    i = 0
    while i < Primitive.zr_ary_len_m(rows)
      name, numbers = Primitive.zr_ary_at_m(rows, i)
      out[symbolize ? name.to_sym : name] = Primitive.zr_match_taken_m(self, numbers)
      i += 1
    end
    out
  end

  # `m[index, length]`: at most `length` groups.
  def groups_from(index, length)
    Primitive.attr! :hidden
    size = Primitive.zr_match_size_m(self)
    index = Primitive.zr_index_operand_m(index)
    length = Primitive.zr_index_operand_m(length)
    return nil if length < 0

    index += size if index < 0
    index < 0 || index > size ? nil : Primitive.zr_match_groups_m(self, 0)[index, length]
  end

  # The calls of integer_at with more than two arguments
  # (`Primitive.attr! :more_args`).
  def more_args(_name, *args)
    Primitive.attr! :hidden
    raise ArgumentError, wrong_arity(args.size, 1..2)
  end
end
