# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a class held in a hash value constructs and dispatches" do
  class Circle
    def initialize(r) = @r = r
    def area = 3.14 * @r * @r
  end
  class Square
    def initialize(s) = @s = s
    def area = @s * @s
  end
  REG = { "c" => Circle, "s" => Square }
  p REG["c"].new(2).area
  p REG["s"].new(3).area
  %w[c s].each { |k| p REG[k].new(4).area }
end

part "a cloned or duped method calls the method it came from" do
  def dbl(n) = n * 2
  p(method(:dbl).clone.call(5))
  p(method(:dbl).dup.call(5))
  m = method(:dbl); c = m.clone; p c.call(5)
  p(method(:dbl).call(7))
  class K
    def tw(x) = x + x
  end
  mm = K.new.method(:tw)
  p(mm.clone.call(8))
  p(mm.dup.call(9))
end

part "a factory class method sets a field on the object that" do
  # A factory class method (`def self.from_raw`) makes an instance
  # with a bare `new`, then calls a setter on it with the value of a
  # user-defined `fetch`. The `fetch` has a nil default, and the call
  # gives "" in its place.

  class T_issue207_factory_pattern_P
    def initialize(h)
      @h = h
    end
    def fetch(key, default = nil)
      return @h[key] if @h.key?(key)
      default
    end
  end

  class T_issue207_factory_pattern_T
    attr_accessor :title
    def self.from_raw(params)
      instance = new
      instance.title = params.fetch(:title, "")
      instance
    end
  end

  p = T_issue207_factory_pattern_P.new({title: "hello", count: 42})
  t = T_issue207_factory_pattern_T.from_raw(p)
  puts t.title
end

part "a string range answers every range method a numeric one" do
  a = ("a".."e")
  p a.class
  p a.to_s
  p a.inspect
  p a.begin
  p a.end
  p a.first
  p a.last
  p a.exclude_end?
  p a.to_a
  p a.size
  p a.include?("c")
  p a.include?("z")
  p a === "c"
  p a.cover?(5)
  p a.map { |s| s.upcase }
  p a.select { |s| s < "c" }
  p a.count { |s| s < "c" }
  p a.first(2)
  p a == ("a".."e")
  p a == ("a"..."e")
  b = ("a"..."d")
  p b.to_a
  p b.inspect
  p ("a".."e").to_s
  p [*"a".."c"]
end

part "and node poly operand" do
  # `a && b` where `a` is an ivar that held a String and then an
  # Integer. Any value that is not nil or false is truthy.

  class T_and_node_poly_operand_Holder
    def initialize
      @poly = "x"   # string first…
      @poly = 42    # …then an Integer
      @counter = 0
    end

    attr_reader :poly, :counter

    def chain
      if @poly && @counter == 0
        @counter = 1
      end
      @counter
    end
  end

  h = T_and_node_poly_operand_Holder.new
  puts h.chain    # 1
end

part "chained or assign collection poly array" do
  # `(arr[idx] ||= []) << v` — chained `||=` over an Array element.
  # The `||=` expression gives the element, so `<<` appends to the
  # element in the Array.

  class T_chained_or_assign_collection_poly_array_C
    def initialize
      @a = Array.new(3) { [] }    # an Array of empty Arrays
    end
    def push(idx, v)
      (@a[idx] ||= []) << v
    end
    def count(i); @a[i].length; end
  end

  c = T_chained_or_assign_collection_poly_array_C.new
  c.push(0, 10)
  c.push(0, 20)
  c.push(1, 100)
  puts c.count(0)   # 2
  puts c.count(1)   # 1
  puts c.count(2)   # 0
end

