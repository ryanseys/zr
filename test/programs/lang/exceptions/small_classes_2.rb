# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "poly recv int iterators" do
  # times / upto / downto with a block, on a receiver only known to be an
  # Integer at run time. The arm that unboxes a boxed receiver and re-dispatches
  # through the typed Integer emitters only ever ran for the BLOCKLESS names, so
  # these raised NoMethodError naming Integer, the class that defines them.
  def pick(n) = n > 0 ? 3 : "x"

  v = pick(1)
  acc = []
  v.times { |i| acc << i }
  v.upto(5) { |i| acc << i }
  v.downto(1) { |i| acc << i }
  p acc

  # each answers the receiver, and a break value is still the call's value
  p v.times { |i| i }
  p v.upto(5) { |i| i }
  p v.downto(1) { |i| i }
  p(v.times { |i| break i * 10 if i == 2 })

  # a receiver that is not an Integer answers NoMethodError, as CRuby does --
  # the plain coercion the blockless names use would have run the loop zero
  # times instead
  begin
    pick(0).times { |i| p i }
  rescue NoMethodError => e
    p e.message
  end

  # and nil short-circuits through a safe-nav guard
  def maybe(n) = n > 0 ? 3 : nil
  [1, 0].each do |k|
    w = maybe(k)
    p w&.times { |i| i }
    p w&.upto(5) { |i| i }
    p w&.downto(1) { |i| i }
  end
end

part "raise shortform default args" do
  # A short-form `raise Cls, "msg"` of an exception whose initialize has
  # defaulted parameters (positional or keyword) fills those defaults. The
  # raise passes only the message to initialize.
  class Boom < StandardError
    attr_reader :level, :code
    def initialize(message, level = 7, code: 3)
      super(message)
      @level = level
      @code = code
    end
  end

  begin
    raise Boom, "one-arg raise"
  rescue Boom => e
    puts "#{e.message} level=#{e.level} code=#{e.code}"
  end

  begin
    raise Boom.new("explicit", 8, code: 9)
  rescue Boom => e
    puts "#{e.message} level=#{e.level} code=#{e.code}"
  end
end

part "raise with an exception hook" do
  # `raise obj, "msg"` where obj's class overrides #exception does not even
  # BUILD: codegen hands the constructed object to the raise-argument
  # coercion unboxed, where a boxed value is wanted, and the generated program
  # is rejected. Any program using this shape fails to compile, so this gap
  # "diverges" by failing to produce a binary at all.
  class WithHook
    def exception(msg = nil)
      RuntimeError.new("custom exception hook: #{msg}")
    end
  end

  begin
    raise WithHook.new, "hi"
  rescue => e
    puts e.message
  end

  begin
    raise WithHook.new
  rescue => e
    puts e.message
  end
end

part "raising a non exception is a type error" do
  # `raise <non-exception>` coerces at runtime -- a String becomes a
  # RuntimeError, everything else raises CRuby's TypeError.

  def try
    yield
  rescue TypeError => e
    puts "TypeError: #{e.message}"
  end
  try { raise 42 }
  try { raise nil }
  try { raise :sym }
  begin
    raise "boom"
  rescue RuntimeError => e
    puts "RuntimeError: #{e.message}"
  end
  mixed = [Object.new, "msg"]
  begin
    raise mixed[1]
  rescue RuntimeError => e
    puts "poly string: #{e.message}"
  end
  begin
    raise mixed[0]
  rescue TypeError => e
    puts "poly object: #{e.message}"
  end
end
