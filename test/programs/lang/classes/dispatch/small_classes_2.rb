# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "object new builds a distinct boxed sentinel" do
  # Each call to `Object.new` builds a distinct object, so two
  # sentinels are distinct by identity.

  A = Object.new
  B = Object.new
  p A == B
  p A == A
  p A.is_a?(Object)
end

part "poly2" do
  # Test Phase 2: heterogeneous arrays, bimorphic dispatch

  # Heterogeneous array
  arr = [1, "two", 3.0, true, nil]
  arr.each do |x|
    puts x
  end
  # 1, two, 3.0, true, (blank)

  # Array with mixed types
  nums = [10, 20, 30]
  puts nums.length  # 3

  # Duck typing (bimorphic)
  class Dog
    def speak
      "Woof!"
    end
  end

  class Cat
    def speak
      "Meow!"
    end
  end

  def make_noise(animal)
    puts animal.speak
  end

  make_noise(Dog.new)  # Woof!
  make_noise(Cat.new)  # Meow!

  puts "done"
end

part "poly merge arm" do
  # A user class that owns `merge` does not hide Hash#merge: a Hash that arrives
  # at the same call still runs Hash#merge. This is also true when the user
  # method's parameter is a different kind of hash.
  class Flash
    def merge(other)
      other.size
    end
  end

  def pick(f) = f ? {a: 1} : Flash.new

  p pick(true).merge(b: 2)
  p pick(true).merge({b: 2})
  p pick(false).merge({"x" => "y"})
  p pick(true).merge({a: 9})
  p pick(true).merge(b: 2, c: 3)

  # a hash whose keys are not symbols, through the same dispatch
  def pick2(f) = f ? {"a" => 1} : Flash.new
  p pick2(true).merge({"b" => 2})

  # and the ordinary typed receivers, unchanged
  p({a: 1}.merge(b: 2))
  p({"a" => 1}.merge({"b" => 2}))
  p Flash.new.merge({"a" => "b"})
end
