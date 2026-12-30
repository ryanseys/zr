# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "begin else value" do
  # The value of `begin ... rescue ... else ... end`: the else clause's on
  # success (including an empty else), the rescue arm's on an exception, in
  # expression and method-tail position and inside a block. CRuby generated
  # the expectations.
  a = begin; :body; rescue; :r; else; false; end
  p a
  b = begin; :body; rescue; :r; else; 3; end
  p b
  c = begin; 1; rescue; 2; else; nil; end
  p c
  d = begin; 1; rescue; 2; else; 42; end
  p d
  e = begin; "s"; rescue; "r"; else; "e"; end
  p e
  f = begin; raise "x"; rescue; :r; else; :e; end
  p f
  def g; begin; 1; rescue; 2; else; false; end; end
  p g
  h = begin; 1; rescue; 2; else; 7; ensure; 99; end
  p h
  i = begin; :body; rescue; :r; end
  p i
  def j(n)
    begin
      Integer(n)
    rescue ArgumentError
      :bad
    else
      [n, true]
    end
  end
  p j("1")
  p j("x")
  k = [1, 2].map { |v| begin; v; rescue; 0; else; v.to_s; end }
  p k
  m = begin; 1; rescue; 2; else; end
  p m
  def n; begin; :x; rescue; :r; else; end; end
  p n
end

part "call arg valueless" do
  # An argument with no value -- an unresolved call, which lowers to a raise --
  # sitting in a non-final position beside another side-effecting argument. The
  # argument-sequencing pass has nothing to sequence it into: a valueless
  # expression has no C storage, and it does not return, so no sibling can
  # observe it. Left to the argument slot, it coerces to the parameter's type.

  def join(a, b)
    a.to_s + b
  end

  key = "sid"
  begin
    puts join(nil.missing_method, "cookie." + key)
  rescue NoMethodError
    puts "raised"
  end
end

part "exception inspect" do
  class SubIns < StandardError; end
  p(SubIns.new("m").inspect)
  i = SubIns.new("m").inspect
  p i
  p(RuntimeError.new("m").inspect)
  p(StandardError.new.inspect)
  p(SubIns.new.inspect)
  begin
    raise SubIns, "z"
  rescue => e
    p e.inspect
  end
  p [RuntimeError.new("boxed")].first.inspect

  # A `to_s` that gives no String, or an object whose own `to_s` gives none:
  # inspect shows the address form (rb_obj_as_string).
  class Odd < StandardError
    def initialize(text) = @text = text
    def to_s = @text
  end
  module Odder
    def self.to_s = 5
  end
  [5, nil, Odder, :"a\nb"].each { |text| puts Odd.new(text).inspect.sub(/0x\h+/, "0x") }
end

part "exception new nil message" do
  # `Exception.new(nil)`: nil is not a message, so the class name answers, the
  # way the no-argument form does; an empty String is a message.
  p RuntimeError.new(nil).message
  p KeyError.new(nil).message
  p StandardError.new(nil).to_s
  p RuntimeError.new("").message
  p RuntimeError.new.message
  p RuntimeError.new("real").message
  class MyErr < StandardError; end
  p MyErr.new(nil).message
  p MyErr.new("m").message
  begin
    raise RuntimeError, nil
  rescue => e
    p e.message
  end
end

part "isa namespaced exception collision" do
  # `is_a?` against a namespaced exception class answers true, also when
  # another module holds a class of the same leaf name. is_a?, kind_of? and
  # instance_of? agree with `rescue` and #ancestors. The shape comes from
  # net/http, where Timeout::Error sits beside URI::Error.
  module A
    class Error < StandardError; end
    class Sub < Error; end
  end

  module B
    class Error < RuntimeError; end
    class Sub < Error; end
  end

  a = A::Sub.new("x")
  b = B::Sub.new("x")

  # Each answers its own namespace's parent...
  p a.is_a?(A::Error)
  p b.is_a?(B::Error)
  # ...and not the other one's, which shares the leaf name.
  p a.is_a?(B::Error)
  p b.is_a?(A::Error)

  # The builtin grandparents still answer, and they differ between the two.
  p a.is_a?(StandardError)
  p b.is_a?(RuntimeError)
  p a.is_a?(RuntimeError)

  # instance_of? goes through the same name, and is exact.
  p a.instance_of?(A::Sub)
  p a.instance_of?(A::Error)

  # ancestors was never wrong; pinned so the two cannot drift apart.
  p A::Sub.ancestors.take(3).map(&:to_s)
  p B::Sub.ancestors.take(3).map(&:to_s)

  # rescue was never wrong either.
  begin
    raise A::Sub, "boom"
  rescue B::Error
    puts "WRONG namespace"
  rescue A::Error => e
    puts "rescued: #{e.class}"
  end
