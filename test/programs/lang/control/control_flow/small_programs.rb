# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "break inside a case inside a loop leaves the loop" do
  out = []
  i = 0
  loop do
    case i
    when 3
      break
    when 7
      break
    end
    out << i
    i = i + 1
    break if i > 50
  end
  p out
end

part "for over paren collection" do
  # A parenthesized collection in a for loop must iterate like the bare form.
  sum = 0
  for i in (0..4)
    sum += i
  end
  p sum

  for j in (1...4)
    p j
  end

  total = 0
  for element in ([5, 6, 7])
    total += element
  end
  p total

  for key, value in ({ "a" => 1, "b" => 2 })
    puts "#{key}=#{value}"
  end
end

part "if elsif else answers the same as a statement and as a" do
  n = -5
  if n < 0
    puts :negative
  elsif n == 0
    puts :zero
  else
    puts :positive
  end

  n2 = 0
  result = if n2 < 0
    :negative
  elsif n2 == 0
    :zero
  else
    :positive
  end
  puts result
end

part "loop and redo" do
  i = 0
  result = loop do
    i += 1
    break i * 10 if i == 3
  end
  puts result

  j = 0
  attempts = 0
  while j < 3
    attempts += 1
    if attempts < 5 && j == 1
      redo
    end
    j += 1
  end
  puts j
  puts attempts
end

part "loop enum with index find" do
  # Blockless Kernel#loop yields an infinite Enumerator; with_index over a
  # generator-backed enum is lazy, and Enumerator#find drives via #next so
  # infinite sources terminate on the block's break and finite sources
  # return nil on no match.
  r = loop.with_index.find { |_, i| break i if i == 3 }
  p r
  e = loop
  p e.class
  a = [10, 20, 30].each
  p a.find { |v| v > 15 }
  p a.rewind.find { |v| v > 99 }
  p [1, 2, 3].each.with_index.find { |v, i| v + i == 5 }
end

part "next inside a case inside a while skips to the following" do
  out = []
  i = 0
  while i < 8
    i = i + 1
    case i % 3
    when 0
      next
    end
    out << i
  end
  p out
end

part "next value each index" do
  # `next <value>` through each.with_index collectors: map contributes the value,
  # select/reject decide inclusion, the scalar terminals read the value.
  p [10, 20, 30].each_with_index.map { |x, i| next 0 if i == 1; x + i }       # [10, 0, 32]
  p [10, 20, 30].each_with_index.map { |x, i| x + i }                         # [10, 21, 32]
  p [10, 20, 30].each_with_index.select { |x, i| next true if i == 0; x > 15 } # [[10,0],[20,1],[30,2]]
  p [1, 2, 3, 4].each_with_index.count { |x, i| next true if i == 0; x.even? } # 3
  p [2, 4, 6].each_with_index.all? { |x, i| next true if i == 2; x.even? }     # true
  p [10, 20, 30].each_with_index.map { |x, i| }                               # [nil, nil, nil] (empty body)
end

part "next value flat map" do
  # `next [..]` inside a flat_map block flattens its array, exactly like the tail.
  p [1, 2, 3].flat_map { |x| next [0] if x == 2; [x, x] }        # [1, 1, 0, 3, 3]
  p [1, 2, 3].flat_map { |x| [x, x * 10] }                       # [1, 10, 2, 20, 3, 30]
  p ["a", "b"].flat_map { |s| next ["X"] if s == "b"; [s, s] }   # ["a", "a", "X"]
end

part "next value map" do
  # `next <value>` inside a map block contributes that value, rather than
  # dropping the element as a bare `continue` would.
  p [1, 2, 3].map { |x| next x * 2 }                                  # [2, 4, 6]

  # An interior conditional next with a fall-through tail expression.
  p [1, 2, 3, 4].map { |x| next 0 if x.even?; x }                     # [1, 0, 3, 0]

  # A next carrying a computed local, mixed with a tail.
  p [1, 2, 3].map { |x| y = x * x; next y if x == 2; y + 100 }        # [101, 4, 109]

  # String elements with a conditional next.
  p ["a", "bb", "ccc"].map { |s| next "X" if s.length == 2; s.upcase } # ["A", "X", "CCC"]

  # A next whose value type differs from the tail widens the result to a poly
  # array, so the carried value is boxed (not coerced to the tail's scalar type).
  p [1, 2, 3].map { |x| next "big" if x > 2; x }                      # [1, 2, "big"]
  p [1, 2, 3].map { |x| next x.to_f if x == 2; x * 10 }              # [10, 2.0, 30]

  # A plain map (no next) and select/reject keep their behavior.
  p [1, 2, 3].map { |x| x + 1 }                                       # [2, 3, 4]
  p [1, 2, 3, 4].select { |x| x > 2 }                                 # [3, 4]
  p [1, 2, 3, 4].reject(&:even?)                                      # [1, 3]
end

part "redo reruns the current iteration without retesting" do
  i = 0
  attempts = 0
  while i < 3
    attempts += 1
    if attempts < 5 && i == 1
      redo
    end
    i += 1
  end
  puts i
  puts attempts
end

part "unless with else" do
  n = 5
  unless n < 0
    puts :non_negative
  else
    puts :negative
  end
end

part "while until" do
  i = 0
  sum = 0
  while i < 10
    i += 1
    next if i == 5
    break if i == 8
    sum += i
  end
  puts sum
  puts i

  n = 5
  until n == 0
    n -= 1
  end
  puts n

  count = 0
  count += 1 while count < 3
  puts count
end
