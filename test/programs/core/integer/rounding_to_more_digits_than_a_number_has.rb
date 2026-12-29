# The power of ten of a large count of digits is not needed where the result
# is 0. truncate moves a multiple of the unit below zero, as ruby 4.1.0 does,
# where a Bignum takes part.
p 5.round(-1_000_000_000), -5.round(-1_000_000_000), 5.truncate(-1_000_000_000), (2**100).round(-2_000_000_000)
p 5.floor(-1_000_000_000), -5.ceil(-1_000_000_000), 0.floor(-1_000_000_000), 0.ceil(-1_000_000_000)
p (-5).floor(-30), 5.ceil(-30), 5.round(-19), (2**62).round(-19), (2**62).round(-18), 15.round(-1, half: :even), 25.round(-1, half: :even)

LONG = 336_888_177_471_206_195_200

[-LONG, -LONG + 1, LONG, -(10**18), -(10**19), -(10**18) - 1, 10**19, -20, -21].each do |n|
  [1, 2, 18, 19, 20].each { |digits| puts "#{n} #{digits}: #{[n.round(-digits), n.floor(-digits), n.ceil(-digits), n.truncate(-digits)].inspect}" }
end
