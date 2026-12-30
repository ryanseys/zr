# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a bare double splat asks deconstruct keys for its keys" do
  # A bare `**` asks `deconstruct_keys` for the pattern's keys, as no rest
  # does. `**rest`, `**nil` and an empty pattern ask for every key (nil).
  o = Object.new
  def o.deconstruct_keys(keys) = (p keys; {a: 1, b: 2})
  case o
  in {a: 1, b: 2, **} then p :bare
  end
  case o
  in {a: 1, **r} then p r
  end
  case o
  in {a: 1, **nil} then p :nil_rest
  in {a: 1} then p :plain
  end
  case o
  in {} then p :empty
  in {**r} then p r
  end
end

part "a case in inside a method classifies by class and by" do
  class Classifier
    def classify(v)
      case v
      in Integer => n if n % 2 == 0
        "even int #{n}"
      in Integer
        "odd int"
      in String
        "string"
      else
        "other"
      end
    end
  end
  c = Classifier.new
  puts c.classify(4)
  puts c.classify(3)
  puts c.classify("hi")
end

part "case in deconstruct" do
  # case/in against a custom #deconstruct (array pattern).
  class Pt; def deconstruct; [1, 2]; end; end
  r = case Pt.new
      in [a, b] then [a, b]
      end
  p r
end

part "case in deconstruct absent" do
  # An array pattern against an object with no #deconstruct never matches; the
  # arm fails closed and the else branch is taken (as in CRuby).
  class NoDe; end
  r = case NoDe.new
      in [a, b] then "matched"
      else "nomatch"
      end
  p r
end

part "case in matches by class by alternation and by nil and" do
  # Test pattern matching (case/in)

  # Type-based matching
  def describe(val)
    case val
    in Integer
      "integer: #{val}"
    in String
      "string: #{val}"
    in Float
      "float"
    in true | false
      "boolean"
    in nil
      "nil"
    end
  end

  puts describe(42)       # integer: 42
  puts describe("hello")  # string: hello
  puts describe(3.14)     # float
  puts describe(true)     # boolean
  puts describe(nil)      # nil

  # Value matching
  def check(x)
    case x
    in 0
      "zero"
    in 1
      "one"
    in Integer
      "other int"
    end
  end

  puts check(0)   # zero
  puts check(1)   # one
  puts check(99)  # other int

  puts "done"
end

part "case in object with no deconstruct falls through to else" do
  # An array pattern asks `#deconstruct` at run time; a class without
  # one simply does not match (no raise), so the `else` arm runs.

  class Plain
  end
  o = Plain.new
  case o
  in [a, b]
    puts "matched"
  else
    puts "no deconstruct, fell to else"
  end
end

part "parenthesized pattern is the pattern inside" do
  # `(A | B)` in pattern position is just the alternation inside -- prism
  # wraps it in a ParenthesesNode, and the pattern walk must unwrap it both
  # where it stands alone and where a capture binds it.
  #
  # zr's pattern lowering had no parentheses arm, so the node fell through
  # to the generic expression rejection ("unsupported syntax at \"Integer |
  # String\"") -- anthropic's credential reader and jpt's path parser both
  # spell it this way.
  config = { expires_in: 300 }
  case config
  in { expires_in: (Integer | String) => expires_in }
    puts "expires: #{expires_in}"
  end

  segments = ["@", "name", "first"]
  case segments
  in [("@" | "$"), *rest]
    puts "anchored, rest=#{rest.inspect}"
  end

  case 42
  in (Integer | Float)
    puts "numeric"
  end
end
