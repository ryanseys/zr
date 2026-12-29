# File and directory calls in the binary: write, read back, stat and remove.
require "tmpdir"
Dir.mktmpdir("zr-aot") do |dir|
  path = File.join(dir, "note.txt")
  File.write(path, "line one\nline two\n")
  puts File.size(path)
  puts File.readlines(path).map(&:chomp).inspect
  File.open(path, "a") { |f| f.puts "line three" }
  puts File.read(path).lines.length
  puts File.basename(path), File.extname(path)
  puts Dir.children(dir).inspect
end
# zr-test: limits build_mb=4096 run_mb=3072
