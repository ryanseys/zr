# A thread's or a fiber's block with `**nil` refuses the keywords that
# new or resume was given. The error has no place in the program.
Thread.report_on_exception = false
def show(name)
  yield
rescue ArgumentError => e
  puts "#{name}: #{e.message} #{e.backtrace.size}"
end

none = ->(**nil) { 1 }
def refuses(**nil) = 2
show("thread of a method") { Thread.new(k: 1, &method(:refuses)).join }
show("thread of a lambda") { Thread.new(k: 1, &none).join }
show("fiber of a lambda") { Fiber.new(&none).resume(k: 1) }
show("fiber of a method") { Fiber.new(&method(:refuses)).resume(k: 1) }
show("with none") { p Thread.new(&none).value, Fiber.new(&none).resume }
# zr-test: needs fibers
