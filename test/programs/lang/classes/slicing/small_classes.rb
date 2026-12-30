# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a class variable given a non zero value in the class body" do
  # ClassVariableReadNode -- `@@var`, plus expression-form
  # ClassVariableWriteNode (the `@@x = ...` last-expression-as-return
  # path) and several real-world class-var idioms.
  #
  # This test uses only class variables inside one class. It does not
  # read a class variable across a class hierarchy.

  # 3. Cvar with explicit non-zero initial value at class body. The
  #    cvar has the value from the source, not a type default.
  class Config
    @@debug = true
    @@max_retries = 5

    def self.debug?; @@debug; end
    def self.max_retries; @@max_retries; end
  end

  puts Config.debug?           # true
  puts Config.max_retries      # 5
end

part "a class variable updated across many class method calls" do
  # ClassVariableReadNode -- `@@var`, plus expression-form
  # ClassVariableWriteNode (the `@@x = ...` last-expression-as-return
  # path) and several real-world class-var idioms.
  #
  # This test uses only class variables inside one class. It does not
  # read a class variable across a class hierarchy.

  # 4. Cvar updated across many class-method calls -- the cumulative
  #    state lives in the cvar, not in any temporary. The test calls
  #    `add` once for each value, with no chain.
  class Tally
    @@total = 0

    def self.add(n)
      @@total = @@total + n
    end

    def self.total
      @@total
    end
  end

  Tally.add(10)
  Tally.add(20)
  Tally.add(12)
  puts Tally.total             # 42
end

part "nested reopen resolves enclosing const" do
  # A class first defined COMPACT (`class Outer::Widget`) and later reopened
  # NESTED (`module Outer; class Widget`) must resolve a bare constant against the
  # reopen's enclosing nesting (`Outer::Helper`), not just the compact def's own
  # scope -- the rubygems `Gem::StubSpecification` / `prepend BetterPermissionError`
  # shape.
  module Outer
  end

  class Outer::Widget
  end

  module Outer
    module Helper
      def hi = "helper"
    end

    class Widget
      prepend Helper
    end
  end

  puts Outer::Widget.new.hi
end

part "poly first last n" do
  # `first(n)` / `last(n)` on a value whose type is only known at run time, in a
  # program where a user class owns the name (which is what routes the call
  # through the dispatch at all).
  class Bag
    def initialize(a)
      @a = a
    end

    def first(n = 1)
      @a[0, n]
    end

    def last(n = 1)
      @a[-n, n]
    end
  end

  def pick(f)
    f ? [1, 2, 3, 4] : nil
  end

  x = pick(true)
  p x.first
  p x.first(2)
  p x.last
  p x.last(2)
  p x.first(0)
  p x.first(99)

  b = Bag.new([7, 8, 9])
  p b.first
  p b.first(2)
  p b.last(2)

  def pickh(f)
    f ? { "a" => 1, "b" => 2 } : nil
  end
  p pickh(true).first(1)
end

part "reopening a user class adds and replaces methods" do
  # Pre-15.2 this was the codebase's one SILENT-wrongness bug: the second
  # `class Foo` registered a shadowed duplicate, so `b` never dispatched
  # and the original `a` kept winning.

  class Foo
    def a
      "first"
    end
  end

  class Foo
    def b
      "added"
    end

    def a
      "replaced"
    end
  end

  puts Foo.new.a
  puts Foo.new.b
end

part "two unrelated classes with the same class variable name" do
  # ClassVariableReadNode -- `@@var`, plus expression-form
  # ClassVariableWriteNode (the `@@x = ...` last-expression-as-return
  # path) and several real-world class-var idioms.
  #
  # This test uses only class variables inside one class. It does not
  # read a class variable across a class hierarchy.

  # 2. Per-class isolation: two unrelated classes with the same cvar
  #    name each keep their own value. Counter.tick does not change
  #    Other's count.
  class Other
    @@count = 100

    def self.value
      @@count
    end
  end

  puts Other.value             # 100, unaffected by Counter.tick calls
end
