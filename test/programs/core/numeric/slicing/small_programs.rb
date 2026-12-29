# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a symbol range succeeds by name a float range refuses to" do
  # Symbol range iterates by name succession.
  p (:a..:e).to_a
  # Float range: O(1) min/max, drift-free step, float bsearch, and each
  # raises (can't iterate a float range).
  p (1.0..3.0).min
  p (1.0..3.0).max
  p (1.0..3.0).step(0.5).to_a
  p (0.0..10.0).bsearch { |x| x >= 3.5 }
  p(begin; (1.0..3.0).to_a; rescue => e; e.message; end)
  # Negative integer step walks a descending range.
  p (10..2).step(-2).to_a
  # downto/upto beyond i64 iterate as BigInt, and .size is exact.
  big = 2 ** 100
  p big.downto(big - 2).to_a
  p big.downto(big - 2).size
  # downto with a Float limit yields integers.
  p 5.downto(2.0).to_a
  # C99 hex-float strings.
  p Float("0x1p4")
  p Float("0xa")
end

part "bignum times counts from zero" do
  # `(10**30).times` counts from 0 like any receiver: ruby yields lazily, so an
  # early `break` works even when the full count is physically unrunnable. A
  # negative receiver yields nothing and answers itself.
  got = []
  r = (10**30).times do |i|
    got << i
    break :early if i >= 2
  end
  p got
  p r
  p((-(10**30)).times { raise "unreachable" })
  p (10**30).times.first(2)
end

part "clamp accepts a range as well as two bounds" do
  p 0.clamp(1..5)
  p 9.clamp(1..5)
  p 3.clamp(1..5)
  p 0.clamp(1..)
  p 99.clamp(..5)
  p 9.clamp(1, 5)
  begin
    9.clamp(1...5)
  rescue ArgumentError => e
    puts "ArgumentError"
  end
end

part "range float begin iterate" do
  begin; p (1.0..5.0).sum; rescue TypeError => e; puts "sum: #{e.message}"; end
  begin; (1.0..5.0).each { |x| p x }; rescue TypeError => e; puts "each: #{e.message}"; end
  begin; p (1.0..5.0).to_a; rescue TypeError => e; puts "to_a: #{e.message}"; end
  begin; p (1.0..5.0).map { |x| x * 2 }; rescue TypeError => e; puts "map: #{e.message}"; end
  begin; p (1.0..5.0).count; rescue TypeError => e; puts "count: #{e.message}"; end
  begin; p (1.0..5.0).size; rescue TypeError => e; puts "size: #{e.message}"; end
  p (1..5.0).to_a
  p (1.0..5.0).include?(2.5)
  r = (2.0..9.0)
  begin; p r.sum; rescue TypeError => e; puts "local: #{e.message}"; end
  p (1.0..5.0).step(2.0).to_a
end

part "range size covers endless and float ends" do
  p (1..5).size
  p (1...5).size
  p (1..).size
  p (1..5.5).size
  p (1...5.5).size
  p (10..1).size
  p Proc.new { |x| x * 3 }.call(4)
end

part "range step" do
  # `(a..b).step(k)` without a block returns the stepped values, and
  # `.to_a` gives them as an Array.

  puts (1..10).step(3).to_a.inspect
  puts (0..20).step(5).to_a.inspect

  # Inclusive vs exclusive end:
  puts (1...10).step(3).to_a.inspect

  # step larger than range -> single element.
  puts (1..10).step(100).to_a.inspect

  # step exactly hits the end.
  puts (1..10).step(1).to_a.inspect
end

part "range step endless" do
  p((1..10).step(2).to_a)
  p((10..1).step(2).to_a)
  p((1...10).step(3).to_a)
  p((-5..5).step(3).to_a)
  p((1..1).step(2).to_a)
  p((1...1).step(2).to_a)
  p(10.step(1, -2).to_a)
  p(1.step(5).to_a)
  p((1..10000000).step(1000000).to_a)
end

part "range step without argument" do
  p (1..3).step.to_a
  p ("a".."e").step(2).to_a
  p ((1..10) % 3).to_a
  p (1..5).step(2).size
end
