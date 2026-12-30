# A thread that sends signals faster than their command runs gets its turn
# no more often than any other thread, so the main thread has time for its
# own work between two commands.
now = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
busy = lambda do |seconds|
  started = now.()
  nil while now.() - started < seconds
end

runs = 0
trap(:USR1) do
  runs += 1
  busy.(0.03)
end
sender = Thread.new do
  100.times do
    Process.kill(:USR1, Process.pid)
    sleep 0.001
  end
end
busy.(0.5)
sender.kill
p runs.between?(1, 8)
# zr-test: needs fibers processes
