# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "lazy names each alias packs with index and takes a string" do
  # A lazy shows the alias that made it, with_index without a block yields
  # the value and its index as two values, and to_enum takes a String name.
  puts (1..10).lazy.map {}.collect {}.flat_map {}.collect_concat {}.select {}.find_all {}.filter {}.inspect

  p (0..Float::INFINITY).lazy.with_index(2).map(&->(i, j) { [i - 1, j] }).take(2).to_a
  p (0..Float::INFINITY).lazy.with_index(2).take(2).to_a

  %w[with_index map select].each do |name|
    p [name, [1, 2, 3].to_enum.lazy.to_enum(name).first(2).to_a, [1, 2, 3].to_enum.lazy.to_enum(name.to_sym).first(2).to_a]
  end
  p [1, 2, 3].to_enum.lazy.to_enum("with_index", 10).first(2).to_a
end

part "yielder new needs a block" do
  begin; Enumerator::Yielder.new; rescue => e; p e.class, e.message; end
  p Enumerator.new { |y| y << 1 << 2; y.yield 3 }.to_a
end

part "yielder to proc is a lambda over yield" do
  # Enumerator::Yielder#to_proc is method(:yield).to_proc, as CRuby's
  # yielder_to_proc makes it: a lambda that yields its arguments.
  e = Enumerator.new do |y|
    pr = y.to_proc
    p pr.lambda?, pr.arity
    pr.call(1)
    pr.call(2, 3)
    pr.call
    [4, 5].each(&pr)
    [[6, 7]].each(&pr)
    { a: 1 }.each(&pr)
    pr.call(8, k: 9)
  end
  e.each { |*args, **kw| p [args, kw] }
  p Enumerator.new { |y| [1, [2, 3]].each(&y) }.to_a
end
