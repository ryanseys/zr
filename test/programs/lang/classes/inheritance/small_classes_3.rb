# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "runtime subclass dynamic self" do
  class B
    def self.who
      name
    end
    def self.make
      new
    end
    def self.tally
      @count = (@count || 0) + 1
    end
    def self.count = @count
    def self.describe_self
      "#{self} / #{self.name} / #{to_s}"
    end
  end

  k = Class.new(B)
  def k.name = "K"

  puts B.who
  puts k.who
  puts k.make.class == k
  puts k.describe_self
  B.tally
  k.tally
  k.tally
  p [B.count, k.count]

  # variable-held compile-time class still right
  h = B
  puts h.who
  # sibling class-method call through dynamic self
  class Registry
    def self.create
      build(:x)
    end
    def self.build(tag)
      "#{name}:#{tag}"
    end
  end
  r = Class.new(Registry)
  def r.build(tag) = "override:#{tag}"
  puts Registry.create
  puts r.create
end

part "self operator subclass dispatch" do
  # `self[k]` and `self[k] = v` from inside a parent-defined method
  # call the subclass override at runtime, not the parent's operator.
  # This is the operator form of a bare method call to a subclass.
  #
  # Roundhouse example: ActiveRecord::Base#fill_timestamps does
  # `self[:updated_at] = now if cols.include?(:updated_at)`, and
  # the call goes to the column code of the subclass. No model
  # raises NotImplementedError.

  class Base
    def [](name)
      raise NotImplementedError
    end

    def []=(name, value)
      raise NotImplementedError
    end

    def fetch
      self[:foo]
    end

    def fill
      self[:foo] = "bar"
    end
  end

  class Article < Base
    def [](name); "result"; end
    def []=(name, value); @foo = value; end
    def foo; @foo; end
  end

  a = Article.new
  puts a.fetch
  a.fill
  puts a.foo
end

part "super qualified superclass" do
  module A
    module B
      class Handler
        def initialize; @req = 1; end
        def greet; "hi from #{@req}"; end
      end
    end
  end
  class Child < A::B::Handler
    def initialize
      super
      @ws = 2
    end
  end
  c = Child.new
  puts c.greet
  puts "ok"
end
