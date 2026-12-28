# Ruby's `Ractor::IsolationError`, raised by `Ractor.new` itself and catchable
# there, not a compile error. The verdict rides on
# the Proc value (`RProc::with_outer_capture`), so a literal block and a
# `&proc` argument reach the same raise. Since 4.1 a block may read a local
# that is assigned once and holds a shareable object, so `x` is assigned twice.

x = 5
x += 1
begin
  Ractor.new { x + 1 }
rescue => e
  puts "raised: #{e.class}: #{e.send(:message)}"
end
begin
  Ractor.new(&proc { x + 1 })
rescue => e
  puts "raised: #{e.class}: #{e.send(:message)}"
end
puts "still running"