end

part "modifier rescue standard error" do
  # A modifier rescue catches StandardError and its descendants only, the way the
  # full begin/rescue form does. This arm caught everything, so a subclass of
  # Exception was swallowed.
  class NotStd < Exception; end
  class Std < StandardError; end

  p((raise(Std, "s") rescue "caught-std"))
  p((raise("plain") rescue "caught-runtime"))
  p((raise(ArgumentError, "a") rescue "caught-arg"))

  # a non-StandardError passes straight through the modifier rescue
  r = begin
    (raise(NotStd, "x") rescue "should-not-catch")
  rescue Exception => e
    [e.class.to_s, e.message]
  end
  p r

  # and an explicit rescue of it still catches
  s = begin
    raise NotStd, "y"
  rescue NotStd => e2
    e2.message
  end
  p s
end

part "nomethod scalar slot" do
  # A call to a method that the receiver does not have, in a position that
  # expects a scalar value. The call raises NoMethodError at runtime, as in
  # CRuby.
  class CommentRow
    def created_at; "2020-01-01"; end
  end
  class StoryRow
    def created_at; "2021-02-02"; end
  end
  class Wrap
    def initialize(note); @note = note; end
    def render
      s = @note.created_at.strftime("%Y")
      s.to_s
    end
  end
  begin
    puts Wrap.new(CommentRow.new).render
  rescue NoMethodError
    puts "NoMethodError"
  end
end

part "raise with a bare class runs the classs own initialize" do
  # `raise E` must CONSTRUCT via `E.new` -- running defaults and `super`
  # -- rather than short-cutting the message to the class name. The
  # class-name default lives in the prelude's `Exception#to_s`.

  class E < StandardError
    def initialize(m = "def")
      super
    end
  end
  class F < StandardError
    def initialize(m = "dd")
      super("wrapped: #{m}")
    end
  end
  class G < StandardError; end

  begin; raise E; rescue => e; p e.message; end
  begin; raise E, "x"; rescue => e; p e.message; end
  begin; raise E.new; rescue => e; p e.message; end
  begin; raise F; rescue => e; p e.message; end
  begin; raise G; rescue => e; p e.message; end
  begin; raise StandardError; rescue => e; p e.message; end
end

part "rescue widens nil local to exception" do
  def f
    raised = nil
    begin
      raise NotImplementedError, "boom"
    rescue NotImplementedError => e
      raised = e
    end
    raised
  end

  puts f.inspect
end

part "unresolved call raises" do
  def id(x); x; end
  begin
    id({}).no_such_method_xyz
    puts "not reached"
  rescue NoMethodError => e
    puts e.class
  end
  begin
    r = id(nil).no_such_method_abc
    puts r.inspect
  rescue NoMethodError => e
    puts e.class
  end
  puts "after"
end

part "void value in value position" do
  # A method that always raises never returns a value. Its result can still
  # sit in value position -- assigned to a local or passed as an argument.
  # That use never runs, because the call raises first.

  def boom
    raise "always raises"
  end

  def sink(x)
    x.to_s
  end

  def use_arg
    sink(boom)        # boom never returns; arg in value position
  end

  def use_local
    v = boom          # boom never returns; local in value position
    v.to_s
  end

  # Never executed (CRuby never raises), but all must AOT-compile -- including
  # a void value handed straight to puts / print / p.
  if false
    use_arg
    use_local
    puts boom
    print boom
    p boom
  end
  puts "ok"
end
