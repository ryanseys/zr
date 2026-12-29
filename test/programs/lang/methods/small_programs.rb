# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "flat map pair index param" do
  h = { 1 => [1], 2 => [2] }
  n = 0
  h.each_with_index.flat_map { |(k, g), i| n += 1; [k, i] }.each { |v| }
  p n

  a = [[1, 2], [3, 4]]
  m = 0
  p(a.each_with_index.flat_map { |(x, y), i| m += 1; [x, y, i] })
  p m

  p(a.each_with_index.flat_map { |(x, y), i| [i] })
end

part "grapheme clusters alias" do
  # grapheme_clusters / each_grapheme_cluster alias to the chars/each_char
  # machinery -- equivalent over the supported text domain (no combining
  # sequences).
  p "hello".grapheme_clusters
  acc = []
  "abc".each_grapheme_cluster { |ch| acc << ch }
  p acc
  p "ab".each_grapheme_cluster.to_a
end

part "poly delete dispatch" do
  # `delete` on a boxed receiver dispatches on what the receiver turns out to
  # be: a Hash gives the deleted value, an Array the object, a String the
  # stripped copy. It does not always call String#delete.
  opts = { n: 1, map: { 'a' => 7 }, list: [1, 2, 3], text: 'banana' }
  h = opts[:map]
  p h.delete('a')
  p h

  a = opts[:list]
  p a.delete(2)
  p a

  s = opts[:text]
  p s.delete('a')

  k = opts[:n]
  m = { 1 => 'one' }
  mm = [m, nil].first
  p mm.delete(k)
end

part "splat in a when clause tests every candidate" do
  a = [1, 2]
  case 1
  when *a then puts "hit"
  else puts "miss"
  end
  case 9
  when *a then puts "hit"
  else puts "miss"
  end
  case 5
  when 3, *a, 5 then puts "mixed hit"
  else puts "mixed miss"
  end
  kinds = [Integer, String]
  case "s"
  when *kinds then puts "kind hit"
  end
  none = []
  case 1
  when *none then puts "never"
  else puts "empty ok"
  end
end
