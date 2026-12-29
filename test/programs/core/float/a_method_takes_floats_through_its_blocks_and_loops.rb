# Loops over Floats: the inline blocks of each, times, map and the like
# have locals of their own, and a block that is not inline reads and writes
# the locals of its method.

Body = Struct.new(:x, :v, :mass)

def energy(bodies)
  e = 0.0
  bodies.each_with_index do |b, i|
    half = 0.5 * b.mass
    e += half * b.v * b.v
    (i + 1).upto(bodies.size - 1) do |j|
      other = bodies[j]
      d = b.x - other.x
      e -= (b.mass * other.mass) / Math.sqrt(d * d)
    end
  end
  e
end

def advance(bodies, dt)
  i = 0
  n = bodies.size
  while i < n
    b = bodies[i]
    j = i + 1
    while j < n
      o = bodies[j]
      dx = b.x - o.x
      dist = Math.sqrt(dx * dx + 0.01)
      mag = dt / (dist * dist * dist)
      b.v -= dx * o.mass * mag
      o.v += dx * b.mass * mag
      j += 1
    end
    i += 1
  end
  bodies.each { |body| body.x += dt * body.v }
end

bodies = [Body.new(0.0, 0.1, 10.0), Body.new(1, 0.5, 2), Body.new(3.5, -0.25, 1.5)]
p energy(bodies)
50.times { advance(bodies, 0.01) }
p bodies.map(&:to_a), energy(bodies)

def sums(rows)
  total = 0.0
  best = nil
  rows.each do |row|
    s = 0.0
    row.each { |v| s += v * 1.5 }
    best = s if best.nil? || s > best
    total += s
    next if s < 0.0
    total += 0.5
  end
  [total, best]
end
p sums([[1, 2.5], [], [-3.0, 1e300, -1e300], [-7]])

def broken(values)
  acc = 1.0
  at = values.each do |v|
    t = acc * v
    break t if t > 50.0
    if t == 6.0
      v = 9
      acc += 0.5
      redo
    end
    acc = t
  end
  [at, acc]
end
p broken([2, 3.0, 4]), broken([2.0, 10, 100])

# The block's locals start anew each time.
def anew(n)
  out = []
  n.times do |i|
    x = 1.5 * i if i.even?
    out << x
    x = (x || 0) + 0.25
    out << x
  end
  out
end
p anew(4)

def captured(n)
  x = 1.0
  y = 0.0
  add = ->(by) { x += by }
  n.times do |i|
    y += x * 0.5
    add.(i * 0.25)
  end
  [x, y, add.(1), x]
end
p captured(5)

def yields
  a = 1.5
  a *= yield(a * 2.0)
  a -= yield(a)
  a
end
p(yields { |v| v + 1 }, yields { |v| v.to_i })

def mandelbrot(w, h)
  (0...h).map do |row|
    ci = 2.0 * row / h - 1.0
    (0...w).map do |col|
      cr = 2.0 * col / w - 1.5
      zr = zi = 0.0
      n = 0
      while n < 40
        t = zr * zr - zi * zi + cr
        zi = 2.0 * zr * zi + ci
        zr = t
        break if zr * zr + zi * zi > 4.0
        n += 1
      end
      " .:-=+*#%@"[n / 4] || "@"
    end.join
  end
end
puts mandelbrot(40, 16)

def fibers(n)
  gen = Fiber.new do
    x = 0.5
    loop { x = Fiber.yield(x * 2.0) + x }
  end
  y = gen.resume
  n.times { |i| y += gen.resume(y + i) }
  y
end
p fibers(6)

def binding_of(a)
  x = a * 2.0
  b = binding
  x += 1.0
  b.local_variable_set(:x, b.local_variable_get(:x) * 10)
  [x, b.eval("x + a"), b.local_variables]
end
p binding_of(0.75)
