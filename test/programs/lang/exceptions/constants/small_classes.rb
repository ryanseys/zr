# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "const self ref raises name error" do
  # A top-level const assigned via `<CONST> = <Class>.new(...)` is not
  # yet defined while the right side runs. So when initialize (or any
  # method that it calls) reads <CONST>, the read raises NameError, as
  # in MRI.

  class App
    def initialize
      @arr = []
      @arr << 1   # force heap allocation so App is not value-type
      begin
        _ = APP
        puts "direct: no raise"
      rescue NameError => e
        puts "direct: " + e.message
      end
      helper
    end

    def helper
      begin
        _ = APP
        puts "indirect: no raise"
      rescue NameError => e
        puts "indirect: " + e.message
      end
    end
  end

  APP = App.new
  puts "after: APP class = " + APP.class.name
end

part "exception class constants" do
  # Builtin exception classes as first-class values: referencing the constant
  # (raise_error matchers, e.class comparisons, superclass walks) works like any
  # other builtin class object, and raise/rescue also resolves them by name.
  # RuntimeError.superclass is StandardError, as in CRuby.
  p IndexError
  p FrozenError
  x = ZeroDivisionError
  p x
  p IndexError.name
  begin; raise IndexError, "m"; rescue => e; p e.class == IndexError; end
  p KeyError.superclass
  p FrozenError.superclass
  p RuntimeError.superclass
  p NotImplementedError.superclass
  p FloatDomainError.ancestors.include?(RangeError)
  p IndexError < StandardError
  p LocalJumpError <= Exception
end

part "missing qualified constant raises name error with the full" do
  module Store
  end

  begin
    puts Store::MISSING
  rescue NameError => e
    puts "NameError: #{e.message}"
  end
end

part "nameerror name for constant" do
  module CM
    A = 1
  end
  begin
    CM.const_get(:nope)
  rescue NameError => e
    p e.name
  end
  begin
    CM::Nope
  rescue NameError => e
    p e.name
  end
end

part "uninit const raises nameerror" do
  # Uninitialised constant reads raise NameError instead of
  # silently returning 0.

  begin
    puts NONEXISTENT_CONST
  rescue NameError
    puts "uninit raised"
  end

  # Self-referential init `X = X + 1` reads X before X is bound;
  # CRuby raises NameError.
  begin
    X = X + 1
    puts X
  rescue NameError
    puts "self-ref raised"
  end
end

part "unset constant raises a name error" do
  begin
    puts UNDEFINED_CONST
  rescue NameError => e
    puts "caught: #{e.message}"
  end
end
