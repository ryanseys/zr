p Thread.new(k: 1) { |k: 5| k }.value
p Thread.new(1, k: 1) { |a, k: 5| [a, k] }.value
p Thread.new(1, k: 1) { |*a, **k| [a, k] }.value
p Thread.start(k: 1) { |k: 5| k }.value
p Thread.fork(k: 1) { |*a, **k| [a, k] }.value

keywords = { k: 1 }
p Thread.new(**keywords) { |*a, **k| [a, k] }.value
p Thread.new(*[1], **keywords) { |*a, **k| [a, k] }.value
p Thread.new({ k: 1 }) { |a, k: 5| [a, k] }.value
p Thread.new({ "a" => 1 }) { |a, **k| [a, k] }.value
p Thread.new("a" => 1) { |a, **k| [a, k] }.value

# One array spreads over the block's parameters, also next to an empty **.
p Thread.new([1, 2]) { |a, b| [a, b] }.value
p Thread.new([1, 2], **{}) { |a, b| [a, b] }.value

# A lambda and a method check them.
taker = ->(a, k:) { [a, k] }
def take(a, k:) = [a, k]
p Thread.new(1, k: 2, &taker).value
p Thread.new(1, k: 2, &method(:take)).value
[{}, { j: 1 }, { k: 1, j: 2 }].each do |given|
  thread = Thread.new(1, **given, &taker)
  thread.report_on_exception = false
  thread.value
rescue ArgumentError => e
  p e.message
end

# A subclass hands them on through `super`.
class Zsuper < Thread
  def initialize(*, **) = super
end

class Own < Thread
  def initialize(a, k: 0)
    super { [a, k] }
  end
end
p Zsuper.new(1, k: 3) { |a, k: 0| [a, k] }.value
p Zsuper.start(1, k: 2) { |*a, **k| [a, k] }.value
p Own.new(1, k: 2).value
# zr-test: needs fibers
