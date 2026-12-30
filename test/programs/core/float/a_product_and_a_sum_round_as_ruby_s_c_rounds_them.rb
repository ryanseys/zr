# ruby's C has `i * unit + beg` in Float#step and `d += numbits * M_LN2` in
# Math.log. Compilers for arm64 fuse each into one instruction that rounds
# once. Elsewhere the product rounds first.
FUSED = RUBY_PLATFORM.match?(/arm64|aarch64/)

def muladd(x, y, z) = FUSED ? (x.to_r * y.to_r + z.to_r).to_f : x * y + z

(3..40).each do |n|
  unit = 1.0 / n
  steps = 1.0.step(2.0, unit).to_a
  want = steps.each_index.map { |i| [muladd(i.to_f, unit, 1.0), 2.0].min }
  puts "step 1/#{n}: #{steps.zip(want).count { |a, b| a != b }} differ" if steps != want
end

LN2 = 0.6931471805599453
logs = (650..1000).count do |k|
  x = 3**k
  bits = x.bit_length < Float::MAX_EXP ? 0 : x.bit_length - Float::MANT_DIG
  Math.log(x) != muladd(bits.to_f, LN2, Math.log((x >> bits).to_f))
end
puts "log: #{logs} differ"
