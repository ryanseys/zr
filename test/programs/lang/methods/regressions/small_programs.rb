# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "int array literal lshift heterogeneous" do
  # `<Integer array literal> << <non-Integer>` shape (`[1, 2] << "c"`).
  # Pushing a non-Integer element onto a literal Integer array gives
  # a heterogeneous array, as in CRuby.
  #
  # This test covers direct ArrayNode literals on the LHS only, not a
  # stored ivar / local (`@slots = [nil] * N; @slots << ...`).
  p ([1, 2] << "c") == [1, 2, "c"]       # true
  p ([1, 2] << nil) == [1, 2, nil]       # true
  p ([1, 2] << 3) == [1, 2, 3]           # true (int <<, no lift)
end

part "multi target nested" do
  # MultiTargetNode -- nested LHS in destructuring multi-assign.
  #
  #   a, (b, c), d = 1, [2, 3], 4
  #
  # Each parenthesized group on the LHS is a MultiTargetNode that
  # recursively unpacks its slot of the RHS. Here each inner-array RHS
  # slot holds one element type (Integer, String or Float). This test
  # does not cover two-level nesting where intermediate slots are
  # heterogeneous.

  a, (b, c), d = 1, [2, 3], 4
  puts a    # 1
  puts b    # 2
  puts c    # 3
  puts d    # 4

  # String-typed inner array
  x, (s, t), y = 10, ["hello", "world"], 20
  puts x    # 10
  puts s    # hello
  puts t    # world
  puts y    # 20
end

part "nomethoderror carries the arguments and whether the call" do
  p NoMethodError.new("m", :nm, [1, 2]).args
  p NoMethodError.new("m", :nm, [1], true).private_call?
  p NoMethodError.new("m", :nm, [1]).private_call?
end

part "parens multi stmt and local write expr" do
  # Verify two expression-context constructs:
  # - `(stmt1; stmt2; ...; expr)` — leading statements run for
  #   side effects; the value of the parens is the last expression.
  # - `local = expr` and `local OP= expr` used as expressions —
  #   they assign and yield the new value of the local.

  # (1) Multi-stmt parens — leading side effects must run.
  x = 0
  y = (x = x + 1; x = x + 1; x)
  puts x      # 2
  puts y      # 2

  # (2) `local = expr` as the value of an outer expression.
  a = 0
  b = (a = 5)
  puts a      # 5
  puts b      # 5

  # (3) `local OP= expr` as the value of an outer expression.
  c = 10
  d = (c += 3)
  puts c      # 13
  puts d      # 13
end

part "sort reduce" do
  # Test Array#sort, reduce, min, max, sum

  arr = (1..10).to_a
  arr.reverse!

  # sort
  sorted = arr.sort
  puts sorted.first  # 1
  puts sorted.last   # 10

  # min/max/sum
  puts arr.min   # 1
  puts arr.max   # 10
  puts arr.sum   # 55

  # reduce
  puts arr.reduce(0) { |sum, x| sum + x }   # 55
  puts arr.reduce(1) { |prod, x| prod * x } # 3628800

  # inject (alias)
  puts arr.inject(0) { |s, x| s + x }  # 55
end

part "str nul bound slice bytes" do
  # A string with embedded NUL bytes is not cut at the first NUL:
  #
  #   - an s[a, n] slice reads past a NUL that comes after a.
  #   - s.bytes[i] includes the bytes after the first NUL.
  #
  # Concat also keeps the NULs.

  nul = 0.chr
  s = "abc" + nul + "def"
  puts "len=#{s.length}"
  puts "slice_full=#{s[0, 7].length}"
  puts "slice_after_nul=#{s[4, 3].length}"
  puts "slice_around_nul=#{s[2, 3].length}"
  puts "b0=#{s.bytes[0]}"
  puts "b3=#{s.bytes[3]}"
  puts "b4=#{s.bytes[4]}"
  puts "b6=#{s.bytes[6]}"
  puts "bytes_len=#{s.bytes.length}"
end

part "transpose gc root" do
  # `Array#transpose` builds the result array and its inner columns.
  # A collection that the next column's allocation triggers must not
  # free the result array.
  #
  # Trigger: a transpose of a large array-of-arrays. Optcarrot's
  # `(0..7).map { (0...0x10000).map {...} }.transpose` allocates
  # 8 outer + 65536 × 8 inner ints in close succession.

  big = (0..7).map { |a| (0..1023).map { |b| a * 1000 + b } }.transpose
  puts big.length        # 1024
  puts big[0].length     # 8
  puts big[100][3]       # 3*1000 + 100 = 3100
  puts big[1023][7]      # 7*1000 + 1023 = 8023
end
