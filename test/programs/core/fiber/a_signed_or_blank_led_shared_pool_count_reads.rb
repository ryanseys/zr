# A count with blanks and a sign before it reads, as strtoul reads it:
# here the limit is 2. A negative minimum reads too, with no warning.
GC.disable
held = Array.new(2) { Fiber.new { Fiber.yield }.tap(&:resume) }
p((Fiber.new { 1 }.resume rescue $!.message))
held.each(&:resume)
p Fiber.new { 2 }.resume
# zr-test: env RUBY_SHARED_FIBER_POOL_MINIMUM_COUNT=-3 'RUBY_SHARED_FIBER_POOL_MAXIMUM_COUNT=	+2'
# zr-test: needs fibers
