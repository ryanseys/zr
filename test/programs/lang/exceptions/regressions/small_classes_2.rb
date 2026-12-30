# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a keyword argument keeps its default when only positional" do
  class Crash
    attr_reader :ivar
    def fn(*opts, ivar: false)
      @ivar = ivar
    end
  end
  c = Crash.new
  c.fn("foo", "bar")
  raise if c.ivar
  puts "ok"
end

part "a local first assigned inside an if that never runs reads" do
  def value(assign)
    param = "x" if assign
    param
  end

  raise "FAIL" unless value(false).nil?
  p value(false)
  p value(true)
  x = "set" if false
  p x
  p x.nil?
end

part "float divmod raises floatdomainerror for infinity and nan" do
  def t
    yield
  rescue FloatDomainError => e
    e.message
  end
  puts t { (1.0/0.0).divmod(2) }
  puts t { (-1.0/0.0).divmod(2) }
  puts t { (0.0/0.0).divmod(2) }
  p (7.5).divmod(2)
  p (7.5).divmod(2.5)
  p (-7.5).divmod(2)
end
