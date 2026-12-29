# The method keeps these locals as plain doubles. A String command that
# interrupts it still finds them as Floats, each with its last value.
def run(a)
  x = a * 2.0
  big = a * 1.0e300
  unset = 1.5 if a > 100
  i = 0
  while i < 4
    x += 0.5
    big *= 2.0
    Process.kill(:USR1, Process.pid) if i == 2
    i += 1
  end
  [x, big, unset]
end

trap("USR1", "$seen = [x, big, unset, i, a, [x.class, big.class]]")
p run(1.25), $seen
p run(3), $seen
# zr-test: needs processes
