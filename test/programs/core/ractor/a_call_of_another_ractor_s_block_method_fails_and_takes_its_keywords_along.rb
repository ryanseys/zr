# A method that define_method made from a block belongs to the Ractor
# that made it, and a call from another one raises. The keywords that the
# call passed go with it: the calls after the error get none of them.
Warning[:experimental] = false

class Host
  define_method(:take) { |x = 1, **k| [x, k] }
end

r = Ractor.new do
  host = Host.new
  given = { z: 1 }
  shown = ->(*args) { args }
  log = []
  begin
    host.take(1, k: 2)
  rescue RuntimeError => e
    log << e.message
  end
  begin
    host.take(1, k: 2)
  rescue
    log << shown.call
  end
  begin
    host.take(1, **given)
  rescue
    log << shown.call
  end
  begin
    host.take(1, **given)
  rescue
    log << [3, 4].first(1) << [3, 4].join << 5.to_s
  end
  log
end
puts r.value.map(&:inspect)

# The report of an error and the error's `initialize` call such methods
# as well. An `initialize` that fails makes a new error, with no end.
class Exception
  define_method(:detailed_message) { |**| "own" }
end

2.times do
  Ractor.new { raise ArgumentError, "in a ractor" }.value
rescue Ractor::RemoteError => e
  p e.cause.class
end

class Exception
  define_method(:initialize) { |*| nil }
end

r = Ractor.new do
  raise "never made"
rescue SystemStackError => e
  e.class.name
end
p r.value
# zr-test: needs fibers
