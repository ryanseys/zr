# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a anchored name shadows a same named constant in scope" do
  # Two constant-resolution rules rubygems and bundler lean on all through their
  # compatibility shims.
  #
  # 1. `if defined?(Const)` gates a whole definition. Whether the constant exists
  #    is fixed for a whole-program target, so the branch is decided at compile
  #    time -- and registration and emission have to decide it the SAME way, or a
  #    class reaches codegen with nothing registered behind it.
  # 2. A `::`-anchored path names the top level and nothing else, including when
  #    the definition it names comes LATER in the flattened program.

  # A `::`-anchored name that shadows a same-named constant in scope.
  COLOUR = :top_level
  module Shadow
    COLOUR = :nested
    def self.here = COLOUR
    def self.rooted = ::COLOUR
  end
  p Shadow.here, Shadow.rooted
end

part "a gate on a value constant not a class still answers" do
  # Two constant-resolution rules rubygems and bundler lean on all through their
  # compatibility shims.
  #
  # 1. `if defined?(Const)` gates a whole definition. Whether the constant exists
  #    is fixed for a whole-program target, so the branch is decided at compile
  #    time -- and registration and emission have to decide it the SAME way, or a
  #    class reaches codegen with nothing registered behind it.
  # 2. A `::`-anchored path names the top level and nothing else, including when
  #    the definition it names comes LATER in the flattened program.

  # A VALUE constant, not a class: `resolve_class` has nothing to say about it,
  # so the const registry has to be consulted too.
  class Holder
    LIMIT = 7
    def known = defined?(LIMIT)
    def unknown = defined?(NO_SUCH_LIMIT)
  end
  p Holder.new.known, Holder.new.unknown
  module Namespaced
    SIZE = 2
    def self.known = defined?(SIZE)
  end
  p Namespaced.known
  p defined?(Holder::LIMIT)
  p defined?(Holder::MISSING)
end

part "a gate on something the program does define compiles and" do
  # Two constant-resolution rules rubygems and bundler lean on all through their
  # compatibility shims.
  #
  # 1. `if defined?(Const)` gates a whole definition. Whether the constant exists
  #    is fixed for a whole-program target, so the branch is decided at compile
  #    time -- and registration and emission have to decide it the SAME way, or a
  #    class reaches codegen with nothing registered behind it.
  # 2. A `::`-anchored path names the top level and nothing else, including when
  #    the definition it names comes LATER in the flattened program.

  # A gate on something the program DOES define: the branch compiles and runs.
  # (Asked BEFORE the definition, zr answers "constant" where ruby answers nil --
  # a constant's document-order visibility is a separate, pre-existing
  # over-approximation, filed as `tests/gaps/issue_defined_before_the_definition.rb`.)
  class DefinedBelow; end
  if defined?(DefinedBelow)
    class GatedOnReal
      VALUE = 41
      def call = VALUE + 1
    end
  end
  p GatedOnReal.new.call
end

part "a top anchored superclass resolves to a target defined" do
  # Two constant-resolution rules rubygems and bundler lean on all through their
  # compatibility shims.
  #
  # 1. `if defined?(Const)` gates a whole definition. Whether the constant exists
  #    is fixed for a whole-program target, so the branch is decided at compile
  #    time -- and registration and emission have to decide it the SAME way, or a
  #    class reaches codegen with nothing registered behind it.
  # 2. A `::`-anchored path names the top level and nothing else, including when
  #    the definition it names comes LATER in the flattened program.

  # A top-anchored superclass whose target is defined later in the program.
  module Pkg
    module Timeout
      class Error < RuntimeError; end
    end
  end

  module Pkg
    module Net
      # Resolved against the top level, skipping the `Pkg::Net` cref -- a bare
      # `Timeout::Error` here would find `Pkg::Timeout::Error` too, but the
      # anchored spelling must not depend on that coincidence.
      class OpenTimeout < ::Pkg::Timeout::Error; end
    end
  end

  class Elsewhere
    class TimeoutError < ::Pkg::Timeout::Error; end
  end

  p Pkg::Net::OpenTimeout.ancestors[0, 3]
  p Elsewhere::TimeoutError.ancestors[0, 3]
  begin
    raise Elsewhere::TimeoutError, "timed out"
  rescue Pkg::Timeout::Error => e
    p [e.class, e.message]
  end
end

part "begin unknown const tail" do
  # A begin whose body is an unknown constant: the read emits a raise, whose C
  # type is the class struct, and assigning that to the slot the handler's value
  # settled on did not compile. Control never reaches the assignment.
  p(begin; NoSuchConst1; rescue NameError => e; "x"; end)
  p(begin; NoSuchConst2; rescue NameError; 5; end)
  p(begin; 7; rescue; 0; end)
  p(begin; NoSuchConst3; rescue NameError => e3; e3.class.to_s; end)
  def f; NoSuchConst4; rescue NameError; -1; end
  p f
  p(begin; [1,2]; rescue; 0; end)
