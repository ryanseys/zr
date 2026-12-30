# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a prepended module s method wins over the class s own" do
  class Animal
    def speak
      "generic"
    end
  end

  module Tagged
    def tag
      "base(#{super})"
    end
  end

  class Widget
    include Tagged
    def tag
      "widget"
    end
  end
  puts Widget.new.tag
end

part "prepend super basic" do
  # `super` inside a prepended method calls the original
  # (overridden) method body of the class.
  module M
    def hi
      "prepend-" + super
    end
  end

  class C
    def hi
      "base"
    end
    prepend M
  end

  puts C.new.hi
end

part "stacked prepends resolve in reverse declaration order" do
  # `prepend M1; prepend M2` -- M2 (most recently prepended) is closest,
  # ahead of M1, ahead of the class's own definition.

  module M1
    def label
      "m1"
    end
  end
  module M2
    def label
      "m2"
    end
  end
  class Stacked
    prepend M1
    prepend M2
    def label
      "own"
    end
  end
  puts Stacked.new.label
end
