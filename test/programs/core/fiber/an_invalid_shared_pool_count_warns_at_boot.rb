# ruby reads the fiber pool counts at boot. A value that does not read
# whole as a non-negative integer gets a warning, and the pool has no
# limit. A value with blanks before it, or a sign, reads.
p Array.new(5) { Fiber.new { Fiber.yield }.tap(&:resume) }.size
# zr-test: env RUBY_SHARED_FIBER_POOL_MINIMUM_COUNT=x RUBY_SHARED_FIBER_POOL_MAXIMUM_COUNT=5y
# zr-test: needs fibers
