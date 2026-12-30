# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a module s state is shared by every class that includes" do
  class Animal
    def speak
      "generic"
    end
  end

  class Base
    @@count = 0
    def bump
      @@count += 1
    end
    def count
      @@count
    end
  end

  class Sub < Base
    def bump_twice
      @@count += 1
      @@count += 1
    end
  end

  b = Base.new
  s = Sub.new
  b.bump
  s.bump_twice
  puts b.count
  puts s.count
end

part "class prepend ancestors" do
  # A prepended module precedes the class in #ancestors, and dispatch finds the
  # prepended method first.
  module M; def hi; "M"; end; end
  class C; prepend M; def hi; "C"; end; end
  p C.ancestors
  p C.ancestors.include?(M)
  p C.new.hi

  # last prepend lands closest to the front; includes still follow the class
  module A; end
  module B; end
  module I; end
  class Multi
    prepend A
    prepend B
    include I
  end
  p Multi.ancestors
  p(Multi <= A)
  p(Multi < B)

  # a class with no prepend is unchanged
  class Plain; include I; end
  p Plain.ancestors

  # prepend is visible through inheritance
  module P2; end
  class Base2; prepend P2; end
  class Sub2 < Base2; end
  p Sub2.ancestors
end

part "prepend and include together resolve in correct precedence" do
  # MRO here is `Pre, Own, Inc, Object` -- `Own`'s own `label` calls
  # `super` and reaches `Inc` (the next ancestor after `Own`); `Pre`'s
  # `label` calls `super` and reaches `Own`.

  module Pre
    def label
      "pre(#{super})"
    end
  end
  module Inc
    def label
      "inc"
    end
  end
  class Own
    prepend Pre
    include Inc
    def label
      "own(#{super})"
    end
  end
  puts Own.new.label
end
