# Small programs, each in a block of its own.
def part(name)
  puts "# #{name}"
  yield
end

part "each cons each slice raises typeerror for a bad argument" do
  begin
    [1, 2, 3].each_cons("l")
  rescue TypeError => e
    p e.class
  end
  begin
    [1, 2, 3].each_slice(:a)
  rescue TypeError => e
    p e.class
  end
end

part "filter map" do
  # Enumerable#filter_map (Ruby 2.7+): map, then drop falsy results, in one pass.
  # The result is a (boxed) array of the kept values; output matches whether the
  # block body is a nilable `expr if cond` or a plain transform.
  p [1, 2, 3, 4].filter_map { |x| x * 2 if x.even? }   # [4, 8]
  p [1, 2, 3].filter_map { |x| x * 2 }                 # always truthy -> like map
  p ["a", "", "b", ""].filter_map { |s| s.upcase unless s.empty? }
  p [1, 2, 3, 4, 5].filter_map { |x| x if x > 2 }

  # assigned and chained
  evens_doubled = [1, 2, 3, 4, 5, 6].filter_map { |x| x * 2 if x.even? }
  p evens_doubled
  p [1, 2, 3, 4, 5, 6].filter_map { |x| x * 2 if x.even? }.sum

  # nil and false are both dropped
  p [1, 2, 3].filter_map { |x| x.even? ? x : false }
end

part "inject symbol op" do
  # inject/reduce with an arithmetic operator passed as a symbol-to-proc block
  # (inject(&:+)), next to the positional-symbol forms. The symbol-to-proc
  # fold seeds with the first element (no-init-value form).
  p [1, 2, 3].inject(&:+)
  p [1, 2, 3, 4].inject(&:*)
  p [10, 3, 2].inject(&:-)
  p [1, 2, 3].inject(:+)
  p [1, 2, 3].inject(10, :+)
  p [100, 20, 3].inject(&:+)
  p [2, 3, 4].inject(&:*)
end

part "inject symbol variable" do
  # inject/reduce with the operator Symbol held in a VARIABLE: the sole-
  # assignment lookthrough resolves the op statically, in both the emit and
  # the result-type inference (was: typed as the symbol itself).
  s = :+
  p [3, 1, 2].inject(s)
  p [3, 1, 2].reduce(s)
  m = :*
  p [2, 3, 4].reduce(m)
  p [2.5, 1.5].inject(10.0, s)
end

part "str array sort by" do
  # sort_by on an array of strings, with an explicit block and with the
  # `&:length` / `&:bytesize` / `&:to_i` symbol-to-proc shortcuts.
  puts ["bb", "a", "ccc"].sort_by(&:length).inspect
  puts ["bb", "a", "ccc"].sort_by { |s| s.length }.inspect
  puts ["10", "1", "100"].sort_by(&:to_i).inspect
  puts ["zzz", "a", "bb"].sort_by { |s| s.length }.inspect
  # Equal-key elements keep their original order (bubble sort is stable).
  puts ["bb", "a", "cc"].sort_by(&:length).inspect
end
