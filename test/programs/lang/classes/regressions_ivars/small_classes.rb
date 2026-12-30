# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a chained ivar assignment of a call result sets every" do
  # A chained assignment `@a = @b = expr` with a call on the right sets
  # every ivar in the chain to the result, also when the ivars held
  # Strings before and the result is an Integer.

  class T_issue235_chain_tail_widening_C
    def initialize
      @a = "hello"
      @b = "world"
    end

    def make_int
      42
    end

    # A method call on the right, not a literal.
    def reset_call
      @a = @b = make_int
    end

    # A chain of three, with a call on the right.
    def reset_three(c)
      @a = @b = @c = c.length
    end

    def show
      puts @a
      puts @b
    end
  end

  c = T_issue235_chain_tail_widening_C.new
  c.reset_call
  c.show                  # 42 / 42

  c2 = T_issue235_chain_tail_widening_C.new
  c2.reset_three("ab")
  c2.show                 # 2 / 2

  # reset_three also sets @c, which no code reads.
  puts "ok"
end

part "a multiple assignment in initialize sets every ivar it" do
  class MyClass
    def initialize
      @foo, @bar = nil, nil
      @x, @y = 1, 2
    end
    def vals = [@foo, @bar, @x, @y]
  end
  p MyClass.new.vals

  class C2
    def initialize
      @a, @b, @c = "p", "q", "r"
    end
    def read = [@a, @b, @c]
  end
  p C2.new.read
end

part "attr defines the reader alone" do
  class C001
    attr :x
    def initialize; @x = 5; end
  end
  p(C001.new.x)
end

part "empty hash ivar string value" do
  # An ivar set to `{}` takes later `@h[k] = "string"` writes. A read
  # gives back the String, and a missing key gives nil.

  class T_empty_hash_ivar_string_value_Sources
    def initialize
      @file_sources = {}
      @current_file = "a.rb"
    end

    def add(source)
      @file_sources[@current_file] = source if @current_file
    end

    def lookup(name)
      @file_sources[name]
    end
  end

  s = T_empty_hash_ivar_string_value_Sources.new
  s.add("body")
  puts s.lookup("a.rb")        # body
  puts s.lookup("missing")     # (empty line — a missing key gives nil)

  # Integer keys with String values.
  class T_empty_hash_ivar_string_value_IntKeyed
    def initialize; @h = {}; end
    def put(k, v); @h[k] = v; end
    def get(k); @h[k]; end
  end

  ik = T_empty_hash_ivar_string_value_IntKeyed.new
  ik.put(7, "seven")
  ik.put(42, "forty-two")
  puts ik.get(7)               # seven
  puts ik.get(42)              # forty-two
end

part "init locals" do
  # Locals inside `initialize` work as in any other method.

  class T_init_locals_Test
    attr_reader :a
    def initialize
      x = 1
      @a = x
    end
  end

  class T_init_locals_Sum
    attr_reader :total
    def initialize(n)
      s = 0
      i = 0
      while i < n
        s = s + i
        i = i + 1
      end
      @total = s
    end
  end

  class T_init_locals_Compound
    attr_reader :result
    def initialize(x, y)
      a = x * 2
      b = y + 1
      @result = a + b
    end
  end

  t = T_init_locals_Test.new
  puts t.a              # 1

  s = T_init_locals_Sum.new(5)
  puts s.total          # 10

  c = T_init_locals_Compound.new(3, 4)
  puts c.result         # 11
end

part "ivar and write basic" do
  class T_ivar_and_write_basic_T
    def initialize
      @ready = false
      @count = 0
    end

    def maybe_inc
      @ready &&= step
    end

    def arm
      @ready = true
    end

    def step
      @count += 1
      true
    end

    def state
      "ready=#{@ready} count=#{@count}"
    end
  end

  t = T_ivar_and_write_basic_T.new
  puts t.state
  t.maybe_inc
  puts t.state
  t.arm
  puts t.state
  t.maybe_inc
  puts t.state
  t.maybe_inc
  puts t.state
