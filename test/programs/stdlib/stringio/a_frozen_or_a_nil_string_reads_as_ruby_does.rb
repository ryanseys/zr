require "stringio"
def try = (p yield) rescue puts("#{$!.class}: #{$!.message.sub(/0x\h+/, "0x")}")
io = StringIO.new(nil)
try { [io.read, io.gets, io.getc, io.eof?, io.string] }
try { io.read(1) }
try { io.write("a") }
io = StringIO.new("abc\ndef".dup)
io.getc
io.freeze
try { io.pos }
try { io.getc }
try { io.read }
try { io.rewind }
try { StringIO.new("abc").pread(2, 1) }
try { StringIO.new("abc").pread(0, 9) }
try { StringIO.new("abc").pread(1, 9) }
try { StringIO.new("abc").seek(1, :END) }
try { text = StringIO.new("\uFEFFab"); [text.set_encoding_by_bom, text.pos, text.read] }
try { StringIO.new("a\n\n\nb").each_line("", chomp: true).to_a }
try { StringIO.new("héé".b.force_encoding("UTF-8")).gets("é", 2) }
