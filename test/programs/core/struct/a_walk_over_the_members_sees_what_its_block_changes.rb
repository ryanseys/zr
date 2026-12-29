# Each method that calls a block for the members reads the next one from the
# struct, so it sees what the block changed.

S = Struct.new(:a, :b, :c)

s = S.new(1, 2, 3)
seen = []
s.each { |v| seen << v; s.c = 30 if v == 1 }
p seen, s

s = S.new(1, 2, 3)
seen = []
s.each_pair { |k, v| seen << [k, v]; s.b = 20 if k == :a }
p seen, s

s = S.new(1, 2, 3)
p s.to_h { |k, v| s.c = 33 if k == :a; [k, v] }

s = S.new(1, 2, 3)
p s.select { |v| s.b = 22 if v == 1; true }

# The value that `select` keeps is the one that the member has after the
# block.
s = S.new(1, 2, 3)
p s.select { |v| s.a = :changed if v == 1; true }
s = S.new(1, 2, 3)
p s.filter_map { |v| s.b = nil if v == 1; v }

# A block that stops the walk leaves the struct as it is then.
s = S.new(1, 2, 3)
p s.each { |v| s.c = :late; break v }
p s

# An `each` without a block has the size of the struct, and reads it later.
e = s.each
p e.size
s.a = :now
p e.first, e.to_a
