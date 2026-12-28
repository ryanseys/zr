def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
try { Hash.new(1, capacity: 20)[:none] }
try { Hash.new(capacity: nil) }
try { Hash.new(1, capacity: "x") }
try { Hash.new(1, 2) }
try { Hash.new(foo: 1) }
try { Hash.new({ foo: 1 })[:any] }
try { Hash.new(1) { 2 } }
try { Class.new(Hash).new(3, capacity: 20)[1] }
try { Hash.instance_method(:initialize).parameters }
try { h = { a: 1 }; h.each { h.rehash } }
try { h = { a: 1 }; h.each { h.replace({ b: 1 }) } }