end

part "ivar c keyword" do
  # Test: an ivar can have a keyword name (`@if`), and `@iv_if` is a different ivar.

  class T_ivar_c_keyword_KeywordIvar
    def initialize
      @if = 40
      @iv_if = 1
    end

    def value
      @if + @iv_if + 1
    end
  end

  puts T_ivar_c_keyword_KeywordIvar.new.value
end

part "multi write ivar widening" do
  class T_multi_write_ivar_widening_Pair
    def initialize(a, b)
      @x, @y = [a, b]
    end
    attr_reader :x, :y
  end

  p = T_multi_write_ivar_widening_Pair.new("hello", "world")
  puts p.x
  puts p.y
end

part "nil ivar no predicate stays scalar" do
  # The optcarrot APU::Pulse shape: an ivar initialized to `nil` and
  # later used only in Integer arithmetic (no `.nil?` read anywhere on
  # it). `@freq = (@wave_length + 1) * 2 * @fixed` and the later
  # arithmetic on `@timer` and `@step` give the right Integers.

  class T_nil_ivar_no_predicate_stays_scalar_APUFake
    def initialize
      @wave_length = nil
      @fixed = 1
      @freq = 0
      @timer = 0
      @step = 0
    end

    def configure(n)
      @wave_length = n
      @freq = (@wave_length + 1) * 2 * @fixed
      @timer = @freq
    end

    def step!
      @step = (@step + 1) & 7
      @timer += @freq
      @step
    end

    def report
      @step.to_s + "," + @timer.to_s
    end
  end

  a = T_nil_ivar_no_predicate_stays_scalar_APUFake.new
  a.configure(3)
  puts a.report
  a.step!
  a.step!
  puts a.report
end

part "no attr write shortcut complex" do
  # `def x=(v); @x = v * 2; end` looks like an attr_writer at first glance
  # (single InstanceVariableWriteNode body) but the assignment value is a
  # computation, not a bare param reference. So `c.doubled = 5` runs the
  # method body, and the `* 2` makes the ivar 10.

  class T_no_attr_write_shortcut_complex_C
    def initialize
      @doubled = 0
    end

    def doubled=(v)
      @doubled = v * 2
    end

    def get_doubled
      @doubled
    end
  end

  c = T_no_attr_write_shortcut_complex_C.new

  c.doubled = 5
  puts c.get_doubled    # 10  (5 * 2)

  c.doubled = -7
  puts c.get_doubled    # -14

  puts "done"
end

part "no attr write shortcut multi" do
  # `obj.x = v` must dispatch to `def x=(v)` when x= is not a registered
  # attr_writer. The multi-statement body runs, with its side effect on
  # another ivar.

  class T_no_attr_write_shortcut_multi_C
    attr_accessor :real

    def initialize
      @real = 0
      @logged = ""
    end

    # Multi-statement writer. Side-effects on a *different* ivar so we can
    # tell whether the def actually ran.
    def logged=(v)
      @logged = "set:" + v
      @real = v.length
    end

    def get_logged
      @logged
    end
  end

  c = T_no_attr_write_shortcut_multi_C.new

  # attr_accessor path: writes the ivar.
  c.real = 7
  puts c.real           # 7

  # Multi-statement def x=: the method body runs.
  c.logged = "hello"
  puts c.get_logged     # set:hello
  puts c.real           # 5  (overwritten by the side effect)

  puts "done"
end

