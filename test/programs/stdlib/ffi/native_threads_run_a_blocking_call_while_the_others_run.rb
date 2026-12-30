# With an OS thread for each thread (ZR_THREADS=native in the .env), a
# blocking FFI call and a Fiddle call run without the GVL: the other
# threads run meanwhile, a callback takes the GVL back, and a kill ends
# the call's sleep. A call that keeps the GVL stops the others. A signal's
# command does not wait for the call. All of this goes on in a child that
# was forked inside a fiber.
require "ffi"
require "fiddle"
require "tempfile"

module C
  extend FFI::Library
  ffi_lib FFI::Library::LIBC
  attach_function :usleep, [:uint], :int, blocking: true
  attach_function :usleep_held, :usleep, [:uint], :int
  attach_function :ualarm, [:uint, :uint], :uint
  callback :compare, [:pointer, :pointer], :int
  attach_function :qsort, [:pointer, :size_t, :size_t, :compare], :void, blocking: true
end

ticks = 0
ticker = Thread.new do
  loop do
    ticks += 1
    sleep 0.005
  end
end
sleep 0.02

before = ticks
C.usleep(200_000)
p ticks - before >= 1 # of about 40: a busy host runs fewer

before = ticks
C.usleep_held(100_000)
p ticks - before <= 1

nap = Fiddle::Function.new(Fiddle::Handle::DEFAULT["usleep"], [Fiddle::TYPE_INT], Fiddle::TYPE_INT)
before = ticks
nap.call(200_000)
p ticks - before >= 1

numbers = [5, 3, 9, 1, 7, 2]
buffer = FFI::MemoryPointer.new(:int, numbers.size)
buffer.write_array_of_int(numbers)
order = proc { |a, b| a.read_int <=> b.read_int }
C.qsort(buffer, numbers.size, 4, order)
p buffer.read_array_of_int(numbers.size)

sleeper = Thread.new { C.usleep(5_000_000) }
sleep 0.1
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
sleeper.kill
sleeper.join
# Below the 5 s of the call, which a kill that waited for it would take.
p sleeper.status, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started < 4

ticker.kill
ticker.join

trap(:ALRM) { raise "signal" }
sleeper = Thread.new { C.usleep(5_000_000) }
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
begin
  C.ualarm(50_000, 0)
  sleeper.join
rescue RuntimeError => e
  p e.message, Process.clock_gettime(Process::CLOCK_MONOTONIC) - started < 4
end

trap(:ALRM, "DEFAULT")
$stdout.flush
Fiber.new do
  child = fork do
    sleeper = Thread.new { C.usleep(20_000) }
    p C.usleep(10_000), sleeper.value
    $stdout.flush
    exit!(true)
  end
  p Process.wait2(child)[1].success?
end.resume

# With no free descriptor for the pipe that wakes the threads, each call
# keeps the GVL, and nothing is written to the standard input instead.
input = Tempfile.create(anonymous: true)
child = fork do
  $stdin.reopen(input)
  Process.setrlimit(:NOFILE, 3)
  threads = Array.new(3) { |i| Thread.new { C.usleep(5_000) + i } }
  p threads.map(&:value)
  $stdout.flush
  exit!(true)
end
p Process.wait2(child)[1].success?, input.size
# zr-test: needs dlopen processes
