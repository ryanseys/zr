# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a call on the result of a user defined sees the real" do
  # A call on the result of a user-defined `[]` (`.to_i`, `.length`)
  # sees the real value that `[]` returns, here a String.

  class T_issue219_aref_chain_Bag
    def initialize(h); @h = h; end
    def [](k); @h[k.to_sym]; end
  end

  bag = T_issue219_aref_chain_Bag.new({id: "42"})

  # .to_i calls String#to_i.
  puts bag[:id].to_i              # 42
  puts bag[:id].to_i + 1          # 43

  # .length calls String#length.
  puts bag[:id].length            # 2

  # The Integer goes into a method that adds to it.
  class T_issue219_aref_chain_M
    def self.find(id); id + 1; end
  end
  puts T_issue219_aref_chain_M.find(bag[:id].to_i)      # 43

  # A bag of Integer values: .to_s gives a String.
  class T_issue219_aref_chain_IntBag
    def initialize(h); @h = h; end
    def [](k); @h[k]; end
  end
  ib = T_issue219_aref_chain_IntBag.new({n: 42})
  puts ib[:n].to_s                # "42"
end

part "a class object is not frozen" do
  class C001; end
  p(C001.frozen?)
end

part "a method object stored in a container still calls and" do
  def square(x) = x * x
  arr = [method(:square)]
  m = arr[0]
  p m.call(9)
  p m.arity
  h = { sq: method(:square) }
  p h[:sq].call(6)
  def g(a, *b) = a
  gm = [method(:g)][0]
  p gm.arity
  p gm.call(1, 2, 3)
  class C
    def dbl(x) = x + x
  end
  cm = [C.new.method(:dbl)][0]
  p cm.call(21)
end

part "a rescue picks the first arm whose class matches and a" do
  # Test exception classes

  class T_exceptions_AppError < RuntimeError
  end

  class T_exceptions_NotFoundError < T_exceptions_AppError
  end

  # Raise custom exception
  begin
    raise T_exceptions_NotFoundError, "item not found"
  rescue T_exceptions_NotFoundError => e
    puts e  # item not found
  rescue T_exceptions_AppError => e
    puts "app error"
  end

  # Raise with class name
  begin
    raise T_exceptions_AppError, "something went wrong"
  rescue T_exceptions_NotFoundError => e
    puts "not found"
  rescue T_exceptions_AppError => e
    puts e  # something went wrong
  end

  # Bare rescue catches all
  begin
    raise "generic error"
  rescue => e
    puts e  # generic error
  end

  puts "done"
end

part "array 3d nested" do
  # Deep-nested array literals (3D and beyond). `arr[i][j][k]...`
  # reads the right Integer at each depth — 3D, 4D, 5D, ... all work.

  class T_array_3d_nested_H3
    def initialize
      @t = [[[1, 2, 3], [4, 5, 6]], [[7, 8, 9], [10, 11, 12]]]
    end
    def read(i, j, k); @t[i][j][k]; end
  end

  h3 = T_array_3d_nested_H3.new
  puts h3.read(0, 0, 0)   # 1
  puts h3.read(0, 1, 1)   # 5
  puts h3.read(1, 0, 2)   # 9
  puts h3.read(1, 1, 2)   # 12

  # 4D — any depth works.
  class T_array_3d_nested_H4
    def initialize
      @t = [[[[1, 2], [3, 4]], [[5, 6], [7, 8]]],
            [[[9, 10], [11, 12]], [[13, 14], [15, 16]]]]
    end
    def read(i, j, k, l); @t[i][j][k][l]; end
  end

  h4 = T_array_3d_nested_H4.new
  puts h4.read(0, 0, 0, 0)   # 1
  puts h4.read(0, 1, 0, 1)   # 6
  puts h4.read(1, 0, 1, 0)   # 11
  puts h4.read(1, 1, 1, 1)   # 16
end

part "array plus" do
  # Array#+ joins two mixed Arrays, and two Arrays of user objects.

  # mixed element classes
  a = [1, "x"]
  b = [2, "y"]
  puts (a + b).length

  # user objects
  class T_array_plus_Bar
    def initialize(x); @x = x; end
    attr_accessor :x
  end

  c = [T_array_plus_Bar.new(1)]
  d = [T_array_plus_Bar.new(2)]
  puts (c + d).length
end

part "chained or assign collection str keys" do
  # Same chained `||=`, but on a Hash with String keys.

  class T_chained_or_assign_collection_str_keys_C
    def initialize
      @h = {}
      @h["init"] = []      # a String key with an Array value
    end
    def add(k, v)
      (@h[k] ||= []) << v
    end
    def count(k); @h[k].length; end
  end

  c = T_chained_or_assign_collection_str_keys_C.new
  c.add("init", 7)         # appends to existing
  c.add("foo", 1)
  c.add("foo", 2)
  c.add("bar", 100)
  puts c.count("init")     # 1
  puts c.count("foo")      # 2
  puts c.count("bar")      # 1
