# A compute-only loop never reaches a blocking primitive, so `#kill`/`#raise`
# have no natural delivery point. The back-edge check in every native loop
# delivers them anyway -- kill runs the ensure, raise is rescuable inside
# the body.

Thread.report_on_exception = false
killed = []
t = Thread.new do
  begin
    x = 0
    loop { x += 1 }
  ensure
    killed << :ensure_ran
  end
end
Thread.pass
t.kill
t.join
p t.alive?
p killed

log = []
u = Thread.new do
  begin
    i = 0
    i += 1 while true
    "unreached"
  rescue => e
    log << e.message
  end
end
Thread.pass
u.raise("stop it")
u.join
p log

# A raise that ends a `map` or a `select` between two elements takes both
# off the stack, so the same line can run again.
def frames_on_the_retry(rows, how, started)
  tries = 0
  begin
    started << true if tries == 0
    while true
      case how
      when :map then rows.map { |x| tries == 1 ? (GC.start; return caller(0).size) : x }
      when :select then rows.select { |x| tries == 1 ? (GC.start; return caller(0).size) : x }
      end
    end
  rescue RuntimeError
    tries += 1
    retry
  end
end

%i[map select].each do |how|
  started = Queue.new
  v = Thread.new { frames_on_the_retry([1] * 100, how, started) }
  started.pop
  v.raise("again")
  p v.value
end
# zr-test: needs fibers
