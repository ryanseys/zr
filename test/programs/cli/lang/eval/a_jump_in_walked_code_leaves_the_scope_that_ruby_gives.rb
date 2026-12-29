# Each jump of code that the tree-walking interpreter (ZR_EVAL=walk) runs
# leaves the scope that ruby gives, through the program's own methods and
# through core ones.
$VERBOSE = nil
def show(name)
  v = begin
    yield
  rescue Exception => e
    [e.class, e.message, (e.reason if e.is_a?(LocalJumpError)), (e.exit_value if e.is_a?(LocalJumpError))]
  end
  puts "#{name}: #{v.inspect}"
end
def swallow
  yield
rescue Exception => e
  [:swallowed, e.class]
ensure
  $seen = $!.inspect
end
def twice
  [yield(1), yield(2)]
end
def ev(s) = eval(s)

show("break swallow") { ev("swallow { break 5 }") }
show("errinfo break") { ev("swallow { break 5 }"); $seen }
show("return swallow") { ev("def r1; swallow { return 6 }; 7; end; r1") }
show("errinfo return") { ev("r1"); $seen }
show("next") { ev("twice { |x| next x * 2 if x == 1; x }") }
show("redo") { ev("n = 0; twice { |x| n += 1; redo if n < 3; [x, n] }") }
show("redo arg kept") { ev("[1].each { |x| x += 1; redo if x < 5; $x = x }; $x") }
show("redo for") { ev("out = []; n = 0; for x in [1, 2]; n += 1; x += 10; out << x; redo if n == 1; end; [out, n, x]") }
show("while break") { ev("i = 0; r = while true; i += 1; break i * 2 if i == 3; end; [i, r]") }
show("while next") { ev("i = 0; o = []; while i < 5; i += 1; next if i.odd?; o << i; end; o") }
show("while redo") { ev("i = 0; o = []; while i < 3; i += 1; o << i; redo if i == 3 && o.size < 6; end; o") }
show("while cond break") { ev("while (break 4 if true; 1); end") }
show("until cond next") { ev("n = 0; until (n += 1; next if n < 4; true); end; n") }
show("begin while") { ev("i = 0; begin; i += 1; break if i > 7; next if i < 5; end while i < 3; i") }
show("begin while redo") { ev("i = 0; begin; i += 1; redo if i < 5; end while false; i") }
show("nested loops") { ev("o = []; a = 0; while a < 3; a += 1; b = 0; while b < 3; b += 1; next if b == 2; break if a == 2; o << [a, b]; end; end; o") }
show("break in nested block") { ev("[1, 2].map { |a| [3, 4].each { |b| break b * a if b == 4 } }") }
show("lambda return") { ev("l = -> { [1, 2].each { |x| return x }; 9 }; [l.call, l.()]") }
show("lambda return own") { ev("l = ->(x) { return :neg if x < 0; :pos }; [l.(1), l.(-1)]") }
show("lambda break") { ev("l = lambda { break 3; 4 }; l.call") }
show("lambda next") { ev("l = -> { next 3; 4 }; l.call") }
show("lambda break in block") { ev("l = -> { [1].each { break 5 }; 6 }; l.call") }
show("Kernel#lambda return") { ev("l = lambda { |x| return x; 4 }; l.call(8)") }
show("Kernel#lambda nested return") { ev("l = lambda { |x| [1].each { return x }; 4 }; l.call(8)") }
show("define_method return") { ev("self.class.send(:define_method, :dm1) { |x| return x * 2; 4 }; dm1(4)") }
show("define_method nested return") { ev("self.class.send(:define_method, :dm2) { |x| [1].each { return x * 2 }; 4 }; dm2(4)") }
show("define_method break") { ev("self.class.send(:define_method, :dm3) { |x| break x * 2; 4 }; dm3(4)") }
show("define_singleton_method") { ev("o = Object.new; o.define_singleton_method(:z) { return 11 }; o.z") }
show("proc break ended") { ev("pr = proc { break 1 }; pr.call") }
show("proc new break ended") { ev("pr = Proc.new { break 1 }; pr.call") }
show("proc next") { ev("pr = proc { next 1; 2 }; pr.call") }
show("orphan return") { ev("def mk; proc { return 1 }; end; mk.call") }
show("orphan return lambda") { ev("def mk2; -> { proc { return 1 } }; end; mk2.call.call") }
show("return through ensure") { ev("$o = []; def r2; [1].each { begin; return 1; ensure; $o << $!; end }; ensure; $o << :m; end; [r2, $o]") }
show("break through ensure") { ev("$o = []; r = [1].each { begin; break 1; ensure; $o << $!; end }; [r, $o]") }
show("next through ensure") { ev("$o = []; r = [1, 2].map { |x| begin; next x; ensure; $o << $!; end }; [r, $o]") }
show("loop break through ensure") { ev("$o = []; r = while true; begin; break 1; ensure; $o << $!; end; end; [r, $o]") }
show("own return through ensure") { ev("$o = []; def r3; begin; return 1; ensure; $o << $!; end; end; [r3, $o]") }
show("errinfo in rescue") { ev("$o = []; def r4; begin; raise 'x'; rescue; begin; return 1; ensure; $o << $!.message; end; end; end; [r4, $o, $!]") }
show("ensure overrides") { ev("def r5; begin; return 1; ensure; return 2; end; end; r5") }
show("ensure break overrides raise") { ev("[1].each { begin; raise 'x'; ensure; break 3; end }") }
show("retry") { ev("n = 0; begin; n += 1; raise 'x' if n < 3; n; rescue; retry; end") }
show("retry nested ensure") { ev("$o = []; n = 0; begin; n += 1; raise 'x' if n < 3; [n, $o]; rescue; begin; retry; ensure; $o << [n, $!&.message]; end; end") }
show("retry own ensure") { ev("$o = []; n = 0; begin; n += 1; raise 'x' if n < 3; n; rescue; retry; ensure; $o << n; end; [n, $o]") }
show("retry in nested rescue") { ev("$o = []; n = 0; begin; n += 1; $o << n; raise 'x' if n < 4; n; rescue; begin; raise 'y' if n.odd?; rescue; end; retry; end; $o") }
show("else raises") { ev("begin; 1; rescue; :wrong; else; raise 'from else'; end") }
show("else value") { ev("begin; 1; rescue; 2; else; 3; ensure; 4; end") }
show("rescue Exception own") { ev("begin; [1].each { break 5 }; rescue Exception; :wrong; end") }
show("rescue Exception return") { ev("def r6; begin; [1].each { return 5 }; rescue Exception; :wrong; end; end; r6") }
show("rescue Exception loop") { ev("while true; begin; break 5; rescue Exception; break :wrong; end; end") }
show("default return") { ev("def r7(a = (return 5 if true; 1)); 6; end; [r7, r7(1)]") }
show("default nested return") { ev("def r8(a = [1].each { return 5 }); 6; end; [r8, r8(1)]") }
show("default break") { ev("twice { |a, b = (break 5 if true; 1)| 6 }") }
show("lambda default return") { ev("l = ->(a = (return 5 if true; 1)) { 6 }; [l.call, l.call(1)]") }
show("kw default return") { ev("def r9(a: (return 5 if true; 1)); 6; end; [r9, r9(a: 1)]") }
show("sclass return") { ev("def r10; class << self; return 5; end; 6; end; r10") }
show("sclass block return") { ev("def r11; class << self; [1].each { return 5 }; end; 6; end; r11") }
show("super break") { ev("class SA; def m; yield 1; yield 2; end; end; class SB < SA; def m; super { |x| break x * 10 }; end; def n; [m, 1]; end; end; SB.new.n") }
show("zsuper break") { ev("class SC < SA; def m; super { break 7 }; end; end; SC.new.m") }
show("super return") { ev("class SD < SA; def m; super { |x| return x * 10 }; 3; end; end; SD.new.m") }
show("yield break") { ev("def y1; r = yield 1; [:not, r]; end; y1 { |x| break x + 5 }") }
show("block pass break") { ev("def y2(&b) = twice(&b); y2 { |x| break x + 5 }") }
show("block pass return") { ev("def y3; y2 { |x| return x + 6 }; 1; end; y3") }
show("stored break") { ev("def keep(&b) = $kept = b; keep { break 5 }; $kept.call") }
show("stored return") { ev("def sr; keep { return 5 }; $kept.call; 6; end; sr") }
show("stored next") { ev("keep { |x| next x + 1; 0 }; $kept.call(5)") }
show("recursion") { ev("def rec(n, &b); return b.call(n) if n == 0; rec(n - 1) { |x| return [n, x] }; :no; end; rec(3) { |x| x }") }
show("instance_eval break") { ev("Object.new.instance_eval { break 5 }") }
show("instance_exec return") { ev("def ie; Object.new.instance_exec(1) { |x| return x + 5 }; 1; end; ie") }
show("class_eval return") { ev("def ce; Class.new.class_eval { return 5 }; 1; end; ce") }
show("Class.new break") { ev("Class.new { break 5 }") }
show("catch throw") { ev("catch(:a) { [1].each { throw :a, 5 }; 6 }") }
show("throw through ensure break") { ev("catch(:a) { [1].each { begin; throw :a, 5; ensure; break 6; end }; 7 }") }
show("break through catch") { ev("[1].each { catch(:a) { break 5 } }") }
show("loop StopIteration") { ev("o = []; r = loop { o << 1; raise StopIteration if o.size > 1 }; [o, r]") }
show("loop break") { ev("loop { break 5 }") }
show("return in eval of method") { def em; eval("return 5"); 6; end; em }
show("return in block in eval of method") { def eb; eval("[1].each { return 5 }"); 6; end; eb }
show("return in eval ensure") { def ee; eval("begin; return 5; ensure; $o = $!; end"); 6; end; [ee, $o] }
show("and or value") { ev("x = [1].each { |v| v == 1 and break :got }; x") }
show("times break") { ev("5.times { |i| break i if i == 3 }") }
show("inject break") { ev("(1..10).inject { |a, b| break a if a > 10; a + b }") }
show("each_with_index next") { ev("[5, 6].each_with_index.map { |x, i| next i if x == 5; x }") }
show("hash each break") { ev("{ a: 1, b: 2 }.each { |k, v| break k if v == 2 }") }
show("sort_by break") { ev("[3, 1, 2].sort_by { |x| break :b if x == 2; x }") }
show("sort break") { ev("[3, 1, 2].sort { |a, b| break :s }") }
show("gsub break") { ev("'abc'.gsub(/b/) { break :g }") }
show("string each_char") { ev("'abc'.each_char { |c| break c if c == 'b' }") }
show("enumerator lazy") { ev("(1..Float::INFINITY).lazy.map { |x| x * 2 }.each { |x| break x if x > 5 }") }
show("symbol to_proc") { ev("[1, 2].each(&:succ)") }
show("flip") { ev("(1..10).select { |i| true if (i == 3)..(i == 5) }") }
show("class body block return") { ev("class CBR; [1].each { return 5 }; end; 6") }
show("module body lambda") { ev("module MBL; X = -> { return 5 }.call; end; MBL::X") }
show("block break value nil") { ev("[1].each { break }") }
show("break splat") { ev("[1].each { break 1, 2 }") }
show("return multiple") { ev("def rm; return 1, *[2, 3]; end; rm") }
show("next multiple") { ev("[1].map { next 1, 2 }") }
show("case break") { ev("[1, 2].each { |x| case x when 2 then break :two end }") }
show("redo in lambda") { ev("n = 0; l = -> { n += 1; redo if n < 4; n }; l.call") }
show("redo through ensure") { ev("$o = []; n = 0; [1].each { begin; n += 1; redo if n < 3; ensure; $o << [n, $!]; end }; $o") }
# zr-test: env ZR_EVAL=walk
# zr-test: limits build_mb=6144 run_mb=3072
