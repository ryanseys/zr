def try = (p yield) rescue puts("#{$!.class}: #{$!.message}")
dir = Dir.new(".")
try { dir.send(:initialize, "/") }
dir.close
try { dir.send(:initialize, "/").class }
try { Dir.new(".").freeze.send(:initialize, "/") }
# A frozen Dir still closes, and a walk goes on when its block freezes the
# Dir. All else refuses it before it looks whether it is closed.
dir = Dir.new(".").freeze
try { dir.read }
try { dir.close }
try { dir.children }
try { Dir.new(".").tap { |open| open.each { open.freeze } }.frozen? }
try { dir.dup.scan }
# Dir#scan asks the open directory for the types, wherever the program is.
Dir.mkdir("outer")
Dir.mkdir("outer/inner")
File.write("outer/file", "")
dir = Dir.new("outer")
Dir.chdir("outer/inner") { try { dir.scan.sort } }
try { Dir.for_fd(IO.sysopen("outer")).scan.sort }
