# A program that fills the memory it may have gets a NoMemoryError that it
# can rescue, whether it was a large buffer or many small ones that found
# no room, and it goes on when it lets its data go.
size = File.read("/proc/self/status")[/VmSize:\s+(\d+)/, 1].to_i << 10
Process.setrlimit(Process::RLIMIT_AS, size + (200 << 20))
def fill
  kept = []
  yield kept while true
rescue NoMemoryError => e
  kept.clear
  p e
end
2.times { fill { |kept| kept << "x" * 5_000_000 } }
fill { |kept| kept << "x" * 100_000 }
fill { |kept| kept << [1] * 10_000 }
fill { |kept| kept << (1..5000).to_h { |i| [i, i] } }
fill { |kept| kept << (1 << 40_000_000) + 1 }
puts "end"
# zr-test: needs linux
