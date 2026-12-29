# A Fiber that belonged to a thread that ended is dead: it cannot be
# resumed, and what it holds is still an object. The fiber of a thread
# that runs belongs to that thread.
Thread.report_on_exception = false
def t(name)
  v = begin
    yield
  rescue StandardError => e
    "#{e.class}: #{e.message}"
  end
  puts "#{name}: #{v.inspect}".gsub(/0x\h+/, "0x")
end

root = Thread.new { Fiber.current }.value
t("inspect") { root.inspect }
t("alive") { root.alive? }
t("resume") { root.resume }
t("transfer") { root.transfer }
t("raise") { root.raise("x") }
t("kill") { root.kill }
t("blocking") { root.blocking? }
t("backtrace") { root.backtrace }
t("backtrace_locations") { root.backtrace_locations }
t("storage") { root.storage }
made = Thread.new { Fiber.new { Fiber.yield 1; 2 } }.value
t("made inspect") { made.inspect.sub(/ \S+:\d+/, "") }
t("made alive") { made.alive? }
t("made resume") { made.resume }
t("made transfer") { made.transfer }
t("made raise") { made.raise("x") }
t("made kill") { made.kill }
half = Thread.new { f = Fiber.new { Fiber.yield 1; 2 }; f.resume; f }.value
t("half alive") { half.alive? }
t("half resume") { half.resume }
t("half transfer") { half.transfer }
t("half raise") { half.raise("x") }
t("half kill") { half.kill }
t("half backtrace") { half.backtrace&.size }
cur = Fiber.current
t("main fiber from thread") { Thread.new { cur.resume }.value }
t("main fiber transfer from thread") { Thread.new { cur.transfer }.value }
t("main fiber raise from thread") { Thread.new { cur.raise("q") }.value }
t("main fiber alive from thread") { Thread.new { cur.alive? }.value }
q = Queue.new
live = Thread.new { q << Fiber.current; sleep }
lf = q.pop
t("live root resume") { lf.resume }
t("live root transfer") { lf.transfer }
t("live root raise") { lf.raise("x") }
t("live root inspect") { lf.inspect }
live.kill
t("live root after kill, not joined") { live.join; lf.inspect }
t("killed root resume") { lf.resume }
e = Thread.new { x = [1, 2, 3].each; x.next; x }.value
t("enum next") { e.next }
t("enum peek") { Thread.new { e.next; e.peek }.value }
t("enum again") { e.next }
GC.start
t("after gc") { [root.alive?, made.alive?, half.alive?] }
th = Thread.new { Thread.current.kill; 5 }
t("killed value") { th.value }
th = Thread.new { Fiber.new { Thread.current.kill }.resume; 5 }
t("killed in fiber value") { th.value }
th = Thread.new { Fiber.new { Thread.exit }.resume; 5 }
t("exit in fiber value") { th.value }
th = Thread.new { Fiber.new { raise "deep" }.resume; 5 }
t("raise in fiber value") { th.value }
fs = Thread.new { a = Fiber.new { b = Fiber.new { Fiber.yield 5 }; b.resume; Fiber.yield b }; [a, a.resume] }.value
t("nested") { fs.map(&:alive?) }
t("nested resume") { fs[1].resume }
f = Fiber.new { Thread.new { f.alive? }.value }
t("fiber in thread in fiber") { f.resume }
f = Fiber.new { Thread.new { f.resume }.value }
t("resume resuming from thread") { f.resume }
# zr-test: needs fibers
