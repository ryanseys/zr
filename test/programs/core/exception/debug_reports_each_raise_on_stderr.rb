$DEBUG = true
def m = raise(IOError, "io")
begin; m; rescue IOError; end
begin; raise RuntimeError, "set", ["elsewhere:9"]; rescue; end
begin; [].fetch(3); rescue IndexError; end
begin; throw :zz; rescue UncaughtThrowError; end
begin; exit 3; rescue SystemExit; end
catch(:a) { throw :a }
$DEBUG = false
begin; raise "quiet"; rescue; end
puts "done"

# `$!` is nil while the report asks the error for its message, and the
# error while the report is written. An error of the write is one more
# raise to report, until the stack is full.
class Told < StandardError
  def to_s = "told #{$!.inspect}"
end
report = Object.new
def report.write(*parts) = STDOUT.puts("#{parts.join.chomp}, #{$!.class}")
$stderr = report
$DEBUG = true
begin; raise Told; rescue Told; end
def report.write(*) = raise("again")
begin
  raise "first"
rescue SystemStackError => e
  $DEBUG = false
  p e.message, e.cause
end
