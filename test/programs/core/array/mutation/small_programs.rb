# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "a self splice past the end copies the array as it was" do
  b = [1, 2, 3, 4, 5, 6, 7, 8]
  b[5, 0] = b
  p b
  c = [1, 2, 3]
  c[1, 1] = c
  p c
  d = [1, 2, 3]
  d[0..0] = d
  p d
  e = [1, 2]
  e.concat(e, e)
  p e
  f = [1, 2, 3]
  f.insert(1, *f)
  p f
  g = [1, 2, 3]
  g[10, 0] = g
  p g
  h = [1, 2, 3]
  h.replace(h)
  p h
  i = [1, 2, 3]
  i.unshift(*i)
  p i
end

part "clear answers the emptied array in expression position" do
  # Array#clear in expression position returns the emptied array, for
  # every element kind.

  p [1, 2, 3, 4].clear                #=> []
  p ["a", "b"].clear                   #=> []
  p [1.0, 2.0].clear                   #=> []
  p [:x, :y].clear                     #=> []
  p([1, 2, 3, 4].clear == [])          #=> true (same-typed empty arrays)
  p ["a", "b"].clear.length            #=> 0
  p [1.0, 2.0].clear.length            #=> 0

  # clear after a shift resets the array, so a later push refills
  # from index 0.
  a = [1, 2, 3]
  a.shift
  a.clear
  a.push(9)
  p a                                   #=> [9]

  # Statement form still empties in place.
  b = ["x", "y", "z"]
  b.clear
  p b.length                            #=> 0
  puts "done"
end

part "insert past the end pads the gap with nil" do
  # Array#insert beyond the length pads with nils like CRuby, on typed
  # int/str arrays (nil sentinel / NULL) and poly arrays.
  b = [1, 2, 3]
  b.insert(5, 8)
  p b
  s = %w[a b]
  s.insert(4, "z")
  p s
  q = [1, "x"]
  q.insert(4, :y)
  p q
  n = [1, 2]
  n.insert(1, 9)
  p n
end

part "insert with no values leaves the array alone whatever its" do
  p [1, 2, 3].insert(1)
  w = [1, 2, 3].insert(1); p w
  p [1, 2, 3].insert(1, 9)
  p ["a", "b"].insert(0)
  x = [1, "a"]
  p x.insert(1)
  p [1.5, 2.5].insert(-1)
end

part "rfind fetch values try convert deconstruct and the prepend" do
  # Array conformance: rfind, fetch_values (+IndexError), Array.try_convert,
  # empty-literal sample, deconstruct/to_ary identity, prepend/append aliases.
  p [1, 2, 3, 4].rfind { |x| x.even? }
  p [1, 2, 3, 4].rfind { |x| x > 10 }
  p [1, 2, 3].fetch_values(0, 2)
  p [1, 2, 3].fetch_values(0, -1)
  begin
    [1, 2, 3].fetch_values(0, 5)
  rescue IndexError => e
    puts "IE: #{e.message}"
  end
  p Array.try_convert([1, 2])
  p Array.try_convert("x")
  p [].sample
  p [1, 2, 3].deconstruct
  p [1, 2].to_ary
  p [].to_ary
  p [].deconstruct
  p [1, 2].prepend(0)
  a = [1, 2]; a.append(nil); p a
end
