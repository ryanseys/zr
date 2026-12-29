# A bare `super` in the string of an eval passes the parameters of the
# method around it, with their current values, however many blocks, strings
# and Bindings are between them.
class Above
  def greet(*args, k: 0, &block) = [args, k, block&.call]
end

def t(name)
  puts "#{name}: #{yield.inspect}"
rescue StandardError => e
  puts "#{name}: #{e.class}: #{e.message}"
end

t("eval") { Class.new(Above) { def greet(n) = eval("super") }.new.greet(9) }
t("eval eval") { Class.new(Above) { def greet(n) = eval("eval('super')") }.new.greet(9) }
t("eval eval local") { Class.new(Above) { def greet(n) = eval("q = 1; eval('super')") }.new.greet(9) }
t("eval eval eval") { Class.new(Above) { def greet(n) = eval("eval(\"eval('super')\")") }.new.greet(9) }
t("eval block") { Class.new(Above) { def greet(n) = eval("[1].map { super }") }.new.greet(9) }
t("block eval") { Class.new(Above) { def greet(n) = [1].map { eval("super") } }.new.greet(9) }
t("block eval block eval") { Class.new(Above) { def greet(n) = [1].map { eval("[2].map { eval('super') }") } }.new.greet(9) }
t("eval def eval") { Class.new(Above) { eval("def greet(n) = eval('super')") }.new.greet(9) }
t("eval def eval eval") { Class.new(Above) { eval("def greet(n) = eval(%q(eval('super')))") }.new.greet(9) }
t("eval assign eval") { Class.new(Above) { def greet(n) = eval("n = 10; eval('super')") }.new.greet(9) }
t("eval block param shadow") { Class.new(Above) { def greet(n) = eval("[5].map { |n| eval('super') }") }.new.greet(9) }
t("kw") { Class.new(Above) { def greet(n, *r, k: 3) = eval("eval('super')") }.new.greet(9, 8, k: 7) }
t("binding eval") { Class.new(Above) { def greet(n) = binding.eval("super") }.new.greet(9) }
t("eval binding eval") { Class.new(Above) { def greet(n) = eval("binding").eval("super") }.new.greet(9) }
t("eval binding eval2") { Class.new(Above) { def greet(n) = eval("zz = 1; binding").eval("super") }.new.greet(9) }
t("binding local eval") { Class.new(Above) { def greet(n) = (b = binding; b.eval("w = 1"); b.eval("super")) }.new.greet(9) }
t("block param shadow") { Class.new(Above) { def greet(n) = [5].map { |n| super }.first }.new.greet(9) }
t("block eval shadow") { Class.new(Above) { def greet(n) = [5].map { |n| eval("super") }.first }.new.greet(9) }
t("destructure") { Class.new(Above) { def greet((a, b), n) = eval("eval('super')") }.new.greet([1, 2], 9) }
t("anon") { Class.new(Above) { def greet(*, **, &) = eval("eval('super')") }.new.greet(1, 2, k: 9) }
t("define_method in def") { Class.new(Above) { def mk = define_singleton_method(:greet) { |n| eval("super") } }.new.tap(&:mk).greet(3) }
t("define_method in def, own block") { Class.new(Above) { def mk = define_singleton_method(:greet) { |n| [1].each { eval("super") } } }.new.tap(&:mk).greet(3) }
t("define_method top") { Class.new(Above) { define_method(:greet) { |n| eval("super") } }.new.greet(3) }
t("define_method top, block") { Class.new(Above) { define_method(:greet) { |n| [1].each { eval("super") } } }.new.greet(3) }
t("explicit in define_method") { Class.new(Above) { define_method(:greet) { |n| eval("super(n)") } }.new.greet(3) }
t("noblock") { Class.new(Above) { def greet(n, &nil) = eval("super") }.new.greet(3) }
t("nokey") { Class.new(Above) { def greet(n, **nil) = [1].map { eval("super") } }.new.greet(3) }
t("repeat") { Class.new(Above) { def greet(_, _, a = 1, _b = 2, *r, z) = [1].map { eval("super") } }.new.greet(3, 4, 5, 6, 7, 8) }
t("repeat2") { Class.new(Above) { def greet(_, _) = eval("super") }.new.greet(3, 4) }
t("destructure2") { Class.new(Above) { def greet(x, (a, (b, *c)), n = 3, *r, (d, e), f, k: 1, **o, &blk) = [0].map { eval("a = 9; f += 1; eval('super')") } }.new.greet(0, [1, [2, 3]], 4, 5, [6, 7], 8, k: 3, z: 1) { :b } }
t("fwd") { Class.new(Above) { def greet(...) = eval("eval('super')") }.new.greet(3, k: 4) { :blk } }
t("fwd2") { Class.new(Above) { def greet(...) = eval("eval('super(...)')") }.new.greet(3, k: 4) { :blk } }
t("fwd3") { Class.new(Above) { def greet(*) = [1].map { eval("super(*)") } }.new.greet(3, 4) }
t("fwd4") { Class.new(Above) { def greet(*, **, &) = [1].map { eval("[2].map { super(*, **, &) }") } }.new.greet(3, k: 4) { :blk2 } }
t("own block") { Class.new(Above) { def greet(n) = [1].map { eval("super { :own }") } }.new.greet(3) }
t("own super in a def in eval") { Class.new(Above) { [1].each { eval("def greet(q) = [1].map { |q| eval('super') }") } }.new.greet(3) }
# zr-test: needs macos linux