part "forward call class method nested" do
  # Nested forward-ref: `T_forward_call_class_method_nested_Outer.new(T_forward_call_class_method_nested_Inner.new)` where both T_forward_call_class_method_nested_Outer and
  # T_forward_call_class_method_nested_Inner are defined later than the construction site. The T_forward_call_class_method_nested_Inner.new
  # nested arg must reach T_forward_call_class_method_nested_Outer.initialize's param as the Inner
  # object.

  class T_forward_call_class_method_nested_Driver
    def boot
      @outer = T_forward_call_class_method_nested_Outer.new(T_forward_call_class_method_nested_Inner.new(42))
    end
    def reach
      @outer.payload.value
    end
  end

  class T_forward_call_class_method_nested_Inner
    def initialize(v)
      @v = v
    end
    def value
      @v
    end
  end

  class T_forward_call_class_method_nested_Outer
    def initialize(inner)
      @inner = inner
    end
    def payload
      @inner
    end
  end

  d = T_forward_call_class_method_nested_Driver.new
  d.boot
  puts d.reach
end

part "hash fetch hash default" do
  # `Hash#fetch(key, {})` on a Hash with Integer values. A hit gives the
  # Integer, and a miss gives the empty Hash default.

  class T_hash_fetch_hash_default_P
    def self.lookup_present(params)
      params.fetch "x", {}
    end

    def self.lookup_missing(params)
      params.fetch "missing", {}
    end
  end

  box = { "x" => 7 }
  v1 = T_hash_fetch_hash_default_P.lookup_present(box)
  v2 = T_hash_fetch_hash_default_P.lookup_missing(box)
  # Hit path returns the Integer value
  puts v1.is_a?(Integer) ? v1 : "non-int"
  # Miss path returns the empty hash
  puts v2.is_a?(Hash) ? "hash" : "non-hash"
end

part "hash fetch string default on int leaf" do
  # `params.fetch "k", ""` on a Hash[String, Int] (or
  # Hash[Symbol, Int]). A hit gives the Integer, and a miss gives the
  # empty String default.

  class T_hash_fetch_string_default_on_int_leaf_P
    def self.lookup_str(params)
      params.fetch "title", ""
    end

    def self.lookup_sym(params)
      params.fetch :title, ""
    end
  end

  # Hit path: the Integer at the key.
  puts T_hash_fetch_string_default_on_int_leaf_P.lookup_str({ "x" => 1, "title" => 42 })
  # Miss path: the empty-string default.
  puts T_hash_fetch_string_default_on_int_leaf_P.lookup_str({ "x" => 1 })

  # Sym-keyed counterpart.
  puts T_hash_fetch_string_default_on_int_leaf_P.lookup_sym({ x: 1, title: 99 })
  puts T_hash_fetch_string_default_on_int_leaf_P.lookup_sym({ x: 1 })

  # Control: the default has the same class as the values.
  class T_hash_fetch_string_default_on_int_leaf_Q
    def self.lookup(params)
      params.fetch "x", 0
    end
  end
  puts T_hash_fetch_string_default_on_int_leaf_Q.lookup({ "x" => 7 })
  puts T_hash_fetch_string_default_on_int_leaf_Q.lookup({ "other" => 1 })
end

part "imeth name collision recv aware" do
  # Two unrelated classes each define `def get(k)` with different
  # return types. `r = c.get("/foo")` calls IntClient#get, so `r` is
  # an IntBag, not the String that StrBag#get returns.

  class T_imeth_name_collision_recv_aware_StrBag
    def initialize
      @h = {"a" => "b"}
      @h.delete("a")
      @h["x"] = "got-x"
    end
    def get(k)
      @h[k]
    end
  end

  class T_imeth_name_collision_recv_aware_IntBag
    attr_accessor :status
    def initialize
      @status = 42
    end
  end

  class T_imeth_name_collision_recv_aware_IntClient
    def get(path)
      out = T_imeth_name_collision_recv_aware_IntBag.new
      out.status = path.length
      out
    end
  end

  s = T_imeth_name_collision_recv_aware_StrBag.new
  puts s.get("x")

  c = T_imeth_name_collision_recv_aware_IntClient.new
  r = c.get("/foo")
  puts r.status
end

part "implicit self param poly" do
  class T_implicit_self_param_poly_TokenSink
    def initialize
      @value = ""
    end

    def set_token(value)
      @value = value.to_s
    end

    def run
      set_token(1)
      set_token("done")
      puts @value
    end
  end

  T_implicit_self_param_poly_TokenSink.new.run
