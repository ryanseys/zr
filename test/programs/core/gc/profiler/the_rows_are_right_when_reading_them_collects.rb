# GC::Profiler.raw_data allocates while it reads the rows, and each collection
# that this starts adds a row. The rows then move to a larger buffer.
GC::Profiler.enable
60.times { GC.start }
GC.stress = true
rows = GC::Profiler.raw_data
GC.stress = false
p rows.size >= 60
p rows.each_cons(2).all? { |a, b| b[:GC_SEQUENCE] == a[:GC_SEQUENCE] + 1 }
p rows.all? { |row| row[:GC_TIME] >= 0 && row[:HEAP_TOTAL_SIZE].positive? && row[:GC_FLAGS].is_a?(Hash) }
GC::Profiler.disable
