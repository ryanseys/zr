# frozen_string_literal: true

# Derived from the C of CRuby and of its gems (Ruby or BSD-2-Clause); see
# THIRD_PARTY_NOTICES.md.
#
# ARGF: one stream over the files ARGV names, and over standard input
# when it names none. This follows io.c's ARGF: argf_next_argv opens
# each file as the walk reaches it, a read that ends a file closes it
# and moves on, and the line numbers run on across the whole set.
# ruby's ARGF is the only instance of an unnamed class, whose report
# is the words "ARGF.class".
# `$.`: the number of the line the last read took, from any IO, or from
# ARGF, which counts across its files. Nothing has been read yet.
$. = 0

stream = Class.new do
  include Enumerable

  # argf_initialize: an ARGF.class of its own reads the files it is given.
  def initialize(*argv) = start(argv)

  # The program's ARGF starts on ARGV itself, so it sees a change to ARGV.
  # `@init` and `@next` are io.c's init_p and next_p: 0 before the first
  # read and -1 after a close, then 1; and 1 to open the next name, 0
  # while a file is open, -1 on standard input.
  private def start(argv)
    @argv = argv
    @filename = nil
    @current = nil
    @lineno = 0
    @init = 0
    @next = 0
    @binmode = false
    @encodings = nil
    @inplace_mode = nil
    @write_io = nil
    self
  end

  attr_reader :argv, :lineno

  # argf_inplace_mode_get: nil when ARGF does not edit in place, "" when
  # it edits with no backup, or the backup's extension.
  def inplace_mode = @inplace_mode&.dup

  # argf_inplace_mode_set: a false value stops the edit in place. It
  # returns ARGF.
  def inplace_mode=(ext)
    unless ext
      @inplace_mode = nil
      return self
    end

    text = Primitive.zr_convert_type(ext, String, :to_str)
    # StringValueCStr: a NUL character, which in UTF-16 or UTF-32 is not
    # a NUL byte alone.
    nul = Encoding.wide?(text.encoding) ? text.each_char.any? { |c| c.ord.zero? } : text.b.include?("\0")
    raise ArgumentError, +"string contains null byte" if nul

    @inplace_mode = text.dup.freeze
    self
  end

  # argf_initialize_copy: a copy reads on its own, from a copy of the
  # names that are left.
  def initialize_copy(orig)
    super
    @argv = @argv.dup
  end

  # argf_set_lineno: `$.` is the program's ARGF's last line number, so
  # another ARGF leaves it alone.
  def lineno=(n)
    @lineno = Primitive.zr_int_operand_m(n)
    $. = @lineno if equal?(ARGF)
  end

  # argf_lineno_setter: an assignment to `$.` sets the line number of the
  # program's ARGF too.
  def lineno_assigned(n)
    Primitive.attr! :hidden
    @lineno = n
  end

  def filename
    next_argv
    @filename
  end

  alias path filename

  def file
    next_argv
    @current
  end

  def to_io
    next_argv
    generic? ? @current.public_send(:to_io) : @current
  end

  def to_write_io
    raise IOError, +"not opened for writing" unless @current
    return @current.public_send(:to_write_io) if generic?

    @write_io || @current
  end

  def to_s = "ARGF".b

  alias inspect to_s

  def fileno = descriptor(:fileno)

  def to_i = descriptor(:to_i)

  # argf_closed: no file has been opened yet where the first one is
  # missing.
  def closed?
    next_argv
    return true if @current.nil?

    generic? ? @current.public_send(:closed?) : @current.closed?
  end

  # argf_close_m: the current file closes, the next read takes the next
  # name, and the line numbers start again.
  def close
    next_argv
    close_current
    @next = 1 unless @next == -1
    @lineno = 0
    self
  end

  # argf_skip: the rest of the current file goes unread.
  def skip
    if @init.nonzero? && @next.zero?
      close_current
      @next = 1
    end
    self
  end

  def binmode
    @binmode = true
    next_argv
    return @current.public_send(:binmode) if generic?

    @current.binmode
    self
  end

  def binmode? = @binmode

  def external_encoding = @current ? encoded.external_encoding : Encoding.default_external

  def internal_encoding = @current ? encoded.internal_encoding : Encoding.default_external

  # argf_set_encoding: the encodings hold for each file the walk opens.
  def set_encoding(*args, **options)
    raise ArgumentError, +"no stream to set encoding" unless next_argv

    if generic?
      @current.__send__(:set_encoding, *args, **options)
    else
      @current.set_encoding(*args, **options)
      @encodings = [@current.external_encoding, @current.internal_encoding]
    end
    self
  end

  # argf_getline: a file that runs out closes, and the next one goes on.
  def gets(*args, **options)
    while true
      return nil unless next_argv

      line = generic? ? @current.public_send(:gets, *args, **options) : @current.gets(*args, **options)
      if line.nil? && @next != -1 && !generic?
        close_current
        @next = 1
        next
      end
      unless line.nil?
        @lineno += 1
        $. = @lineno if equal?(ARGF)
      end
      return line
    end
  end

  def readline(*args, **options)
    raise EOFError, +"end of file reached" unless next_argv
    return @current.public_send(:readline, *args, **options) if generic?

    gets(*args, **options) || raise(EOFError, +"end of file reached")
  end

  def getc = each_read(:getc)

  def getbyte = each_read(:getbyte)

  # argf_readchar: the end of standard input is nil, and only the end of
  # the last file raises.
  def readchar
    char = each_read(:getc)
    raise EOFError, +"end of file reached" if char.nil? && @next != -1

    char
  end

  def readbyte
    return nil unless next_argv
    return @current.public_send(:readbyte) if generic?

    getbyte || raise(EOFError, +"end of file reached")
  end

  # argf_read: a length reads on into the next files until it is met;
  # none reads every file.
  def read(length = (none = true; nil), buffer = (bare = true; nil))
    length = Primitive.zr_index_operand_m(length) unless length.nil?
    unless buffer.nil?
      buffer = Primitive.zr_str_operand(buffer)
      buffer.clear
    end
    text = buffer
    while true
      return text unless next_argv

      want = length && (length - (text ? text.bytesize : 0))
      piece = if !generic? then @current.read(want)
              elsif none then @current.public_send(:read)
              elsif bare then @current.public_send(:read, want)
              else @current.public_send(:read, want, nil)
              end
      piece = Primitive.zr_str_operand(piece) unless piece.nil?
      if text.nil?
        text = piece
      elsif piece
        text << piece
      end
      if piece.nil? || length.nil?
        break if @next == -1

        close_current
        @next = 1
        next
      end
      break if text.bytesize >= length
    end
    text
  end

  # argf_getpartial: what the current file has; its end is an empty
  # String while more files follow, and EOFError after the last.
  def readpartial(length, buffer = nil) = partial(length, buffer, false, true)

  def read_nonblock(length, buffer = nil, exception: true) = partial(length, buffer, true, exception)

  def each_line(*args, **options)
    return to_enum(:each_line, *args, **options) unless block_given?

    while next_argv
      current = @current
      counted = current.lineno unless generic?
      broke = false
      current.__send__(:each_line, *args, **options) do |*line|
        # The program's ARGF counts the lines its file counts; another
        # counts every piece, and leaves `$.` alone.
        if !equal?(ARGF)
          @lineno += 1
        elsif counted && current.lineno != counted
          counted = current.lineno
          @lineno += 1
          $. = @lineno
        end
        yield(*line)
        # argf_block_call_i: a block that closed or skipped the file, or
        # moved ARGF to another, ends this file's walk.
        if @init == -1 || !current.equal?(@current)
          broke = true
          break
        end
      end
      @next = 1 unless broke
    end
    self
  end

  alias each each_line

  def each_byte(&block) = each_part(:each_byte, &block)

  def each_char(&block) = each_part(:each_char, &block)

  def each_codepoint(&block) = each_part(:each_codepoint, &block)

  # argf_readlines: every file's lines, each file closed after them.
  def readlines(*args, **options)
    lineno = @lineno
    lines = []
    while next_argv
      if generic?
        lines.concat(@current.public_send(:readlines, *args, **options))
      else
        lines.concat(@current.readlines(*args, **options))
        close_current
      end
      @next = 1
      @lineno = lineno + lines.size
      $. = @lineno if equal?(ARGF)
    end
    @init = 0
    lines
  end

  alias to_a readlines

  def eof? = at_end(:eof?)

  def eof = at_end(:eof)

  def pos = place(:pos)

  def tell = place(:tell)

  def pos=(offset)
    raise ArgumentError, +"no stream to set position" unless next_argv

    generic? ? @current.public_send(:pos=, offset) : @current.pos = offset
  end

  def seek(*args)
    raise ArgumentError, +"no stream to seek" unless next_argv

    generic? ? @current.public_send(:seek, *args) : @current.seek(*args)
  end

  # argf_rewind: the lines of the current file no longer count.
  def rewind
    raise ArgumentError, +"no stream to rewind" unless next_argv
    return @current.public_send(:rewind) if generic?

    before = @current.lineno
    result = @current.rewind
    # The program's ARGF keeps `$.`; another ARGF never sets it.
    @lineno -= before
    result
  end

  # argf_write: a stream that is no IO writes to itself.
  def write(*texts) = IO.writev(@current && generic? ? @current : to_write_io, texts)

  # rb_io_print, rb_io_printf, rb_io_putc and rb_io_puts send ARGF's own
  # `write`.
  def print(*objects) = IO.print_to(self, objects)

  def printf(*args)
    write(Kernel.format(*args))
    nil
  end

  def putc(char) = IO.put_char(self, char)

  def puts(*objects) = IO.c_puts(self, objects)

  private

  # ARGF_GENERIC_INPUT_P: a stream that is not an IO, as a program's own
  # $stdin. It answers a call of ARGF's method with its own public method
  # of that name (ARGF_FORWARD).
  def generic?
    Primitive.attr! :hidden
    !@current.is_a?(IO)
  end

  # argf_fileno, for `fileno` and `to_i`.
  def descriptor(name)
    Primitive.attr! :hidden
    raise ArgumentError, +"no stream" unless next_argv

    generic? ? @current.public_send(name) : @current.fileno
  end

  # argf_tell, for `pos` and `tell`.
  def place(name)
    Primitive.attr! :hidden
    raise ArgumentError, +"no stream to tell" unless next_argv

    generic? ? @current.public_send(name) : @current.pos
  end

  # argf_eof, for `eof?` and `eof`: at the end of the current file, before
  # the walk moves on.
  def at_end(name)
    Primitive.attr! :hidden
    next_argv
    return false unless @current
    return true if @init.zero?

    next_argv
    generic? ? @current.public_send(name) : @current.eof?
  end

  # The stream whose encodings are ARGF's: an IO, or what the stream
  # converts to (rb_io_check_io).
  def encoded
    Primitive.attr! :hidden
    IO.try_convert(@current) || raise(FrozenError.new("can't modify frozen NilClass: nil", receiver: nil))
  end

  # argf_next_argv: whether there is a stream to read, opening the next
  # name when the last one ran out. With no names, it is standard input.
  def next_argv
    Primitive.attr! :hidden
    if @init.zero?
      @next = @argv && !@argv.empty? ? 1 : -1
      @init = 1
    elsif @argv.nil?
      @next = -1
    elsif @next == -1 && !@argv.empty?
      @next = 1
    end
    if @next == 1
      close_current if @init == 1
      # Not `loop`, whose frame a backtrace would show.
      opened = false
      until opened
        if @argv.empty?
          @next = 1
          return false
        end
        name = File.send(:path_of, @argv.shift)
        @filename = name
        if name == +"-"
          @current = $stdin
          opened = !@inplace_mode
          Primitive.zr_warn_here_m(+"Can't do inplace edit for stdio; skipping") unless opened
        else
          @current = File.open(name, "r")
          opened = !@inplace_mode || edit_in_place(name)
        end
      end
      @current.binmode if @binmode && !generic?
      @current.set_encoding(*@encodings) if @encodings && !generic?
      @next = 0
    elsif @next == -1
      @current = $stdin
      @filename = "-".b
      if @inplace_mode
        Primitive.zr_warn_here_m(+"Can't do inplace edit for stdio")
        $stdout = STDOUT
      end
    end
    @init = 1 if @init == -1
    true
  end

  # The file that ARGF opened, `name`, edited in place (-i): it moves to
  # its backup name, or goes when there is no backup, and $stdout writes a
  # new file of that name, with the old file's mode. The file that
  # $stdout wrote before closes. Warns and returns false to skip a file
  # that cannot move.
  def edit_in_place(name)
    Primitive.attr! :hidden
    out = $stdout
    out.close if out.is_a?(IO) && !out.equal?(STDOUT) && !out.closed?
    mode = @current.stat.mode
    begin
      if @inplace_mode.empty?
        File.unlink(name)
      else
        File.rename(name, backup_name(name))
      end
    rescue SystemCallError => e
      why = @inplace_mode.empty? ? "Can't remove #{name}" : "Can't rename #{name} to #{backup_name(name).dup.force_encoding(name.encoding)}"
      Primitive.zr_warn_here_m("#{why}: #{e.message.sub(/ @ .*\z/m, "")}, skipping file")
      @current.close
      return false
    end
    write = File.open(name, File::WRONLY | File::CREAT | File::TRUNC, 0o666)
    write.chmod(mode)
    $stdout = @write_io = write
    true
  end

  # The backup's name: the suffix converted to the name's encoding, as
  # rb_str_cat_conv_enc_opts appends it, or its bytes when it cannot be.
  def backup_name(name)
    Primitive.attr! :hidden
    suffix = begin
      @inplace_mode.encode(name.encoding)
    rescue EncodingError
      return name.b + @inplace_mode.b
    end
    (name.b + suffix.b).force_encoding(name.encoding)
  end

  # argf_close: the current file closes; standard input stays open. The
  # file that an edit in place writes stays $stdout until the next file.
  def close_current
    Primitive.attr! :hidden
    @write_io = nil
    return if @current.nil? || @current.equal?($stdin)

    IO.send(:closing, @current)
    @init = -1
  end

  # A read of one character or byte, which moves on at a file's end.
  def each_read(name)
    Primitive.attr! :hidden
    while true
      return nil unless next_argv

      got = if generic? then @current.public_send(name)
            elsif name == :getc then @current.getc
            else @current.getbyte
            end
      if got.nil? && @next != -1 && !generic?
        close_current
        @next = 1
        next
      end
      return got
    end
  end

  # FOREACH_ARGF: each file's own iterator, then the next file.
  def each_part(name, &block)
    Primitive.attr! :hidden
    return to_enum(name) unless block

    while next_argv
      current = @current
      broke = false
      @current.__send__(name) do |*part|
        yield(*part)
        # argf_block_call_i: a block that closed or skipped the file, or
        # moved ARGF to another, ends this file's walk.
        if @init == -1 || !current.equal?(@current)
          broke = true
          break
        end
      end
      @next = 1 unless broke
    end
    self
  end

  def partial(length, buffer, nonblock, exception)
    Primitive.attr! :hidden
    buffer = Primitive.zr_str_operand(buffer) unless buffer.nil?
    unless next_argv
      buffer&.clear
      raise EOFError, +"end of file reached"
    end
    got = begin
      if !generic?
        nonblock ? @current.read_nonblock(length, buffer, exception: exception) : @current.readpartial(length, buffer)
      else
        # argf_forward_call drops what a stream that is no IO reads, so the
        # read finds its end.
        asked = buffer.nil? ? [length] : [length, buffer]
        nonblock && !exception ? @current.public_send(:read_nonblock, *asked, exception: false) : @current.public_send(nonblock ? :read_nonblock : :readpartial, *asked)
        nil
      end
    rescue EOFError
      nil
    end
    return got unless got.nil?
    return partial_end(exception) if @next == -1

    close_current
    @next = 1
    return partial_end(exception) if @argv.empty?

    buffer || +""
  end

  def partial_end(exception)
    Primitive.attr! :hidden
    raise EOFError, +"end of file reached" if exception

    nil
  end
end

stream.set_temporary_name("ARGF.class")
ARGF = stream.allocate.send(:start, ARGV)