end

part "method name collision multi class" do
  # Multiple unrelated classes define the same method name. A call on
  # each element of an Array of mixed objects calls each object's own
  # method with the String arguments.
  #
  # Coverage:
  #   - Two unrelated classes (Index/T_method_name_collision_multi_class_UsersHandler) define
  #     `handle(req, res)` -- both get the Strings "/" and "ok".
  #   - A third class (T_method_name_collision_multi_class_SQLite) has `attr_accessor :handle` (a
  #     0-param getter). It takes no arguments, so the 2-arg call does
  #     not go to it.
  #   - `db.handle` (0-arg call) on the T_method_name_collision_multi_class_SQLite returns the ivar value
  #     unchanged.

  class T_method_name_collision_multi_class_IndexHandler
    def handle(req, res); "i-" + req + ":" + res; end
  end
  class T_method_name_collision_multi_class_UsersHandler
    def handle(req, res); "u-" + req + ":" + res; end
  end
  class T_method_name_collision_multi_class_SQLite
    attr_accessor :handle
    def initialize(name); @handle = name; end
  end

  handlers = [T_method_name_collision_multi_class_IndexHandler.new, T_method_name_collision_multi_class_UsersHandler.new]
  i = 0
  while i < handlers.length
    h = handlers[i]
    puts h.handle("/", "ok")
    i += 1
  end

  db = T_method_name_collision_multi_class_SQLite.new("conn-1")
  puts db.handle
end

part "method named log no math collision" do
  # Method names that collide with Math module functions (log, sin,
  # cos, sqrt, exp, atan2, hypot, ...) should not be misinferred as
  # float-returning. A `def log; @log; end` accessor on a user class
  # returns the ivar's Array, so `obj.log[i]` reads an element.

  class T_method_named_log_no_math_collision_Notebook
    attr_accessor :log
    def initialize
      @log = []
    end
    def add(line)
      @log.push(line)
    end
  end

  n = T_method_named_log_no_math_collision_Notebook.new
  n.add("first")
  n.add("second")
  entries = n.log
  puts entries[0]
  puts entries[1]
  puts entries.length.to_s

  # Also verify Math.log still works
  puts Math.log(1.0).to_i.to_s
end

part "mutable str into poly slot" do
  # A view method returns a String built with `String.new` and `<<`.
  # It goes into a `body` attr, and another class writes an Integer to
  # its own `body`. The String keeps its content, so `inspect` gives
  # the quoted String. Roundhouse's Tep::Server#write_response reads a
  # body in this way to write an HTTP response.

  class T_mutable_str_into_poly_slot_View
    def self.index
      s = String.new
      s << "<h1>title</h1>"
      s << "<p>body</p>"
      s
    end
  end

  class T_mutable_str_into_poly_slot_Resp
    attr_accessor :body
    def initialize; @body = ""; end
  end

  class T_mutable_str_into_poly_slot_OtherResp
    attr_accessor :body
    def initialize; @body = 42; end  # an Integer body in another class
  end

  r = T_mutable_str_into_poly_slot_Resp.new
  r.body = T_mutable_str_into_poly_slot_View.index
  # inspect returns the quoted String.
  puts r.body.inspect

  # Use T_mutable_str_into_poly_slot_OtherResp too, so the program has both
  # Integer and String bodies. The String body still works.
  o = T_mutable_str_into_poly_slot_OtherResp.new
  puts o.body.inspect

  r2 = T_mutable_str_into_poly_slot_Resp.new
  r2.body = T_mutable_str_into_poly_slot_View.index
  puts r2.body.inspect
end

