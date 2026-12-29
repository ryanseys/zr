# `redo` starts the block again also from inside an argument, an element,
# a piece of a string or an assignment's value, where some values of the
# expression are already there.
def two(a, b) = [a, b]
n = 0
p([1].map { |x| n += 1; two(x, (redo if n < 3; n)) })
n = 0
p([1].map { |x| n += 1; [x, (redo if n < 3; n), 4] })
n = 0
p([1].map { |x| n += 1; "#{x}#{redo if n < 3; n}" })
n = 0
p([1].map { |x| n += 1; { x => (redo if n < 3; n) } })
n = 0
[1].each { |x| n += 1; a, b = x, (redo if n < 3; n); p [a, b] }
n = 0
[1].each { |x| n += 1; begin; two(1, (redo if n < 3; n)); ensure; p [:ensure, n]; end }
i = 0
while i < 2
  i += 1
  n += 1
  p two(i, (redo if n < 6; n))
end
n = 0
[1].each { |x| n += 1; two(1, begin; redo if n < 3; n; ensure; p [:inner, n]; end) }
n = 0
[1].each { |x| n += 1; two(*[1], *(redo if n < 3; [n])).then { |v| p v } }
n = 0
[1].each { |x| n += 1; x.then { |y| two(y, y) } + two(1, begin; raise "x"; rescue; redo if n < 3; n; end); p n }

# A block that a `break` also leaves, in a method that does nothing else.
def once_more
  i = 0
  1.times do
    break if i > 1
    i += 1
    two(1, (redo if true; 2))
  end
  i
end
p once_more
