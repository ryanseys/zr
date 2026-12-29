require "strscan"

# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "strscan bytes and bounds" do
  # Two StringScanner rows: `get_byte` answers the RAW byte (zr converts
  # through lossy UTF-8 and answers the replacement character for each
  # half of a multibyte char -- data corruption, the to_utf8_lossy
  # family), and `pos=` past the end raises RangeError ("index out of
  # range"). (Found by the 2026-08-24 probe sweep.)
  s = StringScanner.new("é")
  p s.get_byte.bytes
  p s.get_byte.bytes
  begin
    t = StringScanner.new("ab")
    t.pos = 99
    p t.pos
  rescue RangeError => e
    puts e.message
  end
end

part "strscan lookahead" do
  s = StringScanner.new("test string")

  # exist? looks ahead without advancing: bytes from here to the match end.
  p s.exist?(/s/)
  p s.pos

  # check_until peeks up to and including the next match (no advance).
  p s.check_until(/str/)
  p s.pos

  # get_byte reads a single byte and advances by one.
  p s.get_byte
  p s.get_byte
  p s.pos

  # unscan backs up over the most recent scan.
  tok = s.scan(/st /)
  p tok
  p s.pos
  s.unscan
  p s.pos
  p s.scan(/st /)
end

part "strscan scans anchored and until" do
  sc = StringScanner.new("foo123bar")
  puts sc.scan(/[a-z]+/)
  puts sc.scan(/\d+/)
  puts sc.rest
  sc2 = StringScanner.new("a=1;b=2")
  puts sc2.scan_until(/;/)
end