part "poly hash literal from ivar" do
  # A method returns `{ key: @x, ... }`, where one writer sets `@x` to
  # an Integer and another sets it to a String. The Hash literal holds
  # the ivar value, whatever its class.

  class T_poly_hash_literal_from_ivar_C
    def initialize
      @x = 0
    end
    def write_str(s)
      @x = s
    end
    def hash_of_x
      { key: @x }
    end
  end

  c = T_poly_hash_literal_from_ivar_C.new
  c.write_str("hello")
  puts c.hash_of_x.size       # 1
  puts c.hash_of_x.has_key?(:key)  # true

  # Multiple sym-keyed entries, all from ivars of mixed classes.
  class T_poly_hash_literal_from_ivar_D
    def initialize
      @a = 0
      @b = 0
    end
    def write(sa, sb)
      @a = sa
      @b = sb
    end
    def attrs
      { a: @a, b: @b }
    end
  end

  d = T_poly_hash_literal_from_ivar_D.new
  d.write("alpha", "beta")
  puts d.attrs.size           # 2
  puts d.attrs.has_key?(:a)   # true
  puts d.attrs.has_key?(:c)   # false
end

part "poly recv ivar narrow drops unrelated" do
  # `@worker.run(item)` calls `run` on the Worker or Other object in the
  # ivar. An unrelated class also defines `run`, but no code makes one
  # or puts one in the ivar. So the call returns a String, and
  # File.write writes it.

  class T_poly_recv_ivar_narrow_drops_unrelated_Worker
    def run(item)
      item + ""
    end
  end

  class T_poly_recv_ivar_narrow_drops_unrelated_Other < T_poly_recv_ivar_narrow_drops_unrelated_Worker
    def run(item)
      item + "!"
    end
  end

  # T_poly_recv_ivar_narrow_drops_unrelated_Unrelated has no relation to
  # T_poly_recv_ivar_narrow_drops_unrelated_Worker.
  # Never instantiated, never assigned to a T_poly_recv_ivar_narrow_drops_unrelated_Pool@worker slot.
  # Its `run` has zero formal args and returns an Integer.
  class T_poly_recv_ivar_narrow_drops_unrelated_Unrelated
    def run
      1
    end
  end

  class T_poly_recv_ivar_narrow_drops_unrelated_Pool
    attr_accessor :worker
    def initialize(w); @worker = w; end
    def go(item, path)
      File.write(path, @worker.run(item))
      0
    end
  end

  T_poly_recv_ivar_narrow_drops_unrelated_Pool.new(T_poly_recv_ivar_narrow_drops_unrelated_Worker.new).go("a", "spinel_poly_recv_ivar_narrow_a.txt")
  T_poly_recv_ivar_narrow_drops_unrelated_Pool.new(T_poly_recv_ivar_narrow_drops_unrelated_Other.new).go("b", "spinel_poly_recv_ivar_narrow_b.txt")
  puts File.read("spinel_poly_recv_ivar_narrow_a.txt")
  puts File.read("spinel_poly_recv_ivar_narrow_b.txt")
  File.delete("spinel_poly_recv_ivar_narrow_a.txt")
  File.delete("spinel_poly_recv_ivar_narrow_b.txt")
end

part "sym keyed hash ivar value" do
  # A `{ sym_key: <ivar-or-param> }` hash literal whose values are NOT
  # string literals -- ivars, params, method-call results. A read by
  # key gives the String value.
  #
  # Coverage:
  #   - a Symbol-keyed Hash with a value from an ivar.
  #   - a Symbol-keyed Hash with a value from a method param.
  #   - an attributes Hash with a value from a method call.

  class T_sym_keyed_hash_ivar_value_Foo
    attr_reader :title

    def initialize
      @title = "hello"
    end

    def attributes
      { title: @title }
    end

    def with_extra(more)
      { title: @title, extra: more }
    end
  end

  f = T_sym_keyed_hash_ivar_value_Foo.new
  puts f.attributes[:title]       # hello
  puts f.with_extra("world")[:extra]  # world

  class T_sym_keyed_hash_ivar_value_Bar
    def initialize
      @body = "lorem"
    end

    def to_h
      { body: @body, len: @body.length.to_s }
    end
  end

  b = T_sym_keyed_hash_ivar_value_Bar.new
  puts b.to_h[:body]              # lorem
  puts b.to_h[:len]               # 5
end
