def ask(&)
  p Ractor.new(&).value
rescue Ractor::RemoteError => e
  p e.cause.class, e.cause.message
end
Warning[:experimental] = false
Thread.report_on_exception = false
$own = 1
ask { $own }
ask { $own = 2 }
ask { defined?($own) }
ask { alias $other $own }
class Shared; end
ask { Shared.class_eval { def added = 1 } }
ask { Shared.extend(Comparable) }
Shared.instance_variable_set(:@kept, 1)
ask { Shared.instance_variable_get(:@kept) }
ask { Shared.remove_instance_variable(:@kept) }
ask { Class.new { def own = 1 }.new.own }
list = [1]
begin
  Ractor.make_shareable(proc { list << 1 })
rescue => e
  p e.class
end
# zr-test: needs fibers
