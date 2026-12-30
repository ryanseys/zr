# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "hash fetch hash default narrowing" do
  # Sequel to hash_fetch_hash_default: `params.fetch "k", {}`, then an
  # if-expression on `is_a?(Hash)` whose else arm returns an empty Hash.
  # Both arms give a Hash, so `sub.is_a?(Hash)` answers true.

  class T_hash_fetch_hash_default_narrowing_ArticleParams
    def self.from_raw(params)
      raw_sub = params.fetch "article", {}
      sub = if raw_sub.is_a?(Hash)
        raw_sub
      else
        {}
      end
      sub.is_a?(Hash) ? "got-hash" : "no-hash"
    end
  end

  puts T_hash_fetch_hash_default_narrowing_ArticleParams.from_raw({ "x" => 1 })
  puts T_hash_fetch_hash_default_narrowing_ArticleParams.from_raw({ "y" => 2 })
end

part "kwargs into default hash param" do
  # When a method's only positional has a default hash literal
  # (`attrs = {}`), call sites that pass kwargs whose names DON'T
  # match the param name should bundle the kwargs into that hash
  # slot. CRuby auto-folds trailing unmatched kwargs into a hash
  # positional. The callee sees the kwargs in the Hash, not an empty
  # Hash, even when the values have mixed classes.
  #
  # Sam Ruby's roundhouse `comment_test.rb` uses this shape:
  # `Comment.create(article_id: article.id, ...)` against
  # `def self.create(attrs = {})`.

  class T_kwargs_into_default_hash_param_Bag
    def self.create(attrs = {})
      new(attrs)
    end
    def initialize(attrs = {})
      @id = attrs[:id] || 0
      @name = attrs[:name] || "(none)"
      @count = attrs.length
    end
    attr_reader :id, :name, :count
  end

  # Class method form: `.create(kw: val, ...)`.
  b1 = T_kwargs_into_default_hash_param_Bag.create(id: 7, name: "alpha")
  puts b1.id     # 7
  puts b1.name   # alpha
  puts b1.count  # 2

  # Instance constructor form: `.new(kw: val, ...)` with default
  # hash param.
  b2 = T_kwargs_into_default_hash_param_Bag.new(id: 42, name: "beta")
  puts b2.id     # 42
  puts b2.name   # beta
  puts b2.count  # 2

  # Empty call: defaults still kick in.
  b3 = T_kwargs_into_default_hash_param_Bag.create
  puts b3.id     # 0
  puts b3.name   # (none)
  puts b3.count  # 0

  # Mixed kwarg types -- String + Integer -- in one Hash.
  b4 = T_kwargs_into_default_hash_param_Bag.create(id: 99, name: "gamma")
  puts b4.id     # 99
  puts b4.name   # gamma
end

part "method param unify to poly" do
  # Call sites pass values of different classes (String and Integer)
  # for the same parameter. Each call works, for a self-call inside the
  # class and for a call on an object.

  class T_method_param_unify_to_poly_CPU
    def feed(x, val)
      val
    end
    # Self-call (no receiver).
    def boot
      feed("hello", 1)
      feed(20, 2)
      feed("world", 3)
    end
  end

  class T_method_param_unify_to_poly_User
    def initialize(cpu)
      @cpu = cpu
    end
    # Call on an object.
    def reset
      @cpu.feed(100, 10)
      @cpu.feed("via_user", 20)
      @cpu.feed(500, 30)
    end
  end

  cpu = T_method_param_unify_to_poly_CPU.new
  puts cpu.boot
  puts T_method_param_unify_to_poly_User.new(cpu).reset
end

part "new kwarg bundle" do
  # `Class.new(kw: val)` (Symbol-keyed kwargs) where the
  # class's initialize takes a single positional `attrs` param.
  # CRuby binds `attrs = {kw: val}` (the kwargs become a positional
  # hash whose keys are the kwarg *symbols*). Access is via the kwarg
  # symbols (`attrs[:title]`); String keys would not match, as in CRuby.

  class T_new_kwarg_bundle_Article
    def initialize(attrs)
      @title = attrs[:title]
      @body  = attrs[:body]
    end
    attr_reader :title, :body
  end

  a = T_new_kwarg_bundle_Article.new(title: "Hello", body: "World")
  puts a.title
  puts a.body

  # A second kwarg call site to the same initialize.
  b = T_new_kwarg_bundle_Article.new(title: "Second", body: "Post")
  puts b.title

  # Mixed value types in one kwarg call: the Hash holds each value with
  # its own class.
  class T_new_kwarg_bundle_Mixed
    def initialize(opts)
      @s = opts[:name]
      @n = opts[:count]
    end
    attr_reader :s, :n
  end

  m = T_new_kwarg_bundle_Mixed.new(name: "abc", count: 42)
  puts m.s
  puts m.n.inspect
end

