# An error that the program's Warning.warn raises comes out of what gave
# the warning. A constant or a method that the warning is about has its
# new value only where ruby warns after the change.
$VERBOSE = true
def Warning.warn(message, category: nil) = raise(ArgumentError, "W: #{message.chomp[/warning: .*/]}")
def try(name)
  puts "#{name}: #{yield.inspect}"
rescue ArgumentError => e
  puts "#{name}: #{e.message}"
end

X = 1
try("const_set") { Object.const_set(:X, 2) }
try("the constant") { X }
try("a constant in a string") { eval("X = 3") }
try("the constant again") { X }
try("def in a string") { eval("def zz = 1"); eval("def zz = 2") }
try("the method") { zz }
try("a global") { $not_there }
try("an unused literal") { eval("def zy\n self\n 5\nend; :parsed") }
try("object_id") { Class.new { def object_id = 1 }; :made }
try("Kernel#warn") { warn "warning: hello"; :warned }
try("to_f") { "1e400".to_f }
try("Regexp") { Regexp.new("[aa]") }
try("Struct") { Struct.new("Foo", :a); Struct.new("Foo", :b); :made }
try("$;") { $; = "a"; :set }
try("split") { "a b".split }
try("$,") { $, = "x"; :set }
try("join") { [1, 2].join }
try("undef") { Object.class_eval { undef_method :object_id }; :gone }
$VERBOSE = nil
try("not verbose") { $not_there_either }
# zr-test: needs macos linux
