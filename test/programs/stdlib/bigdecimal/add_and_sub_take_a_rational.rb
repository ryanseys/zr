require "bigdecimal"
[1, "0.1", "-1e30", "0.333333333333"].each do |text|
  number = BigDecimal(text)
  [1r / 3, -2r / 7, Rational(10**30, 3), 0r].each do |other|
    p number.add(other, 10), number.sub(other, 10), number.add(other, 25), number.mult(other, 12)
  end
end
[" Infinity", "+Infinity ", "Infinity x", "-Infinity", "NaN ", "+NaN"].each do |text|
  p BigDecimal(text)
rescue ArgumentError => e
  puts e.message
end
