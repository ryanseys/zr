# The method that starts a thread or a fiber is not around the code that
# runs there, so a `return` in an eval there raises.
def in_a_thread
  thread = Thread.new { eval("[1].each { return 5 }") }
  thread.report_on_exception = false
  thread.value
  :no
end

def in_a_fiber
  Fiber.new { eval("return 5") }.resume
  :no
end

def in_an_enumerator
  Enumerator.new { eval("return 5") }.next
  :no
end

def in_a_thread_of_an_eval
  eval("thread = Thread.new { return 5 }; thread.report_on_exception = false; thread.value")
  :no
end

%i[in_a_thread in_a_fiber in_an_enumerator in_a_thread_of_an_eval].each do |name|
  p name => send(name)
rescue LocalJumpError => e
  p name => [e.message, e.reason, e.exit_value]
end
# zr-test: needs fibers
