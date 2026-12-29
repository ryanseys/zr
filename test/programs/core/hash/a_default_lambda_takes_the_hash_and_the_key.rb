# Hash.new and default_proc= take a plain proc of any shape, but a lambda
# only when it takes two arguments.
def show
  yield
rescue TypeError, ArgumentError => e
  puts "#{e.class}: #{e.message}"
end

[->(h, k) { [:two, k] }, ->(h) { 1 }, -> { 1 }, ->(*a) { a.size }, ->(h, *r) { r }, ->(h, k, *r) { r },
 ->(a, b, c) { 1 }, ->(a, b, c, *d) { 1 }, ->(a, b = 1) { b }, ->(h, k, z:) { 1 }].each do |made|
  show { p Hash.new(&made)[:a] }
  show do
    h = {}
    h.default_proc = made
    p h[:a]
  end
end
show { p Hash.new(&:x).default_proc.lambda? }
show { p Hash.new(&{ a: 1 }) }
show { p Hash.new(&method(:Integer)) }
class Sub < Hash
  def initialize = super(&->(_, k) { k })
end
p Sub.new[5]
def two(h, k) = [h.size, k]
p Hash.new(&method(:two))[4]
show { p Hash.new(1) { 2 } }
show { p Hash.new(1, 2) }
show { p Hash.new(capacity: 5)[1] }
show { p Hash.new(k: 5) }
