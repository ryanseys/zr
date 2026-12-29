# Ractor.shareable_proc, shareable_lambda and make_shareable of a block
# that the tree-walking interpreter (ZR_EVAL=walk) made: it keeps the
# values of the locals that it reads, and is refused for the others.
$VERBOSE = nil
$stdout.sync = true
def t(l)
  r = yield
  puts "#{l}: #{r.inspect}"
rescue Exception => e
  puts "#{l}: #{e.class}: #{e.message.gsub(/0x\h+/, "XX")}"
end
def go(src, b = nil) = eval(src, b)
t("plain") { go("Ractor.shareable_proc { 1 + 2 }").call }
t("captured") { go("x = 5; Ractor.shareable_proc { x + 2 }").call }
t("reassigned") { go("y = 5; y = 6; Ractor.shareable_proc { y + 2 }") }
t("written") { go("y = 5; Ractor.shareable_proc { y = 2 }") }
t("unshareable") { go("z = +'a'; Ractor.shareable_proc { z }") }
t("nested block") { go("z = 4; Ractor.shareable_proc { [1, 2].map { |v| v * z } }").call }
t("nested in block") { go("[1, 2].map { |v| Ractor.shareable_proc { v * 3 } }").map(&:call) }
t("param reassigned") { go("[1, 2].map { |v| v += 1; Ractor.shareable_proc { v * 3 } }") }
t("method param") { go("def m1(q, *r, k: 3, **o, &b) = Ractor.shareable_proc { [q, k] }; m1(2)").call }
t("anonymous rest") { go("def m2(*) = Ractor.shareable_proc { [*] }; m2(2)").call }
t("yield") { go("def m3 = Ractor.shareable_proc { yield }; m3 { 1 }") }
t("lambda") { go("Ractor.shareable_lambda { |a| a * 2 }").call(4) }
t("lambda?") { go("Ractor.shareable_lambda { |a| a * 2 }").lambda? }
t("lambda arity") { go("Ractor.shareable_lambda { |a| a * 2 }").call }
t("lambda return") { go("Ractor.shareable_lambda { |a| return a * 2; 5 }").call(3) }
t("passed lambda") { go("pr = proc { |a| a }; Ractor.shareable_lambda(&pr)").lambda? }
t("self") { go("Ractor.shareable_proc(self: 5) { self + 1 }").call }
t("self in block") { go("Ractor.shareable_proc(self: 5) { [1].map { |x| self + x } }").call }
t("ivar self") { go("Ractor.shareable_proc { @a }").call }
t("frozen") { r = go("Ractor.shareable_proc { 1 }"); [r.frozen?, Ractor.shareable?(r)] }
t("binding") { go("Ractor.shareable_proc { 1 }").binding }
t("place") { r = go("\n\nRactor.shareable_proc { 1 }"); [r.source_location, r.source_range.inspect] }
t("inspect") { go("Ractor.shareable_proc { 1 }").inspect.sub(/0x\h+/, "XX") }
t("make nil self") { Ractor.make_shareable(nil.instance_exec { go2 = eval("proc { 7 }") }).call }
t("make main self") { Ractor.make_shareable(go("proc { 7 }")) }
t("make in array") { Ractor.make_shareable([nil.instance_exec { eval("w = 3; proc { w }") }]).first.call }
t("outer local") { ol = 3; go("Ractor.shareable_proc { ol }", binding).call }
t("outer unshareable") { ou = +"s"; go("Ractor.shareable_proc { ou }", binding) }
class Sub < Proc; end
t("subclass") { Sub.new(&go("proc { |a| a }")).then { |s| [s.class, s.arity, s.parameters, s.call(1)] } }
t("binding locals") { b = go("aa = 1; bb = 2; proc { aa }").binding; [b.local_variables.first(2), b.local_variable_get(:aa), b.receiver.to_s, b.eval("aa + bb")] }
t("binding of each local") { b = go("aa = 1; proc { aa }").binding; b.local_variables.map { |n| b.local_variable_get(n).inspect } }
t("symbol") { go("Ractor.shareable_proc(&:to_s)").call(5) }
t("method") { go("Ractor.shareable_proc(&5.method(:+))").call(5) }
# zr-test: env ZR_EVAL=walk
# zr-test: needs macos linux
# zr-test: limits build_mb=6144 run_mb=3072