part "poly dispatch args ret" do
  # A method returns instances of different classes from its branches.

  class T_poly_dispatch_args_ret_A
    def read(v)
      v + 1
    end
  end

  class T_poly_dispatch_args_ret_B
    def read(v)
      v + 2
    end
  end

  class T_poly_dispatch_args_ret_Builder
    def make(flag)
      if flag == 0
        T_poly_dispatch_args_ret_A.new
      else
        T_poly_dispatch_args_ret_B.new
      end
    end

    def make_with_return(flag)
      if flag == 0
        return T_poly_dispatch_args_ret_A.new
      end
      return T_poly_dispatch_args_ret_B.new
    end
  end

  b = T_poly_dispatch_args_ret_Builder.new

  obj0 = b.make(0)
  puts obj0.read(41)

  obj1 = b.make(1)
  puts obj1.read(41)

  ret0 = b.make_with_return(0)
  puts ret0.read(41)

  ret1 = b.make_with_return(1)
  puts ret1.read(41)
end

part "poly int arith auto unify" do
  # Integer receiver + an argument that can be of mixed classes, in
  # arithmetic. Common case: `addr + arr[i][j]`, where `arr` holds a
  # user object and an Integer Array. `[]` on each returns an Integer,
  # so the arithmetic gives an Integer.

  # Class that defines `[]` returning an Integer, stored alongside an
  # Integer Array.
  class T_poly_int_arith_auto_unify_Lookup
    def [](i); i * 10 + 1; end
  end

  arr = [T_poly_int_arith_auto_unify_Lookup.new, [100, 200, 300]]

  # arr[i] is a T_poly_int_arith_auto_unify_Lookup or an Integer Array, then `[j]` is called on it —
  # each one returns an Integer.
  addr = 7
  puts(addr + arr[1][0])  # 7 + 100 = 107
  puts(addr - arr[0][2])  # 7 - 21  = -14
  puts(addr * arr[1][1])  # 7 * 200 = 1400
  puts(arr[1][2] / 3)     # 300 / 3 = 100
end

part "poly int bit index" do
  # `Integer#[N]` (bit-extraction) where the receiver is an ivar that
  # held a String and then an Integer. `int[i]` gives the bit at `i`,
  # so a `pc[8] == tmp[8] ? a : b` style page-bit check works.

  class T_poly_int_bit_index_Holder
    # Mixed-type ivar writes: first a String, then an Integer.
    def initialize
      @x = "init"
      @x = 0b10110100  # 180 — actual value at test time
    end

    attr_reader :x

    # Same-page check pattern: extract bit 8 from each Integer.
    def same_page?(a, b)
      a[8] == b[8]
    end
  end

  h = T_poly_int_bit_index_Holder.new
  v = h.x  # `v` is the Integer 180 here

  # Static index, dynamic value.
  puts v[0]    # 0
  puts v[1]    # 0
  puts v[2]    # 1
  puts v[3]    # 0
  puts v[4]    # 1
  puts v[5]    # 1
  puts v[6]    # 0
  puts v[7]    # 1

  # Dynamic index.
  i = 0
  while i < 4
    puts v[i]
    i += 1
  end

  # Page-bit check: `0x100 | x` flips bit 8 on/off so the comparison
  # differs depending on input.
  puts h.same_page?(h.x, h.x | 0x100)   # false (bit 8 differs)
  puts h.same_page?(h.x, h.x | 0x10)    # true (bit 8 same — both 0)
end

part "poly nil return dispatch" do
  # A subclass override that returns nil must still run when called
  # through an ivar that can hold a Base or a Sub.
  #
  # Two checks:
  #  1. The override's side effect runs (the `puts` inside T_poly_nil_return_dispatch_Sub#hook).
  #  2. The call's *return value* is nil.

  class T_poly_nil_return_dispatch_Base
    def hook(arg); end          # empty body -> returns nil
  end

  class T_poly_nil_return_dispatch_Sub < T_poly_nil_return_dispatch_Base
    def hook(arg)
      puts "subclass-ran: " + arg   # `puts` returns nil
    end
  end

  class T_poly_nil_return_dispatch_Holder
    attr_accessor :h
    def initialize; @h = T_poly_nil_return_dispatch_Base.new; end
    def set(x); @h = x; end
    def call_hook(arg); @h.hook(arg); end
  end

  h = T_poly_nil_return_dispatch_Holder.new
  h.set(T_poly_nil_return_dispatch_Sub.new)
  result = h.call_hook("ok")
  puts result == nil
end
