# The parameters of a proc, a lambda and a method that the tree-walking
# interpreter (ZR_EVAL=walk) runs take the arguments of a call as
# compiled ones do.
$VERBOSE = nil
def show(name)
  v = begin
    yield
  rescue Exception => e
    [e.class, e.message]
  end
  puts "#{name}: #{v.inspect}"
end
$seen = []
def seen(x) = ($seen << x; x)
CALLS = {
  "" => ->(c) { c.call }, "1" => ->(c) { c.call(1) }, "1, 2" => ->(c) { c.call(1, 2) }, "1, 2, 3" => ->(c) { c.call(1, 2, 3) },
  "a: 1" => ->(c) { c.call(a: 1) }, "a: 1, b: 2" => ->(c) { c.call(a: 1, b: 2) }, "1, a: 1" => ->(c) { c.call(1, a: 1) },
  '"s" => 1' => ->(c) { c.call("s" => 1) }, "[1, 2]" => ->(c) { c.call([1, 2]) }, "[1, { a: 1 }]" => ->(c) { c.call([1, { a: 1 }]) },
  "{ a: 1 }" => ->(c) { c.call({ a: 1 }) }, "1, &block" => ->(c) { c.call(1) { 5 } }, "[[1, 2], 3]" => ->(c) { c.call([[1, 2], 3]) }
}.freeze
PARAMS = ["", "x", "x, y", "x, y = 5", "*r", "x, *r, y", "x = 1, *r, y", "a:, b: 4", "x, a: 1", "a:, **k", "x, **nil",
          "(x, *y), z", "&b", "x = seen(1), a: seen(2)", "x,", "x, y = x, *r, z, a: y, **k, &b", "*r, a: 1"].freeze
def names(ps) = ps.scan(/[a-z]\w*(?=[,:)=\s]|\z)/).reject { |n| %w[seen nil].include?(n) }.uniq
PARAMS.each do |ps|
  body = "[#{(names(ps) - (ps.include?("&b") ? ["b"] : [])).join(", ")}#{", b&.call" if ps.include?("&b")}]"
  { "proc" => "proc { |#{ps}| #{body} }", "lambda" => "lambda { |#{ps}| #{body} }", "def" => "def dm(#{ps.delete_suffix(",")}) = #{body}; method(:dm)" }.each do |kind, src|
    c = begin
      eval(src)
    rescue SyntaxError => e
      puts "#{kind} #{ps}: SyntaxError"
      next
    end
    puts "#{kind} |#{ps}| #{c.arity} #{c.parameters.inspect}"
    CALLS.each do |name, call|
      $seen = []
      show("  (#{name})") { r = call.call(c); $seen.empty? ? r : [r, $seen] }
    end
  end
end
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
