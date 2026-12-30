# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "issue private class method def" do
  # `private_class_method def helper ...` under a `module_function` directive
  # registers the def: `private_class_method` takes the def's symbol as an
  # argument, and the def itself defines the method as usual. zr does not model
  # class-method VISIBILITY (tests/gaps/class_method_visibility.rb), so the
  # helper stays callable -- what this pins is that it EXISTS.
  module M
    module_function

    def pub
      helper * 2
    end

    private_class_method def helper
      21
    end
  end

  p M.pub
end

part "operator assignment through self calls private methods" do
  # An operator assignment through a literal `self` may call private
  # readers, writers, `[]` and `[]=`, as a plain `self.x = v` may.
  class Counter
    def bump = (self.count += 1; count)
    def seed = (self.count ||= 5; count)
    def slot = (self[0] ||= :v; self[0])
    def add = (self[1] += 2; self[1])

    private

    attr_accessor :count

    def [](i) = @h[i]

    def []=(i, v)
      @h[i] = v
    end

    def initialize
      @count = 1
      @h = {1 => 1}
    end
  end
  c = Counter.new
  p c.bump, Counter.new.seed, c.slot, c.add
  begin
    c.count += 1
  rescue NoMethodError => e
    p e.message
  end
end

part "private def idiom and retroactive private by name" do
  class A
    def pub_a
      priv_a
    end

    private def priv_a
      "priv_a"
    end
  end

  class B
    def pub_b
      priv_b
    end

    def priv_b
      "priv_b"
    end

    private :priv_b
  end

  puts A.new.pub_a
  puts B.new.pub_b
end

part "protected method callable from a related classs own" do
  class Money
    def initialize(amount)
      @amount = amount
    end

    def greater_than_five
      other = Money.new(5)
      amount > other.amount
    end

    protected

    def amount
      @amount
    end
  end

  puts Money.new(10).greater_than_five
end

part "public method" do
  m = "hello".public_method(:upcase)
  p m.call
  class C; def foo(x); x*3; end; end
  p C.new.public_method(:foo).call(4)
end
