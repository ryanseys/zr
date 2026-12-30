# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "exception classes work across namespaces" do
  # Subclassing a nested error class from outside, raising with a
  # qualified path, and rescue-matching through the shared ancestor.

  module Errs
    class Base3 < StandardError
    end
  end

  class Deep < Errs::Base3
  end

  begin
    raise Deep, "boom"
  rescue Errs::Base3 => e
    puts "caught #{e.message}"
  end

  begin
    raise Errs::Base3, "direct"
  rescue StandardError => e
    puts "caught #{e.message}"
  end
end

part "exception detailed message" do
  # Exception#detailed_message returns "message (ClassName)". (The core method;
  # the optional error_highlight gem's source-snippet augmentation, which applies
  # to a few argument-style errors, is a separate concern and not reproduced.)

  # a RuntimeError carrying a message
  begin
    raise "boom"
  rescue => e
    p e.detailed_message            # "boom (RuntimeError)"
  end

  # an explicit class with a message
  begin
    raise StandardError, "bad state"
  rescue => e
    p e.detailed_message            # "bad state (StandardError)"
  end

  # no message -> the class name is used as the message
  begin
    raise RuntimeError
  rescue => e
    p e.detailed_message            # "RuntimeError (RuntimeError)"
  end

  # a user-defined exception subclass
  class MyError < StandardError; end
  begin
    raise MyError, "oops"
  rescue => e
    p e.detailed_message            # "oops (MyError)"
  end

  # message and detailed_message side by side
  begin
    raise "x"
  rescue => e
    p [e.message, e.detailed_message]   # ["x", "x (RuntimeError)"]
  end
end

part "exception namespaced default message" do
  # The default message of a namespaced exception class uses Ruby's
  # `::` module separator, as in "ActiveRecord::RecordNotFound".

  module ActiveRecord
    class RecordNotFound < StandardError
    end

    class RecordInvalid < StandardError
    end
  end

  module Outer
    module Inner
      class DeepError < StandardError
      end
    end
  end

  # Non-namespaced subclass with underscore in its name should NOT
  # get the underscore replaced (My_Class is one identifier).
  class My_Class < StandardError
  end

  puts ActiveRecord::RecordNotFound.new.message
  puts ActiveRecord::RecordInvalid.new.message
  puts Outer::Inner::DeepError.new.message
  puts My_Class.new.message
end

part "exception subclass eq exception" do
  class SubX < StandardError; end
  p(SubX.new("t") == StandardError.new("t"))

  e001 = SubX.new(3); f001 = e001.exception("other"); p f001.class; p f001.message

  p(SubX.new("t") == SubX.new("t"))    # => true
  p(SubX.new("m").exception.class)     # => SubX
  p(SubX.new("m").cause)               # => nil
  begin; raise SubX, "m"; rescue SubX => e002; p e002.cause; end   # => nil
end

part "exception subclass instance is a boxed value everywhere" do
  # A user-defined `class EE < Exception` instance works correctly
  # wherever it is passed, even through indirect construction and
  # yielding across module and class boundaries (the shape used by the
  # timeout gem's `ExitException`).

  module T
    class EE < Exception
    end
    class Er < RuntimeError
      def self.go(m)
        exc = EE.new(m)
        yield exc
      end
    end
  end
  T::Er.go("x") { |e| puts e.class; puts e.message }
end

part "exception subclass ivar reraise" do
  class PlainErr < StandardError; end
  class DataErr < StandardError
    attr_reader :data
    def initialize(d); super("data fail"); @data = d; end
  end
  begin
    raise PlainErr, "plain"
  rescue PlainErr => pe
    puts pe.message
  end
  begin
    raise DataErr.new(42)
  rescue StandardError => se   # broader catch: message works
    puts se.message
  end
  begin
    begin
      raise DataErr.new(7)
    rescue DataErr => de
      puts de.data
      raise
    end
  rescue => re
    puts "reraised: #{re.message}"
  end
  begin
    raise ArgumentError, "bad arg"
  rescue ArgumentError => ae
    puts ae.message
  end
end

part "exception subclass p inspect" do
  # `p` on a user exception subclass renders like #inspect does, not as the
  # object default.
  class E1 < StandardError; end
  class E2 < StandardError
    def initialize(m = "d"); super; end
  end
  p(E1.new("m"))
  p(E1.new("m").inspect)
  p(E1.new)
  p(E2.new)
  p(RuntimeError.new("via p"))
  a = [E1.new("in array")]
  p a
end

part "exception subclass raise 2arg" do
  class RecordInvalid < StandardError
    attr_reader :record
    def initialize(record)
      super("validation failed")
      @record = record
    end
  end
  begin
    raise RecordInvalid, "the-rec"
  rescue RecordInvalid => e
    puts e.message
    puts e.record
  end
end

