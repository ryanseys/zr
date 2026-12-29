# Finalizers that block -- sleep, lock a mutex, pass, pop a queue --
# run at exit after the other threads, each once, in the order they
# were defined.
lock = Mutex.new
queue = Queue.new
queue << :ready
worker = Thread.new { sleep }
Thread.pass until worker.stop?

def track(kind, &body)
  obj = Object.new
  ObjectSpace.define_finalizer(obj, proc { body.call; $stdout.puts kind; $stdout.flush })
  obj
end

# One that a collection runs is not cut short: a kill from another thread
# waits until it ended. And none runs inside another.
def drop(depth = 50, &finalizer)
  return drop(depth - 1, &finalizer) if depth > 0

  ObjectSpace.define_finalizer(Object.new, finalizer)
  nil
end

started = Queue.new
collector = Thread.new do
  drop { started << 1; sleep 0.05; puts "finalizer ends" }
  GC.start
  puts "not reached"
ensure
  puts "killed"
end
started.pop
collector.kill
p collector.join(5) == collector

count = depth = deepest = 0
nest = proc do
  count += 1
  depth += 1
  deepest = depth if depth > deepest
  3.times { drop(&nest) } if count < 100
  GC.start
  depth -= 1
end
drop(&nest)
GC.start
p deepest

KEEP = [
  track(:sleep) { sleep 0.01 },
  track(:mutex) { lock.synchronize { :held } },
  track(:pass) { Thread.pass },
  track(:queue) { queue.pop },
  track(:worker) { $stdout.puts worker.alive? }
]
puts "main ends"
# zr-test: needs fibers
