# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "poly array slot literal" do
  # `@arr = [a, b]` with objects of one class, then `@arr[i] = v` with a
  # String. The Array holds both classes, and its length stays 2.

  class T_poly_array_slot_literal_Pad
    def initialize(n)
      @n = n
      @arr = []
      @arr << n
    end
    attr_reader :n
  end

  class T_poly_array_slot_literal_Holder
    def initialize
      @pads = [T_poly_array_slot_literal_Pad.new(10), T_poly_array_slot_literal_Pad.new(20)]
      @pads[0] = "x"   # a String in an Array of Pads
    end
    attr_reader :pads

    def count
      @pads.length
    end
  end

  puts T_poly_array_slot_literal_Holder.new.count    # 2
end

part "poly return to str unbox" do
  # A method returns `@hash[key] || ""`. A hit gives the String value.
  # A missing key gives nil, which is falsy, so the method returns "".

  class T_poly_return_to_str_unbox_C
    attr_reader :h
    def initialize
      @h = {}
      @h["a"] = "alpha"
      @h["b"] = "beta"
    end

    def get(key)
      @h[key] || ""
    end
  end

  c = T_poly_return_to_str_unbox_C.new
  puts c.get("a")
  puts c.get("b")
  puts c.get("missing")
  puts c.get("a").length
  puts c.get("missing").length
end

part "send double underscore" do
  # .__send__(:sym, args) and .__send__("sym", args) call .sym(args),
  # the same as .send. CRuby gives __send__ as the alias of send that
  # a class cannot easily override.

  class T_send_double_underscore_Calc
    def add(a, b)
      a + b
    end

    def hello
      "hi"
    end
  end

  c = T_send_double_underscore_Calc.new

  # Symbol arm: .__send__(:sym, args) -> .sym(args).
  puts c.__send__(:add, 10, 20)   # 30
  puts c.__send__(:hello)         # hi

  # String arm: .__send__("sym", args) -> .sym(args).
  puts c.__send__("add", 3, 4)    # 7
  puts c.__send__("hello")        # hi

  puts "done"
end

part "unbox poly index in dispatch" do
  # `arr[idx]`, where both `arr` and `idx` come from Hashes with values
  # of mixed classes. Here `arr` is an Array and `idx` is an Integer.

  class T_unbox_poly_index_in_dispatch_C
    def initialize
      @bag  = { "arr" => [100, 200, 300, 400], "lbl" => "x" }
      @keys = { "i" => 2, "s" => "lbl" }
    end
    def at(k)
      arr = @bag["arr"]      # an Array
      idx = @keys[k]         # an Integer
      arr[idx]               # Array#[] with an Integer index
    end
  end

  puts T_unbox_poly_index_in_dispatch_C.new.at("i").to_s    # 300
end

part "user method named like mutator" do
  # A user class defines a method with the name of a Hash or Array
  # mutator (`update`, `clear`, `concat`, `delete`, `each`, `pop`,
  # `push`, `merge!`, ...). A call to it as the last expression gives
  # its return value, also in the implicit `self.update(...)` form.
  #
  # `T_user_method_named_like_mutator_C.new.f(7)` returns 8, and
  # `T_user_method_named_like_mutator_D.new.run(T_user_method_named_like_mutator_C.new)` returns 30.

  class T_user_method_named_like_mutator_C
    def update(target)
      target
    end
    def f(n)
      update(n + 1)   # implicit self.update
    end
  end

  class T_user_method_named_like_mutator_D
    def run(c)
      c.update(30)    # explicit recv on user class
    end
  end

  puts T_user_method_named_like_mutator_C.new.f(7)
  puts T_user_method_named_like_mutator_D.new.run(T_user_method_named_like_mutator_C.new)
end
