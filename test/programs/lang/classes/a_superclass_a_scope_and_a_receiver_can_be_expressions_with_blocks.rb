# The expression of a superclass, of the scope of a class or a module, of
# `class <<` and of a def's receiver belongs to the code around it: its
# blocks and evals read and write the locals there.
from_a_block = lambda do
  y = String
  class ByBlock < [1].map { y }.first; end
  ByBlock.superclass
end
p from_a_block.call

from_an_eval = lambda do
  y = String
  class ByEval < eval("y"); end
  ByEval.superclass
end
p from_an_eval.call

writes = lambda do
  y = 1
  class Writes < [1].map { y += 1; Integer }.first.then { Object }; end
  y
end
p writes.call

scope = lambda do
  y = Comparable
  module (eval("y"))::Made; end
  class ([1].map { y }.first)::MadeToo; end
  y.constants.sort
end
p scope.call

singleton = lambda do
  y = self
  class << [1].map { y }.first
    def one = 1
  end
  one
end
p singleton.call

def in_a_method
  y = self
  class << [1].map { y }.first
    def two = 2
  end
  two
end
p in_a_method

receiver = lambda do
  y = self
  def (y.then { |z| z }).three = 3
  three
end
p receiver.call

def receiver_in_a_method
  y = self
  def (y.then { |_| y }).four = 4
  four
end
p receiver_in_a_method
# zr-test: needs macos linux
