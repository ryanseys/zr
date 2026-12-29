# A match that must be able to go back to each character of a long text
# needs a stack larger than the text. When memory has no room for it, the
# match ends with a NoMemoryError, and `$~` stays as it was.
require "strscan"

LONG = "abc\n" * 1_000_000
size = File.read("/proc/self/status")[/VmSize:\s+(\d+)/, 1].to_i << 10
Process.setrlimit(Process::RLIMIT_AS, size + (60 << 20))

def failing
  p yield
rescue NoMemoryError => e
  p e
end

"before" =~ /for/
failing { LONG =~ /b.*b/m }
p $~
failing { LONG.match?(/(b.*b)/m) }
failing { LONG.start_with?(/a.*b/m) }
failing { LONG.rindex(/a.*b/m) }
failing { LONG.sub(/b.*b/m, "") }
failing { LONG.gsub(/b.*b/m, "") }
failing { LONG.gsub(/b.*b/m) { "" } }
failing { LONG.scan(/b.*b/m) }
failing { LONG.split(/b.*b/m) }
failing { LONG.partition(/b.*b/m) }
failing { StringScanner.new(LONG).scan(/a.*b/m) }
failing { StringScanner.new(LONG).scan_until(/b.*b/m) }
p $~, LONG[/b.\n/]
p LONG.succ.size
# zr-test: needs linux
