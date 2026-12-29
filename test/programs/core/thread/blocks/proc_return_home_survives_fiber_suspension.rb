# The ec-swap's home-stack slice, oracle-verified: a method running
# inside a fiber suspends mid-body, and after resumption its
# return-proc still unwinds to it (the home stayed alive across the
# suspension because the whole stack was parked, not shared); a proc
# that ESCAPES its dead activation still gets the LocalJumpError.

def maker
  pr = proc { return :via_proc }
  Fiber.yield :suspended
  pr.call
  :after_call
end
f = Fiber.new { maker }
p f.resume
p f.resume
def escape_maker
  proc { return :late }
end
f2 = Fiber.new do
  pr = escape_maker
  begin
    pr.call
  rescue LocalJumpError => e
    "LJE: #{e.message}"
  end
end
p f2.resume

# A fiber that starts where another one ended may have its frames at the
# same addresses. A proc of the ended one finds no home among them.
def late_return(given)
  mine = proc { return :returned }
  return mine unless given
  given.call
rescue LocalJumpError => e
  e.reason
end
late = 3.times.map { Fiber.new { late_return(nil) }.resume }
p late.map { |given| Fiber.new { late_return(given) }.resume }
late = 3.times.map { Thread.new { late_return(nil) }.value }
p late.map { |given| Thread.new { late_return(given) }.value }
# zr-test: needs fibers
