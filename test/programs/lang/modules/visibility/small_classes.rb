# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "module function can call another modules function" do
  # Pre-existing gap found by 14.2's cross-package test: module-function
  # bodies live inside a generated `pub mod` (a real child module), so a
  # reference to a sibling top-level module didn't resolve. One file, no
  # packages needed.

  module A
    def self.f
      41
    end
  end
  module B
    def self.g
      A.f + 1
    end
  end
  puts B.g
end

part "module function include" do
  module MF
    module_function
    def helper(x); x * 2; end
    def greet; "hi"; end
  end
  class Use
    include MF
    def go; helper(3); end
    def hello; greet; end
  end
  p Use.new.go
  p Use.new.hello
  p MF.helper(3)
  p MF.greet

  module MF2
    def named(x); x + 1; end
    module_function :named
  end
  class Use2
    include MF2
    def go; named(1); end
  end
  p Use2.new.go
  p MF2.named(1)

  module Util
    module_function
    def twice(n); n * 2; end
  end
  class Base
    include Util
  end
  class Child < Base
    def go; twice(5); end
  end
  p Child.new.go

  module Sh
    module_function
    def label; "mod"; end
  end
  class Own
    include Sh
    def label; "own"; end
    def go; label; end
  end
  p Own.new.go
end

part "module function is callable via its own def self" do
  module Utility
    def self.triple(x)
      x * 3
    end
  end
  puts Utility.triple(4)
end

part "module function with a name promotes an instance method" do
  # `module_function :name` (argument form) promotes an already-defined
  # instance method to a module (class) method callable as M.name.
  module M
    def which(x)
      return x if x == "found"
      nil
    end
    module_function :which

    def exist?(x)
      !which(x).nil?
    end
    module_function :exist?
  end

  puts M.exist?("found")
  puts M.exist?("missing")
  puts M.which("found")
end
