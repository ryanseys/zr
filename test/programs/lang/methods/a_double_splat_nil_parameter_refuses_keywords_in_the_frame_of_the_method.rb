# A method, a lambda or a block with `**nil` refuses keywords, also an
# empty name of them, with an error in its own frame. `&nil` refuses a
# block in the same way.
def nk(a, **nil) = a
def bt
  yield
rescue ArgumentError => e
  puts "#{e.message}: #{e.backtrace_locations.first(3).map { |l| "#{l.lineno} #{l.label}" }.join(" | ")}"
end
bt { nk(1, a: 1) }
bt { nk(1, **{a: 1}) }
bt { nk(1, **{"a" => 1}) }
l = ->(a, **nil) { a }
bt { l.(1, k: 1) }
bt { l.call(1, k: 1) }
pr = proc { |a, **nil| a }
bt { pr.(1, k: 1) }
bt { [1].each { |x| pr.call(x, k: 1) } }
self.class.define_method(:dm) { |**nil| 1 }
bt { dm(k: 1) }
class NI; def initialize(**nil); end; end
bt { NI.new(k: 1) }
bt { NI.new(**{"k" => 1}) }
def nb(&nil) = 1
bt { nb { } }
bt { nb(1) }
bt { nk }
bt { method(:nk).call(1, k: 1) }
bt { send(:nk, 1, k: 1) }
bt { nk(k: 1) }
TracePoint.new(:raise) { |tp| p [tp.lineno, tp.method_id, tp.raised_exception.message] }.enable do
  bt { nk(1, k: 2) }
  bt { nk() }
end
