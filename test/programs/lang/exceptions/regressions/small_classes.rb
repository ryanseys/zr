# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a bareword that is neither local nor method raises" do
  begin
    undefined_bareword_thing
  rescue NameError => e
    puts "caught #{e.class}"
    puts e.message
  end

  class K
    def probe
      maybe_defined_helper
    rescue NameError
      "fallback"
    end
  end
  p K.new.probe

  # a defined bareword still resolves normally
  def real_helper; 42; end
  p real_helper
end

part "a begin rescue answers with the rescue clause s value when" do
  class Resp
    def code = 200
  end
  class Log
    def self.error(msg) = puts(msg)
  end
  def fetch(fail)
    begin
      raise "boom" if fail
      Resp.new
    rescue => e
      Log.error("failed: #{e.message}")
    end
  end
  r = fetch(false)
  puts r ? r.code : -1
  r2 = fetch(true)
  puts r2 ? r2.code : -1
end

part "a block passed on with a bare reaches the object the" do
  class Foo
    def initialize = @value = false
    def set(*names) = @value = true
    def value = @value
  end
  class Crash
    def initialize = yield (@foo = Foo.new)
    def fn = @foo.value
  end
  module App
    def self.fn(&) = Crash.new(&).fn
  end
  raise unless App.fn { _1.set "foo" }
  puts "ok"
end

part "a def level rescue catches the nomethoderror an guard" do
  def show(u)
    label = (u.details || "~")
    puts label
  rescue NoMethodError => e
    puts "caught"
  end
  show(nil)
end

part "a method that scans nil raises nomethoderror rather than" do
  # nil.scan through a helper must compile (it emitted invalid C: an sp_RbVal
  # element assigned into a const char* block-param slot) and raise NoMethodError
  # at run time like CRuby, rather than failing C compilation.
  def wrap(value)
    tokens = tokenize(value)
    tokens.each { |word| }
    :done
  end

  def tokenize(value) = value.scan(/\S+|\n/)

  begin
    wrap(nil)
  rescue NoMethodError
    puts "raised NoMethodError"
  end
  puts "ok"
end

part "an endless range has no maximum and a beginless range no" do
  def t
    yield
  rescue RangeError => e
    e.message
  end
  puts t { (1..).max }
  puts t { (1...).max }
  puts t { (..5).min }
  puts((1..).min)
  r = (10..)
  puts t { r.max }
end

part "array dig raises typeerror when it reaches a value it" do
  def cls; begin; yield; rescue => e; e.class; end; end
  p(cls { [1, [2]].dig(1, 0, 3) })
  p [1, [2]].dig(1, 0)
  p [1, [2, [3]]].dig(1, 1, 0)
  p [[nil]].dig(0, 0, 5)
  p [{a: 7}].dig(0, :a)
end

part "comparable gives a subclass its operators through the it" do
  class Shape
    include Comparable
    def area; raise NotImplementedError; end
    def <=>(other); area <=> other.area; end
  end
  class Rectangle < Shape
    def initialize(w, h); @w = w; @h = h; end
    def area; @w * @h; end
  end
  class Square < Rectangle
    def initialize(s); super(s, s); end
  end
  p(Square.new(4) > Rectangle.new(2, 3))
  p([Rectangle.new(3, 4), Square.new(5)].sort.map(&:area))
end

part "nameerror name is the bareword that could not be resolved" do
  def undef_ref_m005; some_undefined_local_x005; end
  n = begin; undef_ref_m005; rescue => e; e.name; end
  p n
  n2 = begin; some_other_undef; rescue NameError => e; e.name; end
  p n2
end

part "object clone takes freeze and nil refuses it" do
  x = nil
  r = begin; x.clone(freeze: false); rescue => e; e.class; end
  p r
  p x.clone(freeze: true)
  p x.clone
  def pick(b); b ? "hi" : nil; end
  z = pick(true)
  p z.clone(freeze: false)
  o = Object.new
  p o.clone(freeze: false).frozen?
  p o.clone(freeze: true).frozen?
end

part "raise with cause nil cuts the implicit chain and an" do
  def m
    raise "inner"
  rescue
    raise "outer", cause: nil
  end
  begin
    m
  rescue => e
    p e.message
    p e.cause
  end

  # an explicit non-nil cause is still threaded
  def m2
    raise "first"
  rescue => a
    begin
      raise "second"
    rescue
      raise "third", cause: a
    end
  end
  begin
    m2
  rescue => e
    p e.cause.message
  end

  # no cause: keeps the implicit chain
  def m3
    raise "lo"
  rescue
    raise "hi"
  end
  begin
    m3
  rescue => e
    p e.cause.message
  end
end

part "tap hands the block the receiver and answers with the" do
  class Item
    attr_reader :values
    def initialize = @values = ["a"]
    def label
      [].tap do |result|
        result << values.map { _1 }.join(", ")
      end.join(" ")
    end
  end
  raise unless Item.new.label == "a"
  puts "ok"
end
