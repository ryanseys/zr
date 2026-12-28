require "psych"
require "stringio"
def emit
  io = StringIO.new
  emitter = Psych::Emitter.new(io)
  emitter.start_stream(Psych::Nodes::Stream::UTF8)
  emitter.start_document([], [], true)
  yield emitter
  emitter.end_document(true)
  emitter.end_stream
  p io.string
rescue => e
  puts "#{e.class}: #{e.message}"
end
[nil, "", "a b", "é", "é".encode("UTF-16LE"), "\xff", 5].each do |text|
  emit { _1.scalar(text, nil, nil, true, false, 1) }
  emit { _1.scalar("v", text, nil, true, false, 1) }
  emit { _1.scalar("v", nil, text, false, false, 1) }
  emit { _1.start_sequence(text, nil, true, 1); _1.end_sequence }
end
