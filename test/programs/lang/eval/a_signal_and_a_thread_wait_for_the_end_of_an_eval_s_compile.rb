# No signal's command and no other thread runs in the middle of an eval's
# compile. There a thread would see the compiler's separators, and commands
# that eval would come faster than the compile could go on.
$; = ","
signals = 0
trap(:USR1) { signals += eval("'a,b'.split.size - 1") }
done = false
wrong = 0
threads = [
  Thread.new { until done; Process.kill(:USR1, Process.pid); sleep 0.001; end },
  Thread.new { until done; wrong += 1 if "a,b c".split != ["a", "b c"]; Thread.pass; end }
]
p 30.times.map { |i| eval("'#{i},1'.split.sum(&:to_i)") } == [*1..30]
sleep 0.001 until signals > 0
done = true
threads.each(&:join)
p wrong
# zr-test: needs fibers processes
