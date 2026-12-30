# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "a call may fill some defaulted parameters and leave the" do
  # Default arguments at call sites, and the scope of a default
  # expression. Each section covers a distinct dispatch path. The
  # class names are specific to each path (SelfDefault / CalleeFoo).

  # ---- Partial defaulting ----
  # Caller supplies some leading positional args; trailing defaults
  # fill the rest.
  class M
    def f(a, b = 1, c = 2)
      puts a + b + c
    end
  end
  m = M.new
  m.f(10)             # 13
  m.f(10, 20)         # 32
  m.f(10, 20, 30)     # 60
end

part "a constructor s default parameter fills when the argument" do
  # Default arguments at call sites, and the scope of a default
  # expression. Each section covers a distinct dispatch path. The
  # class names are specific to each path (SelfDefault / CalleeFoo).

  # ---- Constructor default ----
  # `Counter.new` (no arg) and `Counter.new(7)` both need to compile.
  class Counter
    def initialize(start = 0)
      @n = start
    end
    attr_reader :n
  end
  puts Counter.new.n         # 0
  puts Counter.new(7).n      # 7
end

part "a default reaches an implicit self call in the same class" do
  # Default arguments at call sites, and the scope of a default
  # expression. Each section covers a distinct dispatch path. The
  # class names are specific to each path (SelfDefault / CalleeFoo).

  # ---- Implicit-self call inside same class ----
  # Bare-method dispatch from within a class body must also fill in
  # the callee's defaults.
  class SelfDefault
    def initialize
      bar
      bar(99)
    end
    def bar(x = 42)
      puts x
    end
  end
  SelfDefault.new
  # 42
  # 99
end

part "kwargs double splat forward" do
  # Forwarding a `**hash` into a callee's keyword-rest (`**opts`) parameter.
  # The forwarded hash's entries must reach `opts`; the kwrest param keeps its
  # Symbol-keyed hash type (it receives the whole hash, not a value type).
  def collect(**opts)
    opts
  end

  h = {a: 1, b: 2}
  p collect(**h)            # {a: 1, b: 2}
  p collect(c: 3, **h)      # {c: 3, a: 1, b: 2}  -- literal before splat
  p collect(**h, a: 9)      # {a: 9, b: 2}        -- splat then literal (last wins)

  # Reading a single key back out of the kwrest hash.
  def fetch_a(**opts)
    opts[:a]
  end
  p fetch_a(**h)            # 1

  # A named keyword param alongside a kwrest: the named key is consumed,
  # the rest flow into the kwrest hash.
  def split(a:, **rest)
    [a, rest]
  end
  abc = {a: 1, b: 2, c: 3}
  p split(**abc)            # [1, {b: 2, c: 3}]

  # A positional param of the same name does NOT consume a forwarded key: the
  # key stays in the keyword-rest (only keyword params consume).
  def split_positional(a, **rest)
    [a, rest]
  end
  p split_positional(1, **abc)   # [1, {a: 1, b: 2, c: 3}]

  # Forwarding the kwrest onward to another **kw callee.
  def outer(**opts)
    collect(**opts)
  end
  p outer(x: 1, y: 2)       # {x: 1, y: 2}
end
