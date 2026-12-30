# A required file that does not parse raises SyntaxError where the require
# runs, with the file as its path; the program goes on after a rescue.
begin
  require_relative "unparsable_helper"
rescue SyntaxError => e
  p e.class, File.basename(e.path)
end
puts "after"

# An encoding that ruby does not know is an ArgumentError. The require
# raises it, so no frame of the file is in its backtrace.
begin
  require_relative "unknown_encoding_helper"
rescue ArgumentError => e
  puts e.message[/unknown_encoding_helper.*/m], e.message.encoding, e.backtrace.first[/'.*'/]
end
