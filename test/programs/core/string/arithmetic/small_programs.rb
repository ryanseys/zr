# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "float round half modes and string hash sub" do
  p 2.5.round(half: :even)
  p 3.5.round(half: :even)
  p 2.5.round(half: :down)
  puts "hello".sub("l", "l" => "X")
  puts "hello".gsub("l", "l" => "X")
  p 5 << 2.0
  p 100 >> 1.9
end

part "sum answers the byte checksum modulo 2 to the bits and" do
  # String#sum(bits): byte checksum modulo 2**bits (default 16; <= 0 or
  # >= 64 untruncated like CRuby).
  puts "hello".sum(8)
  p "abc".sum
  p "hello".sum(0)
  p "hi".sum(64)
end

part "with a huge count raises before it allocates and a" do
  # String * <huge> raises ArgumentError and does not crash.
  #
  # The receiver is 1000 bytes, not 1, so `len * times` overflows the size check
  # and raises before anything is allocated. A 1-byte receiver takes the ALLOCATE
  # path instead: ruby answers NoMemoryError there, and which of the two
  # NoMemoryError messages it picks depends on the machine -- a golden that
  # travels has to stay on the arithmetic side of the guard.
  begin
    puts ("x" * 1000) * (1 << 60)
  rescue ArgumentError => e
    puts "huge: " + e.message
  end
  begin
    puts "x" * -1
  rescue ArgumentError => e
    puts "neg: " + e.message
  end
  puts "ab" * 3
  puts ("hi" * 0).inspect
end