end

part "cvar op write" do
  # `@@x op= rhs` works as `@@x = @@x op rhs`. `&&=` on a class variable
  # works too.

  class T_cvar_op_write_Counter
    @@count = 0
    @@total = 100
    @@flag = 1

    def self.bump
      @@count += 1
      @@total += 10
    end

    def self.shift
      @@count <<= 2
    end

    def self.zero_flag
      @@flag &&= 7
    end

    def self.report
      puts @@count
      puts @@total
      puts @@flag
    end
  end

  T_cvar_op_write_Counter.bump
  T_cvar_op_write_Counter.bump
  T_cvar_op_write_Counter.bump
  T_cvar_op_write_Counter.report     # 3, 130, 1

  T_cvar_op_write_Counter.shift
  T_cvar_op_write_Counter.report     # 12, 130, 1

  T_cvar_op_write_Counter.zero_flag  # @@flag is truthy (1), so &&= writes 7
  T_cvar_op_write_Counter.report     # 12, 130, 7
end

part "ensure raise overrides body raise" do
  # Ruby semantics: when both the body and the ensure clause raise,
  # the ensure-raise wins — the original body exception is replaced
  # by the ensure exception as it propagates.

  class T_ensure_raise_overrides_body_raise_C
    def f
      begin
        raise "original"
      ensure
        raise "from-ensure"
      end
    end
  end

  begin
    T_ensure_raise_overrides_body_raise_C.new.f
  rescue => e
    puts e
  end
end

part "falls through to and a class may define its own" do
  class Point
    def initialize(x); @x = x; end
  end
  a = Point.new(1)
  b = Point.new(1)
  p(a === b)
  p(a === a)
  class Eq
    def initialize(v); @v = v; end
    def ==(o); o.is_a?(Eq) && o.val == @v; end
    def val; @v; end
  end
  p(Eq.new(3) === Eq.new(3))
  class Own
    def ===(o); "custom"; end
  end
  p(Own.new === 1)
end

part "if static false skips dead branch compile" do
  # A predicate that reads an ivar only ever assigned `nil` is always
  # false. The body never runs, so a call in it that needs a String
  # (as `sub("MODE", @mode)`) does not stop the program.

  class T_if_static_false_skips_dead_branch_compile_Profiler
    def initialize
      # `@mode` is always nil — only ever assigned this literal.
      # So the predicate below is always false.
      @mode = nil
    end

    def run
      # Dead branch when @mode is nil. `sub` with a nil argument
      # would raise TypeError, but this body never runs.
      if @mode
        out = "label_MODE".sub("MODE", @mode)
        puts out
      end
      puts "ran"
    end
  end

  # `if @nil_ivar; ... else; ... end` with a trailing stmt puts
  # the if in statement position. The else arm runs when the
  # predicate is always nil.
  class T_if_static_false_skips_dead_branch_compile_Either
    def initialize
      @verbose = nil
    end

    def run
      if @verbose
        out = "label_MODE".sub("MODE", @verbose)
        puts out
      else
        puts "quiet"
      end
      puts "done"
    end
  end

  T_if_static_false_skips_dead_branch_compile_Profiler.new.run
  T_if_static_false_skips_dead_branch_compile_Either.new.run
end

part "intarray slice assign from intarray ptr array first" do
  # `arr[start, len] = src` slice-assign where `src` came from
  # `.first` (or `.last`) of an Array of Integer Arrays. The slice
  # assign puts the elements of `src` in place. It does not do
  # `arr[start] = len`.

  class T_intarray_slice_assign_from_intarray_ptr_array_first_C
    def initialize
      buf = (0...32).to_a
      @banks = (0...2).map { buf.slice!(0, 8) }
      @ref = [0] * 24
      @ref[5, 8] = @banks.first
      @ref[15, 8] = @banks.last
    end

    def show
      @ref.each { |x| print x, " " }
      puts
    end
  end

  T_intarray_slice_assign_from_intarray_ptr_array_first_C.new.show
end

part "introspect" do
  # Test respond_to?, is_a?, class name, to_s

  class T_introspect_Animal
    def initialize(name)
      @name = name
    end
    def name; @name; end
    def speak; "..."; end
  end

  class T_introspect_Dog < T_introspect_Animal
    def speak; "Woof!"; end
    def fetch; "ball"; end
  end

  d = T_introspect_Dog.new("Rex")

  # is_a?
  puts d.is_a?(T_introspect_Dog)      # true
  puts d.is_a?(T_introspect_Animal)   # true

  # respond_to?
  puts d.respond_to?(:speak)   # true
  puts d.respond_to?(:fetch)   # true
  puts d.respond_to?(:fly)     # false

  # nil?
  puts nil.nil?          # true
  puts d.nil?            # false
  puts 0.nil?            # false

  # Integer predicates
  puts 0.zero?           # true
  puts 5.positive?       # true
  puts (-3).negative?    # true
end
