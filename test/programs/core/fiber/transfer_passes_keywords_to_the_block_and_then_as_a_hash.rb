main = Fiber.current

# The first transfer starts the block with them.
f = Fiber.new do |a, k: 0|
  x = main.transfer([a, k], z: 1)
  [x, main.transfer(z: 2)]
end
p f.transfer(1, k: 2)
# A later one is what the transfer in the fiber returns.
p f.transfer(3, y: 2)
p f.transfer(y: 3)

p Fiber.new { |*a, **k| [a, k] }.transfer(**{})
p Fiber.new { |k:| k }.transfer(k: 5)
begin
  Fiber.new(&->(k:) { k }).transfer(j: 5)
rescue ArgumentError => e
  p e.message
end

# A transfer to the fiber that runs gives its own arguments back.
p main.transfer(1, k: 2)
p main.transfer(k: 2)
p main.transfer
# zr-test: needs fibers
