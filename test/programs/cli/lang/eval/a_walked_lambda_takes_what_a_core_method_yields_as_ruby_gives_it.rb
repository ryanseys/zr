# A lambda or a proc that the tree-walking interpreter (ZR_EVAL=walk) made
# gets what a core method yields as a compiled one does.
$VERBOSE = nil
class Two
  include Enumerable
  def each
    yield 1, 2
    yield 3, 4
    self
  end
end
def show(name)
  v = begin
    yield
  rescue Exception => e
    [e.class, e.message]
  end
  puts "#{name}: #{v.inspect}"
end
BLOCKS = {
  one: "lambda { |k| k }", two: "lambda { |k, v| [k, v] }", opt: "lambda { |k, v = 9| [k, v] }", opts: "lambda { |k = 1, v = 9| [k, v] }",
  rest: "lambda { |*k| k }", one_rest: "lambda { |k, *v| [k, v] }", kw: "lambda { |k, v, z: 1| [k, v, z] }",
  kwreq: "lambda { |k, z:| [k, z] }", pone: "proc { |k| k }", ptwo: "proc { |k, v| [k, v] }", post: "lambda { |k, *r, v| [k, r, v] }"
}
BLOCKS.each do |n, src|
  l = eval(src)
  show("#{n} hash map") { { a: 1 }.map(&l) }
  show("#{n} two map") { Two.new.map(&l) }
  show("#{n} hash each") { r = []; { a: 1 }.each(&l) }
  show("#{n} hash select") { { a: 1 }.select(&l) }
  show("#{n} two select") { Two.new.select(&l) }
  show("#{n} two sort_by") { Two.new.sort_by { |x| x.first }.map(&l) }
  show("#{n} hash any") { { a: 1 }.any?(&l) }
  show("#{n} hash count") { { a: 1 }.count(&l) }
  show("#{n} two find") { Two.new.find(&l) }
  show("#{n} two partition") { Two.new.partition(&l) }
  show("#{n} two each_with_index") { Two.new.each_with_index.map(&l) }
  show("#{n} two flat_map") { Two.new.flat_map(&l) }
  show("#{n} hash group_by") { { a: 1 }.group_by(&l) }
  show("#{n} ary each") { [[1, 2]].each(&l) }
  show("#{n} ary map") { [[1, 2]].map(&l) }
  show("#{n} filter_map") { Two.new.filter_map(&l) }
  show("#{n} each_entry") { Two.new.each_entry.map(&l) }
  show("#{n} transform") { { a: 1 }.to_h(&l) }
  show("#{n} default") { h = Hash.new(&l); h[1] }
  show("#{n} define") { Class.new { define_method(:x, &l) }.new.x(1, 2) }
  show("#{n} curry") { l.curry.arity }
  show("#{n} arity") { [l.arity, l.parameters, l.lambda?] }
end
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
