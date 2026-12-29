# `$~` lives in the scope of the method that a block is written in. A
# Proc of the block sees the match of its last call after the method
# returned, and on another stack (a Thread's or a Fiber's), as the
# method's other blocks do.
def scope
  pr = proc do |s|
    s =~ /(.)(.)?/ if s
    $~ && $~[0]
  end
  Thread.new do
    pr.("x")
    p pr.(nil)
  end.join
  pr
end
later = scope
later.("z")
p later.(nil)
p $~

def groups
  setter = ->(s) { s =~ /(\w)(\d)/ }
  reader = -> { [$1, $2, Regexp.last_match&.pre_match] }
  [setter, reader]
end
setter, reader = groups
setter.("ab3")
p reader.()

def nested
  outer = proc do
    inner = proc { |s| s =~ /n(.)/ if s; $1 }
    inner
  end
  outer.call
end
inner = nested
inner.("no")
p inner.(nil)

def in_fiber
  pr = proc { |s| s =~ /f(.)/ if s; $~&.[](1) }
  Fiber.new { pr.("fz") }.resume
  [pr.(nil), $~&.[](0)]
end
p in_fiber

# Each call of the method has its own `$~`.
first = scope
second = scope
first.("a")
p second.(nil), first.(nil)

# Neither do two calls that both run: a block that the outer one made
# sets the `$~` and `$_` of the outer one, whatever calls the block.
def text(match) = match.is_a?(MatchData) ? match[0] : match
def levels(depth, prev = nil, seen = [])
  if depth == 0
    prev.call
    return seen << text($~)
  end
  levels(depth - 1, -> { [3].each { ("o" * depth) =~ /o+/ } }, seen)
  seen << text($~)
end
p levels(3)
def core(depth, prev = nil, seen = [])
  if depth == 0
    prev.call
    return seen << text($~) << $_
  end
  core(depth - 1, proc { "foo".gsub(/o+/) { "a" } }, seen)
  seen << text($~)
  core(0, proc { %w[e ee].grep(/e{2}/); $_ = "line" }, seen)
  seen << text($~) << $_
end
p core(1)
def yields(depth)
  return (yield; text($~)) if depth == 0
  inner = yields(depth - 1) { [1].each { "foo" =~ /o+/ } }
  [inner, text($~)]
end
p yields(2)

# A Binding has the `$~` of its own call too, also after that returned.
def bindings(depth, outer = nil)
  if depth == 0
    "zoo" =~ /o+/
    return [$~, outer.eval("$~"), eval("$~", outer), eval("$~")].map { text(_1) }
  end
  "foooo" =~ /o+/
  bindings(depth - 1, binding)
end
p bindings(1)
def bound(s) = (s =~ /o+/; binding)
one = bound("foo")
two = bound("fooooo")
one.eval('"xo" =~ /o/')
p text(one.eval("$~")), text(two.eval("$~")), $~
# zr-test: needs fibers
