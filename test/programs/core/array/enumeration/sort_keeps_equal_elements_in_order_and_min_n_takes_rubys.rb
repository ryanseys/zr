# ruby sorts with one stable merge sort on every system since 4.1, so
# equal elements keep their order. max(n) and min(n) first drop elements in
# their own partition, so which equal ones stay, and in what order, is ruby's.
p [24, 14, 34, 29, 4, 9, 39].sort { 0 }
p (1..40).to_a.max(7) { |x, y| x % 5 <=> y % 5 }
p (1..40).to_a.min(7) { |x, y| x % 5 <=> y % 5 }
p (1..12).map { |n| (1..n).to_a.sort { 0 } == (1..n).to_a }