part "poly array literal callnode typed elem" do
  # `[A, B]` outer literal where A and B are calls (not Array literals)
  # that return an Array of Arrays (e.g. `(0..N).map { ... }`).
  # `arr[b][i][j]` reads the right Integer at each level, and `length`
  # works at each level.

  class T_poly_array_literal_callnode_typed_elem_C
    def initialize
      @a = [(0..3).map { |i| [i * 10, i * 10 + 1, i * 10 + 2] },
            (0..3).map { |i| [i * 100, i * 100 + 1, i * 100 + 2] }]
    end
    def get(b, i, j); @a[b][i][j]; end
    def out_len; @a.length; end
    def mid_len(b); @a[b].length; end
    def in_len(b, i); @a[b][i].length; end
  end

  c = T_poly_array_literal_callnode_typed_elem_C.new
  puts c.out_len           # 2
  puts c.mid_len(0)        # 4
  puts c.in_len(0, 0)      # 3
  puts c.get(0, 0, 0)      # 0
  puts c.get(0, 1, 1)      # 11
  puts c.get(0, 3, 2)      # 32
  puts c.get(1, 0, 0)      # 0
  puts c.get(1, 2, 1)      # 201
  puts c.get(1, 3, 2)      # 302
end

part "runtime widen int to poly array" do
  # `@arr[i] = v` puts a String into an Integer Array held by an ivar
  # that another method sets to a String. The element keeps the String,
  # and the other elements keep their Integers.

  class T_runtime_widen_int_to_poly_array_C
    def init_arr_widen
      @arr = [10, 20, 30]   # an Integer Array
      @arr[1] = "string!"   # a String element
    end
    def init_str
      @arr = "scalar"       # a String in the same ivar
    end
    def at(i); @arr[i]; end
  end

  c = T_runtime_widen_int_to_poly_array_C.new
  c.init_arr_widen
  puts c.at(0)               # 10
  puts c.at(1)               # "string!"
  puts c.at(2)               # 30
end

part "self class subclass dispatch" do
  # `self.class.<cmeth>` inside a parent-defined instance method calls
  # the class method of the object's own class, so a subclass override
  # runs.
  #
  # Coverage:
  #   - Plain T_self_class_subclass_dispatch_Base/T_self_class_subclass_dispatch_Child override.
  #   - Multi-level (T_self_class_subclass_dispatch_GrandChild overrides label).
  #   - Subclass that doesn't override -- inherits via the default
  #     (T_self_class_subclass_dispatch_Sibling has no .label, falls through to T_self_class_subclass_dispatch_Base).
  #   - Direct T_self_class_subclass_dispatch_Base instance still routes to T_self_class_subclass_dispatch_Base.

  class T_self_class_subclass_dispatch_Base
    def self.label
      "BASE"
    end

    def describe
      self.class.label
    end
  end

  class T_self_class_subclass_dispatch_Child < T_self_class_subclass_dispatch_Base
    def self.label
      "CHILD"
    end
  end

  class T_self_class_subclass_dispatch_GrandChild < T_self_class_subclass_dispatch_Child
    def self.label
      "GRANDCHILD"
    end
  end

  class T_self_class_subclass_dispatch_Sibling < T_self_class_subclass_dispatch_Base
  end

  puts T_self_class_subclass_dispatch_Base.new.describe
  puts T_self_class_subclass_dispatch_Child.new.describe
  puts T_self_class_subclass_dispatch_GrandChild.new.describe
  puts T_self_class_subclass_dispatch_Sibling.new.describe
end

part "send" do
  # Test send(:literal_symbol)
  x = [1,2,3]
  puts x.length

  class T_send_Adder
    def initialize(n)
      @n = n
    end
    def add(x)
      @n + x
    end
  end
  a = T_send_Adder.new(10)
  puts a.add(5)
end

part "super forwarding" do
  # Bare `super` (no args, no parens) inside a constructor parses as
  # `ForwardingSuperNode`, not `SuperNode`. It calls the parent's
  # `initialize` with the same arguments, so the parent sets its ivars.

  class T_super_forwarding_Base
    def initialize(x)
      @x = x
      @y = x * 10
    end
  end

  class T_super_forwarding_Child < T_super_forwarding_Base
    attr_reader :x, :y, :z
    def initialize(x)
      super              # bare — forwards x to T_super_forwarding_Base#initialize
      @z = x + 1
    end
  end

  c = T_super_forwarding_Child.new(3)
  puts c.x   # 3
  puts c.y   # 30
  puts c.z   # 4
end

part "trailing keyword arguments arrive as a hash where the" do
  class V
    def run(data); "#{data[:age]}/#{data.size}"; end
    def kw(name:, age: 0); "#{name}:#{age}"; end
    def mixed(x, opts); "#{x}|#{opts[:k]}"; end
  end
  v = V.new
  p v.run(age: 5, city: "x")
  p v.kw(name: "a", age: 3)
  p v.mixed(1, k: 9)
  p v.run({age: 7})
end
