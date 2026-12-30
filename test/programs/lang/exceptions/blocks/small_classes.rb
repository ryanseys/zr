# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "block body rescue" do
  r001 = [1, 2].map do |i|
    raise ArgumentError, "x" if i == 1
    i
  rescue ArgumentError
    :handled
  end
  p r001
  r2 = [1, 2].map { |i| begin; raise ArgumentError if i == 1; i; rescue ArgumentError; :h; end }
  p r2
  r3 = [1,2,3].each do |i|
    next if i == 2
  rescue StandardError
    :no
  end
  p r3
  def m3; yield 1; rescue; :caught; end
  p(m3 { |x| x * 2 })
end

part "block tail rescue modifier" do
  # A GNU statement-expression's value is its last statement only when that
  # statement is an EXPRESSION. The statement form of a `rescue` modifier is an
  # if/else over setjmp whose two arms compute the value and drop it, so a block
  # whose tail is one produced a void:
  #
  #   error: void value not ignored as it ought to be
  #
  # The if / case / begin tails were already on the list it was missing from.
  def wrap
    p(yield)
  end

  wrap { 1 rescue 9 }
  wrap { (raise "x") rescue 9 }
  wrap { Integer("101", 2) rescue 9 }
  wrap { Integer("nope") rescue -1 }

  def twice
    [yield, yield]
  end
  p(twice { 2 rescue 0 })

  p [1, 2, 0].map { |d| 10 / d rescue :div0 }
  p ["1", "x"].map { |s| Integer(s) rescue nil }

  # and the tails that already worked, unchanged
  wrap { if true then 1 else 2 end }
  wrap { case 1 when 1 then "one" else "other" end }
  wrap { begin; 5; end }
end

part "proc return ensure raise" do
  # An exception raised inside an `ensure` that runs during a proc-return unwind
  # supersedes the return: it must propagate as a real exception, not be swallowed
  # while the abandoned non-local return is silently resumed.
  def home
    proc {
      begin
        return 1
      ensure
        raise "from ensure"
      end
    }.call
    2
  end
  begin
    puts home
  rescue => e
    puts "rescued: #{e.message}"
  end
end

part "proc return nested ensure" do
  # A nested non-local return that itself runs an ensure -- and so completes a
  # full unwind -- while executing inside an outer proc-return's ensure must not
  # discard the outer return. The outer `return "outer-value"` runs its ensure,
  # which calls inner_ret (whose own proc-return passes an ensure and resolves);
  # the outer return value still has to be delivered.
  def inner_ret
    proc {
      begin
        return 10
      ensure
        puts "  inner ensure"
      end
    }.call
    20
  end
  def outer
    proc {
      begin
        return "outer-value"
      ensure
        x = inner_ret
        puts "ensure ran (#{x})"
      end
    }.call
    "WRONG: fell through"
  end
  puts outer
end

part "proc unknown tail raise" do
  # A proc whose last expression raises (a call to a missing method, or a read
  # of a missing constant) raises that error when called.
  x = [1, "a"].sample
  g = -> { x.no_such_method_here }   # raises NoMethodError
  h = -> { NoSuchConst }             # raises NameError
  begin
    g.call
  rescue Exception => e
    puts e.class
  end
  begin
    h.call
  rescue Exception => e
    puts e.class
  end
  puts "done"
end

part "raise kinds" do
  # `raise` accepts several operand shapes: a message string raises a
  # RuntimeError, an exception class (with an optional message) raises an
  # instance of it, and any NON-exception value is a TypeError.
  def try
    yield
  rescue => e
    puts "#{e.class}: #{e.message}"
  end

  try { raise "boom" }                # RuntimeError: boom
  try { raise ArgumentError, "bad" }  # ArgumentError: bad
  try { raise ArgumentError }         # ArgumentError: ArgumentError
  try { raise 42 }                    # TypeError: exception class/object expected
  try { raise nil }                   # TypeError: exception class/object expected
  try { raise [1, 2] }                # TypeError: exception class/object expected
  try { raise :nope }                 # TypeError: exception class/object expected

  # The operand can be a runtime-typed (poly) value; raise dispatches on its
  # actual class.
  things = ["late", 99]
  try { raise things[0] }             # RuntimeError: late
  try { raise things[1] }             # TypeError: exception class/object expected
end

part "raise with a splat argument reraises the class and" do
  # `raise(*exc)` -- a splat whose element count is a runtime value -- routes
  # through the runtime `Kernel#raise` (optparse's `{|*exc| raise(*exc)}`),
  # rather than the static 0..3-arg form.

  def relay
    yield
  rescue => e
    exc = [ArgumentError, "wrapped: #{e.message}"]
    raise(*exc)
  end
  begin
    relay { raise "orig" }
  rescue ArgumentError => e
    puts e.message
  end
end

part "rescue bind in lambda proc body" do
  # `rescue => e` inside a lambda / proc body binds `e` as a body-local
  # exception, and `#{e.message}` interpolates the message String. The
  # test prints inside the body, so it does not depend on the value that
  # the call returns.
  lambda { begin; raise "a"; rescue => e; puts "got #{e.message}"; end }.call
  proc { begin; raise "boom"; rescue => e; puts "p #{e.message} (#{e.class})"; end }.call

  # Same construct, stored then called.
  f = lambda { begin; raise "late"; rescue => e; puts "f: #{e.message}"; end }
  f.call

  # A non-raising path through the body runs too.
  g = proc { begin; puts "no raise"; rescue => e; puts "unreached #{e.message}"; end }
  g.call
end

part "yielding call in rescue expr" do
  def wrap001
    yield
  end
  r001 = (begin; wrap001 { raise ArgumentError, "d" }; rescue => e001; 0; end); p r001
  r002 = (begin; wrap001 { 5 }; rescue => e; 0; end); p r002
  def w2; yield; end
  r003 = begin; w2 { raise "z" }; rescue => e; :c; end; p r003
  def w3(a); yield a; end
  r004 = (begin; w3(2) { |x| raise ArgumentError if x == 2; x }; rescue ArgumentError; :r; end); p r004
end
