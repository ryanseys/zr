# The operators of Float and Integer, changed while a method that uses them
# runs, and by a refinement.

class Float
  alias plain_plus +
  alias plain_times *
  alias plain_less <
  alias plain_minus -@
end

CHANGES = {
  plus: -> { Float.class_eval { def +(other) = plain_plus(other).plain_plus(1000.0) } },
  times: -> { Float.class_eval { def *(other) = :"times_#{other}" } },
  less: -> { Float.class_eval { def <(other) = !plain_less(other) } },
  minus: -> { Float.class_eval { def -@ = plain_minus.plain_times(10.0) } },
}
RESETS = -> { Float.class_eval { alias_method :+, :plain_plus; alias_method :*, :plain_times; alias_method :<, :plain_less; alias_method :-@, :plain_minus } }

def run(at, change)
  x = 0.5
  seen = []
  i = 0
  while i < 5
    change.call if i == at
    x += 0.25
    y = x * 2.0
    seen << x << y << (x < 1.0) << -x
    i += 1
  end
  seen
end

p run(9, -> {})
CHANGES.each do |name, change|
  p name, run(2, change)
  RESETS.call
end
p run(9, -> {})

# The operands that an operator of the program gets, and their classes.
class Float
  def /(other) = [self, other, self.class]
end
def divides(a) = [(a * 2.0) / 4, (a + 1) / (a * 3.0), 1 / a]
p divides(1.5), divides(1.5e300)

class Integer
  alias plain_plus +
  def +(other) = other.is_a?(Float) ? [:float, self, other] : plain_plus(other)
end
def adds(n, x)
  y = x * 0.5
  [n + y, n + 1, y + n]
end
p adds(3, 5.0)

module Shifted
  refine Float do
    def -(other) = "#{self} less #{other}"
    def >(other) = super ? :yes : :no
  end
end

def before(a) = [(a + a) - 0.5, (a + a) > 1.0]
using Shifted
def after(a)
  x = a + a
  x = x - 0.5
  [x, (a + a) > 1.0, a * 0.1 > a]
end
p before(1.5), after(1.5)

module Math
  class << self
    alias plain_sqrt sqrt
  end
end
def roots(x)
  y = Math.sqrt(x) + Math.sqrt(x * 1.0)
  def Math.sqrt(v) = plain_sqrt(v).plain_times(-1.0)
  [y, Math.sqrt(x) + Math.sqrt(x * 1.0)]
end
p roots(4.0)
