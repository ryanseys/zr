def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
try { [String.new("a", encoding: nil), String.new("a", capacity: nil), String.new(encoding: nil).encoding] }
try { String.new("é", capacity: 10).encoding }
try { String.new(nil) }
try { String.new(capacity: "x") }
try { String.new("a", foo: 1) }
try { "abc".dup.send(:initialize) }
try { "abc".dup.send(:initialize, capacity: 5) }
try { "abc".dup.send(:initialize, encoding: "BINARY").encoding }
try { "abc".freeze.send(:initialize) }
try { "abc".freeze.send(:initialize, "abc") }
try { "abc".freeze.send(:initialize, capacity: 1) }
