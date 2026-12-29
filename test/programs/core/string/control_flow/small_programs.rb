# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "loop do end with break value" do
  i = 0
  result = loop do
    i += 1
    break i * 10 if i == 3
  end
  puts result
end

part "next value each slice" do
  # `next <value>` through each_slice(n).map contributes the value.
  p [1, 2, 3, 4].each_slice(2).map { |a, b| next 0 if a == 1; a + b }   # [0, 7]
  p [1, 2, 3, 4, 5].each_slice(2).map { |a, b| a }                      # [1, 3, 5]
end

part "str array max min by" do
  # max_by / min_by on String arrays return the element,
  # not the score (and not 0).
  puts ["hello", "hi", "goodbye"].max_by { |s| s.length }
  puts ["hello", "hi", "goodbye"].min_by { |s| s.length }
  # Negation flips the ordering.
  puts ["a", "bb", "ccc"].max_by { |s| -s.length }
end
