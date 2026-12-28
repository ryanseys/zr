def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
dir = Dir.new(".")
try { dir.send(:initialize, "/") }
dir.close
try { dir.send(:initialize, "/").class }
try { Dir.new(".").freeze.send(:initialize, "/") }
