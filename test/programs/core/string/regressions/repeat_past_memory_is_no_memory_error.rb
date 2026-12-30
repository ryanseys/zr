# A String repeated past what memory holds raises NoMemoryError, which a
# program can rescue; uncaught, it prints no line, as ruby's has no
# backtrace.
require "stringio"
begin
  "x" * (1 << 60)
rescue NoMemoryError => e
  p [e.class, e.message]
end

def t
  p yield.size
rescue NoMemoryError, ArgumentError => e
  p [e.class, e.message]
end
t { "x".ljust(1 << 60) }
t { Array.new(1 << 60) }
t { String.new(capacity: 1 << 60) }
t { "ab" * (1 << 59) }
t { "\0" * ((1 << 63) - 1) }

# So does any other method that makes a buffer of the size it is given.
puts "other methods"
t { Array.new(1 << 59) }
t { [1] * (1 << 59) }
t { [1].fill(2, 0, 1 << 59) }
t { [].tap { |a| a[1 << 59] = 1 } }
t { [].tap { |a| a[1 << 59, 0] = [1, 2] } }
t { [1].insert(1 << 59, 2) }
t { (1..).first(1 << 59) }
t { [1].cycle.first(1 << 59) }
t { "x".unpack("C#{1 << 59}") }
t { ["x"].pack("a#{1 << 60}") }
t { [0].pack("@#{1 << 60}") }
t { Random.bytes(1 << 60) }
t { StringIO.new(+"").tap { |io| io.pos = 1 << 60; io.write("x") } }

# The receiver keeps what it has.
a = [1, 2]
t { a.fill(0, 2, 1 << 59) }
p a

"y" * (1 << 61)
# zr-test: exit 1
