# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a user defined find and fetch return their own values" do
  # A user-defined `find` or `fetch` returns the value of its own body
  # (a String here), not the value of the built-in method with that
  # name.

  # Class method form (canonical ActiveRecord finder shape).
  class T_issue204_user_find_fetch_Bag
    def self.find(id); "row-#{id}"; end
    def self.fetch(id); "fetched-#{id}"; end
  end
  puts T_issue204_user_find_fetch_Bag.find(42)        # row-42
  puts T_issue204_user_find_fetch_Bag.fetch(99)       # fetched-99

  # Instance method form on a hash-wrapping class.
  class T_issue204_user_find_fetch_C
    def initialize(h); @h = h; end
    def find(key); @h[key.to_sym]; end
    def fetch(key); @h[key.to_sym]; end
  end
  c = T_issue204_user_find_fetch_C.new({a: "alpha", b: "beta"})
  puts c.find(:a)          # alpha
  puts c.fetch(:b)         # beta

  # The built-in Array#find still works.
  puts ["x", "y", "z"].find { |v| v == "y" }   # y
end

part "ensure runs on raise" do
  # When the body of a `begin..ensure..end` raises, the ensure
  # clause must still run before the exception keeps propagating.

  class T_ensure_runs_on_raise_C
    def initialize
      @cleanup = "no"
      @before_raise = 0
    end

    def f
      begin
        @before_raise = 1
        raise "boom"
      ensure
        @cleanup = "yes"
      end
    end

    def report
      begin
        f
      rescue => e
        puts e
      end
      puts @before_raise
      puts @cleanup
    end
  end

  T_ensure_runs_on_raise_C.new.report
end

part "nested class in class" do
  # Nested class definition inside another class.
  # `T_nested_class_in_class_A::B` names the inner class, and a bare `B`
  # inside the outer class finds it too.

  class T_nested_class_in_class_A
    class B
      def initialize(x)
        @x = x
      end
      attr_reader :x
    end

    def make_b(x)
      B.new(x)
    end
  end

  # Direct construction via the path
  b = T_nested_class_in_class_A::B.new(7)
  puts b.x

  # Construction via the outer class
  b2 = T_nested_class_in_class_A.new.make_b(42)
  puts b2.x

  # T_nested_class_in_class_A nested class with its own nested class
  class T_nested_class_in_class_Outer
    class Mid
      class Inner
        def hello
          "hi"
        end
      end
    end
  end

  puts T_nested_class_in_class_Outer::Mid::Inner.new.hello
end

part "object answers 0 for itself and nil for another" do
  o = Object.new
  p(o <=> o)
  p(o <=> Object.new)
  p(o == o)
  a = "x"
  b = "y"
  p(a <=> b)
  p([1,2] <=> [1,2])
  class C; end
  c = C.new
  p(c <=> c)
  p(c <=> C.new)
end