part "exception super message" do
  # A user Exception subclass with a custom initialize that forwards to super must
  # carry the resolved message when raised WITHOUT an explicit message argument.
  # `raise E` calls the custom initialize, so the message is the default or
  # super-built one, not the class name.

  # Bare `super` forwards the defaulted param.
  class E < StandardError
    def initialize(m = "def"); super; end
  end
  begin; raise E; rescue => e; p e.message; end          # "def"
  begin; raise E, "x"; rescue => e; p e.message; end      # "x"
  begin; raise E.new; rescue => e; p e.message; end       # "def"
  begin; raise E.new("y"); rescue => e; p e.message; end  # "y"

  # super("...") with interpolation, raised argless.
  class F < StandardError
    def initialize(m = "dd"); super("wrapped: #{m}"); end
  end
  begin; raise F; rescue => e; p e.message; end           # "wrapped: dd"

  # No custom initialize: message defaults to the class name (unchanged fast path).
  class G < StandardError; end
  begin; raise G; rescue => e; p e.message; end           # "G"

  # Inherited user initialize from a user parent.
  class Base < StandardError
    def initialize(m = "base-def"); super; end
  end
  class Sub < Base; end
  begin; raise Sub; rescue => e; p e.message; end          # "base-def"

  # Custom initialize that also sets an ivar, raised argless.
  class H < StandardError
    def initialize(m = "oops", code = 42); @code = code; super(m); end
  end
  begin; raise H; rescue => e; p e.message; end            # "oops"

  # Built-in raises are unaffected.
  begin; raise StandardError; rescue => e; p e.message; end  # "StandardError"
  begin; raise "boom"; rescue => e; p e.message; end         # "boom"
end

part "extending a non module raises type error" do
  begin
    Object.new.extend(42)
  rescue TypeError => e
    puts "TypeError"
  end
end

part "module superclass raises rubys own type error" do
  # Every built-in CLASS is subclassable (`zr_abi::NOT_PAYLOAD_ROOTS` is a
  # denylist of the shapes that are not payload wrappers, not an allowlist
  # of the ones that are). What is left is the two superclasses RUBY
  # refuses, and zr compiles each into ruby's own raise rather than a
  # compile error naming zr.

  begin
    class WantsModule < Comparable
    end
  rescue TypeError => e
    puts "module: #{e.message}"
  end
  begin
    class WantsClass < Class
    end
  rescue TypeError => e
    puts "class: #{e.message}"
  end
end

part "rescue matches an included module" do
  module Alertable; end
  class AppError < StandardError
    include Alertable
  end
  begin
    raise AppError, "direct"
  rescue Alertable => e
    puts "alertable: #{e.message}"
  end
end

part "rescue walks class hierarchy" do
  # `rescue ParentClass => e` should catch a raised subclass
  # instance, and `e.is_a?(AncestorClass)` should walk the class
  # hierarchy. So a `raise C` where `C < B < A < StandardError` is
  # caught by `rescue B`, `rescue A` and `rescue StandardError`,
  # and `e.is_a?(X)` is true for each ancestor X.

  class A < StandardError; end
  class B < A; end
  class C < B; end

  # `rescue B` catches a raised C
  begin
    raise C, "boom"
  rescue B => e
    puts "caught B: " + e.message
  end

  # is_a? walks the chain
  begin
    raise C, "x"
  rescue => e
    puts "is_a A? " + (e.is_a?(A) ? "yes" : "no")
    puts "is_a B? " + (e.is_a?(B) ? "yes" : "no")
    puts "is_a C? " + (e.is_a?(C) ? "yes" : "no")
    puts "is_a StandardError? " + (e.is_a?(StandardError) ? "yes" : "no")
    puts "is_a String? " + (e.is_a?(String) ? "yes" : "no")
  end

  # Standard library exception hierarchy: ArgumentError < StandardError.
  # `rescue StandardError` should catch ArgumentError.
  begin
    raise ArgumentError, "bad"
  rescue StandardError => e
    puts "caught StandardError via ArgumentError: " + e.message
  end
end

part "user exception subclass uses native representation" do
  # A USER exception subclass is backed by the native `RubyException` (D3): a
  # custom ivar, `super` into the native `initialize` (which stores the message
  # in its hidden slot), and reflection all match CRuby -- `instance_variables`
  # is `[:@code]` only (NOT `@message`), and `@message` reads nil while
  # `#message` returns the super-provided text.

  class MyErr < StandardError
    def initialize(code)
      @code = code
      super("boom #{code}")
    end
    def code
      @code
    end
  end

  e = MyErr.new(42)
  puts e.message
  puts e.code
  puts e.is_a?(StandardError)
  p e.instance_variables
  p e.instance_variable_get(:@message)
  p e.instance_variable_get(:@code)
  begin
    raise MyErr, "direct"
  rescue StandardError => ex
    puts "#{ex.class}: #{ex.message}"
  end
end
