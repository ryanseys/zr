# The child of a fork has only the thread that forked. A thread that was
# ending at that moment must leave nothing behind that the child's
# collector, or its next thread, waits for.
def ending
  thread = Thread.new { sleep }
  Thread.pass
  thread.kill
  nil
end

ended = (1..40).count do |i|
  ending
  pid = fork do
    GC.start
    Thread.new { GC.start }.join if i.even?
    exit!(0)
  end
  limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 20
  until (done = Process.wait2(pid, Process::WNOHANG))
    break Process.kill(:KILL, pid) && Process.wait(pid) if Process.clock_gettime(Process::CLOCK_MONOTONIC) > limit

    sleep 0.001
  end
  done && done.last.success?
end
p ended
# zr-test: needs processes fibers
