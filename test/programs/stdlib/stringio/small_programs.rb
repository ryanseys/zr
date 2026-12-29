require "stringio"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "append mode seeks to the end before each write and a read" do
  # StringIO's write modes: append mode seeks to the END before each write
  # (zr overwrites from position 0 -- "cb" instead of "abc": data
  # corruption, not a missing error), and a read-only StringIO refuses a
  # write with IOError (zr writes and answers the byte count). (Found by
  # the 2026-08-24 probe sweep.)
  s = StringIO.new(+"ab", "a")
  s.write("c")
  p s.string
  begin
    StringIO.new("x", "r").write("y")
  rescue IOError => e
    puts e.message
  end
end

part "stringio open yields the io answers the block s value and" do
  # `StringIO.open(string) { |io| ... }` must YIELD the new StringIO to the
  # block and answer the block's value, closing the io afterwards -- the same
  # contract `File.open` has. zr's row builds the StringIO and returns it,
  # dropping the block entirely, so the answer is the io rather than what the
  # block computed.
  #
  # Found while adding the payload-root class-method probe for value subclasses
  # (`B.open` on a `class B < StringIO`); this is the BASE class, so it is not a
  # subclassing bug. Fix: the `StringIO.open` row has to call the block with the
  # constructed io and return its value.

  p StringIO.open("hi") { |f| f.read }
  p StringIO.open("a\nb") { |f| f.readlines }

  # Without a block it answers the io, which zr already does.
  p StringIO.open("hi").class

  # The io is closed once the block returns.
  io = nil
  StringIO.open("x") { |f| io = f }
  p io.closed?
end

part "ungetbyte pushes a byte back for the next read to take" do
  s = StringIO.new("hello")
  p s.read(2)
  p s.ungetbyte(65)
  p s.read
end

part "ungetc pushes a character back for the next read to take" do
  s = StringIO.new("hello")
  p s.read(2)
  p s.getc
  p s.ungetc("Z")
  p s.read
end
