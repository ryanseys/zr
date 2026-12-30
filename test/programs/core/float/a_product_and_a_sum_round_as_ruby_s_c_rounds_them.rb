# ruby's C has `i * unit + beg` in Float#step. Compilers for arm64 fuse it
# into one instruction that rounds once. Elsewhere the product rounds first.
FUSED = RUBY_PLATFORM.match?(/arm64|aarch64/)

def muladd(x, y, z) = FUSED ? (x.to_r * y.to_r + z.to_r).to_f : x * y + z

(3..40).each do |n|
  unit = 1.0 / n
  steps = 1.0.step(2.0, unit).to_a
  want = steps.each_index.map { |i| [muladd(i.to_f, unit, 1.0), 2.0].min }
  puts "step 1/#{n}: #{steps.zip(want).count { |a, b| a != b }} differ" if steps != want
end

# The last digit of Math.log is zr's own.
puts [650, 801, 1000].map { |k| Math.log(3**k).round(10) }
