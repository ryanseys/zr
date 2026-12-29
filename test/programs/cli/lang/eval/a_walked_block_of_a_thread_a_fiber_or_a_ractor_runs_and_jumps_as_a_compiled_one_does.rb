# The first code that a thread, a fiber or a ractor runs can be a block of
# the tree-walking interpreter (ZR_EVAL=walk).
$VERBOSE = nil
def show(name)
  v = begin
    yield
  rescue Exception => e
    [e.class, e.message, (e.reason if e.is_a?(LocalJumpError)), (e.exit_value if e.is_a?(LocalJumpError))]
  end
  puts "#{name}: #{v.inspect}"
end
def twice
  [yield(1), yield(2)]
end
def ev(s, b = nil) = eval(s, b)

show("thread break") { ev("t = Thread.new { break 5 }; t.report_on_exception = false; t.join; t.value") }
show("thread return") { ev("def tr; t = Thread.new { return 5 }; t.report_on_exception = false; t.join; t.value; end; tr") }
show("thread outer break") { ev("twice { Thread.new { }.join; break 5 }") }
show("thread place") { ev("Thread.new { 5 }").inspect[/ .*:\d+/] }
show("thread arguments") { ev("Thread.new(1, 2, k: 3) { |a, *b, **c| [a, b, c] }").value }
show("fiber break") { ev("f = Fiber.new { break 5 }; f.resume") }
show("fiber yields break") { ev("def fy; Fiber.new { yield }.resume; end; fy { break 5 }") }
show("fiber return") { ev("def fr; Fiber.new { return 5 }.resume; 3; end; fr") }
show("fiber values") { ev("f = Fiber.new { |a| b = Fiber.yield(a + 1); a + b }; [f.resume(1), f.resume(5)]") }
show("enumerator") { ev("e = Enumerator.new { |y| y << 1; y.yield(2, 3); :end }; [e.next, e.next, (e.next rescue $!.result)]") }
show("ractor") { ev("Ractor.new { [self.class, 5] }").value }
show("ractor argument") { ev("k = 9; Ractor.new(3) { |a| a + k }").value }
show("ractor unshareable") { ev("k = []; Ractor.new(3) { |a| k }") }
# zr-test: env ZR_EVAL=walk
# zr-test: needs fibers
# zr-test: limits build_mb=6144 run_mb=3072
