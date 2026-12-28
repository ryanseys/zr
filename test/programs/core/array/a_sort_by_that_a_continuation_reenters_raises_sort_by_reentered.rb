# A continuation that a comparison of sort_by's keys took cannot enter it
# again after sort_by returned. sort and sort_by free their memory once,
# also for a long list and after an error.
verbose, $VERBOSE = $VERBOSE, nil
require "continuation"
$VERBOSE = verbose
class Key
  class << self
    attr_accessor :cont, :failing
  end
  attr_reader :rank

  def initialize(rank) = @rank = rank

  def <=>(other)
    callcc { |k| Key.cont = k } unless Key.cont
    raise "no order" if Key.failing
    rank <=> other.rank
  end
end
def by_key(times)
  Key.cont = nil
  e = nil
  begin
    result = (1..100).to_a.reverse.sort_by { |n| Key.new(n) }
  rescue => e
  end
  times -= 1
  Key.cont.call if times.positive?
  [e.class, e&.message, result&.first(3)]
end
p by_key(1), by_key(2), by_key(4)
Key.failing = true
p by_key(1), by_key(3)
Key.failing = false
p((1..100).map { Key.new(-_1) }.sort.first(2).map(&:rank))