end

part "const defined invalid name" do
  # Module#const_defined? validates the constant name. A defined name answers
  # true, an undefined-but-well-formed name answers false, and a malformed name
  # (lowercase / leading underscore / a non-identifier byte) raises NameError
  # "wrong constant name <name>".
  # (Only a literal name argument is folded; a runtime name rejects separately.)
  module M
    X = 1
  end

  p M.const_defined?("X")   # true
  p M.const_defined?(:X)    # true
  p M.const_defined?("Y")   # false (well-formed, undefined)
  p M.const_defined?(:Zz)   # false
  p M.const_defined?("X1")  # false

  def check(&blk)
    blk.call
    puts "no raise"
  rescue NameError => e
    puts e.message
  end

  check { M.const_defined?("name") }
  check { M.const_defined?("_Foo") }
  check { M.const_defined?("@x") }
  check { M.const_defined?("1A") }
  check { M.const_defined?("A B") }
  check { M.const_defined?("") }
  check { M.const_defined?(:lower) }
end

part "constant path off a dynamic scope resolves at runtime" do
  # `expr::NAME` where the scope is a runtime value (`self.class::Reason`,
  # optparse) resolves the constant off that value at runtime, walking its
  # ancestry -- so a subclass sees its own override.

  class Base
    Reason = "base"
    def reason; self.class::Reason; end
  end
  class Sub < Base
    Reason = "sub"
  end
  puts Base.new.reason
  puts Sub.new.reason
  holder = Base
  puts holder::Reason
end

part "defined x asks about the root namespace not the enclosing" do
  module Underscore
    module Rails
      if defined?(::Rails)
        puts "guard TRUE"
      else
        puts "guard false"
      end
    end
  end

  module Toplevel1
  end
  module Wrap
    module Toplevel1
      p defined?(::Toplevel1)
      p defined?(::Wrap)
      p defined?(::NotDefinedAnywhere)
    end
  end
end

part "kwarg only toplevel leading optional" do
  # One shape per file: a companion call that supplies the positional would
  # hide the case this checks.
  def top(a = nil, k: :default)
    "a=#{a.inspect} k=#{k.inspect}"
  end
  puts top(k: 1)
end

part "namespaced constant read via double colon" do
  class Foo
    BAR = 42
  end
  puts Foo::BAR
end

part "qualified definition form does not see the namespace" do
  # `class Store::Cart`'s cref is just [Cart] -- real Ruby raises
  # NameError for `DEFAULT`, naming the cref head's qualified path.

  module Store
    DEFAULT = 10
  end

  class Store::Cart
    def d
      DEFAULT
    rescue NameError => e
      "NameError: #{e.message}"
    end
  end

  puts Store::Cart.new.d
end

part "the same gate reads a nested path and a plain constant" do
  # Two constant-resolution rules rubygems and bundler lean on all through their
  # compatibility shims.
  #
  # 1. `if defined?(Const)` gates a whole definition. Whether the constant exists
  #    is fixed for a whole-program target, so the branch is decided at compile
  #    time -- and registration and emission have to decide it the SAME way, or a
  #    class reaches codegen with nothing registered behind it.
  # 2. A `::`-anchored path names the top level and nothing else, including when
  #    the definition it names comes LATER in the flattened program.

  # The same gate written against a nested path, and against a plain constant
  # assignment rather than a class.
  module Outer
    module Inner; end
  end
  p defined?(Outer::Inner)
  p defined?(Outer::Nope)
  p defined?(NEVER_ASSIGNED)
end

part "top level constant read and write" do
  MAX = 100
  puts MAX
end

part "top level def defines and calls" do
  def greet(name, punct = "!")
    "hi #{name}#{punct}"
  end
  puts greet("world")
  puts greet("you", "?")
end

part "unless defined is the vendored shim spelling of the same" do
  # Two constant-resolution rules rubygems and bundler lean on all through their
  # compatibility shims.
  #
  # 1. `if defined?(Const)` gates a whole definition. Whether the constant exists
  #    is fixed for a whole-program target, so the branch is decided at compile
  #    time -- and registration and emission have to decide it the SAME way, or a
  #    class reaches codegen with nothing registered behind it.
  # 2. A `::`-anchored path names the top level and nothing else, including when
  #    the definition it names comes LATER in the flattened program.

  # ...and `unless defined?` -- the vendored-shim spelling.
  unless defined?(Vendored)
    module Vendored
      VERSION = "0.1"
    end
  end
  p Vendored::VERSION
end
