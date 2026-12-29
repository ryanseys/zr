# The rows the raise saw, as Location objects: nil before a raise, and
# unchanged when set_backtrace replaces the strings.
def inner = raise("x")
def outer = inner

begin
  outer
rescue => e
  l = e.backtrace_locations
  p l.class, l.size, l.map(&:class).uniq
  f = l.first
  p f.lineno, f.label, f.base_label, f.path, f.to_s, f.inspect
  p f.absolute_path == File.expand_path(__FILE__)
  p l.map(&:to_s) == e.backtrace
end

p RuntimeError.new("y").backtrace_locations
e = RuntimeError.new("z")
e.set_backtrace(["a.rb:1:in 'm'"])
p e.backtrace_locations, e.backtrace

begin
  raise "w"
rescue => e2
  e2.set_backtrace(["b.rb:2"])
  p e2.backtrace_locations.size, e2.backtrace
end

# Errors that calls raise one after the other share the rows of the calls
# that go on. Each of them has all its rows, also when the others are gone.
def nest(depth, kept)
  kept << (raise("in #{depth}") rescue $!)
  if depth > 0
    nest(depth - 1, kept)
    [1].each { kept << (raise("out #{depth}") rescue $!) }
  end
  kept << (raise("end #{depth}") rescue $!)
end
kept = []
nest(5, kept)
kept = kept.values_at(0, 1, 4, 6, 7, 9, -1)
GC.start
kept.each do |error|
  puts "#{error.message}: #{error.backtrace_locations.map { |l| "#{l.lineno} #{l.label}" }.join(", ")}"
  p error.backtrace == error.backtrace_locations.map(&:to_s)
end
