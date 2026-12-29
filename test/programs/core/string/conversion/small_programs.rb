# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "numeric coerce non numeric string" do
  begin
    42.coerce("l")
  rescue ArgumentError => e
    p e.class
  end
  begin
    2.5.coerce("")
  rescue ArgumentError => e
    p e.class
  end
end

part "symbol breadth and to proc" do
  # Symbol Tier A + the `&:sym` block-argument conversion
  # (`Symbol#to_proc`).

  p :b <=> :a
  p :hello.length
  p :a.succ
  p :HeLLo.downcase
  p :he.to_s
  p :he.inspect
  p :he.upcase
  p :he.capitalize
  p :he.empty?
  p :upcase.to_proc.call("hi")
  p [3, 1, 2].map(&:to_s)
  p ["b", "a"].map(&:upcase)
end

part "symbol to proc forwards block" do
  p :map.to_proc.call([1, 2]) { |x| x * 3 }
  p :each.to_proc.call([1, 2]) { |x| }
  p :select.to_proc.call([1, 2, 3]) { |x| x.odd? }
end

part "symbol to proc is lambda and hash values at uses default" do
  # :name.to_proc.lambda? is true (CRuby). Hash#values_at routes each key
  # through [], so a missing key yields the hash's default, not bare nil.

  p :upcase.to_proc.lambda?
  p ["x", "y"].map(&:upcase)
  p Hash.new(0).values_at(:x, :y)
  p({ a: 1 }.values_at(:a, :z))
end

part "to f reads a bare leading or trailing dot" do
  p ".5".to_f
  p "5.".to_f
  p "-.5".to_f
  p ".5e1".to_f
end

part "to i 0 reads 0x 0b 0o a bare leading zero and a sign" do
  puts "0xff".to_i(0)
  puts "0b101".to_i(0)
  puts "0o755".to_i(0)
  puts "0777".to_i(0)
  puts "42".to_i(0)
  puts "-0xff".to_i(0)
  puts "+0b101".to_i(0)
end

part "to i 0 takes the base from the literal prefix" do
  # String#to_i(0) auto-detects the base from the literal prefix.
  puts "0xff".to_i(0)
  puts "0b10".to_i(0)
  puts "0777".to_i(0)
  puts "0o755".to_i(0)
  puts "42".to_i(0)         # no prefix → decimal
  # Sign handling.
  puts "-0xff".to_i(0)
  puts "+0b101".to_i(0)
end

part "to i honours an explicit base argument" do
  # String#to_i with an explicit base argument parses the digits in that
  # base.
  puts "ff".to_i(16)
  puts "1010".to_i(2)
  puts "777".to_i(8)
  puts "z".to_i(36)
  puts "-ff".to_i(16)
  puts "1_0".to_i(16)
end

part "to i with a base accepts the matching literal prefix and a" do
  p "0x1f".to_i(16)
  p "-0x1f".to_i(16)
  p "-1f".to_i(16)
  p "0b11".to_i(2)
end
