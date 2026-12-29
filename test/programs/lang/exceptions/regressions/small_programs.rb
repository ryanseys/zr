# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a raised exception is not frozen" do
  begin
    raise "x"
  rescue => e
    p e.frozen?
  end
  begin
    raise ArgumentError, "y"
  rescue ArgumentError => e
    p e.frozen?
    p e.nil?
  end
  ex = RuntimeError.new("z")
  p ex.frozen?
end

part "an uncaught throw raises uncaughtthrowerror carrying the" do
  p(begin; throw :nope, 42; rescue => e; e.class; end)
  v = begin; throw :y; rescue UncaughtThrowError => e; e.tag; end
  p v
  w = begin; throw :z, 7; rescue UncaughtThrowError => e; e.value; end
  p w
end

part "frozenerror receiver is the object that refused the write" do
  a = [1, 2].freeze
  r = begin; a << 3; rescue FrozenError => e; e.receiver.equal?(a); end
  p r
  r2 = begin; [1].freeze << 2; rescue FrozenError => e; e.receiver; end
  p r2
  s = ["x"].freeze
  r3 = begin; s.push("y"); rescue FrozenError => e; e.receiver; end
  p r3
  h = { a: 1 }.freeze
  r4 = begin; h[:b] = 2; rescue FrozenError => e; e.class; end
  p r4
end

part "hash fetch raises keyerror carrying the key whatever type" do
  begin
    {}.fetch(:sym)
  rescue KeyError => e
    p e.key
  end
  begin
    {}.fetch(42)
  rescue KeyError => e
    p e.key
  end
  begin
    {}.fetch("str")
  rescue KeyError => e
    p e.key
  end
  p({}.fetch(:s, "d"))
  p({}.fetch(7, 0))
  p({}.key?(:x))
  p({}["str"])
end

part "instance of asks for the exact class where is a walks the" do
  p ArgumentError.new.instance_of?(StandardError)
  p ArgumentError.new.instance_of?(ArgumentError)
  p ArgumentError.new.instance_of?(Exception)
  p ArgumentError.new.is_a?(StandardError)
  p RuntimeError.new.instance_of?(RuntimeError)
  p RuntimeError.new.instance_of?(StandardError)
  begin
    raise TypeError, "x"
  rescue => e
    p e.instance_of?(TypeError)
    p e.instance_of?(StandardError)
  end
end

part "interrupt signo is 2 however the exception was raised" do
  begin
    raise Interrupt
  rescue Interrupt => e
    p e.signo
  end
  begin
    raise Interrupt, "boom"
  rescue Interrupt => e
    p e.signo
    p e.message
  end
  p Interrupt.new.signo
end

part "iterating a beginless range raises typeerror naming" do
  begin
    (..5).each { |x| x }
    puts "no-raise-1"
  rescue TypeError => e
    puts e.message
  end
  begin
    (...5).each { |x| x }
    puts "no-raise-2"
  rescue TypeError => e
    puts e.message
  end
  (1..3).each { |x| print x }
  puts
end

part "keyerror descends from indexerror where argumenterror and" do
  begin
    raise ArgumentError, "x"
  rescue => e
    p e.class.superclass
  end
  begin
    raise TypeError, "y"
  rescue => e
    p e.class.superclass
  end
  begin
    {}.fetch(:missing)
  rescue KeyError => e
    p e.class.superclass
  end
  p ArgumentError.superclass
end

part "nameerror from a missing constant carries the name and the" do
  begin
    Object.const_get(:Nope)
  rescue NameError => e
    p e.name
    p e.message
    p e.receiver
  end
  begin
    Nonexistent
  rescue NameError => e
    p e.name
  end
end

part "nomethoderror receiver is the object the call was made on" do
  begin
    "s".no_such
  rescue NoMethodError => e
    p e.receiver
  end
  begin
    42.frobnicate
  rescue NoMethodError => e
    p e.receiver
  end
  begin
    3.14.no_way
  rescue NoMethodError => e
    p e.receiver
  end
end

part "push with a splat inside tap appends to the tapped array" do
  values = ["<url>"]
  result = [].tap do |words|
    words << "Usage:"
    words.push(*values.map { _1 })
  end.join(" ")
  raise unless result == "Usage: <url>"
  puts "ok"
end

part "random bytes raises argumenterror for a negative size" do
  r = Random.new(42)
  puts r.bytes(0).bytesize
  begin
    r.bytes(-1)
  rescue ArgumentError => e
    puts "ArgumentError"
    puts e.message
  end
  begin
    Random.bytes(-5)
  rescue ArgumentError
    puts "class ok"
  end
end

part "rescue matches by ancestry so standarderror lets an" do
  begin
    raise Interrupt
  rescue StandardError
    puts "wrong: StandardError caught Interrupt"
  rescue Exception => e
    puts "ok: #{e.class}"
  end
  begin
    raise ArgumentError, "x"
  rescue RuntimeError
    puts "wrong: RuntimeError caught ArgumentError"
  rescue ArgumentError
    puts "ok: ArgumentError"
  end
  begin
    raise ArgumentError, "y"
  rescue StandardError => e
    puts "ok: StandardError caught #{e.class}"
  end
  begin
    raise "plain"
  rescue RuntimeError => e
    puts "ok: RuntimeError caught #{e.class}"
  end
end

part "uncaughtthrowerror new wants both a tag and a value" do
  r0 = begin; UncaughtThrowError.new; rescue => e; e.class; end
  p r0
  r1 = begin; UncaughtThrowError.new(:tag); rescue => e; e.class; end
  p r1
  p UncaughtThrowError.new(:tag, 5).class
end
