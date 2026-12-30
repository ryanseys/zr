# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "poly array slot sized default" do
  # `@arr = [nil] * N`, then `@arr[i] = v` writes of an Integer and a
  # String. The Array holds the mixed values, and its length stays N.

  class T_poly_array_slot_sized_default_Holder
    def initialize
      @arr = [nil] * 3
      @arr[0] = 42      # int
      @arr[1] = "two"   # a String — the Array now holds mixed classes
    end
    attr_reader :arr

    def count
      @arr.length
    end
  end

  puts T_poly_array_slot_sized_default_Holder.new.count   # 3
end

part "poly shl array push dispatch" do
  # `<<` on an ivar that held nil and then an Integer Array pushes the
  # value onto the Array. It is a bit-shift only when the receiver is
  # an Integer.

  class T_poly_shl_array_push_dispatch_C
    def initialize
      # First `nil`, then an Integer Array.
      @v = nil
      @v = [10, 20, 30]
    end
    def push(x); @v << x; end
    def length; @v.length; end
    def get(i); @v[i]; end
  end

  c = T_poly_shl_array_push_dispatch_C.new
  c.push(99)
  c.push(88)
  puts c.length         # 5
  puts c.get(0)         # 10
  puts c.get(3)         # 99
  puts c.get(4)         # 88

  # Bit-shift on an Integer receiver.
  x = 1
  puts x << 3           # 8
end

part "send literal string" do
  # .send("sym", args) with a plain string literal calls .sym(args), the
  # same as the :symbol form.

  class T_send_literal_string_Calc
    def add(a, b)
      a + b
    end

    def hello
      "hi"
    end
  end

  c = T_send_literal_string_Calc.new
  puts c.send("add", 2, 3)       # 5
  puts c.send("hello")           # hi

  puts "done"
end
