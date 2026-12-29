# The enumerator of Integer#upto gives each number to next, and raises
# StopIteration after the last one. Its next runs on a Fiber.
e = 1.upto(2)
p e.next, e.next
begin
  e.next
rescue StopIteration => stop
  puts "#{stop.class}: #{stop.message}"
  p stop.result
end
# zr-test: needs fibers
