["a", "(?i)a", "(?i:a)", "(?mix:a)", "(?-i:a)", "(?i-m:a|b)", "(?i:a)b", "(?i:a", "(?:a)", "(?m-ix:(b))", "a/b", "\n", "(?<n>a)"].each do |source|
  regexp = Regexp.new(source, Regexp::EXTENDED)
  p regexp.to_s, regexp.inspect, Regexp.new(regexp.to_s) == regexp
  p Regexp.new(source).to_s
rescue RegexpError => e
  puts e.message
end
p Regexp.union(/a/i, "b.", /c/mx)
