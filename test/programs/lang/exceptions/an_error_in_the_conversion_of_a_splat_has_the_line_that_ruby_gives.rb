# The conversion of a splat, a double splat or a block argument runs in
# the frame of the code around it, at the line where ruby has it.
class Bad
  def to_a = raise(ArgumentError, "to_a")
  def to_proc = raise(ArgumentError, "to_proc")
  def to_hash = raise(ArgumentError, "to_hash")
end
def f(*, **) = nil
def at
  yield
rescue ArgumentError => e
  puts "#{e.message}: #{e.backtrace_locations[1..2].map { |l| "#{l.lineno} #{l.label}" }.join(" | ")}"
end
b = Bad.new
at do
  f(
    *b
  )
end
at do
  f(
    1,
    2,
    *b,
    3
  )
end
at do
  f(
    1,
    &b
  )
end
at do
  f(
    1,
    **b
  )
end
at do
  self
    .f(
      1,
      *b
    )
end
at do
  self
    .f(
      1,
      &b
    )
end
at do
  [
    1,
    *b
  ]
end
at do
  [
    1,
    *b,
    2
  ]
end
at do
  x = 1,
      *b
end
at do
  a, c =
    1,
    *b
end
class P
  def g(*) = nil
end
class Q < P
  attr_accessor :b
  def g(*)
    super(
      1,
      *b
    )
  end
  def h
    yield(
      1,
      *b
    )
  end
end
q = Q.new
q.b = b
def q.[](*) = 1
def q.[]=(*); end
at { q.g }
at { q.h { } }
at do
  q[
    1,
    *b
  ]
end
at do
  q[
    1,
    *b
  ] = 5
end
at do
  q[
    1,
    *b
  ] += 5
end
at do
  q[
    1,
    *b
  ], z = 5
end
at do
  case 5
  when 4,
       *b
    1
  end
end
def r(b)
  return 1,
    *b
end
at { r(b) }
at do
  loop do
    break 1,
      *b
  end
end
at do
  f(
    1,
    *b,
    k: 1
  )
end
at do
  f(
    1,
    *b,
    &b
  )
end
at do
  {
    a: 1,
    **b
  }
end
def fw(...) = f(1,
  ...)
at { fw(*b) }
at do
  f 1,
    *b
end
at do
  f(
    1,
    a: 1,
    **b
  )
end
at do
  f(
    1,
    a: 1,
    **b, &nil
  )
end
at { q.instance_exec { g(1, **b) } }
class Q
  def kw
    yield(
      1,
      **b
    )
  end
  def sk(*, **)
    1
  end
end
class R < Q
  def sk(*, **)
    super(
      1,
      **b
    )
  end
end
at { q.kw { } }
at { R.new.tap { |x| x.b = b }.sk }
