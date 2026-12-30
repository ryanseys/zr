# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "exception subclass custom method" do
  # A user-defined method (or attr_reader) on an exception subclass dispatches:
  # the instance keeps its concrete class instead of collapsing to the base
  # exception type, while message/class/is_a? still route through the
  # exception machinery.
  class MyError < StandardError
    attr_reader :code
    def initialize(code = 7)
      super("failed(#{code})")
      @code = code
    end
    def detail = "boom detail"
  end

  puts MyError.new.detail
  e = MyError.new(42)
  puts e.detail
  puts e.code
  puts e.message
  puts e.class
  puts e.is_a?(MyError)
  puts e.is_a?(StandardError)
  puts e.is_a?(RuntimeError)
  begin
    raise MyError.new(9)
  rescue MyError => ex
    puts "#{ex.class}: #{ex.message} code=#{ex.code}"
  end
end

part "rescuing a middle class catches a raised leaf subclass" do
  class AppError < StandardError
  end
  class ValidationError < AppError
  end

  begin
    raise ValidationError, "bad input"
  rescue AppError => e
    puts "caught as AppError: #{e.send(:message)}"
  end
end

part "user exception subclass super chain and inherited" do
  # A user exception subclass with NO `initialize` inherits the native default:
  # `Plain.new(msg)` stores the message in the hidden slot, so `#message`
  # returns it and `instance_variables` is empty. Multi-level `super` chains
  # (`B < A < StandardError`, bare `super` forwarding) also resolve natively.

  class Plain < RuntimeError
  end
  p1 = Plain.new("hi")
  puts p1.message
  p p1.instance_variables

  class A < StandardError
    def initialize(msg = "a-default")
      super
    end
  end
  class B < A
    def initialize
      super()
      @tag = "b"
    end
    def tag; @tag; end
  end
  b = B.new
  puts b.message
  puts b.tag
  puts b.is_a?(A)

  class Done < StopIteration
  end
  puts Done.new("stop").message
end
