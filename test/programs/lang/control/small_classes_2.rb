# Small programs, each in a block of its own. No two define a constant or
# a method of one name.
def part(name)
  puts "# #{name}"
  yield
end

part "case when splat" do
  # `when *list` spreads the list the way a call site's splat does: a plain
  # value is one candidate and nil is none. With a subject each candidate
  # answers `===`; without one, its own truth is the test.
  def kind(value, candidates)
    case value
    when *candidates then :hit
    else :miss
    end
  end

  p kind(1, [1, 2])
  p kind(9, [1, 2])
  p kind(5, 5)
  p kind(5, nil)
  p kind(5, 4..6)
  p kind("s", [Integer, String])

  def any_of(*flags)
    case
    when *flags then :yes
    else :no
    end
  end

  p any_of(false, nil)
  p any_of(false, 1)
  p any_of

  # The candidates run in order and stop at the first hit.
  def loud(tag, value)
    puts "test #{tag}"
    value
  end

  case 2
  when *[loud("first", 1)], *[loud("second", 2)], *[loud("third", 3)] then puts "matched"
  end
end

part "poly size user return" do
  # `size` / `length` on a receiver of no single type answers an Integer --
  # unless a user class owns the name and answers something else. Then the
  # call can answer either the builtin Integer or the user method's value.
  #
  # A user `size` that answers an Integer agrees with the builtins, so the
  # count stays a plain number.
  class Widget
    def size(extra = nil) = [1, extra]
  end
  class Counter
    def size = 7
  end
  def mk(f) = f ? Widget.new : [1, 2]
  def mk2(f) = f ? Counter.new : [1, 2]
  p mk(true).size
  p mk(false).size
  p mk2(true).size
  p mk2(false).size
  p [Widget.new, [1,2]][0].size
  p [Widget.new, [1,2]][1].size
  p [Counter.new, "ab"][1].size
  v = mk(true)
  p v.size
  p v.size.class
  p({a: 1, b: 2}.size)
  p [1,2,3].size
  p "abc".size
  p :sym.size
end

part "safe nav arg iterators" do
  # `v&.each_slice(n) { }` / `v&.each_cons(n) { }`. The re-dispatch materializes
  # the boxed receiver into a poly array and re-enters the call so the array
  # emitters serve it -- and poking the receiver's cached type is not enough to
  # make them: under the guard, the re-emission asks the inference again and
  # re-establishes the receiver as poly, so they declined and the call fell
  # through to NoMethodError. The node is pinned for the inference now.
  def pick(n) = n > 0 ? [1, 2, 4, 5] : nil
  def hash_or_nil(n) = n > 0 ? { "a" => 1, "b" => 2 } : nil

  [1, 0].each do |k|
    v = pick(k)
    p v&.each_slice(2) { |s| s }
    p v&.each_cons(2) { |s| s }
    h = hash_or_nil(k)
    p h&.each_slice(1) { |s| s }
    p h&.each_cons(1) { |s| s }
  end
end

part "safe nav predicate" do
  x = nil
  p(x&.positive?)
  def f(v)
    v&.positive? ? "y" : "n"
  end
  puts f(5)
  puts f(nil)
  y = 5
  p(y&.positive?)
  p(y&.zero?)
  p(y&.abs)
  s = nil
  p(s&.empty?)
end
