# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "empty symbol literal" do
  # The empty symbol literal `:""` is a real Symbol whose name is "".

  s = :""
  puts s.to_s.length          #=> 0
  puts(s == :"")              #=> true
  puts(:"" == :"")           #=> true
  puts(:"" == :a)            #=> false

  # In a symbol array and as a value.
  arr = [:"", :a, :""]
  puts arr.length             #=> 3
  puts arr[0].to_s.length     #=> 0
  puts arr[1].to_s            #=> a

  # Round-trips through to_s/to_sym.
  t = "".to_sym
  puts(t == :"")             #=> true
  puts "done"
end

part "repeat the justify family and the character walk all keep" do
  # A NUL is an ordinary byte in a Ruby String. Repeat, unary plus, the justify
  # family and the character walk all keep the NUL and everything after it.
  s = "a\0b"
  p((s * 2).bytes)
  p((+s).bytes)
  p(s.center(7, "-").bytes)
  p(s.ljust(6, "-").bytes)
  p(s.rjust(6, "-").bytes)
  p(s.center(7).bytes)
  p(s.ljust(6).bytes)
  p(s.rjust(6).bytes)
  p(s.chars.map(&:bytes))
  p(s.each_char.to_a.map(&:bytes))
  n = 0
  s.each_char { |ch| n += 1 }
  p n
  u = 0.chr * 3
  p(u.bytes)
  p(u.length)
  p(("" + 0.chr).ljust(3, "x").bytes)
  # the copy unary plus hands back is mutable, and keeps the NUL through an append
  c = +s
  c << "z"
  p(c.bytes)
end

part "str int hash missing key nil" do
  h = {"a" => 1, "b" => 2}
  # Missing-key reads are value-level nil.
  p h["miss"]
  p h["miss"].nil?
  p h["miss"].inspect
  p(h["miss"] || 42)
  # Stored in a local, then observed (the case the consumption-site rewrites miss).
  v = h["miss"]
  p v.nil?
  p(v || 7)
  # Present keys are unaffected.
  p h["a"]
  p h["a"].nil?
  p(h["a"] + 1)
  w = h["b"]
  p(w + 10)
end

part "symbol id2name ruby desc minmax" do
  # Symbol#id2name: the symbol's name as a String (alias of to_s).
  p :hello.id2name
  p :foo_bar.id2name
  puts :sym.id2name.class

  # RUBY_DESCRIPTION is a String (value is engine-specific; only the
  # class is asserted so it stays portable).
  puts RUBY_DESCRIPTION.class

  # Range#minmax: [min, max], honouring exclusive end.
  p (1..10).minmax
  p (1...10).minmax
  p (5..5).minmax
end

part "undump is the inverse of dump so the pair round trips" do
  # String#undump is the inverse of String#dump. Round-tripping a string
  # through dump then undump returns the original (each engine round-trips
  # its own dump format, so the comparison is version-independent).
  ["hello", "a\tb\nc", "q\"u\\o#te", "tab\there", "café"].each do |s|
    puts(s.dump.undump == s)
  end
  # undump of an explicit dumped form
  puts "\"hi\\nthere\"".undump
end
