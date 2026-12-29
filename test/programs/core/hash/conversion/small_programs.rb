# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "an integer keyed integer valued hash nests boxes and reads" do
  # Integer-keyed Integer-valued hash: nesting, boxing, poly access
  p({ 1 => { 2 => 3 } })
  p({ 1 => { 2 => 3 }, 4 => { 5 => 6 } })
  p({ 1 => { 2 => 3 } }[1])
  h = { 1 => { 2 => 3 } }
  p h[1][2]
  a = [{ 1 => 2 }, { 3 => 4 }]
  p a
  p a[0][1]
  p a[1][3]
  p a[0][9]
  p({ 1 => 10, 2 => 20 }.is_a?(Hash))
  p({ 1 => 10, 2 => 20 }.to_a)
  p({ 1 => 10, 2 => 20 }.any?([1, 10]))
  p({ 1 => 10, 2 => 20 }.sort_by { |k, v| -v })
  p({ 1 => 10, 2 => 20 }.reduce(0) { |s, (k, v)| s + v })
end

part "empty hash receiver call" do
  # A bare empty-hash literal as a receiver coerces to the same str-keyed poly
  # hash the emitter builds for {}, so direct calls dispatch.
  p({}.size)
  p({}.empty?)
  p({} == {})
  p [].size
end

part "to h maps elements through its block" do
  p [[1, 2], [3, 4]].to_h
  p [[1, 2], [3, 4]].to_h { |a, b| [b, a] }
  p({ a: 1, b: 2 }.to_h { |k, v| [v, k] })
  p (1..3).to_h { |i| [i, i * i] }
end

part "to h with block" do
  # Array/Enumerable#to_h with a block maps each element to a [key, value] pair
  # and collects the pairs into a hash.
  p [1, 2, 3].to_h { |x| [x, x * x] }
  p %w[a bb ccc].to_h { |s| [s, s.length] }
  p (1..3).to_h { |n| [n.to_s, n] }
  p({a: 1, b: 2}.to_h { |k, v| [k, v * 10] })
  p ["a", "b"].each_with_index.to_h { |s, i| [s, i] }

  # blockless to_h still builds a hash from an array of pairs
  p [[1, 2], [3, 4]].to_h

  h = [1, 2].to_h { |x| [x, x + 1] }
  p h[2]
end
