# `$~` and `$_` that a Fiber's or a Thread's own block sets belong to
# that stack, not to the method that made the block (rb_fiber_start
# sets ec->root_lep to the block's lep, so the block's svars go to
# ec->root_svar). test_fiber.rb's test_separate_lastmatch.
def in_a_fiber
  /a/ =~ "a"
  inner = nil
  Fiber.new do
    p $~                      # the fiber starts with no match
    /b/ =~ "b"
    inner = $~
    [1].each { /c/ =~ "c" }   # a block in the fiber's block shares its $~
    p $~[0]
  end.resume
  [inner[0], $~[0]]
end
p in_a_fiber

def in_a_thread
  /a/ =~ "xa"
  Thread.new { /t/ =~ "t"; $~[0] }.value.then { [_1, $~[0]] }
end
p in_a_thread

def two_resumes
  /a/ =~ "a"
  f = Fiber.new do
    /b/ =~ "b"
    Fiber.yield
    $~[0]                     # still the fiber's own match
  end
  f.resume
  /z/ =~ "z"
  [f.resume, $~[0]]
end
p two_resumes

# A proc called after its method returned still reads that method's $~.
def made
  /m/ =~ "m"
  proc { $~[0] }
end
p made.call

# A block that a method gives to a Fiber made elsewhere keeps the
# method's $~ only while it runs on the method's stack.
def handed(&blk) = Fiber.new(&blk).resume
def caller_side
  /q/ =~ "q"
  [handed { $~ }, $~[0]]
end
p caller_side

# The match of a block that the method made elsewhere is the method's, in
# the fiber too, and so is the one of an Enumerator's block, which runs in
# a block of the core library on its fiber.
def another_call(depth, match = nil, look = nil)
  "zo" =~ /o+/
  if depth == 0
    r = Fiber.new do
      "foo" =~ /o+/
      mine = $~[0]
      match.call("foooo")
      [mine, $~[0], look.call[0]]
    end.resume
    return [*r, $~[0]]
  end
  r = another_call(0, proc { |s| s =~ /o+/ }, proc { $~ })
  [*r, $~[0]]
end
p another_call(1)

def with_next
  "zo" =~ /o+/
  e = Enumerator.new { |y| y << $~[0]; "foo" =~ /o+/; y << $~[0] }
  [e.next, $~[0], e.next, $~[0]]
end
p with_next

# A Binding of the fiber's scope uses the fiber's match, and one of
# another scope its own.
def bound(s) = (s =~ /o+/; binding)
def bindings
  "zo" =~ /o+/
  mine = binding
  other = bound("fooo")
  r = Fiber.new do
    "foo" =~ /o+/
    [mine, other].map { |b| b.eval("$~")[0] }
  end.resume
  [*r, $~[0]]
end
p bindings

# It keeps the numbers of its locals too, while other code runs.
def floats(n)
  gen = Fiber.new do
    x = 0.5
    loop { x = Fiber.yield(x * 2.0) + x }
  end
  y = gen.resume
  n.times { |i| y += gen.resume(y + i) }
  y
end
p floats(6)
# zr-test: needs fibers
