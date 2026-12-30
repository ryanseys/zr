# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "elsif isa chain" do
  # An `if/elsif/else` chain with `is_a?(Class)` checks in the elsif
  # branch, on a receiver of unknown type.
  #
  # All arms below return the same string, so the example checks only
  # that the program compiles and runs.

  class A
  end

  class B
  end

  def normalize(value)
    if value.is_a?(A)
      "ok"
    elsif value.is_a?(B)
      "ok"
    else
      "ok"
    end
  end

  puts normalize(A.new)              # ok
  puts normalize(B.new)              # ok
  puts normalize(42)                 # ok

  # Same shape but as the method's tail-position return.
  def classify(value)
    if value.is_a?(A)
      1
    elsif value.is_a?(B)
      1
    else
      1
    end
  end

  puts classify(A.new)               # 1
  puts classify(B.new)               # 1
  puts classify(99)                  # 1
end

part "initialize family visibility" do
  class Hooked
    attr_accessor :v
    def initialize(v); @v = v; end
    def initialize_copy(src); @v = src.v; end
  end
  p Hooked.private_method_defined?(:initialize_copy)

  p Hooked.public_method_defined?(:initialize_copy)     # => false
  class Plain; def initialize(v); @v = v; end; end
  p Plain.private_method_defined?(:initialize_copy)     # => true

  class Plain2
    attr_accessor :v
    def initialize(v); @v = v; end
  end
  o001 = Plain2.new(1); o001.send(:initialize_copy, Plain2.new(5)); p o001.v   # => 1
  p Plain2.new(1).respond_to?(:initialize_copy, true)                          # => true
  p Hooked.new(1).respond_to?(:initialize_copy, true)                          # => true
end

part "void value begin writer tail" do
  # A value-position `begin` whose tail is a writer call (or nil) is
  # void/nil-typed: the begin result temp -- and the ivar slot it flows into --
  # must widen to poly instead of C `void` (error: incomplete type 'void').
  class Boot
    def name=(v)
      @n = v
      nil
    end

    def n
      @n
    end

    def init_a(v)
      @a = begin
        self.name = v
        nil
      end
    end

    def a
      @a
    end

    def init_b(v)
      @b = begin
        self.name = v
      end
    end
  end

  b = Boot.new
  b.init_a(7)
  p b.a
  p b.n

  b2 = Boot.new
  b2.init_b(9)
  p b2.n
end
